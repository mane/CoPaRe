# CoPaRe 1.6.0 (23) validation

Local checks on 13 December 2026 used Xcode 27.2 and an Apple Silicon Mac. The unsigned Mac App Store Release build and the unsigned GitHub Distribution build both contain arm64 and x86_64 code. The tests ran on arm64. Both builds retain the macOS 26.2 deployment target.

| Check | Result |
|---|---|
| CoPaReTests on the App Store host | 110 tests passed across 13 suites. |
| CoPaReTests on the GitHub host | The same 110 tests passed across 13 suites. A temporary copy of the Xcode project redirected the unit test dependency and scheme to the GitHub target. The updater was disabled for tests. |
| Interface | Eight functional UI and launch tests passed with a separate App Store test identity, private pasteboard, temporary files and test keys. Launch performance was excluded. |
| Previous backups | Both hosts read the same v1 fixture produced with the 1.5.1 implementation. The backup and transfer implementations match 1.5.0. Tests covered original and equivalent accented passwords, emoji, wrong passwords, v2 re-export and restore, and a byte-for-byte comparison of the original file. |
| New backups | Argon2id matched an independent reference vector. Authentication rejected modified contents and unsupported cost parameters. File tests covered size limits, cancellation and private permissions. |
| Bundles | The App Store package check passed without Sparkle, update keys or network entitlements. Both builds include the Sodium license notices. Temporary copies passed strict local code signature checks for both architectures after ad hoc signing, including the GitHub updater helpers. |
| GitHub updates | The feed rehearsal passed 13 checks. A separate run used a ZIP of the full locally signed GitHub app with a temporary update key and test URL. Sparkle 2.9.0 and 2.11.0 tools verified the XML and ZIP signatures. The release verifier rejected tampering, foreign identifiers and version or URL mismatches. |
| Future update signatures | 18 offline checks passed for Ed25519 plus ML-DSA-65, including rotation and rollback rejection. The experimental verifier stays outside both app targets. |

## Signed distribution packages

- Apple accepted the Developer ID disk image for notarization on 13 December 2026. Stapling and Gatekeeper verification passed. The mounted copy matched the staged app and passed strict verification of both architectures and the embedded Sparkle components.
- DMG SHA-256 `d73e460213c32a8dac605bd66be0e0c964584a89b1a1e4d08bd0fd22e736248b`
- The Mac App Store package uses Apple Distribution signing and includes the provisioning profile for `io.copare.app`. App Store Connect finished processing build 23. Submission is separate from build processing.

## Compatibility and release checks

- Preserve original backups and passwords. New v2 backups and migrated local vaults need 1.6 or later. When moving a backup between distribution channels, use the encrypted export and restore actions. The portable backup needs no access to the originating Mac's Keychain.
- A signed integration host used synthetic data, unique Keychain services and the production app's private access group. An unprovisioned signature failed with `errSecMissingEntitlement`. The Developer ID export now embeds a provisioning profile and restricts access to `6246LWZM9N.io.copare.app`. The App Store package uses the same application identifier as its default group.
- The integration test wrote data with the 1.5.1 implementation under the provisioned test identity. It checked the 1.6 reader, migration, relaunch, recovery, conflicts with legacy keys, rejection of access without authentication and cleanup. The interactive unlock prompt was closed after no response, so a successful interactive unlock is unconfirmed. Tests never opened production clipboard contents or the user's vault.
- The signed Apple Distribution package and installer passed local signature checks. Check the [Apple encryption questionnaire](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations) for the actual App Store build.
- The GitHub target uses [Sparkle 2.11.0 stable](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0). Sparkle 2.9 from the 1.5.1 release successfully replaced a temporary copy with the 1.6.0 Developer ID export. The installed archive passed signature checks on both architectures. Sparkle 2.11.0 rejected a downgrade to 1.5.1 and the old feed without a product identifier. Verify the signed feed and ZIP before publishing as described in the [distribution steps](DISTRIBUTION.md).
