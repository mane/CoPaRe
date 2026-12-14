# App Store Connect Metadata - English (U.S.)

## App Information

App name:
CoPaRe

Subtitle:
Private Clipboard Manager

Primary category:
Productivity

Secondary category:
Utilities

Content rights:
CoPaRe does not contain, show, or access third-party content supplied by the developer. Clipboard content is supplied locally by the user.

Age rating notes:
No objectionable content supplied by the developer, gambling, unrestricted embedded web browser, commerce, user-generated public content, or account system.

Pricing:
Free

## macOS App Version 1.7.0

Screenshots:
- release/app-store/screenshots/en-US/mac/01-clipboard-history.png
- release/app-store/screenshots/en-US/mac/02-encrypted-backup.png
- release/app-store/screenshots/en-US/mac/03-privacy-controls.png
- release/app-store/screenshots/en-US/mac/04-quick-copy.png

Promotional Text:
Find recent copies with Quick Copy and save reusable snippets. Move encrypted backups between Macs with a password and an optional recovery key.

Description:
CoPaRe is a private clipboard manager for macOS.

Keep recent copies close at hand without turning your clipboard into a permanent archive. Captured history stays in your current session and is cleared when CoPaRe quits. Choose which useful text to keep as reusable snippets in an encrypted local vault.

QUICK COPY, FROM YOUR KEYBOARD
Press Option-Command-V to open a compact search panel. Find an item, move through results with the arrow keys, and press Return to copy it and return to your previous app. Use the menu bar or main window to browse text, links, images, and file references.

SNIPPETS THAT FIT YOUR WORK
Create, edit, duplicate, and tag reusable text. Turn a captured text item or URL into a snippet with Save as Snippet.

ENCRYPTED BACKUPS
Back up loaded snippets with your own passphrase or a password generated on your Mac. You can also generate a separate recovery key for each backup. Anyone with the file and either credential can read the snippets. Store your credentials separately from the file. CoPaRe cannot retrieve them. Test your saved password and any recovery key before discarding an earlier backup.

Restore backups made in 1.5 or 1.6, or move new backups to another Mac running CoPaRe 1.7 or later. Readable JSON import and export remain available separately.

TEXT FROM IMAGES
Select an image and choose Copy Text to recognize its text on your Mac. Recognition runs locally when you request it, without creating a stored OCR index.

CONTROL WHAT STAYS
Pause capture, exclude apps, set per-app capture rules, and choose retention intervals. Pin items for the current session. Sensitive-content filtering helps skip likely secrets and protected pasteboard data.

OPTIONAL AUTOMATIC PROTECTION
Require local system authentication to unlock CoPaRe. Enable locking when you leave the app, when the display or Mac sleeps, when users switch, or after inactivity within CoPaRe. Set copied content to expire from the system clipboard. CoPaRe clears only its own unchanged copy and preserves anything copied afterward.

LOCAL BY DESIGN
No account, cloud sync, analytics, advertising SDKs, or telemetry. CoPaRe encrypts saved snippets on disk. With snippet storage and unlock protection enabled, a local encrypted recovery file helps preserve pending edits if you quit while locked.

CoPaRe copies selected content back to the clipboard. Paste it using your usual app shortcut. It uses public macOS APIs and does not require Accessibility permission. Search Web previews the Google query for confirmation. Strict disables web search and keeps CoPaRe copies on this Mac.

Requires macOS 26.2 or later.

Keywords:
clipboard,history,copy,paste,snippets,privacy,ocr,backup,keyboard,productivity

Support URL:
https://copare.it/support/

Marketing URL:
https://copare.it/

Version:
1.7.0

What's New

- You can now create a separate recovery key for each encrypted backup. If you forget the password, that key can open the file. Store it separately from the backup.
- Each backup uses a fresh encryption key. CoPaRe can generate a longer password and hides it when you switch apps.
- CoPaRe checks saved snippets as it upgrades the local vault. Your clipboard history stays in the current session.

CoPaRe 1.7 restores backups from 1.5 and 1.6. New backups and upgraded vaults require 1.7 or later. If you might return to an earlier version, create a backup with that version before updating and keep its password.

Copyright:
© 2026 EDDY BOSCOLO

## App Review Information

Sign-in required:
No

Demo account:
Not applicable

Review notes:
CoPaRe is a sandboxed macOS menu bar clipboard utility. No account, subscription, server or Accessibility permission is required. The Mac App Store delivers updates. Clipboard history is cleared on quit. Only explicitly saved snippets and pending snippet changes can persist in local encrypted storage.

Version 1.7.0 (24) adds optional recovery keys for encrypted backups. Each key works only with its own backup. Either the password or that key can open the file. A recovery key cannot unlock the app or the local vault. CoPaRe does not send credentials to a server, save them in Keychain or copy them to the clipboard.

Suggested review steps

1. Complete onboarding. In the main window, click New Snippet and save sample text. Use a test profile and sample data only. Backups include all loaded snippets.
2. Open Settings (Command-Comma). Under Snippets, click Create Encrypted Backup… and choose Generate and Show Password. Record the password, including all hyphens.
3. Click Generate and Show Recovery Key. The password becomes hidden. Store the recovery key separately. Save Backup… stays disabled until you check both acknowledgments. Click Save Backup… and choose a new file. Wait for the verification message.
4. Click Restore Encrypted Backup… and select Recovery Key. Enter the key before clicking Choose Backup… and selecting the file. If the sample snippet is still loaded, CoPaRe skips the duplicate and reports no new snippets. On a clean profile the snippet is restored.
5. Repeat with Password and the recorded password. An incorrect password or recovery key leaves existing snippets unchanged. Backups from 1.5 and 1.6 open with their original passwords. Files created with 1.7 require version 1.7 or later.
6. To test a password-only backup, click Create Encrypted Backup…, enter and repeat a passphrase of at least 12 characters, and click Save Backup… without generating a recovery key.

Contact first name:
Eddy

Contact last name:
Boscolo

Contact phone:
Preserve the existing App Store Connect App Review contact number.

Contact email:
Preserve the existing App Store Connect App Review contact email.

## App Privacy

Privacy Policy URL:
https://copare.it/privacy/

User Privacy Choices URL:
https://copare.it/privacy/#privacy-choices

Tracking:
No

Data collected:
None

Data linked to the user:
None

Data used to track the user:
None

Third-party advertising:
No

Analytics:
No

Crash data:
No third-party crash reporting. Any crash reports are handled by Apple's system mechanisms if the user has opted in at the OS/App Store level.

## Export Compliance

The Mac App Store build uses Apple CryptoKit AES-256-GCM and HKDF-SHA-512, Security, Keychain and LocalAuthentication. The snippet vault, locked session and pending edits use distinct derived keys. Earlier local files may require HKDF-SHA-256 on read.

Portable v3 backups use a random 256-bit file key wrapped with AES-256-GCM. Argon2id v1.3 derives a wrapping key from the password and a random 16-byte salt using 128 MiB of memory, three passes and one lane. The app statically links Clibsodium from swift-sodium 0.12.0 for Argon2id. An optional, locally generated recovery secret uses HKDF-SHA-512 to derive a separate wrapping key. The reader retains the 64 MiB Argon2id profile for v2 backups and CommonCrypto PBKDF2-HMAC-SHA-256 for v1.

Complete the [App Store Connect export compliance questionnaire](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations) for this build and its actual distribution territories. CoPaRe uses standard cryptographic algorithms in addition to those provided by Apple's operating system. Check the territory selection before answering the question about France.

## Build Selection

App Store Apple ID:
6771382344

Bundle ID:
io.copare.app

Version:
1.7.0

Build:
24

Build the package with scripts/app-store-build.sh before submission.
