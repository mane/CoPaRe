# GitHub update verification in CoPaRe 1.7

The packaged GitHub edition uses Sparkle 2.11.0 with a modified Autoupdate helper. The Mac App Store target contains neither Sparkle nor the update keys. Development builds skip in-app updates unless the packaged helper and public key are present.

## What the installed app trusts

1. Sparkle authenticates its XML feed using Ed25519. The feed must identify `io.copare.app`. A signature failure cannot expire into an unsigned fallback.
2. Before extraction, [the installer patch](sparkle-installer.patch) requires a full application ZIP, a valid Sparkle Ed25519 signature, an exact positive feed length and a build number. It disables key-rotation fallback and rejects packages and deltas.
3. [ArchiveSeal](ArchiveSeal.swift) verifies the same ZIP with CryptoKit ML-DSA-87 using the installed app's public key. It checks the signed version against the installed version, requires a strictly higher build and binds that build to the feed. A file larger than 64 MiB is rejected.
4. After extraction, Sparkle checks the update. The helper also requires a top-level `CoPaRe.app`, a matching code signing identity, valid nested signatures, the signed version and build, the same bundle identifier, feed URL, public keys and update policy. Only then can Sparkle proceed with installation.

The host app's signature protects its public keys and embedded helper. The startup check for the verifier class only detects a packaging mistake. The installed version and build set the rollback floor. Manually replacing the app can reset that floor. A missing or compromised key requires a separately authenticated installation. Production builds reject changes of either key through Sparkle.

The transition *to* 1.7 is checked by the older client. The additional signature is enforced by packaged 1.7 clients on **subsequent updates**. The XML feed itself still uses Ed25519. Apple signing, notarization, manual DMG downloads and App Store updates retain their own trust mechanisms. No claim of full post-quantum security or CNSA certification follows from using ML-DSA-87.

## Signed bytes

The signer starts with a ZIP from `ditto` with an empty archive comment. It updates the two-byte little-endian comment length to 6,236 and appends the following comment.

| Size | Contents |
|---|---|
| 64 bytes | ASCII `CoPaRe1\|X.Y.Z\|BUILD`, padded on the right with spaces. Decimal components have no leading zeroes. |
| 6,172 bytes | Canonical Base64 encoding of the 4,627-byte ML-DSA-87 signature. |

ML-DSA-87 signs the bytes from the start of the ZIP through the padded metadata, including the updated comment length. Its context is `io.copare.app/github/zip/ML-DSA-87/v1`. The signature is at a fixed offset from the end. Verification never unpacks entries or searches the payload for a marker. Sparkle signs the complete resulting archive using Ed25519, including the ML-DSA-87 signature. Repacking or modifying the archive invalidates verification.

## Provisioning the release key

Retain the existing Sparkle Ed25519 key. Generate an independent ML-DSA-87 signing key once on a trusted signing Mac. The tool writes a **raw, unencrypted, 32-byte seed** with mode 0600 and refuses to replace an existing file. Use a private directory on encrypted storage outside the checkout. Secure a separate encrypted recovery copy. The private key must never be committed, supplied as a command argument or embedded in the app.

Run these commands from the repository root with Xcode and the macOS 26.2 SDK or newer. Replace the sample encrypted volume path. Only run `generate` when provisioning the first key.

```bash
mkdir -p build/tools
xcrun swiftc -O -D COPARE_SIGNER -target "$(uname -m)-apple-macos26.2" \
  scripts/update-signatures/ArchiveSeal.swift scripts/update-signatures/SigningTool.swift \
  -o build/tools/copare-sign
export COPARE_MLDSA87_KEY_FILE=/Volumes/Signing/Private/CoPaRe.mldsa87.seed
build/tools/copare-sign generate "$COPARE_MLDSA87_KEY_FILE"
```

Record the printed **public key** in a separately protected release configuration. Set `COPARE_MLDSA87_PUBLIC_KEY` to that exact Base64 string on each release. Keep this value independent of the private key file. Recomputing it from whatever key happens to be present would defeat the mismatch check. The `public` command can be used to compare against the original record during recovery.

[release.sh](../release.sh) checks the selected key, builds the helper from the pinned Sparkle commit in a temporary directory, and inserts the verifier, public key and license before Developer ID export. It signs and rechecks the ZIP before replacing local release files. A direct Xcode archive omits these steps. Review the patch and update the explicit revision check whenever the Sparkle dependency changes.

The 1.7.0 production ML-DSA-87 public key has SHA-256 `d636128af6b69514d77496d48b90f4345892cc28b8e2f7ed0f5f7814744fe21d` over the decoded public bytes. Compare it with the key in an authenticated copy of 1.7.0 before signing a later release. Keep the existing key for future updates.

## Reproducible tests

The checks use temporary signing material and local files. Set `packages` to the resolved SwiftPM package directory. The installer test also needs Python 3 and Xcode.

```bash
packages=build/release/DerivedData/SourcePackages
mkdir -p build/tools
xcrun swiftc -D COPARE_SIGNER -target "$(uname -m)-apple-macos26.2" \
  scripts/update-signatures/ArchiveSeal.swift scripts/update-signatures/ArchiveSealCheck.swift \
  -o build/tools/check-archive
build/tools/check-archive
swift scripts/update-signatures/AppcastCheck.swift "$packages/artifacts/sparkle/Sparkle/bin/generate_appcast"
scripts/update-signatures/tests/test-installer.sh "$packages/checkouts/Sparkle"
swift scripts/update-signatures/HybridUpdateCheck.swift
```

- `ArchiveSealCheck` tests the methods called by the installer, including rollback, malformed metadata and key substitution. Passing a 1.7 test ZIP and its extracted app also checks their metadata against a simulated older build with the same keys.
- `AppcastCheck` exercises the release signing tool, streaming extraction, Sparkle feed generation and both signature checks. It optionally takes an older Sparkle `sign_update` as a second argument.
- `test-installer.sh` builds the universal helper and instruments a disposable source copy to drive its real verification and extraction method on the native architecture. It uses ad hoc test signatures, skips XPC startup and stops before installation.
- `HybridUpdateCheck` separately rehearses a potential key transition with synthetic manifests. This experiment is outside the production trust path.

Before publishing, run [signed upgrade tests](../../docs/DISTRIBUTION.md#github-updater-checks-for-17) with the actual distribution identities in a private environment.

## References

The implementation uses [Apple CryptoKit MLDSA87](https://developer.apple.com/documentation/cryptokit/mldsa87) and [NIST FIPS 204](https://csrc.nist.gov/pubs/fips/204/final). The helper builds on [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/tree/bef2743ccad93e1c04e70c44cd80252d90d2637f) and its [update settings](https://sparkle-project.org/documentation/customization/).
