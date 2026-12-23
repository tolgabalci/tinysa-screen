#!/bin/bash
# Builds the download, tinySA Screen+.app, in build/: a release build for Apple silicon and Intel Macs, signed ad hoc, or with the
# identity in SIGN_IDENTITY ("Developer ID Application: …", with the hardened runtime and a timestamp, as notarizing
# needs; scripts/release.sh does that and the rest).
#   scripts/build-app.sh            the app
#   scripts/build-app.sh --zip      the app, and build/tinySA-Screen-<version>.zip for a release
set -euo pipefail
cd "$(dirname "$0")/.."
ZIP=
for option in "$@"; do
  case "$option" in
    --zip) ZIP=1 ;;
    *) echo "Unknown option: $option" >&2; exit 2 ;;
  esac
done
source scripts/edition.sh
source scripts/app-bundle.sh
NAME=$(edition download name)
IDENTIFIER=$(edition download bundleIdentifier)
APP="build/$NAME.app"

swift build -c release --arch arm64 --arch x86_64
BINARY=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/tinysa-screen
make_app "$APP" "$BINARY" "$NAME" "$IDENTIFIER" "$(edition download icon)"
# The Python module comes with the app, the same version as it: `tinysa-screen version --json` says where ("python").
mkdir -p "$APP/Contents/Resources/python"
cp integrations/python/tinysa_screen.py "$APP/Contents/Resources/python/"

# The second copy first, under the app's own identifier: it's the same program, and macOS knows it as the same app.
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  if [[ -n "$GLASS_BINARY" ]]; then
    codesign --force --options runtime --timestamp --identifier "$IDENTIFIER" --sign "$SIGN_IDENTITY" "$GLASS_BINARY"
  fi
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
  codesign --verify --strict --verbose=2 "$APP"
else
  [[ -n "$GLASS_BINARY" ]] && codesign --force --identifier "$IDENTIFIER" --sign - "$GLASS_BINARY"
  codesign --force --sign - "$APP"
fi
echo "Built $APP ($VERSION, build $BUILD): $(lipo -archs "$APP/Contents/MacOS/tinysa-screen")"

if [[ -n "$ZIP" ]]; then
  ZIP="build/tinySA-Screen-$VERSION.zip"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  echo "Zipped $ZIP"
fi
