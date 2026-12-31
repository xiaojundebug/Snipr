#!/usr/bin/env bash
# Assemble an unsigned app from a compiled executable and the checked-in resources.
set -euo pipefail
cd "$(dirname "$0")/.."
BINARY="${1:?Missing executable}"
APP="${2:?Missing app path}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/Snipr"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# App icon: Assets.car, plus AppIcon.icns for places that still read the flat file.
xcrun actool Resources/AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon \
  --platform macosx --minimum-deployment-target 26.0 --target-device mac \
  --output-partial-info-plist /dev/null >/dev/null

cp LICENSE "$APP/Contents/Resources/LICENSE"
for catalog in Resources/*.xcstrings; do
  xcrun xcstringstool compile "$catalog" --output-directory "$APP/Contents/Resources" >/dev/null
done
