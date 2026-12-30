#!/bin/bash
# Builds "LayerDeck Menu.app" (Apple Silicon and Intel in one app) and a zip of it, in macos/dist.
# The app is signed ad hoc, which means it is not notarised: people open it the first time with
# right-click > Open (macOS 14 and earlier) or System Settings > Privacy & Security > Open Anyway (macOS 15 and later).
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${1:-1.2.0}"
PKG=LayerDeckMenu
APP="dist/LayerDeck Menu.app"

rm -rf dist && mkdir -p dist
(cd $PKG && swift build -c release --arch arm64 --arch x86_64 --product LayerDeckMenu)
BIN="$(cd $PKG && swift build -c release --arch arm64 --arch x86_64 --show-bin-path | tail -1)/LayerDeckMenu"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/LayerDeckMenu"
sed "s/__VERSION__/$VERSION/g" $PKG/Resources/Info.plist > "$APP/Contents/Info.plist"

# icon: the LayerDeck logo at every size macOS asks for
ICONSET="dist/AppIcon.iconset"; mkdir -p "$ICONSET"
SRC="../docs/icons/layerdeck.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$SRC" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$SRC" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

codesign --force --deep --sign - --identifier app.layerdeck.menu "$APP"
codesign --verify --deep --strict "$APP"

ZIP="dist/LayerDeck-Menu-$VERSION-macOS.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "built: $APP"
lipo -archs "$APP/Contents/MacOS/LayerDeckMenu"
ls -la "$ZIP"
