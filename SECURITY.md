# Security Policy

## Supported versions

Security fixes are applied to the latest `main` branch.

## Security posture

CoPaRe is built with defense-in-depth controls appropriate for a local clipboard manager.

Implemented controls:

- App Sandbox enabled
- Hardened Runtime enabled for release builds
- Release entitlement `com.apple.security.get-task-allow = false`
- Captured clipboard history is session-only and is never written to disk
- Runtime payloads are wrapped with an in-memory session key and revealed on demand
- Locking CoPaRe temporarily removes live history from the normal in-memory path, encrypts a RAM-only lock snapshot, and pauses clipboard capture until unlock
- Preview text is auto-masked for likely secret/token-like captures
- Search indexing avoids storing full plaintext bodies for copied text/URL entries
- Optional snippet persistence stores only user-authored snippets in an encrypted vault at rest in the app support container with restrictive local file permissions
- Keychain access is used for snippet-vault operations, lock/unlock, and cleanup; ordinary clipboard capture does not access Keychain
- When app lock is enabled, the saved-snippets vault key is stored with `userPresence`, so macOS requires system authentication before releasing that key
- The manager retains the protected lock-snapshot key and an authenticated `LAContext` during the unlocked session. Protected vault operations reuse that context with `interactionNotAllowed` enabled; locking discards the cached key and invalidates the context
- With snippet persistence and unlock protection enabled, pending manual snippet changes and deletion markers are encrypted in a local recovery file before asynchronous saving or automatic lock. The recovery file uses a separate HKDF-derived AES key and never contains captured history. Pending changes are recovered after authenticated unlock and the file is removed after a successful normal-vault save
- Secure Wipe removes the recovery file and attempts deletion of its protected key as well as the normal snippet-vault keys; incomplete cleanup is reported
- Sensitive file-path filtering evaluates both original and symlink-resolved paths
- Foreground application and pasteboard source markers can veto a capture. Source attribution is best effort. Strict skips unknown, conflicting and marked remote sources
- Focused detail payloads are cleared when the app resigns active and after a short timeout
- Re-copied text is marked with concealed/auto-generated pasteboard types to discourage capture by other well-behaved clipboard tools
- GitHub updates require a signed, product-bound Sparkle feed and Ed25519-signed ZIP archives verified before extraction. Mac App Store builds update through Apple
- Outbound network access is limited to Sparkle update checks against the configured appcast feed and downloading signed update archives when an update is accepted
- No telemetry/tracking code paths in app source

## Data formats and recovery in 1.6

- Portable backups use AES-256-GCM with authenticated parameters. New v2 files use NFC-normalized UTF-8 passwords, a random 16-byte salt and Argon2id v1.3 with 64 MiB, three passes and one lane. The reader rejects other v2 cost profiles before key derivation. Password generation draws 140 random bits from macOS. The generator does not copy passwords to the clipboard or write them to preferences or Keychain.
- Older v1 backups retain PBKDF2-HMAC-SHA256 with the original 32-byte salt and bounded work factor. The reader tries the supplied UTF-8 spelling first, then distinct NFC and NFD spellings. Restoration leaves the source file untouched. A 1.5 installation cannot open a new v2 backup.
- New local vaults authenticate the version, key service and timestamp. Vault, lock snapshot and recovery keys are separated by HKDF-SHA256 purpose labels and a random nonce. A read never creates a key. Legacy files can be opened with a matching modern or legacy Keychain entry. Migration verifies the replacement and checks the committed bytes before retiring old vault keys.
- Locking blocks access and pauses capture even on storage failure. If a vault warning appears, unlock and retry the save or export a backup before quitting. In the exceptional case where snapshot sealing fails, the app keeps the original session-encrypted bodies and their in-memory previews outside the visible history until authenticated recovery or wipe.
- Plain JSON exports need explicit confirmation. With unlock protection enabled, exporting JSON, weakening lock protection, turning off persistence and wiping require a fresh system authentication. Wipe can run from a locked session without revealing its contents. It does not erase exported files, copies made by other apps or system backups.
- Files are staged with owner-only permissions before writing and committed by a same-volume rename. Use a protected destination for exports. A file provider or backup system can copy files independently.
- Search Web previews up to 300 characters before opening Google in a browser. It is unavailable in Strict and for files, images, masked previews and text classified as sensitive. Detection cannot identify every secret.

The [offline update-signature rehearsal](scripts/update-signatures/README.md) exercises dual verification and key rotation with temporary keys. Neither shipping target uses that experimental verifier. No post-quantum guarantee is made for the production updater.

## What CoPaRe does not claim

- It does not guarantee detection of every secret copied to clipboard.
- It cannot protect clipboard data if the logged-in macOS session is already compromised.
- It is not a replacement for endpoint hardening (EDR, patching, account security, OS hardening).

## Verify security controls locally

Run:

```bash
./scripts/security-check.sh /Applications/CoPaRe.app
```

You can also inspect entitlements directly:

```bash
codesign -d --entitlements :- /Applications/CoPaRe.app
```

Expected release value:

- `com.apple.security.get-task-allow` must be `false`

## Reporting a vulnerability

Please do not disclose vulnerabilities publicly before a fix is available.

Include:

- impact and attack scenario
- reproduction steps
- affected commit/version
- suggested mitigation (if available)
