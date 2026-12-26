#!/usr/bin/env bash
# Builds Pathbar, signs it with a stable identity and opens it.
# A stable signature keeps the Automation and Full Disk Access grants across rebuilds.
#   scripts/dev.sh           build and open
#   scripts/dev.sh --build   build only
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Build/Products/Release/Pathbar.app"
IDENTITY="${PATHBAR_SIGN_IDENTITY:-Walid Local Dev}"

mkdir -p build
(cd App && xcodegen generate >/dev/null)
if ! xcodebuild build -project App/Pathbar.xcodeproj -scheme Pathbar -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build -quiet >build/build.log 2>&1; then
  grep -E "error:" build/build.log | head -20
  exit 1
fi
# The Finder extension first: the app's signature covers it. Both keep the rights the build gave them.
# With the hardened runtime no other program can load code into Pathbar, which may read the whole disk.
codesign --force --sign "$IDENTITY" --options runtime --preserve-metadata=entitlements "$APP/Contents/PlugIns/PathbarFinder.appex"
codesign --force --sign "$IDENTITY" --options runtime --preserve-metadata=entitlements "$APP"
[ "${1:-}" = "--build" ] && exit 0
pkill -f "$PWD/build/Build/Products/[A-Za-z]*/Pathbar.app/Contents/MacOS/Pathbar" || true
# macOS starts the new extension when it is next needed.
pkill -f "$PWD/build/Build/Products/[A-Za-z]*/Pathbar.app/Contents/PlugIns/PathbarFinder.appex" || true
sleep 0.3
open "$APP"
