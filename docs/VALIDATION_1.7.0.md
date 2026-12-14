# CoPaRe 1.7.0 (24) local validation

The following checks ran on 14 December 2026 on an Apple silicon Mac with Xcode 27.2. The minimum system remains macOS 26.2. The app tests used synthetic data and isolated identities. The Mac App Store export used the configured Apple signing identity.

| Check | Result |
|---|---|
| App Store host | All 121 unit tests passed in 13 suites using a separate test identity. |
| GitHub host | The same 121 tests passed in a temporary project copy targeting the GitHub build, with its network updater inactive. |
| Interface | All nine functional and launch checks passed with a separate App Store test identity. The test host now comes to the foreground before interaction. Backup checks cover separate acknowledgements, hiding secrets, cancellation and switching to recovery-key entry. Launch performance was excluded. |
| Compatibility | Both hosts read backups created with the 1.5.1 and 1.6.0 writers. A separate local run also tested both earlier vault writers with and without unlock protection. |
| New file format | An independent Argon2id, HKDF-SHA-512 and AES-GCM fixture opened with both credentials. Tests covered altered parameters, altered key slots, Unicode, duplicate imports, wrong credentials, size limits and cancellation. |
| Vault and pending changes | Tests covered key rotation, preserving old data on failed migration, deletion protection, lock, recovery after restart and wipe. An injected read error preserved a v2 protected vault, its key, pending edits and deletion markers through restart. Mismatched staged bytes aborted both transitions between protected and unprotected storage without changing settings. |
| Distribution builds | Unsigned App Store Release and GitHub Distribution builds contain arm64 and x86_64 code. The App Store package check passed without Sparkle, update keys or updater-specific entitlements. |
| Signed Mac App Store package | Xcode archived and exported 1.7.0 (24). The installer certificate and Apple Distribution signature were verified. Both slices passed strict signature verification. The bundle and team IDs, sandbox and user-selected file access match the 1.6.0 package. No network entitlement, Sparkle, updater key or debugger permission was present. The provisioning profile expires on 31 July 2027. |
| GitHub installer | The patched Sparkle 2.11.0 Autoupdate tool built for both architectures. The native integration test exercised 27 scenarios with temporary ad hoc signatures. Two valid applications passed, 16 inputs were rejected before extraction and nine failed after extraction. |
| Signature and feed checks | 40 archive checks and 14 Sparkle feed and ZIP checks passed. The verifier rejected a modified ZIP even after the test Ed25519 signer signed it again. The separate key-rotation simulation passed 18 checks. Automatic rotation is disabled in production. |
| Full ZIP rehearsal | A temporary copy of the universal GitHub app with the patched helper passed strict nested signature checks before packaging and after streaming extraction. Sparkle generated a local feed. Both ZIP signatures, the signed feed and extracted metadata verified with temporary keys. |

See the [data inventory](CRYPTOGRAPHY.md) and [installer test commands](../scripts/update-signatures/README.md).

## Scope and remaining release checks

- The tests ran natively on arm64. Intel execution, a successful interactive macOS unlock with provisioned 1.7 identities and an actual signed upgrade on each channel remain unverified. Local data tests used isolated keys.
- The installer integration test stops before installation. It excludes XPC launch, actual replacement and relaunch. The full ZIP rehearsal used an ad hoc signature. It did not use a Developer ID certificate or submit anything to Apple.
- The GitHub [1.6.0 release](https://github.com/mane/CoPaRe/releases/tag/v1.6.0) offered a DMG and checksum during this check. The [signed feed on main](https://github.com/mane/CoPaRe/blob/main/release/appcast.xml) still advertised 1.5.1 (22). Test direct upgrades from both versions in a private environment, then test a higher build from the packaged 1.7 client. Earlier installers enforce their own signature policies.
- A release operator must provision the independent production key, protect its backup and confirm the public key. Verify Developer ID export, nested signatures, notarization, Gatekeeper and the exact ZIP and feed before publication. The GitHub release and website are separate from the [Mac App Store submission](../release/APP_STORE_SUBMISSION.md).
