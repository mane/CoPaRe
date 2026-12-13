# CoPaRe 1.6.0

- CoPaRe locks and stops recording even if pending edits cannot be written. If you see a recovery warning, unlock and save before quitting.
- Strict keeps copies made by CoPaRe on this Mac, skips copies with uncertain origins and turns off web search. Other presets show you the exact Google query before opening your browser.
- A sensitive representation can block an entire copy. An interrupted or failed privacy scan discards the pending capture.
- CoPaRe accepts single-frame PNG and TIFF images up to 24 megapixels to limit memory use during privacy checks.
- Encrypted backups support locally generated passwords and automatic verification. You can still restore backups created with CoPaRe 1.5.
- Turning off persistence and exporting readable JSON now require confirmation. When unlock protection is enabled, macOS authenticates these actions and a full wipe.
- The GitHub edition uses Sparkle 2.11.0, verifies the product identifier in the signed feed and restricts updates to verified ZIP files. Its Developer ID profile enables access to CoPaRe’s private macOS Keychain group.

## Before moving between Macs

Use version 1.6 or later on the destination Mac for newly created encrypted backups. Restoring an existing backup leaves its file unchanged. Keep your original file and password until you have checked the restored snippets.

If you might return to 1.5, create and keep a backup in 1.5 before upgrading. Once 1.6 saves the local vault in its new format, older releases cannot read that vault.
