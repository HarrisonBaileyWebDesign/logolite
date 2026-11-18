#!/bin/bash
# Release build: makes site/LogoLite.dmg (drag-to-Applications installer) ready to publish.
# Run from anywhere:  bash app/package.sh
set -e
cd "$(dirname "$0")"
VERSION="1.0"
ROOT="$(cd .. && pwd)"
DIST="$ROOT/dist"
APP="$DIST/LogoLite.app"

rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Compiling…"
swiftc -O -parse-as-library -target arm64-apple-macos14.2 LogoLite.swift -o "$APP/Contents/MacOS/LogoLite"

echo "Drawing icon…"
swift make_icon.swift "$DIST/icon_1024.png"
ICONSET="$DIST/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$DIST/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$DIST/icon_1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>LogoLite</string>
  <key>CFBundleDisplayName</key><string>LogoLite</string>
  <key>CFBundleIdentifier</key><string>uk.byhb.logolite</string>
  <key>CFBundleExecutable</key><string>LogoLite</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.2</string>
  <key>LSUIElement</key><true/>
  <key>NSAudioCaptureUsageDescription</key><string>LogoLite listens to your Mac's audio so the logo can pulse to the bass.</string>
</dict></plist>
PLIST

codesign --force --sign - "$APP"

echo "Making disk image…"
STAGE="$DIST/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
mkdir -p "$ROOT/site"
hdiutil create -volname "LogoLite" -srcfolder "$STAGE" -ov -format UDZO "$ROOT/site/LogoLite.dmg" >/dev/null

echo "Done: site/LogoLite.dmg ($(du -h "$ROOT/site/LogoLite.dmg" | cut -f1))"
