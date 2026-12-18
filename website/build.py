"""Generate the complete static copare.it site, with no server dependencies."""
import argparse
import json
import re
from html import escape
from pathlib import Path

SOURCE = Path(__file__).resolve().parent
SITE = SOURCE.parent / 'site'
ORIGIN = 'https://copare.it'
GITHUB = 'https://github.com/mane/CoPaRe'
VERSION = '1.7.1'
STORE = 'https://apps.apple.com/app/copare/id6771382344'
LANGUAGES = {
    'en': ('English', 'en_US'), 'it': ('Italiano', 'it_IT'),
    'fr': ('Français', 'fr_FR'), 'de': ('Deutsch', 'de_DE'),
    'es': ('Español', 'es_ES'), 'pt': ('Português', 'pt_PT'),
    'nl': ('Nederlands', 'nl_NL'), 'pl': ('Polski', 'pl_PL'),
    'ja': ('日本語', 'ja_JP'), 'zh-Hans': ('简体中文', 'zh_CN'),
    'ko': ('한국어', 'ko_KR'),
}
PAGES = {'home': '', 'help': 'support/', 'policy': 'privacy/'}
ICONS = {
    'key': 'M14 13a6 6 0 1 0-3-3l-8 8v3h4v-3h3v-2z M16 7h1',
    'seal': 'M12 2l8 3v6c0 5-4 9-8 11-4-2-8-6-8-11V5z M8 12l3 3 5-6',
    'password': 'M5 10h14v11H5z M8 10V7a4 4 0 0 1 8 0v3 M9 15h.1 M12 15h.1 M15 15h.1',
    'vault': 'M3 4h18v16H3z M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0 M12 8v2m0 4v2M3 9h2m-2 6h2',
    'update': 'M3 7l4 4 7-8 M3 15l4 4 2-2 M11 15l4 4 7-8',
    'restore': 'M3 5v6h6 M3 11a9 9 0 1 1 2 7 M12 7v5l3 2',
}
FAQ = {
    'home': ('faq', 'quit net move paste mac'),
    'help': ('help', 'open old quick missing pin restart json fail strict ocr lock clear store'),
}


def route(lang, page):
    return ('/' if lang == 'en' else f'/{lang.lower()}/') + PAGES[page]


def catalog(lang):
    path = SOURCE / 'i18n' / f'{lang}.json'
    pairs = json.loads(path.read_text(encoding='utf-8'), object_pairs_hook=list)
    values = dict(pairs)
    if len(values) != len(pairs) or any(not v.strip() for v in values.values()):
        raise ValueError(f'{path} contains duplicate keys or blank text')
    if VERSION not in values['get.dmg'] or VERSION not in values['new.label']:
        raise ValueError(f'{path} needs updated release text')
    return {k: escape(v) for k, v in values.items()}


def template(name, values):
    html = (SOURCE / 'templates' / f'{name}.html').read_text(encoding='utf-8')
    # Only insert pre-escaped values. Indent multiline fragments like the template.
    def insert(match):
        indent, key = match.groups()
        return indent + values[key].replace('\n', '\n' + indent)
    return re.sub(r'( *)\{\{([\w.]+)\}\}', insert, html).rstrip()


def features(t):
    return '\n'.join(f"""<article class="feature">
  <span class="feature-icon" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="{icon}"/></svg></span>
  <h3>{t['new.' + key]}</h3>
  <p>{t['new.' + key + 'Text']}</p>
  <span class="feature-detail">{t['new.' + key + 'Hint']}</span>
</article>""" for key, icon in ICONS.items())


def faq(page, t):
    prefix, items = FAQ[page]
    links = {
        'move': (t['support'] + '#backups', t['new.guide']),
        'net': (t['privacy'], t['privacy.link']),
        'old': (t['dmg'], t['get.dmg']),
        'store': (t['notes'], t['new.notes']),
    }
    for key in items.split():
        name = f'{prefix}.{key}'
        answer = t[name + 'Text']
        if key in links:
            url, label = links[key]
            answer += f' <a href="{url}">{label}</a>'
        yield f'<details><summary>{t[name]}<span aria-hidden="true">+</span></summary><p>{answer}</p></details>'


def render(lang, page, t):
    current = ' aria-current="page"'
    name, locale = LANGUAGES[lang]
    urls = {code: route(code, page) for code in LANGUAGES}
    alternates = {**urls, 'x-default': urls['en']}
    t = dict(t, lang=lang, name=name, locale=locale, origin=ORIGIN, version=VERSION,
             github=GITHUB, notes=f'{GITHUB}/releases/tag/v{VERSION}',
             dmg=f'{GITHUB}/releases/download/v{VERSION}/CoPaRe-v{VERSION}.dmg',
             store=STORE,
             home=route(lang, 'home'), support=route(lang, 'help'), privacy=route(lang, 'policy'),
             currentPrivacy=current if page == 'policy' else '',
             currentSupport=current if page == 'help' else '',
             title=t[page + '.title'], description=t[page + '.description'],
             canonical=ORIGIN + urls[lang], history='/assets/optimized/copare-1.7-history')
    t['alternates'] = '\n'.join(
        f'<link rel="alternate" hreflang="{code}" href="{ORIGIN}{url}">'
        for code, url in alternates.items())
    t['languages'] = '\n'.join(
        f'<a lang="{code}" hreflang="{code}" href="{url}"{current if lang == code else ""}>{LANGUAGES[code][0]}</a>'
        for code, url in urls.items())
    if page in FAQ:
        t['faq'] = '\n'.join(faq(page, t))
        backup = '/assets/optimized/copare-1.7-backup.webp'
        t['backupImage'] = (f'<a class="backup-image" href="{backup}">'
                            f'<img src="{backup}" width="1000" height="748" loading="lazy" '
                            f'alt="{t["backup.alt"]}"></a>')
    if page == 'home':
        t['features'] = features(t)
    t['body'] = template(page, t)
    return template('layout', t) + '\n'


def generate():
    files = {}
    locations = []
    keys = catalog('en').keys()
    for lang in LANGUAGES:
        t = catalog(lang)
        if t.keys() != keys:
            raise ValueError(f'{lang} has a different set of keys: {t.keys() ^ keys}')
        for page in PAGES:
            url = route(lang, page)
            files[url.lstrip('/') + 'index.html'] = render(lang, page, t)
            locations.append(f'  <url><loc>{ORIGIN}{url}</loc></url>')
    files['sitemap.xml'] = '\n'.join([
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">',
        *locations, '</urlset>', '',
    ])
    return files


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='fail on stale generated files')
    args = parser.parse_args()
    outputs = generate()
    for file, html in outputs.items():
        dest = SITE / file
        if args.check:
            if not dest.is_file() or dest.read_bytes() != html.encode('utf-8'):
                raise SystemExit(f'Stale {file}. Run python3 website/build.py')
        else:
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_text(html, encoding='utf-8')
    print(f'{len(outputs) - 1} pages in {len(LANGUAGES)} languages and sitemap.xml')
