#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/WiredDisplayTests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc Shared/Placement.swift Shared/FrameRenderer.swift Sources/LatestFrame.swift Tests/*.swift -o "$tmp/PlacementTests"
"$tmp/PlacementTests"
xcrun swiftc -O Shared/{Placement,FrameRenderer}.swift Sources/NeuralScaler.swift \
  Tests/SuperResolution/Bench.swift -o "$tmp/SuperResolution"
"$tmp/SuperResolution" "${1:-}"

if [[ "${1:-}" == window ]]; then
  xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos15.2" -O \
    Shared/{FrameRenderer,Placement,PixelView}.swift MirrorZoom/TypingPanel.swift \
    Tests/WindowCheck/main.swift -o "$tmp/WindowCheck"
  "$tmp/WindowCheck"
fi
