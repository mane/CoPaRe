# Changelog

All notable changes to this project are documented in this file.

The format is inspired by Keep a Changelog and this project follows Semantic Versioning.

## [1.7.1] - 2026-12-18

### Fixed

- **Open CoPaRe** now opens the main window from the menu bar or Quick Copy even with an empty history and no previous window.
- Opening CoPaRe restores a minimized window and brings a hidden app back to the foreground.

## [1.7.0] - 2026-12-14

### Security

- Encrypted backups now use a fresh AES-256 file key and Argon2id with 128 MiB of memory. You can generate a password and a separate, optional recovery key. Either credential can open that backup.
- Both editions can restore 1.5 and 1.6 backups. Keep an older backup if you may need to return to an earlier version. Older versions cannot open files created with 1.7.
- New vaults, locked sessions and pending edits use HKDF-SHA-512. CoPaRe verifies migrated vault data before retiring the previous keys.
- Packaged GitHub builds require Ed25519 and ML-DSA-87 signatures on subsequent in-app ZIP updates. The installer checks the extracted app and rejects older versions, repeated builds and key changes. Mac App Store updates remain with Apple.

## [1.6.0] - 2026-12-13

### Security

- CoPaRe locks and stops recording even if pending edits cannot be written. If you see a recovery warning, unlock and save before quitting.
- Strict keeps copies made by CoPaRe on this Mac, skips copies with uncertain origins and turns off web search. Other presets show you the exact Google query before opening your browser.
- A sensitive representation can block an entire copy. An interrupted or failed privacy scan discards the pending capture.
- Encrypted backups support locally generated passwords and automatic verification. You can still restore backups created with CoPaRe 1.5.
- Turning off persistence and exporting readable JSON now require confirmation. When unlock protection is enabled, macOS authenticates these actions and a full wipe.
- Vault and recovery migration verifies older data before replacement. New files use authenticated metadata and independent HKDF-derived keys.
- GitHub builds use Sparkle 2.11.0. The signed feed must identify CoPaRe and only ZIP updates are accepted. Release packaging verifies the signatures and app metadata before replacing the feed.
- Both targets share the backup and privacy code. The App Store target excludes Sparkle and its network permissions.

## [1.5.1] - 2026-10-27

### Fixed

- Fixed the menu bar history width at 400 points for empty, short, and long content. Previews and source-app names stay on one line with a trailing ellipsis when needed, without changing the content copied to the clipboard.

## [1.5.0] - 2026-09-23

### Added

- Added a compact Quick Copy panel on `⌥⌘V`, with metadata search, keyboard selection, Return to copy, Escape to dismiss, and focus restoration to the previous app.
- Added snippet editing, duplication, and an explicit Save as Snippet editor for captured text and URLs.
- Added optional automatic locking on CoPaRe focus loss, display/Mac sleep, user switching, and inactivity within CoPaRe when unlock protection is enabled.
- Added configurable expiry for copies made by CoPaRe on the system clipboard, clearing only if nothing newer has been copied.
- Added portable password-protected snippet backups using PBKDF2-HMAC-SHA256 and AES-256-GCM, while retaining the separate readable JSON transfer actions.
- Added on-demand Copy Text for images using local Vision recognition, without storing extracted text in history or a search index.

### Fixed

- Isolated unit and UI tests from the user's clipboard, preferences, saved snippets, and Keychain keys.
- Protected pending snippet edits and deletions with an encrypted recovery file so automatic locking followed by quitting does not lose them; Secure Wipe removes this file and its key.
- Reused the authenticated unlock context for protected vault operations, preventing their own authentication UI from triggering focus-loss locking.
- Reported invalid, unsupported, oversized, and unreadable snippet imports separately from successful imports with no new entries.
- Preserved the first per-app rule when duplicate bundle identifiers use different separators.
- Made direct Xcode and Xcode Cloud App Store builds use a dedicated Info.plist and App Store entitlements in every configuration, keeping Sparkle configuration in the GitHub target.
- Aligned the App Store packaging script with the dedicated configuration and made it reject any Sparkle update keys.
- Corrected the documented test scheme and minimum macOS/Xcode requirements.
- Clarified onboarding and user-initiated web actions in the website privacy information.

### Changed

- Cached parsed capture rules and exclusions until their text changes.
- Moved snippet file reading and backup password derivation off the main actor, bounded JSON transfers to 10 MB and encrypted backups to 14 MB, and rejected transfers whose vault or content state changed while loading.
- Clarified the distinction between readable JSON transfers and encrypted backups, kept both limited to loaded snippets, added vault loading to Settings, and restricted export file permissions to the current user.
- Added regression coverage for authenticated vault storage, stale writes, key failures, clipboard pause/deduplication, settings caches, snippet transfers, quick selection/search, automatic locking, clipboard expiry, snippet editing, and image-text extraction.
- Kept all six new features in the shared App Store/GitHub source using public macOS APIs and existing sandbox entitlements, without Accessibility permission or synthetic paste events.

## [1.4.2] - 2026-05-30

### Changed

- Updated the macOS app icon across all AppIcon asset sizes.
- Refreshed App Store listing metadata for the new icon submission.
- Refreshed README, website, and repository hygiene documentation after the 1.4.1 release.

## [1.4.1] - 2026-05-20

### Fixed

- Fixed manual snippet export permissions for sandboxed builds by enabling user-selected read/write access.
- Prevented clipboard content copied while monitoring is paused or locked from being captured after monitoring resumes.
- Preserved unloaded saved snippets when persistence runs before the saved snippet vault is explicitly loaded.
- Blocked and masked signed URLs and URL credentials that contain token-like query values.
- Moved image OCR filtering off the pasteboard polling path so image captures do not block the UI while OCR runs.
- Made Gatekeeper assessment failures stop notarized release builds instead of being ignored.

## [1.4.0] - 2026-04-28

### Added

- Added privacy pause controls from the main window and menu bar.
- Added snippet tags, tag-aware search, and tag persistence.
- Added quick actions for clean text, Markdown links, opening URLs, web search, and QR code previews.
- Added snippet import and export from Settings.
- Added per-app capture rules with ignore, text-only, TTL, and per-app history limit support.

### Changed

- Improved image and file previews in the clipboard detail view.
- Expanded privacy settings with masked-preview retention and capture rule controls.

## [1.3.8] - 2026-04-28

### Changed

- Kept GitHub distribution focused on the manually installed CoPaRe app and signed Sparkle update flow.

### Fixed

- Preserved leading and trailing whitespace for captured text and saved snippets so copied code and formatted text round-trip correctly.
- Improved secure wipe coverage by deleting both current and legacy Keychain-backed snippet keys.

## [1.3.7] - 2026-04-01

### Added

- Added a manual `Check for Updates…` action directly in the menu bar menu.
- Added a manual `Check for Updates…` button in Settings under the Updates section.

### Changed

- The manual update controls now reflect the current Sparkle session state and disable themselves while an update session is already running.

## [1.3.6] - 2026-04-01

### Fixed

- Corrected the Sparkle release-signing workflow for sandboxed builds by re-signing Sparkle helpers and XPC services explicitly instead of using a deep app re-sign, which could break in-app updates.
- Added release validation for Sparkle helper signing and quarantine state so broken updater bundles fail before publication.
- The menu bar `Open CoPaRe` action now reuses the existing main window instead of opening duplicate windows.

### Changed

- The main app scene now behaves as a single reusable window rather than a window group.
- CoPaRe now exposes the full app version and build number in both Settings and the menu bar panel.

## [1.3.5] - 2026-04-01

### Added

- Added a generated DMG installer background, including a HiDPI variant for Retina displays, so release packages can present a polished drag-to-Applications window without hand-maintained assets.

### Changed

- The release pipeline now builds a styled DMG with a bundled `Applications` shortcut, fixed icon placement, and a single-window install flow instead of a bare app-only disk image.
- Release packaging can now bootstrap a local `dmgbuild` toolchain automatically when one is not already available on the machine.

## [1.3.4] - 2026-04-01

### Fixed

- Restored Sparkle installer connectivity in release builds by preserving the app's expanded mach-lookup entitlements during the final Developer ID signing step.

### Changed

- Security verification now fails fast if a signed release still contains unresolved entitlement placeholders.

## [1.3.3] - 2026-04-01

### Changed

- CoPaRe now runs as a menu bar-only app and no longer shows a Dock icon while it is active.

## [1.3.2] - 2026-03-06

### Fixed

- Restored unlock reliability on app startup by skipping snapshot restoration when no locked snapshot is present.
- Stabilized in-app update checks by switching Sparkle feed resolution to the tracked `release/appcast.xml` on `main`.

### Changed

- Added explicit error logging when snippet key cleanup fails during empty-store save flows.
- Added a shared `CoPaRe` scheme for consistent local/CI `xcodebuild test` execution.

## [1.3.1] - 2026-03-05

### Added

- First-launch guided onboarding ("How to") redesigned as a complete interactive tour:
  - 4-step flow (overview, search/filter, actions, security profile)
  - required hands-on tasks to learn core actions
  - always available from app menu via `CoPaRe > Interactive How To…`

### Changed

- Masked likely secret/token-like captures in item previews to reduce accidental plaintext exposure in memory/UI.
- Reduced plaintext indexing scope for copied text/URL entries by keeping search terms limited to app-source metadata.
- Improved secure wipe UX with explicit confirmation and clear post-action status messaging.

### Security

- Expanded secret-detection heuristics:
  - embedded JWT detection (inside larger text blocks)
  - broader token patterns (GitHub, Slack, AWS-style prefixes)
  - PGP private key block detection
- Hardened sensitive file-path checks by evaluating both the original path and the symlink-resolved target.
- Improved Keychain key-deletion flow for wipe operations by attempting direct deletion first and using authenticated fallback only when required.

## [1.3.0] - 2026-03-04

### Added

- Global launcher shortcut: `⌥⌘V` now opens CoPaRe and focuses search immediately.
- New `Copy as Plain Text` action for text, URL, and file entries (main list, detail pane, and menu bar panel).
- Source application visibility for captured entries:
  - shown in history cards
  - shown in detail header
  - shown in menu bar quick panel labels
- Optional on-device OCR indexing for copied images, so image entries can be found via text search.
- First-run security onboarding wizard with selectable presets:
  - `Balanced`
  - `Strict`
- Security preset selector in Settings for reapplying a policy at any time.

### Changed

- Extended search indexing to include source-app metadata and richer minimal terms for text/file captures.
- Image OCR indexing is now controlled by a dedicated Settings toggle and disabled automatically when image capture is off.
- Settings now persist and manage:
  - onboarding completion state
  - selected security preset
  - global shortcut enable/disable
  - OCR indexing enable/disable

### Security

- OCR-derived text is still passed through sensitive-content filtering when enabled, preventing indexing of likely secrets.
- Plain-text copy reuses the existing protected pasteboard markers (`ConcealedType` and `AutoGeneratedType`) to reduce accidental capture by other well-behaved clipboard tools.

## [1.2.1] - 2026-03-04

- Previous stable release (see Git history and release notes for full details).
