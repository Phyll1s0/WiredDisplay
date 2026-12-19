#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
output="${WIRED_BUILD_DIR:-$PWD/build}"
mkdir -p "$output"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/WiredDisplay.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT

build_app() {
  local name="$1" executable="$2" version="$3" sources="$4" plist="$5"
  local app="$tmp/$name.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  xcrun swift Tools/Icon.swift "$tmp/$executable.iconset" "$executable"
  iconutil -c icns "$tmp/$executable.iconset" -o "$app/Contents/Resources/$executable.icns"
  cp LICENSE "$app/Contents/Resources/"
  cp "$plist" "$app/Contents/Info.plist"
  if [[ "$executable" == WiredDisplay ]]; then
    cp Resources/Upscale.metal "$app/Contents/Resources/"
  fi
  xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos$version" -O Shared/*.swift "$sources"/*.swift -o "$app/Contents/MacOS/$executable"
  codesign --force --sign - "$app"
  codesign --verify --strict "$app"
  ditto "$app" "$output/$name.app"
  codesign --verify "$output/$name.app"
  echo "Built $output/$name.app"
}
case "${1:-all}" in
  all|wired|mirror) ;;
  *) echo "Usage: ./build.sh [all|wired|mirror]" >&2; exit 2 ;;
esac
if [[ "${1:-all}" != mirror ]]; then build_app 有线投屏 WiredDisplay 14.0 Sources Resources/Info.plist; fi
if [[ "${1:-all}" != wired ]]; then build_app 镜像放大 MirrorZoom 15.2 MirrorZoom Resources/MirrorZoom.plist; fi
