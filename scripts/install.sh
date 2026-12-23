#!/bin/bash
# Builds tinySA Screen and puts it in ~/Applications (Spotlight finds it there).
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/edition.sh
NAME=$(edition download name)
scripts/build-app.sh
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/$NAME.app"
cp -R "build/$NAME.app" "$HOME/Applications/"
echo "Installed $HOME/Applications/$NAME.app"
