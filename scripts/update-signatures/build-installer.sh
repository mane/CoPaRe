#!/usr/bin/env bash
# Build the GitHub-only, unsigned updater without modifying the SPM checkout.
set -euo pipefail

if [[ $# != 3 ]]; then
  echo "Usage: $0 CHECKOUT_PATH WORK_DIR OUTPUT_FILE" >&2
  exit 2
fi

here="$(cd "$(dirname "$0")" && pwd -P)"
checkout="$(cd "$1" && pwd -P)"
# Sparkle 2.11.0. Review the patch and update this pin together with Package.resolved.
revision=bef2743ccad93e1c04e70c44cd80252d90d2637f
if [[ "$(git -C "$checkout" rev-parse HEAD)" != "$revision" ]]; then
  echo "Unexpected Sparkle revision. Review the installer patch before upgrading." >&2
  exit 1
fi
mkdir -p "$2" "$(dirname "$3")"
work="$(cd "$2" && pwd -P)"
source_dir="$(mktemp -d "$work/Sparkle.XXXXXX")"
git -C "$checkout" --no-replace-objects archive --format=tar "$revision" | tar -xf - -C "$source_dir"
# Normalize trailing spaces on Sparkle's blank lines before applying the patch.
sed -i '' -E 's/[[:blank:]]+$//' "$source_dir/Autoupdate/AppInstaller.m"
patch -d "$source_dir" -p1 -F0 < "$here/sparkle-installer.patch"
cp "$here/ArchiveSeal.swift" "$source_dir/Autoupdate/"

# The separate command-line tools use ArgumentParser. Omit those package
# references so this helper can be built entirely from the pinned source.
sed -i '' -e '/Begin XCRemoteSwiftPackageReference section/,/End XCSwiftPackageProductDependency section/d' \
  -e '/ArgumentParser/d' -e '/swift-argument-parser/d' "$source_dir/Sparkle.xcodeproj/project.pbxproj"

# A private scheme keeps DerivedData (including the module cache) in WORK_DIR.
schemes="$source_dir/Sparkle.xcodeproj/xcshareddata/xcschemes"
sed -e 's/5D06E8CF0FD68C7C005AE3F6/72B398D11D3D879300EE297F/g' -e 's/BinaryDelta/Autoupdate/g' \
  "$schemes/BinaryDelta.xcscheme" > "$schemes/Autoupdate.xcscheme"
xcodebuild -project "$source_dir/Sparkle.xcodeproj" -scheme Autoupdate \
  -derivedDataPath "$source_dir/DerivedData" -destination 'generic/platform=macOS' \
  -configuration Release -sdk macosx -disableAutomaticPackageResolution \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  MACOSX_DEPLOYMENT_TARGET=26.2 'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
  SWIFT_VERSION=5.0 SWIFT_OBJC_INTERFACE_HEADER_NAME=Autoupdate-Swift.h

helper="$source_dir/DerivedData/Build/Products/Release/Autoupdate"
for arch in arm64 x86_64; do
  lipo "$helper" -verify_arch "$arch"
done
LC_ALL=C grep -aqF 'CoPaReArchiveSeal' "$helper"
install -m 755 "$helper" "$3"
