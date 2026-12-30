#!/usr/bin/env bash
# Makes the download: builds Whippet, signs it with a Developer ID, has Apple notarize it and packs it in a disk image.
# It publishes nothing. The version is MARKETING_VERSION in App/project.yml and its notes are in CHANGELOG.md.
#   RELEASE_KEYS=<folder> scripts/release.sh
# The folder holds notary.env (KEY_ID, ISSUER_ID and IDENTITY, the certificate's name) and AuthKey_<KEY_ID>.p8.
# The certificate itself is in the keychain. Everything ends up in build/release.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${RELEASE_KEYS:?Name the folder with the signing keys in RELEASE_KEYS.}"
setting() { sed -n "s/^$1=//p" "$RELEASE_KEYS/notary.env" | tr -d "\"'"; }
IDENTITY="$(setting IDENTITY)"
[ -z "$(git status --porcelain)" ] || { echo "There are changes that are not committed."; exit 1; }
VERSION="$(sed -n 's/^ *MARKETING_VERSION: //p' App/project.yml | sort -u)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "App/project.yml should have one version, but says: $VERSION"; exit 1; }
WORK="build/release-work"
OUT="build/release"
DMG="$OUT/Whippet-$VERSION.dmg"
[ ! -e "$DMG" ] || { echo "$DMG is already there. Move it away first."; exit 1; }
mkdir -p "$WORK" "$OUT"

awk -v v="$VERSION" '$0 ~ "^## " v "( |$)" {f=1; next} /^## /{f=0} f' CHANGELOG.md > "$OUT/notes.md"
grep -q . "$OUT/notes.md" || { echo "CHANGELOG.md says nothing about $VERSION."; exit 1; }

echo "Building $VERSION"
(cd App && xcodegen generate >/dev/null)
xcodebuild build -project App/Whippet.xcodeproj -scheme Whippet -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$WORK" ARCHS=arm64 \
  CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" -quiet >"$WORK/build.log" 2>&1 \
  || { grep -E "error:" "$WORK/build.log" | head -20; exit 1; }
APP="$WORK/Build/Products/Release/Whippet.app"

# The names of functions and the folders it was built in are only for debugging, and kept in the symbols file.
for binary in "$APP/Contents/PlugIns/WhippetFinder.appex/Contents/MacOS/WhippetFinder" "$APP/Contents/MacOS/Whippet"; do
  strip -Sx "$binary" 2>/dev/null
  if grep -qaF -e "$PWD" -e "$HOME" "$binary"; then echo "$binary still says where it was built."; exit 1; fi
done
for part in "$APP" "$APP/Contents/PlugIns/WhippetFinder.appex"; do
  says="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$part/Contents/Info.plist")"
  [ "$says" = "$VERSION" ] || { echo "$part calls itself version $says."; exit 1; }
done

# The Finder extension first: the app's signature covers it. Both keep the rights the build gave them.
for part in "$APP/Contents/PlugIns/WhippetFinder.appex" "$APP"; do
  codesign --force --sign "$IDENTITY" --options runtime --timestamp --preserve-metadata=entitlements "$part"
done
codesign --verify --deep --strict "$APP"

notarize() {
  local answer
  answer="$(xcrun notarytool submit "$1" --key "$RELEASE_KEYS/AuthKey_$(setting KEY_ID).p8" \
    --key-id "$(setting KEY_ID)" --issuer "$(setting ISSUER_ID)" --wait --output-format json)"
  echo "$answer" > "$WORK/notary-$(basename "$1").json"
  [[ "$answer" == *'"Accepted"'* ]] || { echo "Apple did not accept $1: $answer"; exit 1; }
}

# The app carries its own ticket, so it also opens on a Mac that is offline.
echo "Asking Apple to check the app"
ditto -c -k --keepParent "$APP" "$WORK/Whippet.zip"
notarize "$WORK/Whippet.zip"
xcrun stapler staple -q "$APP"

echo "Packing it"
[ -x "$WORK/venv/bin/dmgbuild" ] || { python3 -m venv "$WORK/venv"; "$WORK/venv/bin/pip" install --quiet --disable-pip-version-check "dmgbuild==1.6.7"; }
WHIPPET_ROOT="$PWD" WHIPPET_APP="$PWD/$APP" "$WORK/venv/bin/dmgbuild" -s scripts/dmg/settings.py Whippet "$WORK/Whippet.dmg" >/dev/null
codesign --force --sign "$IDENTITY" --timestamp "$WORK/Whippet.dmg"
echo "Asking Apple to check the disk image"
notarize "$WORK/Whippet.dmg"
xcrun stapler staple -q "$WORK/Whippet.dmg"

# Without this Finder's menu would show the copy in the build folder too.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$APP" 2>/dev/null || true
pluginkit -r "$PWD/$APP/Contents/PlugIns/WhippetFinder.appex" 2>/dev/null || true

# What makes a crash report from this version readable. Not for publishing.
ditto -c -k --keepParent "$WORK/Build/Products/Release/Whippet.app.dSYM" "$OUT/Whippet-$VERSION-symbols.zip"
mv "$WORK/Whippet.dmg" "$DMG"
cp "$DMG" "$OUT/Whippet.dmg"
(cd "$OUT" && shasum -a 256 "Whippet-$VERSION.dmg" > "Whippet-$VERSION.dmg.sha256")
sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$(cut -d' ' -f1 "$DMG.sha256")/" packaging/homebrew/whippet.rb > "$OUT/whippet.rb"
echo "Ready: $DMG"
