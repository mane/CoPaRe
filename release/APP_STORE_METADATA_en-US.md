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

## macOS App Version 1.7.1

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
1.7.1

What's New

Open CoPaRe now brings up the main window from the menu bar or Quick Copy even when your clipboard history is empty. You can create a snippet without copying anything first.

Copyright:
© 2026 EDDY BOSCOLO

## App Review Information

Sign-in required:
No

Demo account:
Not applicable

Review notes:
CoPaRe is a sandboxed macOS menu bar clipboard utility. No account, subscription, server or Accessibility permission is required. The Mac App Store delivers updates.

Version 1.7.1 (25) fixes a window-opening issue. To verify it, launch the app with an empty history, complete onboarding if shown and close the main window with Command-W. Click the CoPaRe menu bar icon and choose Open CoPaRe. The main window should appear with an empty history and the New Snippet button available. Close the window again, choose Quick Copy from the menu bar, then click Open CoPaRe in the panel. You can type in the search field immediately.

Clipboard history stays on the Mac and is cleared on quit. The encryption, backup formats and privacy practices are unchanged from 1.7.0. Only explicitly saved snippets and pending snippet changes can persist in encrypted local storage.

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
1.7.1

Build:
25

Build the package with scripts/app-store-build.sh before submission.
