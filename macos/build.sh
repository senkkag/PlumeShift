#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
app=build/PlumeShift.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp build/plugins/plumeshift{,-logger}.wasm macos/InstallSunbird.command "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.senkkag.PlumeShift</string>
<key>CFBundleExecutable</key><string>PlumeShift</string>
<key>CFBundleName</key><string>PlumeShift</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleShortVersionString</key><string>0.2.1</string>
</dict></plist>
PLIST
export MACOSX_DEPLOYMENT_TARGET=14.0
rustc -O --crate-type staticlib core/switch.rs -o build/libswitch.a
swiftc -swift-version 5 -O -target "$(uname -m)-apple-macosx14.0" macos/*.swift build/libswitch.a -o "$app/Contents/MacOS/PlumeShift"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" "build/PlumeShift-macOS-$(uname -m).zip"
