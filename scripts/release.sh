#!/bin/bash
# Builds, notarizes and packages build/Clipnest-<version>-arm64.dmg.
# Needs a Developer ID Application certificate and a notarytool keychain profile
# ($NOTARY_PROFILE, "clipnest" by default).
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-clipnest}"
APP=build/Clipnest.app
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
DMG="build/Clipnest-$VERSION-arm64.dmg"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait | tee "$TMP/notary.log"
  grep -q "status: Accepted" "$TMP/notary.log"
}

SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application}" bash build.sh
[ "$(lipo -archs "$APP/Contents/MacOS/Clipnest")" = arm64 ] || { echo "error: expected an arm64 build" >&2; exit 1; }

# The app gets its own ticket, so it also opens offline once copied out of the image.
ditto -c -k --keepParent "$APP" "$TMP/Clipnest.zip"
notarize "$TMP/Clipnest.zip"
xcrun stapler staple "$APP"

mkdir "$TMP/dmg"
ditto "$APP" "$TMP/dmg/Clipnest.app"
ln -s /Applications "$TMP/dmg/Applications"
hdiutil create -volname Clipnest -srcfolder "$TMP/dmg" -format UDZO -ov "$DMG"
codesign --timestamp --sign "${SIGN_IDENTITY:-Developer ID Application}" "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"

xcrun stapler validate "$DMG"
spctl -a -t exec -vv "$APP"
spctl -a -t open --context context:primary-signature -vv "$DMG"
echo "Ready: $DMG"
