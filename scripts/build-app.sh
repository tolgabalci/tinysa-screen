#!/bin/bash
# Builds tinySA Screen.app in build/: a release build for Apple silicon and Intel Macs, signed ad hoc, or with the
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
VERSION=$(cat VERSION)
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
source scripts/edition.sh
NAME=$(edition download name)
IDENTIFIER=$(edition download bundleIdentifier)
APP="build/$NAME.app"

swift build -c release --arch arm64 --arch x86_64
BINARY=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/tinysa-screen

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/python"
cp "$BINARY" "$APP/Contents/MacOS/tinysa-screen"
# The Python module comes with the app, the same version as it: `tinysa-screen version --json` says where ("python").
cp integrations/python/tinysa_screen.py "$APP/Contents/Resources/python/"
# The peaks' own sounds, WAV, AIFF or CAF files named as Settings shows them, beside the Mac's (`PeakSounds`).
if [ -d Resources/Sounds ]; then cp -R Resources/Sounds "$APP/Contents/Resources/"; fi
# The About box's art (`AboutBox`).
cp Resources/AboutArt.jpg "$APP/Contents/Resources/"
# What the pictures of Settings' themes are drawn from (`ThemeArtwork`): made by scripts/theme-art.sh.
cp -R Resources/ThemeArt "$APP/Contents/Resources/"
# macOS gives a program the look of the SDK its file says it was built with, as it starts: from macOS 26's SDK on,
# Liquid Glass in every control, title bar and menu. The app has two looks, its own and Liquid Glass, and the person
# chooses in Settings, so the app holds the program twice (`LookChoice`):
#   tinysa-screen        says macOS 13's SDK: the app's own look on every macOS. The app's program, and the command line.
#   tinysa-screen-glass  the same program saying the SDK it was really built with: Liquid Glass on macOS 26 and later.
# As the app starts, the copy that's running hands over to the other one if the other's look is the one wanted.
# SwiftPM links without naming the SDK, and the linker then writes the deployment target (macOS 13) as the SDK's
# version, so each copy is told what to say (macOS 27 ignores UIDesignRequiresCompatibility, so the SDK's version is
# the one switch there is). With an SDK older than macOS 26's (Xcode 16, as on CI) there's no second copy: the app has
# its own look alone, and Settings doesn't offer Liquid Glass.
says_sdk() {  # says_sdk <file> <version>: the file told to say that SDK, and checked
  vtool -set-build-version macos 13.0 "$2" -replace -output "$1" "$1" 2>/dev/null
  for arch in $(lipo -archs "$1"); do
    BUILT_WITH=$(vtool -arch "$arch" -show-build "$1" | awk '$1 == "sdk" { print $2 }')
    [[ "$BUILT_WITH" == "$2" ]] || {
      echo "The $arch $(basename "$1") says it was built with the macOS $BUILT_WITH SDK, not $2" >&2
      exit 1
    }
  done
}
MACOS_BINARY="$APP/Contents/MacOS/tinysa-screen"
GLASS_BINARY="$APP/Contents/MacOS/tinysa-screen-glass"
SDK=$(xcrun --sdk macosx --show-sdk-version)
says_sdk "$MACOS_BINARY" 13.0
if [[ "${SDK%%.*}" -ge 26 ]]; then
  cp "$MACOS_BINARY" "$GLASS_BINARY"
  says_sdk "$GLASS_BINARY" "$SDK"
  echo "Two looks: the app's own, and Liquid Glass (the macOS $SDK SDK) on macOS 26 and later"
else
  GLASS_BINARY=
  echo "One look, the app's own: the macOS $SDK SDK has no Liquid Glass"
fi
sed -e "s/@NAME@/$NAME/" -e "s/@IDENTIFIER@/$IDENTIFIER/" -e "s/@VERSION@/$VERSION/" -e "s/@BUILD@/$BUILD/" \
  Resources/Info.plist >"$APP/Contents/Info.plist"

ICONS=$(mktemp -d)/AppIcon.iconset
mkdir -p "$ICONS"
for px in 16 32 128 256 512; do
  sips -z $px $px Resources/AppIcon.png --out "$ICONS/icon_${px}x${px}.png" >/dev/null
  sips -z $((px * 2)) $((px * 2)) Resources/AppIcon.png --out "$ICONS/icon_${px}x${px}@2x.png" >/dev/null
done
iconutil -c icns "$ICONS" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONS")"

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
