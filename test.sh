#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/WiredDisplayTests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc MirrorZoom/Placement.swift MirrorZoom/FrameRenderer.swift Tests/*.swift -o "$tmp/PlacementTests"
"$tmp/PlacementTests"

if [[ "${1:-}" == window ]]; then
  xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos15.2" -O \
    MirrorZoom/{FrameRenderer,Placement,PixelView,TypingPanel}.swift \
    Tests/WindowCheck/main.swift -o "$tmp/WindowCheck"
  "$tmp/WindowCheck"
fi
