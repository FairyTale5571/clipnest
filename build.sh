#!/bin/bash
# Builds and signs build/Clipnest.app (release).
# Signing certificate: $SIGN_IDENTITY, or the first Developer ID / Apple Development one in the keychain.
# A permanent certificate keeps macOS permissions (Accessibility, folders) across rebuilds.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Clipnest"

APP=build/Clipnest.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Clipnest"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

# App icon
if [ ! -f build/AppIcon.icns ]; then
  TMP="$(mktemp -d)"
  swift scripts/make-icon.swift "$TMP/icon.png"
  ICONSET="$TMP/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o build/AppIcon.icns
  rm -rf "$TMP"
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Pick the certificate: $SIGN_IDENTITY, else the best one in the keychain, else ad-hoc.
IDENTITIES="$(security find-identity -v -p codesigning)"
IDENTITY=""
for name in ${SIGN_IDENTITY:+"$SIGN_IDENTITY"} "Developer ID Application" "Apple Development" "MyPaste Local Dev"; do
  LINE="$(grep -F "$name" <<< "$IDENTITIES" | head -1 || true)"
  if [ -n "$LINE" ]; then
    IDENTITY="$(awk '{print $2}' <<< "$LINE")"
    LABEL="$(sed -E 's/^[^"]*"(.*)".*$/\1/' <<< "$LINE")"
    break
  elif [ "$name" = "${SIGN_IDENTITY:-}" ]; then
    echo "error: certificate \"$name\" not found in the keychain" >&2
    exit 1
  fi
done

ARGS=(--force --options runtime)
if [ -z "$IDENTITY" ]; then
  echo "warning: no signing certificate found, signing ad-hoc: macOS may ask for permissions after every build" >&2
  IDENTITY=-
  LABEL="ad-hoc"
elif [[ "$LABEL" == "Developer ID Application"* ]]; then
  ARGS+=(--timestamp) # required for notarization
fi
codesign "${ARGS[@]}" --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP (signed: $LABEL)"
