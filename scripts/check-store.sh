#!/bin/bash
# Checks an app for the Mac App Store (scripts/build-store.sh runs it): that its programs hold none of what the store
# edition is built without, by its words and its types' names, and that they're signed for Apple's sandbox as they have
# to be. Says each thing found, and exits 0 only when there's nothing.
#   scripts/check-store.sh <app>
set -euo pipefail
APP=${1:?which app}
# What other programs work with the app through, and calls of the Mac's that aren't public. Each is in the download's
# program, which this check has to refuse (scripts/check-store.sh "build/<the download>.app"). Swift keeps a string of
# under 16 bytes in the code, where it can't be found, so what has only short ones (the ~/.tinysa-busy file) is found by
# its types' names.
LEFT_OUT=(
  control.sock "control socket" jsonrpc "model context" MCPServer CommandLineTool CommandLineExtras ControlServer
  ControlClient SessionInput FeedTaps FeedMarkers BorrowRequest OwnBorrow PortUsers lsof tinysa_screen.py
  titlebarHandlesDoubleClickWhenTransparent
)
FOUND=0
found() { echo "Store check: $*" >&2; FOUND=1; }

entitlements() { codesign -d --entitlements - --xml "$1" 2>/dev/null | plutil -convert json -o - - 2>/dev/null || echo '{}'; }
keys() { entitlements "$1" | plutil -convert xml1 -o - - | sed -n 's/.*<key>\(.*\)<\/key>.*/\1/p' | sort | tr '\n' ' '; }

WORDS=$(mktemp)
trap 'rm -f "$WORDS"' EXIT
for program in "$APP"/Contents/MacOS/*; do
  name=$(basename "$program")
  strings -a -n 4 - "$program" >"$WORDS"
  for word in "${LEFT_OUT[@]}"; do
    if grep -qF -- "$word" "$WORDS"; then found "$name has \"$word\""; fi
  done
  if grep -qiw mcp "$WORDS"; then found "$name has \"MCP\""; fi
  signed=$(keys "$program")
  case "$name" in
    tinysa-screen)
      [[ " $signed" == *" com.apple.security.app-sandbox "* ]] || found "$name isn't signed for the sandbox" ;;
    tinysa-screen-glass)
      [[ "$signed" == "com.apple.security.app-sandbox com.apple.security.inherit " ]] ||
        found "$name is signed with \"${signed% }\": it needs app-sandbox and inherit, and nothing else" ;;
    *) found "$name isn't one of the app's programs" ;;
  esac
done
# The store refuses an app with a file that only its owner can read (error 90255), or a folder only they can open.
while IFS= read -r path; do
  found "others can't read ${path#"$APP/"} ($(stat -f %Sp "$path"))"
done < <(find "$APP" \( -type f ! -perm -444 \) -o \( -type d ! -perm -555 \))
if [[ -e "$APP/Contents/Resources/python" ]]; then found "the Python module is in the app"; fi
[[ "$FOUND" == 0 ]] || exit 1
echo "Store check passed: $(ls "$APP/Contents/MacOS" | tr '\n' ' ')"
