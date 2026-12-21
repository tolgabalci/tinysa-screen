#!/bin/bash
# What the pictures of Settings' themes are drawn from, into Resources/ThemeArt (`ThemeArtwork`): the window's title
# bar in each look and theme colour, and a real frame of the analyzer's screen with the hold over it. The showcase
# pictures them (`Showcase.themeArt`), from both copies of the program, the app's own look and Liquid Glass, so run it
# with an Xcode that builds both. No window comes on the screen.
#   scripts/theme-art.sh             the title bars again, from the frame there now: after a change to the toolbar
#   scripts/theme-art.sh <frames>    the frame and hold too, from frames as the showcase takes them (PNG screens,
#                                    times.txt and start.txt): the last frame, and the hold over all of them
# The scenarios' themes area checks the title bars against the toolbar (ThemeArtworkTests).
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$PWD/Resources/ThemeArt
WORK=$(mktemp -d /tmp/theme-art.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
if [ $# -gt 0 ]; then
  FRAMES=$(cd "$1" && pwd)
  BARS=
else
  # The frame there now, as a recording of one frame: the title bars alone, no labels read.
  FRAMES=$WORK/frames
  mkdir -p "$FRAMES"
  cp "$OUT/frame.png" "$FRAMES/0000.png"
  echo 0 >"$FRAMES/times.txt"
  echo 2026-01-01T00:00:00Z >"$FRAMES/start.txt"
  BARS=1
fi
GLASS=$(scripts/glass-debug.sh)
OWN=$(swift build --show-bin-path)/tinysa-screen
mkdir -p "$WORK/art"
for run in "$OWN tinysa-screen" "$GLASS tinysa-screen-glass"; do
  set -- $run
  colour=$(defaults read "$2" themeColor 2>/dev/null || true)
  # (TINYSA_SCREEN_SHOWCASE_THEME_ART_BARS only when set: any value of it, even empty, means the bars alone.)
  env TINYSA_SCREEN_HOME="$WORK" TINYSA_SCREEN_SHOWCASE="$FRAMES" TINYSA_SCREEN_SHOWCASE_THEME_ART="$WORK/art" \
    ${BARS:+TINYSA_SCREEN_SHOWCASE_THEME_ART_BARS=1} TINYSA_SCREEN_EDITOR_SNAPSHOTS="$WORK/pictures" "$1"
  # The theme colour the showcase went through, put back as it was.
  if [ -n "$colour" ]; then
    defaults write "$2" themeColor "$colour"
  else
    defaults delete "$2" themeColor 2>/dev/null || true
  fi
done
cp "$WORK"/art/toolbar-* "$OUT/"
if [ -z "$BARS" ]; then cp "$WORK/art/frame.png" "$WORK/art/hold.txt" "$OUT/"; fi
ls -l "$OUT"
