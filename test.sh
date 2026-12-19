#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/WiredDisplayTests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc MirrorZoom/Placement.swift Tests/PlacementTests.swift -o "$tmp/PlacementTests"
"$tmp/PlacementTests"
