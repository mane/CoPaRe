#!/usr/bin/env bash
# Apply only to a disposable, unsigned archive before Developer ID export.
set -euo pipefail

app="${1:?Expected an archived CoPaRe.app}"
helper="${2:?Expected the patched Autoupdate tool}"
pin="${COPARE_MLDSA87_PUBLIC_KEY:?Missing approved public key}"
framework="$app/Contents/Frameworks/Sparkle.framework"
destination="$framework/Versions/B/Autoupdate"
plist="$app/Contents/Info.plist"
if [[ ! -f "$destination" || "${#pin}" != 3456 || "$(plutil -extract CFBundleIdentifier raw "$plist")" != io.copare.app ]] ||
   ! LC_ALL=C grep -aqF 'CoPaReArchiveSeal' "$helper"; then
  echo "Expected a GitHub build, ML-DSA-87 public key and verified installer." >&2
  exit 1
fi

for arch in arm64 x86_64; do lipo "$helper" -verify_arch "$arch"; done
plutil -insert CoPaReMLDSA87Key -string "$pin" "$plist"
install -m 755 "$helper" "$destination"
codesign --force --sign - --options runtime "$destination"
codesign --force --sign - --options runtime "$framework"
codesign --verify --strict --all-architectures "$framework"
