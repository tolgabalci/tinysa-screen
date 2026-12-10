#!/bin/bash
# Builds tinySA Screen.app in build/: a release build for Apple silicon and Intel Macs, signed ad hoc, or with the
# identity in SIGN_IDENTITY ("Developer ID Application: …", with the hardened runtime and a timestamp, as notarizing
# needs; scripts/release.sh does that and the rest).
#   scripts/build-app.sh            the app
#   scripts/build-app.sh --zip      the app, and build/tinySA-Screen-<version>.zip for a release
#   scripts/build-app.sh --classic  the app with the look from before macOS 26 on every macOS, to compare
set -euo pipefail
cd "$(dirname "$0")/.."
CLASSIC=
ZIP=
for option in "$@"; do
  case "$option" in
    --classic) CLASSIC=1 ;;
    --zip) ZIP=1 ;;
    *) echo "Unknown option: $option" >&2; exit 2 ;;
  esac
done
VERSION=$(cat VERSION)
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
APP="build/tinySA Screen.app"

swift build -c release --arch arm64 --arch x86_64
BINARY=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/tinysa-screen

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/python"
cp "$BINARY" "$APP/Contents/MacOS/tinysa-screen"
# The Python module comes with the app, the same version as it: `tinysa-screen version --json` says where ("python").
cp integrations/python/tinysa_screen.py "$APP/Contents/Resources/python/"
# macOS gives an app the look of the SDK it says it was built with: from macOS 26's SDK on, Liquid Glass, which the app
# takes up (`ToolbarLook.glass`): its toolbar's buttons are segments of the system's own controls on glass platters,
# and one translucent material lies behind its title bar and its side list. SwiftPM links without naming the SDK, and
# the linker then writes the deployment target (macOS 13) as the SDK's version, so the binary is told the SDK it was
# really built with. With an older SDK (Xcode 16, as on CI), or with --classic, the same code keeps the look from before
# on every macOS: --classic says macOS 13's SDK, as every build did up to 1.7 (macOS 27 ignores
# UIDesignRequiresCompatibility, so the SDK's version is the one switch there is).
MACOS_BINARY="$APP/Contents/MacOS/tinysa-screen"
SDK=$(xcrun --sdk macosx --show-sdk-version)
[[ -n "$CLASSIC" ]] && SDK=13.0
vtool -set-build-version macos 13.0 "$SDK" -replace -output "$MACOS_BINARY" "$MACOS_BINARY" 2>/dev/null
for arch in $(lipo -archs "$MACOS_BINARY"); do
  BUILT_WITH=$(vtool -arch "$arch" -show-build "$MACOS_BINARY" | awk '$1 == "sdk" { print $2 }')
  [[ "$BUILT_WITH" == "$SDK" ]] || {
    echo "The $arch app says it was built with the macOS $BUILT_WITH SDK, not $SDK" >&2
    exit 1
  }
done
if [[ "${SDK%%.*}" -ge 26 ]]; then
  echo "Says the macOS $SDK SDK: Liquid Glass on macOS 26 and later"
else
  echo "Says the macOS $SDK SDK: the look from before macOS 26 on every macOS"
fi
sed -e "s/@VERSION@/$VERSION/" -e "s/@BUILD@/$BUILD/" Resources/Info.plist >"$APP/Contents/Info.plist"

ICONS=$(mktemp -d)/AppIcon.iconset
mkdir -p "$ICONS"
for px in 16 32 128 256 512; do
  sips -z $px $px Resources/AppIcon.png --out "$ICONS/icon_${px}x${px}.png" >/dev/null
  sips -z $((px * 2)) $((px * 2)) Resources/AppIcon.png --out "$ICONS/icon_${px}x${px}@2x.png" >/dev/null
done
iconutil -c icns "$ICONS" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONS")"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
  codesign --verify --strict --verbose=2 "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "Built $APP ($VERSION, build $BUILD): $(lipo -archs "$APP/Contents/MacOS/tinysa-screen")"

if [[ -n "$ZIP" ]]; then
  ZIP="build/tinySA-Screen-$VERSION.zip"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  echo "Zipped $ZIP"
fi
