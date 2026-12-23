#!/bin/bash
# Builds tinySA Screen+ and puts it in ~/Applications (Spotlight finds it there).
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/edition.sh
NAME=$(edition download name)
scripts/build-app.sh
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/$NAME.app"
cp -R "build/$NAME.app" "$HOME/Applications/"
# Up to 1.8.2 it was "tinySA Screen.app", which the store edition is called too: only the download's own goes.
OLD="$HOME/Applications/tinySA Screen.app"
if [[ -d "$OLD" && ! -L "$OLD" && $(plutil -extract CFBundleIdentifier raw "$OLD/Contents/Info.plist" 2>/dev/null) == \
  "$(edition download bundleIdentifier)" ]]; then
  rm -rf "$OLD"
fi
echo "Installed $HOME/Applications/$NAME.app"
