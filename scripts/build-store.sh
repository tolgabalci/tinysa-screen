#!/bin/bash
# Builds the store edition (`Edition.store`) in build/store/: the app for the Mac App Store, for Apple silicon and Intel
# Macs, in Apple's sandbox and without what other programs work with the app through. Fails if the program still has any
# of that (scripts/check-store.sh).
#   scripts/build-store.sh            the app
#   scripts/build-store.sh --trial    the app as it's tried on a tinySA (`StoreTrial`), under a bundle ID of its own
# The app in build/store/ is for trying on this Mac, signed ad hoc or with the certificate TRY_IDENTITY names.
#
# With these it's also made for the store, the same program signed again, in build/store/upload/. macOS doesn't start
# that one until the store has signed it:
#   SIGN_IDENTITY          the application certificate ("3rd Party Mac Developer Application: …")
#   PROVISIONING_PROFILE   the profile's file, which goes in the app and says whose the app is
#   INSTALLER_IDENTITY     the installer certificate ("3rd Party Mac Developer Installer: …"), for the package to upload
#   SIGN_KEYCHAIN          the keychain the two are in, unlocked, where that isn't one the Mac looks in anyway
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
make_app "$APP" "$(swift build "${OPTIONS[@]}" --show-bin-path)/tinysa-screen" "$NAME" "$IDENTIFIER" \
  "$(edition store icon)"
# No encryption but the Mac's own, which the store asks about each upload otherwise.
plutil -insert ITSAppUsesNonExemptEncryption -bool NO "$APP/Contents/Info.plist"

# sign <app> <the app's entitlements> <codesign's options…>
# The second copy first, under the app's own identifier. It takes the app's place as the app starts (`LookChoice`) and
# goes on in the app's sandbox, so it's signed to inherit that and nothing else: with entitlements of its own macOS
# stops it at the hand-over.
sign() {
  local app=$1 entitlements=$2 glass="$1/Contents/MacOS/tinysa-screen-glass"
  shift 2
  if [[ -e "$glass" ]]; then
    codesign --force --options runtime --identifier "$IDENTIFIER" --entitlements packaging/store/second-look.entitlements \
      "$@" "$glass"
  fi
  codesign --force --options runtime --entitlements "$entitlements" "$@" "$app"
  codesign --verify --strict "$app"
  scripts/check-store.sh "$app"
}

sign "$APP" packaging/store/tinysa-screen.entitlements --sign "${TRY_IDENTITY:--}"
echo "Built $APP ($VERSION, build $BUILD): $(lipo -archs "$MACOS_BINARY")"

[[ -n "${SIGN_IDENTITY:-}" && -z "$TRIAL" ]] || exit 0
: "${PROVISIONING_PROFILE:?the store needs one}"
UPLOAD="build/store/upload/$NAME.app"
rm -rf build/store/upload
mkdir -p build/store/upload
ditto "$APP" "$UPLOAD"
cp "$PROVISIONING_PROFILE" "$UPLOAD/Contents/embedded.provisionprofile"
chmod 644 "$UPLOAD/Contents/embedded.provisionprofile"  # its file may be private, and the store refuses that in an app
xattr -cr "$UPLOAD"  # a file that came from the internet says so, and the store refuses the app for it
# With a profile the app also says whose it is, as the profile has it.
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
security cms -D -i "$PROVISIONING_PROFILE" -o "$WORK/profile.plist"
TEAM=$(plutil -extract TeamIdentifier.0 raw "$WORK/profile.plist")
ALLOWED=$(plutil -extract 'Entitlements.com\.apple\.application-identifier' raw "$WORK/profile.plist")
[[ "$ALLOWED" == "$TEAM.$IDENTIFIER" ]] || { echo "The profile is for $ALLOWED, not $TEAM.$IDENTIFIER" >&2; exit 1; }
cp packaging/store/tinysa-screen.entitlements "$WORK/app.entitlements"
plutil -insert 'com\.apple\.application-identifier' -string "$TEAM.$IDENTIFIER" "$WORK/app.entitlements"
plutil -insert 'com\.apple\.developer\.team-identifier' -string "$TEAM" "$WORK/app.entitlements"
KEYCHAIN=()
[[ -n "${SIGN_KEYCHAIN:-}" ]] && KEYCHAIN=(--keychain "$SIGN_KEYCHAIN")
sign "$UPLOAD" "$WORK/app.entitlements" ${KEYCHAIN[@]+"${KEYCHAIN[@]}"} --timestamp=none --sign "$SIGN_IDENTITY"
echo "Signed $UPLOAD for the store"

[[ -n "${INSTALLER_IDENTITY:-}" ]] || exit 0
PACKAGE="build/store/upload/tinySA-Screen-$VERSION-$BUILD.pkg"
productbuild --component "$UPLOAD" /Applications ${KEYCHAIN[@]+"${KEYCHAIN[@]}"} --sign "$INSTALLER_IDENTITY" "$PACKAGE"
pkgutil --check-signature "$PACKAGE"
echo "Made $PACKAGE"
