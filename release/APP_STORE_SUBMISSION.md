# Mac App Store Submission

## Current Target

- App: CoPaRe
- Version: 1.7.1
- Build: 25
- Bundle ID: io.copare.app
- Apple ID: 6771382344
- Team ID: 6246LWZM9N
- Category: Productivity
- Distribution: Mac App Store build, separate from the GitHub/Sparkle build
- Release behavior: automatically release after App Review approval, preserving the existing listing's setting

## Prepared In This Repository

- `scripts/app-store-build.sh` creates a temporary App Store project copy and builds the dedicated `CoPaRe` target without Sparkle.
- `APP_STORE` compilation disables the in-app Sparkle updater UI and status flow.
- Every App Store configuration uses `CoPaRe-AppStore-Info.plist`; packaging rejects any Sparkle `SU*` keys instead of relying on export-time removal.
- `CoPaRe/CoPaRe.AppStore.entitlements` enables sandboxing and user-selected file access without network permissions or Sparkle mach lookup exceptions. Debug has a separate entitlement file for debugger attachment.
- `CoPaRe/PrivacyInfo.xcprivacy` is bundled as an app resource and declares required-reason API usage for file timestamps and UserDefaults.
- The menu bar layout and lifecycle fix shares its implementation with the GitHub target and uses public macOS APIs without new permissions. See `docs/DISTRIBUTION.md` for implementation details and manual verification scenarios.
- The current English listing, release notes, review instructions, and encryption explanation are in `release/APP_STORE_METADATA_en-US.md`.

## Local Verification

Run this whenever the App Store path changes. Unsigned checks preserve `build/app-store/export/`. Save any package you need before running a new signed export.

```bash
./scripts/app-store-build.sh --unsigned-check
```

Create a signed App Store archive/package using the configured Xcode account:

```bash
./scripts/app-store-build.sh --allow-provisioning-updates
```

Upload directly to App Store Connect with the configured Xcode account:

```bash
./scripts/app-store-build.sh --allow-provisioning-updates --upload
```

Or provide an App Store Connect API key explicitly:

```bash
./scripts/app-store-build.sh \
  --allow-provisioning-updates \
  --authentication-key-path /path/to/AuthKey_XXXXXXXXXX.p8 \
  --authentication-key-id XXXXXXXXXX \
  --authentication-key-issuer-id XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX \
  --upload
```

The upload only delivers a build. Wait for processing, select the build in the macOS version, and submit that version for App Review separately. Do not upload the Sparkle-enabled GitHub target.

## What's New

Use the [English release notes](RELEASE_NOTES_v1.7.1.md) for the Mac App Store. The [listing and review instructions](APP_STORE_METADATA_en-US.md) cover both ways to open the main window with an empty history. The [validation record](../docs/VALIDATION_1.7.1.md) covers the menu and Quick Copy tests.

## App Privacy And Encryption

- Tracking: No
- Data collected: None
- Third-party advertising: No
- Account required: No
- Recognition and clipboard processing happen on the Mac.
- Optional Search Web opens the user's default browser with selected text only after an explicit action.
- Clipboard captures are session-only. Only explicitly saved snippets can persist in the encrypted vault or protected pending-change recovery file.

The Mac App Store app uses CryptoKit AES-256-GCM and HKDF-SHA-512, Security, the Keychain and LocalAuthentication. The v3 backup format wraps a fresh file key with a password-derived key and optionally a separate recovery key. Clibsodium from swift-sodium 0.12.0 supplies Argon2id for v2 and v3. CommonCrypto PBKDF2-HMAC-SHA-256 and HKDF-SHA-256 remain for older data. See the [cryptography inventory](../docs/CRYPTOGRAPHY.md).

The build uses standard algorithms in addition to those provided by Apple. The source leaves the export compliance question open. Confirm availability and complete [Apple's encryption questionnaire](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations) for the actual build. The GitHub updater and its signature verifier are excluded from this package.

## App Store Connect Release Steps

1. Open the CoPaRe record for Apple ID `6771382344` and confirm bundle ID `io.copare.app`.
2. Once the current version is [ready for distribution](https://developer.apple.com/help/app-store-connect/update-your-app/create-a-new-version/), create macOS version `1.7.1` and apply the English metadata, What's New, and detailed review notes from `APP_STORE_METADATA_en-US.md`.
3. Keep France excluded from App Store availability for 1.7.1. Preserve the remaining territories, review contact details, price, category, and age-rating information.
4. Verify existing macOS screenshots remain accurate for the submitted interface and add current screenshots when needed.
5. Check the upload in TestFlight and wait until `1.7.1 (25)` finishes processing. Select that exact build for the new version.
6. Confirm App Privacy and encryption declarations match the implementation described above. Check any outstanding agreement or questionnaire requirements presented by Apple.
7. Keep automatic release after approval selected. Add the version for review and complete the review submission.
8. Record the resulting App Review status. A successful upload or submission is not yet a public App Store release; distribution starts after Apple approves and releases the version.

## 1.7.1 build verification and upload

On 18 December 2026, Xcode 27.3 archived and exported CoPaRe 1.7.1 (25). The Apple Distribution app and signed Mac installer passed verification. The local package SHA-256 was `fc9e3a1d2d658df565f3abaad7206d95f456e133ab5142446e6dfe46bc439f0a`. Xcode uploaded the same archive with automatic build numbering disabled. App Store Connect showed 174 available territories and France excluded. The four English screenshots, immediate automatic release after approval and existing rating were retained.

## Submission result for 1.7.1

On 18 December 2026, App Store Connect accepted the encryption questionnaire for build 25. The app uses standard algorithms in addition to those provided by Apple and remains unavailable in France. The English release notes and review instructions were verified after saving.

Apple confirmed one item submitted. The [App Review submission](https://appstoreconnect.apple.com/apps/6771382344/distribution/reviewsubmissions/details/abfe5f38-476a-41af-b697-70496c54707b) and its single macOS version 1.7.1 (25) both showed `Waiting for Review` at submission. Apple will release it automatically to all eligible users once approved.

## 1.7.0 build verification

On 14 December 2026, Xcode 27.2 archived and exported CoPaRe `1.7.0 (24)` from the source at `42a8a95`. The app uses the Apple Distribution identity for team `6246LWZM9N`. Both architectures passed strict signature verification. The installer signature and embedded profile were checked. The application identifier and sandbox permissions match 1.6.0 (23).

The local export at `build/app-store/export/CoPaRe.pkg` has SHA-256 `29f420cdbb064fd861383b812ed962a34cbb872d1de4b8c033799eba86519148`. The upload uses the same archive with automatic version and build number changes disabled. Xcode can sign and package the archive again during upload.

## 1.7.0 upload

On 14 December 2026 at 13:03 Europe/Rome, Xcode reported `Upload succeeded` and `EXPORT SUCCEEDED` for the archive above. Apple began processing the package. Check [TestFlight](https://appstoreconnect.apple.com/apps/6771382344/testflight) and the [App Review page](https://appstoreconnect.apple.com/apps/6771382344/distribution/reviewsubmissions) for processing and review status.

Processing completed on 14 December. App Store Connect showed 174 available countries or regions, including Italy. France was marked `Not Available`. The questionnaire for [build 24](https://appstoreconnect.apple.com/teams/4968e6f7-69d7-4ab2-91e6-d319f20a2840/apps/6771382344/testflight/macos/56a61e24-9a2e-4852-906b-b02c62aecf8c) recorded standard algorithms in addition to those provided by Apple and no planned distribution in France. TestFlight changed from `Missing Compliance` to `Ready to Submit`.

## Submission result for 1.7.0

On 14 December 2026, the developer withdrew 1.6.0 (23) and updated the editable macOS version record to 1.7.0 (24). App Store Connect retained all three screenshots and the existing rating. The saved English description, promotional text, keywords, release notes and review instructions matched the prepared listing after a reload.

At 13:13 Europe/Rome, Apple confirmed `1 Item Submitted`. The [new App Review submission](https://appstoreconnect.apple.com/apps/6771382344/distribution/reviewsubmissions/details/fdc3a9ae-0316-4a02-828b-445794c8b4e7) contained only macOS `1.7.0 (24)`. The submission and the version both showed `Waiting for Review`. Automatic release immediately to all users after approval was selected. At submission, the public version was still 1.5.1.

### Screenshot refresh and resubmission

On 14 December 2026, the developer withdrew the 13:13 submission to replace the three previous Mac screenshots. The [four English (U.S.) images](app-store/screenshots/en-US/mac/) show clipboard history, encrypted backup creation, privacy controls and Quick Copy in that order. The screenshots use the isolated 1.7.0 UI with sample data. Each file is an opaque 2880 × 1800 sRGB PNG.

After reloading App Store Connect, the four filenames and their order matched the [listing](APP_STORE_METADATA_en-US.md). The selected build remained 24. Automatic release to all users on approval and the existing rating were preserved.

At 15:40 Europe/Rome, Apple confirmed `1 Item Submitted`. The [replacement submission](https://appstoreconnect.apple.com/apps/6771382344/distribution/reviewsubmissions/details/ae02412e-6722-43d2-bdba-27daf5aec805) listed a single macOS version, `1.7.0 (24)`. Both the submission and its item showed `Waiting for Review` after a reload.

## 1.6.0 upload

On 13 December 2026 the signed Mac App Store build passed archive and package checks. Xcode confirmed upload of 1.6.0 (23) and App Store Connect showed the build processing. The macOS version record retained the three screenshots and automatic release after approval. Its release notes, description and review instructions were updated. Processing completed, and build 23 was selected and saved in version 1.6.0.

App Store Connect initially showed **Missing Compliance**. The build includes third-party cryptographic code, and France was included in App Store availability at the time. Apple requested the French encryption declaration on the standard-algorithm path.

## Submission result for 1.6.0

On 14 December 2026, France was removed from CoPaRe’s Mac App Store availability. App Store Connect confirmed `Not Available` for France and 174 available countries or regions, including Italy. The automatic availability setting for future App Store territories was left enabled.

For build `1.6.0 (23)`, the saved answers identified standard algorithms in addition to those provided by Apple and no planned distribution on the French App Store. After reloading the version, **Missing Compliance** had cleared. Recheck [Apple’s encryption requirements](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) before adding France back or changing the encryption implementation.

The [original submission](https://appstoreconnect.apple.com/apps/6771382344/distribution/reviewsubmissions/details/3fcbe990-fac3-41f1-b726-9ac5b55dfa4a) contained only macOS `1.6.0 (23)`. It was withdrawn while waiting for review on 14 December 2026. App Store Connect marked the submission `Removed` and the version `Developer Rejected`. The Mac App Store skipped 1.6.0 in favor of 1.7.0.

## Previous Release Verification

On 2026-09-23, Apple's public catalog and the authenticated CoPaRe App Store Connect page showed version `1.4.4` ready for distribution, with selected build `20`. The public release date was 2026-07-13. A local Apple Distribution signing identity and a matching Mac Team Store provisioning profile for `io.copare.app` were present; the profile expires on 2027-05-14. These observations establish the starting state, not the outcome of the `1.5.0` upload or review submission.

## Previous Submission Result

On 2026-09-23, App Store Connect completed processing for `1.5.0 (21)` and the build was selected for macOS version `1.5.0`. The updated English metadata and review instructions were saved, and the version was submitted to App Review after the updated public website was deployed.

- Confirmed submission result: `1 Item Submitted`
- Confirmed version status: `Waiting for Review`
- Release setting: automatically release after approval, to all users immediately
- Review submission: https://appstoreconnect.apple.com/apps/6771382344/distribution/reviewsubmissions/details/3e050ad6-f0a9-48f5-81d4-8cd85d72af64

This records successful submission, not Apple approval or public App Store availability of `1.5.0`.

## Release verification for 1.5.1

On 2026-10-27, Apple's public catalog and App Store Connect confirmed CoPaRe (`io.copare.app`, Apple ID `6771382344`) at version `1.5.0`, released on 2026-09-23 and ready for distribution. The highest build visible in TestFlight before this release was `21`.

macOS version `1.5.1` was created in App Store Connect and its What's New and App Review notes were saved. Automatic release after approval and immediate distribution to all users remain selected.

- GitHub `1.5.1` is published: https://github.com/mane/CoPaRe/releases/tag/v1.5.1
- App Store archive `1.5.1 (22)` compiled and passed the bundle-shape checks.
- A local App Store package was exported successfully at `build/app-store/export-local-v1.5.1/CoPaRe.pkg`. Its app uses Apple Distribution signing and the matching App Store provisioning profile; the installer signature was also verified.
- The initial direct upload failed with `Failed to Use Accounts`. Xcode account access was subsequently restored; `xcodebuild -checkFirstLaunchStatus` returned `0`, so no additional Xcode component installation was needed.
- The existing archive was exported and uploaded successfully without recompilation. The CLI confirmed `Upload succeeded` and `EXPORT SUCCEEDED` on 2026-10-27, and App Store Connect completed processing for `1.5.1 (22)`.
- Build `1.5.1 (22)` was selected and saved for macOS version `1.5.1`. The saved selection and automatic release settings were verified before submission.

## Submission result for 1.5.1

On 2026-10-27 at 12:23 PM Europe/Rome, CoPaRe `1.5.1 (22)` was submitted to App Review. App Store Connect confirmed the following:

- Submission result: `1 Item Submitted`
- Version and submission status: `Waiting for Review`
- Selected build: `1.5.1 (22)`
- Release setting: automatically release after approval, to all users immediately
- Existing rating: kept
- Submission ID: `f3b8dd3c-38f4-478c-85c7-f7a91b015528`
- Review submission: https://appstoreconnect.apple.com/apps/6771382344/distribution/reviewsubmissions/details/f3b8dd3c-38f4-478c-85c7-f7a91b015528

This records successful submission. Public App Store availability of `1.5.1` remains pending Apple's review and approval.
