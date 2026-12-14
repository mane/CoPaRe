# CoPaRe 1.7.0 for macOS

**Before updating**, keep an encrypted backup created by your current version and its password if you might need to go back. CoPaRe 1.7 restores backups from 1.5 and 1.6. Earlier versions cannot open new backups or a local vault upgraded by 1.7.

## What's new

- Each encrypted backup has a fresh file key. Password protection now uses Argon2id with 128 MiB of memory. You can generate a password and an optional independent recovery key. Either credential opens that backup. Store them separately from the file and test them before discarding an earlier backup.
- CoPaRe verifies the replacement vault on disk before switching to it. If that check fails, the original stays available. Saved snippets, the locked session and pending changes use separate encryption keys.
- After installing the GitHub edition of 1.7, future in-app updates require both Ed25519 and ML-DSA-87 signatures before extraction. Older versions apply their existing checks when updating to 1.7.

## Updating

On macOS 26.2 or later, use **Check for Updates…** in the GitHub edition or wait for the next automatic check. Automatic downloads follow your settings. You can upgrade directly without installing intermediate versions.

For a new installation, download [CoPaRe-v1.7.0.dmg](https://github.com/mane/CoPaRe/releases/download/v1.7.0/CoPaRe-v1.7.0.dmg) and drag CoPaRe to Applications. Mac App Store users receive updates through Apple.

**Older installations:** Versions 1.0 and 1.1 require the DMG. Versions 1.2.1 through 1.3.3 can find the update but may fail to connect to the installer because of permissions in the old app. If that happens, or if the updater in 1.3.4 or 1.3.5 fails, quit CoPaRe and install the DMG once. The replacement includes the corrected installer.
