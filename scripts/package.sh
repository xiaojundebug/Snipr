#!/usr/bin/env bash
# Build an Apple Silicon ZIP without installing, updating catalogs or publishing.
set -euo pipefail
cd "$(dirname "$0")/.."

identity="${SNIPR_RELEASE_IDENTITY:-$(git config --local --get snipr.signingIdentity 2>/dev/null || true)}"
if ! [[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]] ||
   ! security find-identity -p codesigning | awk '{print $2}' | grep -Fix "$identity" >/dev/null; then
  echo "Set SNIPR_RELEASE_IDENTITY to the 40-digit fingerprint of a code signing identity in your keychain." >&2
  exit 1
fi

version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
build="$(plutil -extract CFBundleVersion raw Resources/Info.plist)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid version: $version" >&2; exit 1; }
mkdir -p dist
stage="$(mktemp -d dist/.package.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
app="$stage/Snipr.app"
archive="Snipr-$version.zip"

args=(-c release --arch arm64 --scratch-path .build/package)
swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)"
scripts/assemble.sh "$bin/Snipr" "$app"
codesign --force --sign "$identity" "$app"
codesign --verify --strict --all-architectures "$app"

ditto -c -k --norsrc --keepParent "$app" "$stage/$archive"
ditto -x -k "$stage/$archive" "$stage/check"
copy="$stage/check/Snipr.app"
codesign --verify --strict --all-architectures "$copy"
archs="$(lipo -archs "$copy/Contents/MacOS/Snipr")"
[[ "$archs" == arm64 ]] || { echo "Expected arm64, found $archs" >&2; exit 1; }
[[ "$(plutil -extract CFBundleShortVersionString raw "$copy/Contents/Info.plist")" == "$version" ]]
[[ "$(plutil -extract CFBundleVersion raw "$copy/Contents/Info.plist")" == "$build" ]]
diff -qr "$app" "$copy"
mv -f "$stage/$archive" "dist/$archive"
shasum -a 256 "dist/$archive"
