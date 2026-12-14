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
- The 1.7 GitHub release process requires a signed, product-bound Sparkle feed and Ed25519 plus ML-DSA-87 signatures on ZIP updates. Mac App Store builds update through Apple
- Outbound network access is limited to Sparkle update checks against the configured appcast feed and downloading signed update archives when an update is accepted
- No telemetry/tracking code paths in app source

## Data formats and recovery in 1.7

The [data protection inventory](docs/CRYPTOGRAPHY.md) describes the two editions' shared cryptography, file limits and migration checks. These implementation details do not establish certification or full compliance with CNSA 2.0.

- New portable backups use a random 256-bit file key with AES-256-GCM. Argon2id v1.3 derives the password wrapping key from an NFC-normalized UTF-8 password and a random 16-byte salt, with 128 MiB of memory, three passes and one lane. The file also authenticates the parameters and both the presence and contents of the wrapped keys.
- A recovery key is optional and disabled by default. It unlocks its backup independently of the password. Store it separately from the file. The generator uses 260 random bits per password or recovery key. CoPaRe does not copy these secrets to the clipboard or save them in preferences or Keychain. A weak password can still expose a backup even if a strong recovery key is available.
- The reader retains the 1.6 Argon2id profile for v2 backups and PBKDF2-HMAC-SHA-256 for v1. Restoration leaves the source file untouched. Before upgrading, make an encrypted backup using the older version if you may need to return to it. Earlier versions cannot open v3 files. See [backup and restore instructions](README.md#back-up-and-restore-snippets).
- Local vaults, in-memory lock snapshots and pending changes use separate HKDF-SHA-512 purpose labels and fresh random nonces. The vault also authenticates its version, Keychain service and timestamp. CoPaRe reads older vaults with their existing keys and verifies the replacement before retiring old vault keys. The optional portable recovery key cannot unlock the local vault or recover pending edits.
- Locking blocks access and pauses capture even on storage failure. If a vault warning appears, unlock and retry the save or export a backup before quitting. In the exceptional case where snapshot sealing fails, the app keeps the original session-encrypted bodies and their in-memory previews outside the visible history until authenticated recovery or wipe.
- Plain JSON exports need explicit confirmation. With unlock protection enabled, exporting JSON, weakening lock protection, turning off persistence and wiping require a fresh system authentication. Wipe can run from a locked session without revealing its contents. It does not erase exported files, copies made by other apps or system backups.
- Files are staged with owner-only permissions before writing and committed by a same-volume rename. Use a protected destination for exports. A file provider or backup system can copy files independently.
- Search Web previews up to 300 characters before opening Google in a browser. It is unavailable in Strict and for files, images, masked previews and text classified as sensitive. Detection cannot identify every secret.

## GitHub update trust

The [1.7 installer](scripts/update-signatures/README.md) checks both signatures before unpacking a ZIP. It also checks the extracted app's identity, nested code, version, feed and public keys. The installed build is the rollback floor for in-app updates. A manual installation can replace that trust state. A key change requires a separately trusted installation. Automatic key rotation remains an offline experiment.

An older client uses its own checks to install 1.7. The additional signature applies to subsequent in-app upgrades. The feed, DMG, Apple code signing and Mac App Store distribution retain their existing trust mechanisms. This change does not establish end-to-end post-quantum security.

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
