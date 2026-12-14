"""Check the generated CoPaRe site offline. Add --live for production byte comparisons."""
import argparse
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urldefrag, urljoin, urlsplit

sys.dont_write_bytecode = True
from build import GITHUB, LANGUAGES, ORIGIN, PAGES, SITE, STORE, VERSION, route

ROOT = SITE
WEB = ORIGIN
LOCALES = [code.lower() for code in LANGUAGES]
PREFIX = {code.lower(): route(code, "home") for code in LANGUAGES}
EXPECTED = {WEB + base + sub: (lang, sub) for lang, base in PREFIX.items()
            for sub in PAGES.values()}
APPLE = STORE
GH = GITHUB + "/releases/"
DMG = f"{GH}download/v{VERSION}/CoPaRe-v{VERSION}.dmg"
REQUIRED = {APPLE, GH + "tag/v" + VERSION, DMG, DMG + ".sha256"}


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.lang = ""
        self.ids, self.links, self.refs = [], set(), set()
        self.canon, self.alts = [], []
        self.feed(path.read_text(encoding="utf-8"))
        self.close()

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "html":
            self.lang = a.get("lang", "").lower()
        if "id" in a:
            self.ids.append(a["id"])
        if tag == "a":
            self.links.add(a.get("href", ""))
        if tag == "link":
            rel = a.get("rel", "").split()
            if "canonical" in rel:
                self.canon.append(a.get("href", ""))
            if "alternate" in rel:
                self.alts.append((a.get("hreflang", "").lower(), a.get("href", "")))
        if tag == "meta" and a.get("property") == "og:image":
            self.refs.add(a.get("content", ""))
        for key in ("src", "href", "poster"):
            if key in a:
                self.refs.add(a[key] or "")
        for part in a.get("srcset", "").split(","):
            if part.strip():
                self.refs.add(part.split()[0])


def local(url):
    path = (ROOT / unquote(urlsplit(url).path).lstrip("/")).resolve()
    if ROOT not in path.parents and path != ROOT:
        raise ValueError(f"{url} outside web root")
    return path / "index.html" if path.is_dir() else path


def compare(url):
    result = subprocess.run(["curl", "-q", "--silent", "--show-error", "--compressed",
                             "--proto", "=https", "--globoff", "--connect-timeout", "6",
                             "--max-time", "25", "--retry", "1", "--write-out", "%{http_code}",
                             "--url", url], capture_output=True)
    data, status = result.stdout[:-3], result.stdout[-3:]
    if result.returncode or status != b"200":
        return f"{url} HTTP {status.decode(errors='replace')} {result.stderr.decode(errors='replace').strip()}"
    expected = local(url).read_bytes()
    if data != expected:
        return f"{url} byte mismatch (live {len(data)}, local {len(expected)})"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", help="compare against https://copare.it")
    args = parser.parse_args()
    errors = []
    urls = [x.text.strip() for x in ET.parse(ROOT / "sitemap.xml").findall("{*}url/{*}loc")]
    if sorted(urls) != sorted(EXPECTED):
        sys.exit(f"Invalid sitemap ({len(urls)} entries). Missing {sorted(EXPECTED.keys()-set(urls))}, extra {sorted(set(urls)-EXPECTED.keys())}.")
    pages = {url: Page(local(url)) for url in urls}
    files = {local(url): page for url, page in pages.items()}
    checks = set(urls) | {WEB + "/robots.txt", WEB + "/sitemap.xml"}
    if "Sitemap: " + WEB + "/sitemap.xml" not in (ROOT / "robots.txt").read_text():
        errors.append("robots.txt missing sitemap")
    refs = []
    for url, page in pages.items():
        lang, sub = EXPECTED[url]
        alternates = [(code, WEB + prefix + sub) for code, prefix in PREFIX.items()]
        alternates.append(("x-default", WEB + "/" + sub))
        if page.lang != lang or page.canon != [url]:
            errors.append(f"{url} incorrect lang={page.lang} or canonical={page.canon}")
        if not {prefix + sub for prefix in PREFIX.values()} <= page.links:
            errors.append(f"{url} missing language links")
        if sorted(page.alts) != sorted(alternates):
            errors.append(f"{url} alternate mismatch {set(page.alts)^set(alternates)} ({len(page.alts)} links)")
        if len(page.ids) != len(set(page.ids)):
            errors.append(f"{url} duplicate HTML id")
        if not sub and REQUIRED - page.links:
            errors.append(f"{url} missing links {REQUIRED - page.links}")
        for href in page.links:
            if (href.startswith("https://apps.apple.com/") and href != APPLE or
                    href.startswith((GH+"tag/", GH+"download/")) and href not in REQUIRED):
                errors.append(f"{url} unexpected release link {href}")
        refs.extend((url, ref) for ref in page.refs)
    for path in ROOT.rglob("*"):
        if not path.is_file() or path.suffix not in (".css", ".svg", ".png", ".webp", ".jpg", ".jpeg", ".ico", ".woff2"):
            continue
        url = WEB + "/" + path.relative_to(ROOT).as_posix()
        checks.add(url)
        if path.suffix == ".css":
            refs.extend((url, ref) for ref in re.findall(r"""url\(\s*['"]?([^'")\s]+)""", path.read_text()))
    for base, ref in refs:
        target, frag = urldefrag(urljoin(base, ref))
        if urlsplit(target).netloc != urlsplit(WEB).netloc:
            continue
        if not ref or not target.startswith(WEB + "/") or not local(target).is_file():
            errors.append(f"{base} broken reference {ref!r}")
            continue
        path = local(target)
        if path.suffix == ".html" and (path not in files or frag and unquote(frag) not in files[path].ids):
            errors.append(f"{base} broken page or fragment {ref!r}")
        checks.add(target)
    if errors:
        sys.exit("\n".join(errors))
    print(f"PASS offline: {len(pages)} pages, {len(LOCALES)} languages, {len(refs)} references, {len(checks)} local URLs", flush=True)
    if args.live:
        with ThreadPoolExecutor(max_workers=4) as pool:
            errors = list(filter(None, pool.map(compare, sorted(checks))))
        if errors:
            sys.exit("\n".join(errors))
        print(f"PASS live: all {len(checks)} URLs returned HTTP 200 and identical bytes")


if __name__ == "__main__":
    main()
