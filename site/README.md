# CoPaRe website

The static site at [copare.it](https://copare.it/) includes the home page,
support guide and privacy policy in eleven languages. English keeps the original
URLs. Other pages use the same structure under `/it/`, `/fr/`, `/de/`, `/es/`,
`/pt/`, `/nl/`, `/pl/`, `/ja/`, `/zh-hans/` and `/ko/`. The language picker
links directly to the corresponding page. No scripts, cookies, analytics,
remote fonts or third-party assets are needed.

## Editing and checks

Edit `website/templates/`, `website/i18n/` and `website/build.py` from the
repository root. Edit CSS and static assets in `site/` directly. Python 3 and
its standard library are enough to rebuild and check the pages.

```sh
python3 website/build.py
python3 website/build.py --check
python3 website/verify.py
python3 -m http.server 8765 --bind 127.0.0.1 --directory site
```

Check the preview at [localhost](http://127.0.0.1:8765/) on desktop and
mobile. Commit both the source and generated pages. Publish the contents of
`site/` including `.htaccess`, preserving the existing server configuration
and backing up the previous site. No server build is required. After deploying,
run `python3 website/verify.py --live` with curl installed to compare the
published files with this checkout.

## Release checklist

- Update the GitHub version in the generator and all catalogs. Verify the
  published DMG, SHA-256 file, release notes and global Mac App Store link.
  Apple availability depends on review and region.
- Refresh the upgrade guide at `/support/#backups` and all translations.
- Use new filenames for immutable images. The CoPaRe 1.7.0 history window and
  backup dialog in `assets/optimized/` were captured from the isolated app UI
  with example data. The screenshots in App Store Connect are managed separately.
- Preserve the URLs registered in App Store Connect.

## App Store Connect URLs

- [Marketing](https://copare.it/)
- [Support](https://copare.it/support/)
- [Privacy policy](https://copare.it/privacy/)
- [User privacy choices](https://copare.it/privacy/#privacy-choices)
