#!/bin/bash
# Builds the store edition (`Edition.store`) in build/store/: the app for the Mac App Store, for Apple silicon and Intel
# Macs, in Apple's sandbox and without what other programs work with the app through. Fails if the program still has any
# of that (scripts/check-store.sh).
#   scripts/build-store.sh            the app
#   scripts/build-store.sh --trial    the app as it's tried on a tinySA (`StoreTrial`), under a bundle ID of its own
# Signed ad hoc, to run on this Mac, or with:
#   SIGN_IDENTITY   the certificate's name, as the store needs
#   SIGN_KEYCHAIN   the keychain it's in, where that isn't one the Mac looks in anyway
#   PROFILE         the provisioning profile to put in the app, which the store needs too
set -euo pipefail
cd "$(dirname "$0")/.."
TRIAL=
for option in "$@"; do
  case "$option" in
    --trial) TRIAL=1 ;;
    *) echo "Unknown option: $option" >&2; exit 2 ;;
  esac
done
source scripts/edition.sh
source scripts/app-bundle.sh
export TINYSA_SCREEN_EDITION=store
if [[ -n "$TRIAL" ]]; then
  NAME="tinySA Screen Store Trial"
  IDENTIFIER=io.github.tolgabalci.tinysa-screen-storetrial
  OPTIONS=(-c release --scratch-path .build/store-trial -Xswiftc -DSTORE_TRIAL)
else
  NAME=$(edition store name)
  IDENTIFIER=$(edition store bundleIdentifier)
  OPTIONS=(-c release --scratch-path .build/store --arch arm64 --arch x86_64)
fi
APP="build/store/$NAME.app"

swift build "${OPTIONS[@]}"
make_app "$APP" "$(swift build "${OPTIONS[@]}" --show-bin-path)/tinysa-screen" "$NAME" "$IDENTIFIER"
# No encryption but the Mac's own, which the store asks about each upload otherwise.
plutil -insert ITSAppUsesNonExemptEncryption -bool NO "$APP/Contents/Info.plist"

# What the sandbox lets the app do, and with a profile the names it gives the app.
ENTITLEMENTS=$(mktemp -d)/app.entitlements
trap 'rm -rf "$(dirname "$ENTITLEMENTS")"' EXIT
cp packaging/store/tinysa-screen.entitlements "$ENTITLEMENTS"
if [[ -n "${PROFILE:-}" ]]; then
  cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
  security cms -D -i "$PROFILE" -o "$ENTITLEMENTS.profile"
  TEAM=$(plutil -extract TeamIdentifier.0 raw "$ENTITLEMENTS.profile")
  plutil -insert 'com\.apple\.application-identifier' -string "$TEAM.$IDENTIFIER" "$ENTITLEMENTS"
  plutil -insert 'com\.apple\.developer\.team-identifier' -string "$TEAM" "$ENTITLEMENTS"
fi

# The second copy first, under the app's own identifier. It takes the app's place as the app starts (`LookChoice`) and
# goes on in the app's sandbox, so it's signed to inherit that and nothing else: with entitlements of its own macOS
# stops it at the hand-over.
SIGN=(codesign --force --options runtime --sign "${SIGN_IDENTITY:--}")
[[ -n "${SIGN_IDENTITY:-}" ]] && SIGN+=(--timestamp)
[[ -n "${SIGN_KEYCHAIN:-}" ]] && SIGN+=(--keychain "$SIGN_KEYCHAIN")
if [[ -n "$GLASS_BINARY" ]]; then
  "${SIGN[@]}" --identifier "$IDENTIFIER" --entitlements packaging/store/second-look.entitlements "$GLASS_BINARY"
fi
"${SIGN[@]}" --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --strict "$APP"
scripts/check-store.sh "$APP"
echo "Built $APP ($VERSION, build $BUILD): $(lipo -archs "$MACOS_BINARY")"
