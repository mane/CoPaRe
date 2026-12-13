# Mac App Store Submission

## Current Target

- App: CoPaRe
- Version: 1.6.0
- Build: 23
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

- CoPaRe locks and stops recording even if pending edits cannot be written. If you see a recovery warning, unlock and save before quitting.
- Strict keeps copies made by CoPaRe on this Mac, skips copies with uncertain origins and turns off web search. Other presets show you the exact Google query before opening your browser.
- A sensitive representation can block an entire copy. An interrupted or failed privacy scan discards the pending capture.
- Encrypted backups support locally generated passwords and automatic verification. You can still restore backups created with CoPaRe 1.5. Use 1.6 or later for new backups. Keep a backup made in 1.5 if you might return to that version.
- Turning off persistence and exporting readable JSON now require confirmation. When unlock protection is enabled, macOS authenticates these actions and a full wipe.

## App Privacy And Encryption

- Tracking: No
- Data collected: None
- Third-party advertising: No
- Account required: No
- Recognition and clipboard processing happen on the Mac.
- Optional Search Web opens the user's default browser with selected text only after an explicit action.
- Clipboard captures are session-only. Only explicitly saved snippets can persist in the encrypted vault or protected pending-change recovery file.
Both variants use CryptoKit AES-256-GCM, HKDF-SHA256, Security and Keychain for local protection. CommonCrypto PBKDF2-HMAC-SHA256 remains available for reading v1 backups. New v2 backups use the statically linked Clibsodium product of swift-sodium 0.12.0 for Argon2id password derivation. No application server or user account is involved.

The previous operating-system-only declaration no longer describes the dependencies. The 1.6 source omits the automatic exemption answer. Complete the [App Store Connect export compliance questionnaire](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations) for the actual build and distribution territories. Supply any documentation requested by Apple before release.

## App Store Connect Release Steps

1. Open the CoPaRe record for Apple ID `6771382344` and confirm bundle ID `io.copare.app`.
2. Create macOS version `1.6.0` and apply the English metadata, What's New, and detailed review notes from `APP_STORE_METADATA_en-US.md`.
3. Preserve existing review contact details, price, availability, category, and age-rating information unless Apple requires a specific update.
4. Verify existing macOS screenshots remain accurate for the submitted interface and add current screenshots when needed.
5. Upload the App Store build and wait until `1.6.0 (23)` finishes processing. Select that exact build for the new version.
6. Confirm App Privacy and encryption declarations match the implementation described above. Check any outstanding agreement or questionnaire requirements presented by Apple.
7. Keep automatic release after approval selected. Add the version for review and complete the review submission.
8. Record the resulting App Review status. A successful upload or submission is not yet a public App Store release; distribution starts after Apple approves and releases the version.

## 1.6.0 upload

On 13 December 2026 the signed Mac App Store build passed archive and package checks. Xcode confirmed upload of 1.6.0 (23) and App Store Connect showed the build processing. The macOS version record retained the three screenshots and automatic release after approval. Its release notes, description and review instructions were updated. Processing completed, and build 23 was selected and saved in version 1.6.0.

App Store Connect then showed **Missing Compliance**. The build includes third-party cryptographic code and CoPaRe is available in France. On the standard-algorithm path Apple requests the French encryption declaration approval form. See [Apple's requirements](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) and the [French declaration portal](https://demarche.numerique.gouv.fr/commencer/declaration-relative-a-un-moyen-de-cryptologie). Keep the existing territories. Submission to App Review remains pending.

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
