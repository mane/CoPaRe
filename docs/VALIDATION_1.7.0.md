# CoPaRe 1.7.0 (24) local validation

The following checks ran on 14 December 2026 on an Apple silicon Mac with Xcode 27.2. The minimum system remains macOS 26.2. No live clipboard data, production signing keys or user vaults were needed.

| Check | Result |
|---|---|
| App Store host | All 119 unit tests passed in 13 suites using a separate test identity. |
| GitHub host | The same 119 tests passed in a temporary project copy targeting the GitHub build, with its network updater inactive. |
| Interface | All nine functional and launch checks passed with a separate App Store test identity. The test host now comes to the foreground before interaction. Backup checks cover separate acknowledgements, hiding secrets, cancellation and switching to recovery-key entry. Launch performance was excluded. |
| Compatibility | Both hosts read backups created with the 1.5.1 and 1.6.0 writers. A separate local run also tested both earlier vault writers with and without unlock protection. |
| New file format | An independent Argon2id, HKDF-SHA-512 and AES-GCM fixture opened with both credentials. Tests covered altered parameters, altered key slots, Unicode, duplicate imports, wrong credentials, size limits and cancellation. |
| Vault and pending changes | Tests covered key rotation, preserving old data on failed migration, deletion protection, lock, recovery after restart and wipe. One timing-dependent check was changed to wait for persistence and verify the actual saved fields. |
| Distribution builds | Unsigned App Store Release and GitHub Distribution builds contain arm64 and x86_64 code. The App Store package check passed without Sparkle, update keys or updater-specific entitlements. |
| GitHub installer | The patched Sparkle 2.11.0 Autoupdate tool built for both architectures. The native integration test exercised 27 scenarios with temporary ad hoc signatures. Two valid applications passed, 16 inputs were rejected before extraction and nine failed after extraction. |
| Signature and feed checks | 40 archive checks and 14 Sparkle feed and ZIP checks passed. The verifier rejected a modified ZIP even after the test Ed25519 signer signed it again. The separate key-rotation simulation passed 18 checks. Automatic rotation is disabled in production. |
| Full ZIP rehearsal | A temporary copy of the universal GitHub app with the patched helper passed strict nested signature checks before packaging and after streaming extraction. Sparkle generated a local feed. Both ZIP signatures, the signed feed and extracted metadata verified with temporary keys. |

See the [data inventory](CRYPTOGRAPHY.md) and [installer test commands](../scripts/update-signatures/README.md).

## Scope and remaining release checks

- The tests ran natively on arm64. Intel execution, a successful interactive macOS unlock with provisioned 1.7 identities and an actual signed upgrade on each channel remain unverified. Local data tests used isolated keys.
- The installer integration test stops before installation. It excludes XPC launch, actual replacement and relaunch. The full ZIP rehearsal used an ad hoc signature. It did not use a Developer ID certificate or submit anything to Apple.
- The GitHub [1.6.0 release](https://github.com/mane/CoPaRe/releases/tag/v1.6.0) offered a DMG and checksum during this check. The [signed feed on main](https://github.com/mane/CoPaRe/blob/main/release/appcast.xml) still advertised 1.5.1 (22). Test direct upgrades from both versions in a private environment, then test a higher build from the packaged 1.7 client. Earlier installers enforce their own signature policies.
- A release operator must provision the independent production key, protect its backup and confirm the public key. Verify Developer ID export, nested signatures, notarization, Gatekeeper and the exact ZIP and feed before publication. The Mac App Store needs its own signed archive and submission. No publication or website changes are part of these local checks.
