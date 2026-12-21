#!/bin/bash
# What the pictures of Settings' themes are drawn from, into Resources/ThemeArt (`ThemeArtwork`): a real frame of the
# analyzer's screen and the hold over it, and the window's title bar in each look and theme colour, pictured by the
# showcase from frames as it takes them (TINYSA_SCREEN_SHOWCASE: PNG screens, times.txt and start.txt). The title bar
# comes from both copies of the program, the app's own look and Liquid Glass, so run it with an Xcode that builds both.
# Run it again when the toolbar changes. No window comes on the screen.
#   scripts/theme-art.sh <frames>
set -euo pipefail
cd "$(dirname "$0")/.."
FRAMES=$(cd "${1:?a folder of frames}" && pwd)
GLASS=$(scripts/glass-debug.sh)
OWN=$(swift build --show-bin-path)/tinysa-screen
OUT=$PWD/Resources/ThemeArt
WORK=$(mktemp -d /tmp/theme-art.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
# Each copy at the width where its toolbar has the words of a window of middling width: Decay, Waterfall, one Traces
# button, Peaks, Clear, Band, Replay and Record.
for run in "$OWN 1250 tinysa-screen" "$GLASS 1400 tinysa-screen-glass"; do
  set -- $run
  colour=$(defaults read "$3" themeColor 2>/dev/null || true)
  TINYSA_SCREEN_HOME="$WORK" TINYSA_SCREEN_SHOWCASE="$FRAMES" TINYSA_SCREEN_SHOWCASE_DISPLAY=list \
    TINYSA_SCREEN_SHOWCASE_NOGIF=1 TINYSA_SCREEN_SHOWCASE_NO_LINK=1 TINYSA_SCREEN_SHOWCASE_TRACES=1,2 \
    TINYSA_SCREEN_SHOWCASE_SIZE="${2}x800" TINYSA_SCREEN_SHOWCASE_THEME_ART="$OUT" \
    TINYSA_SCREEN_EDITOR_SNAPSHOTS="$WORK/pictures" "$1"
  # The theme colour the showcase went through, put back as it was.
  if [ -n "$colour" ]; then defaults write "$3" themeColor "$colour"; else defaults delete "$3" themeColor 2>/dev/null || true; fi
done
ls -l "$OUT"
