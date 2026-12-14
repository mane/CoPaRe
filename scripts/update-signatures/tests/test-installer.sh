#!/usr/bin/env bash
# Run from the repository with a local Sparkle checkout. No release keys required.
set -euo pipefail
umask 077
if [[ $# != 1 ]]; then
  echo "Usage: $0 SPARKLE_CHECKOUT" >&2
  exit 2
fi
tests="$(cd "$(dirname "$0")" && pwd -P)"
checkout="$(cd "$1" && pwd -P)"
repo="$(cd "$tests/../../.." && pwd -P)"
[[ "$repo" != / && ! -L "$repo/build" ]] || exit 2
mkdir -p "$repo/build"
work="$(mktemp -d "$repo/build/installer-test.XXXXXX")"
cleanup() {
  if [[ "$work" == "$repo"/build/installer-test.?????? && ! -L "$work" ]]; then
    rm -rf -- "$work"
  fi
}
trap cleanup EXIT
cd "$work"
export COPARE_TEST_ROOT="$work" HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/tmp"
mkdir "$HOME" "$TMPDIR"

# Start from the exact production patch in a disposable build. Only this copy
# gets a test entry point, with XPC and all installation stages removed.
"$tests/../build-installer.sh" "$checkout" "$work" "$work/production" > production.log 2>&1 || {
  tail -50 production.log >&2
  exit 1
}
src="$(python3 "$tests/instrument.py")"
arch="$(uname -m)"
xcodebuild -project "$src/Sparkle.xcodeproj" -scheme Autoupdate \
  -derivedDataPath "$src/DerivedData" -destination 'generic/platform=macOS' \
  -configuration Release -sdk macosx -disableAutomaticPackageResolution \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  MACOSX_DEPLOYMENT_TARGET=26.2 ARCHS="$arch" ONLY_ACTIVE_ARCH=NO \
  SWIFT_VERSION=5.0 SWIFT_OBJC_INTERFACE_HEADER_NAME=Autoupdate-Swift.h > harness.log 2>&1 || {
  tail -50 harness.log >&2
  exit 1
}
helper="$src/DerivedData/Build/Products/Release/Autoupdate"
LC_ALL=C grep -aqF COPARE_TEST_ROOT "$helper"
cp "$helper" ./harness
xcrun swiftc -DCOPARE_SIGNER -target "$arch-apple-macos26.2" -module-cache-path "$work/Modules" \
  "$src/Autoupdate/ArchiveSeal.swift" "$tests/Fixture.swift" -o Fixture
./Fixture
