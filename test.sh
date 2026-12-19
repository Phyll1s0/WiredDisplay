#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/WiredDisplayTests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc MirrorZoom/Placement.swift MirrorZoom/FrameRenderer.swift Tests/*.swift -o "$tmp/PlacementTests"
"$tmp/PlacementTests"
