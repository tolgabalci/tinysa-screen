#!/bin/bash
# A debug build with macOS 26's look, for the showcase's pictures: .build/debug/tinysa-screen-glass.
# SwiftPM links without naming the SDK, so a debug build says macOS 13's and has the look from before. This builds it,
# and makes a copy that says the SDK it was built with, signed again (changing the binary breaks its signature).
#   scripts/glass-debug.sh        builds, and prints the copy's path
# The copy keeps its settings in a domain of its own: remove them with `defaults delete tinysa-screen-glass`.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build >&2
BIN=$(swift build --show-bin-path)
vtool -set-build-version macos 13.0 "$(xcrun --sdk macosx --show-sdk-version)" -replace \
  -output "$BIN/tinysa-screen-glass" "$BIN/tinysa-screen" 2>/dev/null
codesign --force --sign - "$BIN/tinysa-screen-glass" 2>/dev/null
echo "$BIN/tinysa-screen-glass"
