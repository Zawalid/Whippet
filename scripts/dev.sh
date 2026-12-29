#!/usr/bin/env bash
# Builds Whippet, signs it with a stable identity and opens it.
# A stable signature keeps the Automation and Full Disk Access grants across rebuilds. Name yours in WHIPPET_SIGN_IDENTITY.
# Without one the app is signed for this Mac only, and macOS may ask for its permissions again after each build.
#   scripts/dev.sh           build and open
#   scripts/dev.sh --build   build only
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Build/Products/Release/Whippet.app"
IDENTITY="${WHIPPET_SIGN_IDENTITY:-Walid Local Dev}"
if [ -z "${WHIPPET_SIGN_IDENTITY:-}" ] && ! security find-identity -p codesigning | grep -qF "\"$IDENTITY\""; then IDENTITY="-"; fi
command -v xcodegen >/dev/null || { echo "xcodegen is missing. Install it with: brew install xcodegen"; exit 1; }

mkdir -p build
(cd App && xcodegen generate >/dev/null)
if ! xcodebuild build -project App/Whippet.xcodeproj -scheme Whippet -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build -quiet >build/build.log 2>&1; then
  grep -E "error:" build/build.log | head -20
  exit 1
fi
# The Finder extension first: the app's signature covers it. Both keep the rights the build gave them.
# With the hardened runtime no other program can load code into Whippet, which may read the whole disk.
codesign --force --sign "$IDENTITY" --options runtime --preserve-metadata=entitlements "$APP/Contents/PlugIns/WhippetFinder.appex"
codesign --force --sign "$IDENTITY" --options runtime --preserve-metadata=entitlements "$APP"
[ "${1:-}" = "--build" ] && exit 0
pkill -f "$PWD/build/Build/Products/[A-Za-z]*/Whippet.app/Contents/MacOS/Whippet" || true
# macOS starts the new extension when it is next needed.
pkill -f "$PWD/build/Build/Products/[A-Za-z]*/Whippet.app/Contents/PlugIns/WhippetFinder.appex" || true
# The app was called Pathbar. That one is closed and goes to the Trash, so that Finder's menu does not show both.
EARLIER="$PWD/build/Build/Products/Release/Pathbar.app"
if [ -d "$EARLIER" ]; then
  pkill -f "$EARLIER/Contents/" || true
  for _ in $(seq 50); do pgrep -f "$EARLIER/Contents/" >/dev/null || break; sleep 0.2; done
  pluginkit -r "$EARLIER/Contents/PlugIns/PathbarFinder.appex" 2>/dev/null || true
  /usr/bin/trash "$EARLIER" || echo "The old Pathbar is still in $EARLIER: put it in the Trash yourself."
fi
# On a busy Mac the old one takes a while to go, and until then macOS refuses to open the new one (error -600).
for _ in $(seq 50); do
  pgrep -f "$PWD/build/Build/Products/[A-Za-z]*/Whippet.app/Contents/MacOS/Whippet" >/dev/null || break
  sleep 0.2
done
for _ in $(seq 10); do
  sleep 0.5
  open "$APP" 2>/dev/null && exit 0
done
echo "Built, but macOS did not open it. Open it with: open $APP"
exit 1
