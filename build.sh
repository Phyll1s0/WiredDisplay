#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
output="$PWD/build"
mkdir -p "$output"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/WiredDisplay.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/有线投屏.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swift Tools/Icon.swift "$tmp/WiredDisplay.iconset"
iconutil -c icns "$tmp/WiredDisplay.iconset" -o "$app/Contents/Resources/WiredDisplay.icns"
cp Resources/Info.plist "$app/Contents/"
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -O Sources/*.swift -o "$app/Contents/MacOS/WiredDisplay"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto "$app" "$output/有线投屏.app"
codesign --verify "$output/有线投屏.app"
echo "Built $output/有线投屏.app"
