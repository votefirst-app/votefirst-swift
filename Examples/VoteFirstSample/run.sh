#!/bin/bash
# Builds the sample into a real app bundle, because macOS gives a bare SwiftPM binary no menu bar, Dock entry or focus.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BUNDLE=".build/VoteFirstSample.app"
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"

cat > "$BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>VoteFirstSample</string>
    <key>CFBundleIdentifier</key><string>app.votefirst.sample</string>
    <key>CFBundleName</key><string>VoteFirst Sample</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>LSMinimumSystemVersion</key><string>12.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

cp .build/release/VoteFirstSample "$BUNDLE/Contents/MacOS/VoteFirstSample"
open "$BUNDLE"
