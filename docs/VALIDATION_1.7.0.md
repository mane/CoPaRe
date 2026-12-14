# CoPaRe 1.7.0 (24) release validation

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

## Signed GitHub upgrades

On 14 December 2026 Apple accepted the Developer ID disk image for notarization with no reported issues. Stapling and validation passed. Gatekeeper accepted the DMG, its mounted app and the app extracted from the update ZIP. Both architectures passed strict code signature checks. The installer service runs outside the host sandbox. The host retained the network and Sparkle service permissions.

The signed feed contains one full ZIP, bundle identifier `io.copare.app`, version 1.7.0 and build 24. The historical Sparkle Ed25519 key authenticated the XML and ZIP. The ML-DSA-87 signature on the same ZIP also verified.

| Starting version | Signed upgrade test |
|---|---|
| 1.2.1, 1.3.0 through 1.3.8, 1.4.0 through 1.4.2, 1.5.0 and 1.5.1 | All 15 ZIP releases passed direct upgrades to build 24 using Sparkle 2.9.0. |
| 1.6.0 | The app from the published DMG passed a direct upgrade using Sparkle 2.11.0. |
| Private 1.7.0 test copy with build number 23 | The patched installer verified both signatures and installed build 24. This lower-numbered fixture was never distributed. |

The tests used the previously distributed Sparkle parsers, version-specific selection rules and installer code on disposable app copies. They covered automatic and interactive update selection, extraction, replacement and the installed application's signature, identity and version. Cancellation before replacement, altered XML and altered ZIPs each preserved the original copy for 1.3.0, 1.5.1, 1.6.0 and the private test build.

## Public download checks

After publication, all four [release attachments](https://github.com/mane/CoPaRe/releases/tag/v1.7.0) matched their signed or checksummed local counterparts byte for byte. The two public feed URLs returned identical XML. Versions 1.3.0 and 1.3.1 use the latest release attachment. The other tested clients use the raw XML on `main`.

In an isolated preferences domain, the Sparkle framework from each of the 16 earlier releases ran its background check over HTTPS against its original URL. All selected 1.7.0 (24). The 1.7.0 client correctly reported no new update. The isolated installation tests also passed when repeated with the public downloads.

The original DMGs matched the expected checksums and signed application code hashes. Versions 1.2.1 through 1.3.3 shipped with unresolved service names and sandboxed installer helpers. A successful check can still be followed by a connection failure in those installations. The new feed cannot change permissions in a running older app. Use the [manual upgrade instructions](../README.md#updating-an-existing-github-installation) if affected.

## Scope of verification

- The tests ran natively on arm64. Intel execution, interactive macOS unlock with provisioned 1.7 identities and an actual Mac App Store upgrade remain unverified. Local data tests used isolated keys.
- The installer tests excluded the live scheduling timer, XPC launch and GUI relaunch. The [historical helper issue](../release/RELEASE_NOTES_v1.3.6.md) can prevent some old installations from starting an upgrade. Install the new DMG once if that happens.
- The [Mac App Store submission](../release/APP_STORE_SUBMISSION.md) uses Apple's update channel.
