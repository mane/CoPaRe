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

## macOS App Version 1.6.0

Screenshots:
- release/app-store/screenshots/en-US/mac/01-private-clipboard-history.png
- release/app-store/screenshots/en-US/mac/02-privacy-controls.png
- release/app-store/screenshots/en-US/mac/03-guided-onboarding.png

Promotional Text:
Find your copies faster with Quick Copy. Edit reusable snippets, extract text from images, and carry encrypted backups between Macs. Private, local, and account-free.

Description:
CoPaRe is a private clipboard manager for macOS.

Keep recent copies close at hand without turning your clipboard into a permanent archive. Captured history stays in your current session and is cleared when CoPaRe quits. Choose which useful text to keep as reusable snippets in an encrypted local vault.

QUICK COPY, FROM YOUR KEYBOARD
Press Option-Command-V to open a compact search panel. Find an item, move through results with the arrow keys, and press Return to copy it and return to your previous app. Use the menu bar or main window to browse text, links, images, and file references.

SNIPPETS THAT FIT YOUR WORK
Create, edit, duplicate, and tag reusable text. Turn a captured text item or URL into a snippet with an explicit Save as Snippet action. Create password-protected backups of loaded snippets and restore them on another Mac running CoPaRe 1.6 or later. Backups made in 1.5 still open. Readable JSON import and export remain available as a separate choice.

TEXT FROM IMAGES
Select an image and choose Copy Text to recognize its text on your Mac. Recognition runs locally when you request it, without creating a stored OCR index.

CONTROL WHAT STAYS
Pause capture, exclude apps, set per-app capture rules, and choose retention intervals. Pin items for the current session. Sensitive-content filtering helps skip likely secrets and protected pasteboard data.

OPTIONAL AUTOMATIC PROTECTION
Require local system authentication to unlock CoPaRe. Enable locking when you leave the app, when the display or Mac sleeps, when users switch, or after inactivity within CoPaRe. Set copied content to expire from the system clipboard. CoPaRe clears only its own unchanged copy and preserves anything copied afterward.

LOCAL BY DESIGN
No account, cloud sync, analytics, advertising SDKs, or telemetry. Saved snippets are encrypted at rest. Pending snippet edits are protected by encrypted recovery when locking, so they can survive a quit without saving captured history.

CoPaRe copies selected content back to the clipboard. Paste it using your usual app shortcut. It uses public macOS APIs and does not require Accessibility permission. Search Web previews the Google query for confirmation. Strict disables web search and keeps CoPaRe copies on this Mac.

Requires macOS 26.2 or later.

Keywords:
clipboard,history,copy,paste,snippets,privacy,ocr,backup,keyboard,productivity

Support URL:
https://copare.it/support/

Marketing URL:
https://copare.it/

Version:
1.6.0

What's New

- CoPaRe locks and stops recording even if pending edits cannot be written. If you see a recovery warning, unlock and save before quitting.
- Strict keeps copies made by CoPaRe on this Mac, skips copies with uncertain origins and turns off web search. Other presets show you the exact Google query before opening your browser.
- A sensitive representation can block an entire copy. An interrupted or failed privacy scan discards the pending capture.
- Encrypted backups support locally generated passwords and automatic verification. You can still restore backups created with CoPaRe 1.5. Use 1.6 or later for new backups. Keep a backup made in 1.5 if you might return to that version.
- Turning off persistence and exporting readable JSON now require confirmation. When unlock protection is enabled, macOS authenticates these actions and a full wipe.

Copyright:
© 2026 EDDY BOSCOLO

## App Review Information

Sign-in required:
No

Demo account:
Not applicable

Review notes:
CoPaRe is a sandboxed, local macOS menu bar clipboard utility. No account, subscription, server, Accessibility permission, or external updater is required. Updates for this build are delivered through the Mac App Store.

Version 1.6.0 adds stronger password-based backups and safety checks for locking, privacy filtering and deletion. Captures stay in the current session. Only explicitly saved snippets can persist on disk.

Suggested review steps

1. Complete onboarding and create a snippet with example text.
2. In Settings, choose Create Encrypted Backup and set or generate a password. Restore the backup and check duplicate handling.
3. Choose JSON export and cancel at the readable-text warning.
4. Choose Search Web on ordinary text, inspect the query and cancel. Strict hides this option.
5. Turn on unlock protection, unlock with macOS and cancel a prompt to turn off persistence. The saved snippet should remain available.
6. Open Quick Copy with Option-Command-V. Lock CoPaRe and verify that history is hidden.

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

Both variants use CryptoKit AES-256-GCM, HKDF-SHA256, Security and Keychain for local protection. CommonCrypto PBKDF2-HMAC-SHA256 remains available for reading v1 backups. New v2 backups use the statically linked Clibsodium product of swift-sodium 0.12.0 for Argon2id password derivation. No application server or user account is involved.

The previous operating-system-only declaration no longer describes the dependencies. The 1.6 source omits the automatic exemption answer. Complete the [App Store Connect export compliance questionnaire](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations) for the actual build and distribution territories. Supply any documentation requested by Apple before release.

## Build Selection

App Store Apple ID:
6771382344

Bundle ID:
io.copare.app

Version:
1.6.0

Build:
23

Build the package with scripts/app-store-build.sh before submission.
