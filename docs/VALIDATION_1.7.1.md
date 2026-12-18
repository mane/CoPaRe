# CoPaRe 1.7.1 (25) validation

## Empty clipboard history

The menu-only launch test failed on the previous code. The scene now handles window creation even when the main window has never appeared. The same code runs in both editions.

On macOS 27.3 with Xcode 27.3, the isolated test app passed 121 unit tests across 13 suites and three focused UI tests. These used a private pasteboard, separate preferences and temporary data. The UI tests checked that the window came to the foreground with “No clipboard items” and a usable New Snippet button.

- Choose **Open CoPaRe** in the status menu before the first window has opened.
- Close the window with Command-W, then reopen it from the status menu.
- Choose **Quick Copy** before the first window has opened. Click **Open CoPaRe** in the panel, then type directly into the main search field.

Both distribution builds contain arm64 and x86_64 code. Runtime tests ran on Apple silicon. The Mac App Store package uses the same sandbox and file access permissions as 1.7.0 and excludes Sparkle.

## GitHub edition

The installer passed Developer ID verification, notarization, stapling and Gatekeeper assessment. The signing key pinned in the 1.7.0 app matched the ML-DSA-87 public key used for this release. The Sparkle feed and ZIP signatures were verified before packaging.

The signed ZIP passed 17 direct installation tests on disposable copies of versions 1.2.1, 1.3.0 through 1.3.8, 1.4.0 through 1.4.2, 1.5.0, 1.5.1, 1.6.0 and 1.7.0. The copies of 1.3.0, 1.5.1, 1.6.0 and 1.7.0 each retained their original version after cancellation, a modified feed and a modified ZIP.

These tests exercised update selection and installation separately from the scheduling timer, XPC launch and GUI relaunch. The [manual upgrade instructions](../README.md#updating-an-existing-github-installation) still apply to older installers with incorrect helper permissions.

| File | SHA-256 |
| --- | --- |
| CoPaRe-v1.7.1.dmg | `2dc3c34d4029364032fe1831b57a24ba95d29fbcaafe03fc3d6d62a176fc394c` |
| CoPaRe-v1.7.1.zip | `7dbab8d941b286686a34b63f42c1b37ff3871cc90f8247470408b6cfac8f8a31` |
| appcast.xml | `308ff1f2474ac5ce99604756d543751cb16cf9d31d6c9b4b7a0c8ac0d18d271d` |

## Production checks on 18 December 2026

All four [public release attachments](https://github.com/mane/CoPaRe/releases/tag/v1.7.1) matched the local files byte for byte. The latest release feed and the raw feed on `main` were identical. In isolated preference domains, the Sparkle framework from each of the 17 prior releases listed above ran its background check over HTTPS using its original URL. All selected 1.7.1 (25). Version 1.7.1 reported no newer update.

The [website](https://copare.it/) passed checks for 33 pages in 11 languages and 1,243 internal references. All 51 public URLs checked returned HTTP 200 and matched the generated files byte for byte.
