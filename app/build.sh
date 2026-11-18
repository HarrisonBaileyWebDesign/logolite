#!/bin/bash
# Developer install: builds LogoLite.app and moves it into /Applications. Needs Xcode Command Line Tools.
set -e
cd "$(dirname "$0")"
APP="LogoLite.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -parse-as-library -target arm64-apple-macos14.2 LogoLite.swift -o "$APP/Contents/MacOS/LogoLite"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>LogoLite</string>
  <key>CFBundleIdentifier</key><string>uk.byhb.logolite</string>
  <key>CFBundleExecutable</key><string>LogoLite</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>14.2</string>
  <key>LSUIElement</key><true/>
  <key>NSAudioCaptureUsageDescription</key><string>LogoLite listens to your Mac's audio so the logo can pulse to the bass.</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
# Install into /Applications (replaces any older copy)
pkill -x LogoLite 2>/dev/null || true
rm -rf "/Applications/$APP"
mv "$APP" /Applications/   # move, not copy, so only one LogoLite exists
echo "Installed to /Applications/$APP"
open "/Applications/$APP"
