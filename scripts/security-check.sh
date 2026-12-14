#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH="${1:-}"
BUILT_LOCALLY=0
DD=""
BUILD_LOG=""
ENT_TMP=""

cleanup() {
  [[ -z "${ENT_TMP}" ]] || rm -f "${ENT_TMP}"
  [[ -z "${BUILD_LOG}" ]] || rm -f "${BUILD_LOG}"
  [[ -z "${DD}" ]] || rm -rf "${DD}"
}
trap cleanup EXIT

if [[ -z "${APP_PATH}" ]]; then
  BUILT_LOCALLY=1
  DD="$(mktemp -d /tmp/copare-security-check-dd.XXXXXX)"
  BUILD_LOG="$(mktemp /tmp/copare-security-check-build.log.XXXXXX)"
  if ! xcodebuild \
    -project "${PROJECT_ROOT}/CoPaRe.xcodeproj" \
    -scheme "CoPaRe GitHub Release" \
    -configuration Release \
    -destination 'platform=macOS' \
    -derivedDataPath "${DD}" \
    build >"${BUILD_LOG}" 2>&1; then
    cat "${BUILD_LOG}" >&2
    exit 1
  fi

  APP_PATH="${DD}/Build/Products/Release/CoPaRe.app"
fi

if [[ ! -d "${APP_PATH}" ]]; then
  echo "ERROR: app not found at ${APP_PATH}" >&2
  exit 1
fi

ENT_TMP="$(mktemp /tmp/copare-entitlements.plist.XXXXXX)"

if ! codesign -d --entitlements :- "${APP_PATH}" >"${ENT_TMP}" 2>/dev/null; then
  echo "ERROR: unable to read entitlements from ${APP_PATH}" >&2
  exit 1
fi

ENT_DUMP="$(plutil -p "${ENT_TMP}" 2>/dev/null || true)"

if printf '%s\n' "${ENT_DUMP}" | grep -F '$(' >/dev/null; then
  echo "ERROR: unresolved entitlement placeholder detected in signed app" >&2
  exit 1
fi

if ! printf '%s\n' "${ENT_DUMP}" | grep -F '"com.apple.security.app-sandbox" => true' >/dev/null; then
  echo "ERROR: app sandbox is not enabled" >&2
  exit 1
fi

if ! printf '%s\n' "${ENT_DUMP}" | grep -F '"com.apple.security.files.user-selected.read-write" => true' >/dev/null; then
  echo "ERROR: user-selected-files read-write entitlement is not enabled" >&2
  exit 1
fi

if printf '%s\n' "${ENT_DUMP}" | grep -F '"com.apple.security.get-task-allow" => true' >/dev/null; then
  echo "ERROR: get-task-allow must be disabled for release builds" >&2
  exit 1
fi

if printf '%s\n' "${ENT_DUMP}" | grep -F '"com.apple.security.cs.disable-library-validation" => true' >/dev/null; then
  echo "ERROR: library validation must stay enabled" >&2
  exit 1
fi

if [[ ! -s "${APP_PATH}/Contents/Resources/Sodium-Licenses.txt" ]]; then
  echo "ERROR: missing Sodium licensing notices" >&2
  exit 1
fi

CODE_SIGN_DV="$(codesign -dv --verbose=4 "${APP_PATH}" 2>&1 || true)"
if ! printf '%s\n' "${CODE_SIGN_DV}" | grep -E 'Runtime Version|flags=.*runtime' >/dev/null; then
  echo "WARNING: hardened runtime signal not detected in current signature metadata"
fi

SPARKLE_FRAMEWORK_PATH="${APP_PATH}/Contents/Frameworks/Sparkle.framework"
SPARKLE_AUTOUPDATE_PATH="${SPARKLE_FRAMEWORK_PATH}/Versions/B/Autoupdate"
SPARKLE_INSTALLER_XPC_PATH="${SPARKLE_FRAMEWORK_PATH}/Versions/B/XPCServices/Installer.xpc"

if [[ -d "${SPARKLE_FRAMEWORK_PATH}" ]]; then
  info_plist="${APP_PATH}/Contents/Info.plist"
  for setting in SURequireSignedFeed SURequireFeedBundleIdentifier SUVerifyUpdateBeforeExtraction; do
    if [[ "$(plutil -extract "${setting}" raw "${info_plist}")" != "true" ]]; then
      echo "ERROR: missing Sparkle protection ${setting}" >&2
      exit 1
    fi
  done
  if [[ "$(plutil -extract SUAllowsPackageUpdates raw "${info_plist}")" != "false" ||
        "$(plutil -extract SUAllowsKeyRotationBeforeExtraction raw "${info_plist}")" != "false" ||
        "$(plutil -extract SUSignedFeedFailureExpirationInterval raw "${info_plist}")" != "0" ]]; then
    echo "ERROR: Sparkle must reject installer packages and unsigned fallback feeds" >&2
    exit 1
  fi
  for helper_path in "${SPARKLE_AUTOUPDATE_PATH}" "${SPARKLE_INSTALLER_XPC_PATH}"; do
    if [[ ! -e "${helper_path}" ]]; then
      echo "ERROR: expected Sparkle helper missing at ${helper_path}" >&2
      exit 1
    fi

    if xattr -lr "${helper_path}" 2>/dev/null | grep -F 'com.apple.quarantine' >/dev/null; then
      echo "ERROR: Sparkle helper still has quarantine attribute: ${helper_path}" >&2
      exit 1
    fi
  done

  if [[ "${BUILT_LOCALLY}" != "1" ]]; then
    if [[ ! -s "${APP_PATH}/Contents/Resources/Sparkle-Licenses.txt" ]]; then
      echo "ERROR: missing Sparkle licensing notices" >&2
      exit 1
    fi
    pin="$(plutil -extract CoPaReMLDSA87Key raw "${info_plist}")"
    if [[ "${#pin}" != 3456 || ( -n "${COPARE_MLDSA87_PUBLIC_KEY:-}" && "${pin}" != "${COPARE_MLDSA87_PUBLIC_KEY}" ) ]] ||
       ! LC_ALL=C grep -aqF 'CoPaReArchiveSeal' "${SPARKLE_AUTOUPDATE_PATH}"; then
      echo "ERROR: missing ML-DSA-87 installer or unexpected pin" >&2
      exit 1
    fi
    for arch in arm64 x86_64; do lipo "${SPARKLE_AUTOUPDATE_PATH}" -verify_arch "${arch}"; done
    expected_app_id="6246LWZM9N.io.copare.app"
    if [[ ! -s "${APP_PATH}/Contents/embedded.provisionprofile" ||
          "$(plutil -extract 'com\.apple\.application-identifier' raw "${ENT_TMP}")" != "${expected_app_id}" ||
          "$(plutil -extract keychain-access-groups.0 raw "${ENT_TMP}")" != "${expected_app_id}" ]] ||
          plutil -extract keychain-access-groups.1 raw "${ENT_TMP}" >/dev/null 2>&1; then
      echo "ERROR: expected a Developer ID profile and only CoPaRe's private Keychain group" >&2
      exit 1
    fi
    AUTOUPDATE_SIGN_DV="$(codesign -dv --verbose=4 "${SPARKLE_AUTOUPDATE_PATH}" 2>&1 || true)"
    if ! printf '%s\n' "${AUTOUPDATE_SIGN_DV}" | grep -F 'Authority=Developer ID Application:' >/dev/null; then
      echo "ERROR: Autoupdate is not signed with a Developer ID Application certificate" >&2
      exit 1
    fi
  fi
fi

echo "Security check passed for ${APP_PATH}"
echo "- app-sandbox: true"
echo "- files.user-selected.read-write: true"
echo "- get-task-allow: false"
if [[ -d "${SPARKLE_FRAMEWORK_PATH}" ]]; then
  echo "- sparkle helper quarantine: none"
  if [[ "${BUILT_LOCALLY}" == "1" ]]; then
    echo "- unpackaged build, updater disabled"
  else
    echo "- sparkle autoupdate signer: Developer ID Application"
    echo "- ML-DSA-87 pin and installer present"
  fi
fi
