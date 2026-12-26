#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/build"
app="$out/Stats Xe.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -O -target x86_64-apple-macosx13.0 Sources/XeActivity.swift Sources/Engine.swift Sources/main.swift -o "$app/Contents/MacOS/StatsXe"
cp LICENSE "$app/Contents/Resources/LICENSE"
swift Tools/AppIcon.swift "$app/Contents/Resources/StatsXe.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>StatsXe</string>
<key>CFBundleIconFile</key><string>StatsXe.icns</string>
<key>CFBundleName</key><string>Stats Xe</string>
<key>CFBundleIdentifier</key><string>local.zhan66.statsxe</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleShortVersionString</key><string>1.1.1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force -s - "$app"
codesign -v --strict "$app"
echo "$app"
