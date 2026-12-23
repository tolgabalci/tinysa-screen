#!/bin/bash
# Builds build/tinySA Screen Store Trial.app: the app in the Mac App Store's sandbox, to try on this Mac
# (`StoreTrial`). One program, with Liquid Glass (the SDK it's really built with), and a bundle ID of its own.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/tinySA Screen Store Trial.app"
swift build -c release -Xswiftc -DSTORE_TRIAL
BINARY=$(swift build -c release -Xswiftc -DSTORE_TRIAL --show-bin-path)/tinysa-screen
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/tinysa-screen"
vtool -set-build-version macos 13.0 "$(xcrun --sdk macosx --show-sdk-version)" -replace \
  -output "$APP/Contents/MacOS/tinysa-screen" "$APP/Contents/MacOS/tinysa-screen" 2>/dev/null
cp -R Resources/Sounds Resources/AboutArt.jpg Resources/ThemeArt "$APP/Contents/Resources/" 2>/dev/null || true
sed -e "s/@VERSION@/$(cat VERSION)/" -e "s/@BUILD@/$(git rev-list --count HEAD)/" Resources/Info.plist >"$APP/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string io.github.tolgabalci.tinysa-screen-storetrial "$APP/Contents/Info.plist"
plutil -replace CFBundleName -string "tinySA Screen Store Trial" "$APP/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "tinySA Screen Store Trial" "$APP/Contents/Info.plist"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" \
  --entitlements packaging/store/tinysa-screen.entitlements "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"
