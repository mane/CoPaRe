# GitHub update signature rehearsal

Run `swift scripts/update-signatures/HybridUpdateCheck.swift` from the repository root on macOS 26+ with the macOS 26 SDK or newer. The script runs entirely offline, creates fresh in-memory test keys, and uses synthetic archive bytes. A failing check stops the process with a nonzero exit status. It never uses the production Sparkle key, developer certificates, or release feed.

This rehearsal is outside both app targets. CoPaRe 1.6.0 still relies on Sparkle and Apple code signing for GitHub updates. Mac App Store releases use Apple's update channel. The test does not provide post-quantum enforcement for installed copies.

## What the test covers

The test signs one unambiguous binary manifest with Ed25519 and ML-DSA-65. Both signatures must be valid under the currently pinned public keys. The signed fields identify the product, channel, numeric version, build, archive SHA-256 digest, key epoch, current key pair fingerprint, and any proposed replacement fingerprint. The verifier rejects a foreign product or channel, a lower marketing version, a build at or below the installed build, modified bytes, and missing or incorrect signatures.

The rotation case also requires both new keys to sign the same transition. The client accepts proposed pins only after validating the outgoing pair's signatures and proving possession of the incoming pair. After committing that transition, the old signers cannot authorize a higher build. No client state is persisted in this test.

## Sparkle feed checks

Run `swift scripts/update-signatures/AppcastCheck.swift /path/to/2.11/bin/generate_appcast /path/to/2.9/bin/sign_update` from the repository root. The optional second tool checks signatures with the Sparkle version shipped in 1.5.1. The script creates an ephemeral key and a metadata-only 1.6.0 archive, verifies its feed and ZIP, and checks rejection of malformed and mismatched releases. Test an actual signed upgrade separately before publishing.

## Migration plan

1. Preserve the existing Sparkle signatures, Developer ID signing, notarization and feed verification. Serve a signed feed that identifies `io.copare.app` before requiring that identifier on installed clients. Exercise upgrades from 1.5.1 and later clients with a private test feed.
2. Keep the current Sparkle signing key available for a bridge release. With feed failure expiry set to zero, Sparkle 2.11 disables its key rotation fallback by default. A ZIP archive alone cannot rotate that key with pre-extraction verification. Test a separately planned bridge under the **existing** key before retiring it. Keep a verified manual reinstall path for clients that miss the bridge or lose their trust anchor.
3. Before enabling hybrid verification, review the actual updater's support for enforcing both checks before extraction and installation. Include all update paths, including background updates and any future deltas. A detached signature that an updater can ignore provides no enforcement. Keep production signing keys independent and pin their public keys in a trusted release.
4. Require the candidate application's signed bundle metadata to match the verified manifest. Store the highest accepted build and key epoch durably, commit new pins only after the verified installation succeeds, and reject rollback, replay, and fallback to single-signature updates. Test interrupted installation, skipped releases, staged rollouts, key compromise recovery, and reinstall behavior before production use.

See [Sparkle signing and key rotation](https://sparkle-project.org/documentation/), [Sparkle update settings](https://sparkle-project.org/documentation/customization/), [Apple's CryptoKit guidance](https://developer.apple.com/videos/play/wwdc2025/314/) and [NIST FIPS 204](https://csrc.nist.gov/pubs/fips/204/final).
