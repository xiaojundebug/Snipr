#!/usr/bin/env bash
# Build, sign, install and launch Snipr in /Applications.
# Usage: scripts/bundle.sh [release|debug]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
# The compiler lists every localizable string it builds into .build/strings (kept between builds, as
# unchanged files aren't compiled again).
STRINGS="$PWD/.build/strings"
mkdir -p "$STRINGS"
swift build -c "$CONFIG" -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$STRINGS"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/Snipr.app"
rm -rf "$APP"
# Localizations: new strings are added to the catalog, strings no longer in the code are marked stale, then
# every language is compiled into the app. Strings not yet translated show in English; they're listed here.
for data in "$STRINGS"/*.stringsdata; do  # a deleted source file's strings are gone too
  [[ -f "$(plutil -extract source raw "$data")" ]] || rm "$data"
done
xcrun xcstringstool sync Resources/Localizable.xcstrings --stringsdata "$STRINGS"/*.stringsdata
scripts/assemble.sh "$BIN_DIR/Snipr" "$APP"
python3 - Resources/*.xcstrings <<'PY'
import json, sys
for path in sys.argv[1:]:
    strings = json.load(open(path))["strings"]
    for key, v in strings.items():
        if v.get("extractionState") == "stale":
            print(f"warning: {path}: \"{key}\" is no longer used; remove it")
        elif key and v.get("shouldTranslate", True) and "zh-Hans" not in v.get("localizations", {}):
            print(f"warning: {path}: no Chinese for \"{key}\"")
PY

# Signing identity: $SNIPR_SIGN_IDENTITY, else an Apple Development cert, else the local self-signed "snipr-dev" cert.
# A stable identity is required for macOS to keep the Screen Recording permission across rebuilds.
IDENTITY="${SNIPR_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -p codesigning 2>/dev/null \
    | grep -E '"(Apple Development|snipr-dev)' | head -n1 \
    | sed -E 's/.*"(.*)".*/\1/' || true)"
fi
if [[ -z "$IDENTITY" ]]; then
  echo "warning: no signing certificate found, using ad-hoc signing (Screen Recording permission must be re-granted after every rebuild)."
  echo "         Run scripts/create-dev-cert.sh once to create a local self-signed certificate."
  IDENTITY="-"
fi
codesign --force --sign "$IDENTITY" "$APP"
echo "Built $APP (signed with: $IDENTITY)"

DEST="/Applications/Snipr.app"
if [[ -L "$DEST" ]] || { [[ -e "$DEST" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$DEST/Contents/Info.plist")" != "com.snipr.app" ]]; }; then
  echo "Refusing to replace an unrelated app or symlink at $DEST" >&2
  exit 1
fi

# Stage on the destination volume before stopping the running copy.
STAGE="$(mktemp -d /Applications/.snipr.XXXXXX)"
trap 'if [[ ! -e "$STAGE/previous.app" ]]; then rm -rf "$STAGE"; fi' EXIT
ditto "$APP" "$STAGE/Snipr.app"
codesign --verify --strict "$STAGE/Snipr.app"
pkill -x Snipr || true
if [[ -d "$DEST" ]]; then mv "$DEST" "$STAGE/previous.app"; fi
if ! mv "$STAGE/Snipr.app" "$DEST"; then
  if [[ -d "$STAGE/previous.app" ]]; then mv "$STAGE/previous.app" "$DEST"; fi
  exit 1
fi
rm -rf "$STAGE/previous.app"
open "$DEST" || { sleep 0.5; open "$DEST"; }
echo "Launched $DEST"
