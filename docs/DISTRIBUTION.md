# Distribution

This document keeps release and App Store publishing details out of the main README.

## Release channels

CoPaRe has two separate distribution shapes:

- GitHub manual-install build: the `CoPaRe GitHub Release` scheme builds the `CoPaRe GitHub` target with Sparkle enabled. Signed update archives and a signed, notarized DMG are published through GitHub Releases.
- Mac App Store build: the `CoPaRe` scheme builds the `CoPaRe` target without Sparkle. All configurations use `CoPaRe-AppStore-Info.plist` and `APP_STORE` compilation. Release and Distribution use `CoPaRe.AppStore.entitlements`, including direct Xcode and Xcode Cloud archives. Debug uses `CoPaRe.AppStore.Debug.entitlements` to allow debugger attachment; it has no network or Sparkle mach lookup permissions.

The two channels can publish different versions. The repository's marketing version describes the current source; `release/appcast.xml` describes the available GitHub updates.

Do not upload the Sparkle-enabled manual-install app to App Store Connect.

## Shared feature compatibility

The following features use the same implementation in both targets. They add no entitlements, external services, Accessibility permission, private APIs, or synthetic paste events.

| Feature | Implementation and sandbox behavior |
|---|---|
| Quick Copy | The existing public Carbon hotkey opens an AppKit `NSPanel`; `NSSearchField` handles search, arrows, Return and Escape. Copy uses `NSPasteboard`, and AppKit restores the previous app's focus. |
| Snippet editing | SwiftUI editors update the local snippet model and existing encrypted vault. Saving captured text or a URL as a snippet is explicit and leaves the original capture session-only. |
| Automatic locking | Local AppKit input events measure interaction within CoPaRe. Documented app/workspace notifications cover app focus loss, display/Mac sleep and user switching. LocalAuthentication and the existing Keychain protection handle unlock. |
| Clipboard expiry | A timer records the pasteboard change count for CoPaRe's own copy and clears it only while that count is still current. Newer copies are preserved. |
| Portable backups | Native save/open panels use the existing user-selected read/write entitlement. Argon2id derives keys for new files. The v1 reader retains CommonCrypto PBKDF2-HMAC-SHA256. CryptoKit AES-256-GCM protects both formats. No password or derived key is saved. |
| Copy Text from images | Vision recognizes text on the device after an explicit action. Results go directly to the copy action without becoming a persistent OCR index or clipboard-history entry. |

Automatic locking is optional and requires unlock protection. Inactivity means inactivity within CoPaRe, rather than system-wide input monitoring. Locking on focus loss also locks CoPaRe when Quick Copy returns to another app. There is no dependency on undocumented screen-lock notifications.

With snippet persistence and unlock protection enabled, pending snippet records and deletion markers are atomically checkpointed to `snippets-pending.json` inside the app's existing support container. CryptoKit authenticates and encrypts this file using a dedicated HKDF-derived key from the authenticated session. It contains no captured clipboard history. Unlock recovers pending changes before showing the session and merges them with the normal snippet vault; the checkpoint is removed after a successful save. Secure Wipe removes the checkpoint and its protected key as well as the normal vault. This uses the existing sandbox container and Keychain access, with no additional entitlement.

The manager retains the protected snapshot key and the authenticated `LAContext` only while unlocked. Protected vault operations reuse that context with `interactionNotAllowed` enabled; they do not initiate another authentication prompt during the unlocked session. Locking discards the cached snapshot key and invalidates the context. The normal saved-snippets vault still requires an explicit load after startup, apart from restoring pending changes from the recovery file after authenticated unlock.

The App Store target continues to exclude Sparkle, its update configuration and updater-specific permissions. These implementation and bundle checks support the App Store submission; approval remains subject to Apple's review.

Both variants use CryptoKit AES-256-GCM and HKDF-SHA-512, Security and Keychain for local protection. Older files retain their original readers. New v3 backups use the statically linked Clibsodium product of swift-sodium for Argon2id password derivation. Verify both password and recovery-key restores against the [data protection inventory](CRYPTOGRAPHY.md).

The source omits the automatic exemption answer. Complete the [App Store Connect export compliance questionnaire](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations) for the actual build and distribution territories. Supply any documentation requested by Apple before release. The App Store package excludes the GitHub update verifier.

## Feature validation before distribution

Run the unit suite against the isolated App Store host:

```bash
xcodebuild -project CoPaRe.xcodeproj -scheme CoPaRe \
  -configuration Debug -destination 'platform=macOS' \
  -only-testing:CoPaReTests test
```

UI tests use a separate defaults domain, private pasteboard, temporary vault and test keys. They require a logged-in macOS session with UI testing automation available:

```bash
xcodebuild -project CoPaRe.xcodeproj -scheme CoPaRe \
  -configuration Debug -destination 'platform=macOS' \
  -only-testing:CoPaReUITests test
```

Build both distribution configurations before signing or publishing:

```bash
xcodebuild -project CoPaRe.xcodeproj -scheme CoPaRe \
  -configuration Distribution -destination 'generic/platform=macOS' \
  -derivedDataPath /tmp/copare-validation-store CODE_SIGNING_ALLOWED=NO build

xcodebuild -project CoPaRe.xcodeproj -scheme 'CoPaRe GitHub Release' \
  -configuration Distribution -destination 'generic/platform=macOS' \
  -derivedDataPath /tmp/copare-validation-github CODE_SIGNING_ALLOWED=NO build

./scripts/app-store-build.sh --unsigned-check
```

These unsigned builds validate source and bundle shape. They skip distribution signing. Use the signed channel-specific flow below for release artifacts. The App Store packaging check writes under `build/app-store/` and leaves existing exports in place.

Exercise these workflows in both variants using non-sensitive test data:

1. Open Quick Copy with `⌥⌘V`, search by title/tag/app, move with arrows, and copy with Return. Check Escape, outside-click dismissal, previous-app focus, locked-state authentication, and access to the main window. Main-window filters should not change.
2. Create, edit and duplicate snippets, including multiline text with leading/trailing whitespace. Save a captured text/URL item as a snippet, review its title/body/tags, and verify persistence after an explicit vault reload. Locking or removing the source while an editor is open must not save stale content.
3. Enable unlock protection and automatic locking. Verify focus loss, sleep/user switching and the configured period without interaction in CoPaRe. Confirm capture pauses while locked and canceled authentication does not reveal history. Save, edit and delete snippets immediately before automatic lock, quit while locked, then relaunch and unlock: pending changes must survive, previously unloaded snippets must remain in the vault, and captured history must not return. Confirm Secure Wipe removes the recovery file and protected key.
4. Enable clipboard expiry, copy from CoPaRe, and verify clearing after the selected interval. Repeat while copying something newer in another app before expiry; that newer value must remain. Check one-time-copy behavior separately from system clipboard expiry.
5. Create an encrypted backup, restore it in a separate test collection or on another Mac, and check titles, whitespace, tags and pins. Verify duplicate handling and rejection of incorrect passwords, modified files and oversized input. Confirm the separate JSON export remains readable and both formats include only loaded snippets.
6. Use Copy Text on images containing text and on an image without text. Verify recognition/copy status, cancellation when changing selection or locking, and the absence of an OCR search index or added history entry.

## Release versioning

CoPaRe uses semantic versioning for release builds:

- `major` for breaking changes (`BREAKING CHANGE` in the commit body or conventional-commit `!:` markers)
- `minor` for new features (`feat:` commits, or commit subjects that start with `Add`, `Introduce`, or `Integrate`)
- `patch` for fixes, hardening, UI refinements, docs, packaging, and maintenance changes

The release baseline is tracked with annotated git tags named `vX.Y.Z`.
Version inference compares commits since the latest release tag.

Helpers:

```bash
./scripts/version.sh current
./scripts/version.sh next
./scripts/version.sh bump
./scripts/version.sh tag
```

Tag the verified release commit after packaging. Follow the [publication order](#publishing-a-github-update) so a client never sees a feed pointing to an unpublished ZIP.

## GitHub updater checks for 1.7

The GitHub target pins [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0). Repeat the update tests after changing the pinned version. The App Store project removes only Sparkle and preserves Clibsodium.

Keep the existing Ed25519 key. The 1.5.1 feed lacks the channel bundle identifier required by 1.6. Generate the signed feed with the 2.11 tools. Confirm the application and nested helper signatures on the signed build. Check the Installer XPC service runs outside the host sandbox and the main application can contact both Sparkle services.

Before invoking `release.sh`, configure `COPARE_MLDSA87_KEY_FILE` and `COPARE_MLDSA87_PUBLIC_KEY` following the [signing and test instructions](../scripts/update-signatures/README.md). Preserve independent backups of both signing keys. The release script builds the additional verification into Sparkle's Autoupdate helper in a temporary archive, embeds the public key and signs the ZIP before Sparkle signs it. It verifies both signatures, app identifier, build, marketing version, download URL, byte length and archived Info.plist.

Test a Developer ID upgrade from 1.6 to 1.7 and from 1.7 to a higher test build in a private environment before publication. Verify that 1.7 rejects a ZIP carrying only a valid Sparkle signature. Check automatic and manual updates, cancellation and relaunch. Earlier clients use their own verification rules for the transition to 1.7.

## Signed DMG release flow

Use `scripts/release.sh` when you want a signed distribution DMG and a Sparkle-ready update archive.

The script:

- archives a universal Distribution build, then uses Xcode's Developer ID export with automatic provisioning for the private Keychain group. An Apple developer account with profile access must be available in Xcode. The unsigned archive and its ad hoc signature are intermediate files only.
- signs the exported app with your `Developer ID Application` certificate and checks the provisioning profile, app ID, Keychain group and nested signatures
- validates security entitlements
- creates `release/CoPaRe-vX.Y.Z.zip` from the signed app bundle for Sparkle
- refreshes `release/appcast.xml` using Sparkle's `generate_appcast` tool and your EdDSA update key, with only the current ZIP in a temporary generation directory
- creates a DMG in `dist/`
- signs the DMG
- optionally notarizes and staples it
- generates a SHA256 file next to the DMG
- optionally installs the verified app to `/Applications`

For safety, the release script does not replace an installed application by default. Pass `--install` only when you also want the fully verified build copied to `/Applications/CoPaRe.app` after packaging and verification finish.

Example:

```bash
./scripts/version.sh bump
git commit -am "Bump release to vX.Y.Z"
./scripts/release.sh \
  --sign-identity "Developer ID Application: NAME SURNAME (TEAMID)" \
  --notary-profile "copare-notary"
```

### Publishing a GitHub update

1. Verify the signed ZIP, XML, notarized DMG and checksum. Test upgrades from older clients using disposable copies. Keep the existing live feed in place while preparing the release.
2. Commit the release files, including the signed XML. Push only the new version tag. Stage the ZIP, DMG, checksum and the identical signed `appcast.xml` as draft release assets. The release tag must match the ZIP URL in the feed.
3. Publish the release as **Latest** with all assets present. Versions 1.3.0 and 1.3.1 fetch [the latest release attachment](https://github.com/mane/CoPaRe/releases/latest/download/appcast.xml). Fetch that attachment and its referenced ZIP over HTTPS and compare both byte for byte with the tested files.
4. Fast-forward `main` to the verified commit. Other Sparkle clients use [the feed on main](https://raw.githubusercontent.com/mane/CoPaRe/main/release/appcast.xml). Confirm the public response matches the release attachment after cache refresh. Never edit or reformat the signed XML.

One-time Sparkle setup before your first release:

```bash
xcodebuild -resolvePackageDependencies \
  -project CoPaRe.xcodeproj \
  -clonedSourcePackagesDirPath build/SourcePackages
./build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys --account io.copare.sparkle
```

Notes:

- `scripts/release.sh` uses `io.copare.sparkle` as the default Sparkle key account
- by default, Sparkle assets use the version-specific URL `https://github.com/mane/CoPaRe/releases/download/vX.Y.Z/`
- override `SPARKLE_DOWNLOAD_URL_PREFIX` only if you want to self-host update assets somewhere else
- the feed contains only the current release, so publication needs only its ZIP; older local ZIPs are preserved but do not enter the feed or generate delta dependencies
- the generated signed feed is copied byte-for-byte to `release/appcast.xml`; do not edit it after generation

Typical outputs:

- `release/CoPaRe-vX.Y.Z.zip`
- `release/appcast.xml`
- `dist/CoPaRe-vX.Y.Z.dmg`
- `dist/CoPaRe-vX.Y.Z.dmg.sha256`

## Mac App Store build flow

Use `scripts/app-store-build.sh` for a Mac App Store archive/package. It builds the `CoPaRe` target in a temporary project copy with Sparkle also removed from the package graph. The target's dedicated Info.plist and entitlements are used by both this script and direct Xcode archives. The script validates that no Sparkle framework, binary dependency, update keys, or mach lookup exceptions enter the App Store bundle, and checks that the privacy manifest is present.

Unsigned local shape check:

```bash
./scripts/app-store-build.sh --unsigned-check
```

Signed local export:

```bash
./scripts/app-store-build.sh --allow-provisioning-updates
```

For CLI signing with an App Store Connect API key:

```bash
./scripts/app-store-build.sh \
  --allow-provisioning-updates \
  --authentication-key-path /path/to/AuthKey_XXXXXXXXXX.p8 \
  --authentication-key-id XXXXXXXXXX \
  --authentication-key-issuer-id XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX
```

Typical outputs:

- `build/app-store/archives/CoPaRe-vX.Y.Z-AppStore.xcarchive`
- `build/app-store/export/`
- `release/APP_STORE_SUBMISSION.md` contains the submission checklist and review/privacy drafts

Requirements:

- App Store Connect app record for the configured bundle ID
- Apple Distribution or Mac App Distribution signing assets for team `6246LWZM9N`
- a valid Mac App Store provisioning profile, or an Xcode account/API key that can create one with `--allow-provisioning-updates`

## Repository hygiene

Keep these files versioned:

- `release/appcast.xml`
- `release/RELEASE_NOTES_vX.Y.Z.md`
- `release/APP_STORE_METADATA_en-US.md`
- `release/APP_STORE_SUBMISSION.md`
- `release/app-store/screenshots/`

Do not commit generated local build outputs:

- `build/`
- `dist/`
- `DerivedData/`
- `release/*.zip`
- `release/*.delta`
- `.xcarchive`, `.xcresult`, `.ipa`, and `.pkg` files
