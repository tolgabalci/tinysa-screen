# What the build scripts of the app share (build-app.sh, build-store.sh, store-trial.sh). Sourced from the repository's
# root, after `set -euo pipefail`.

# make_app <app> <program> <name> <bundle ID> <icon>: the app with its program, its resources, both its looks, its Info.plist
# and its icon, ready to sign. Sets VERSION, BUILD, MACOS_BINARY and GLASS_BINARY (empty where there's one look).
make_app() {
  local app=$1 program=$2 name=$3 identifier=$4 icon=$5
  VERSION=$(cat VERSION)
  BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
  rm -rf "$app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$program" "$app/Contents/MacOS/tinysa-screen"
  # The peaks' own sounds, WAV, AIFF or CAF files named as Settings shows them, beside the Mac's (`PeakSounds`).
  if [ -d Resources/Sounds ]; then cp -R Resources/Sounds "$app/Contents/Resources/"; fi
  # The About box's art (`AboutBox`).
  cp Resources/AboutArt.jpg "$app/Contents/Resources/"
  # What the pictures of Settings' themes are drawn from (`ThemeArtwork`): made by scripts/theme-art.sh.
  cp -R Resources/ThemeArt "$app/Contents/Resources/"
  two_looks "$app"
  sed -e "s/@NAME@/$name/" -e "s/@IDENTIFIER@/$identifier/" -e "s/@VERSION@/$VERSION/" -e "s/@BUILD@/$BUILD/" \
    Resources/Info.plist >"$app/Contents/Info.plist"
  make_icon "Resources/$icon.png" "$app/Contents/Resources/AppIcon.icns"
}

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
two_looks() {
  local sdk
  sdk=$(xcrun --sdk macosx --show-sdk-version)
  MACOS_BINARY="$1/Contents/MacOS/tinysa-screen"
  GLASS_BINARY="$1/Contents/MacOS/tinysa-screen-glass"
  says_sdk "$MACOS_BINARY" 13.0
  if [[ "${sdk%%.*}" -ge 26 ]]; then
    cp "$MACOS_BINARY" "$GLASS_BINARY"
    says_sdk "$GLASS_BINARY" "$sdk"
    echo "Two looks: the app's own, and Liquid Glass (the macOS $sdk SDK) on macOS 26 and later"
  else
    GLASS_BINARY=
    echo "One look, the app's own: the macOS $sdk SDK has no Liquid Glass"
  fi
}

# says_sdk <file> <version>: the file told to say that SDK, and checked
says_sdk() {
  local arch built_with
  vtool -set-build-version macos 13.0 "$2" -replace -output "$1" "$1" 2>/dev/null
  for arch in $(lipo -archs "$1"); do
    built_with=$(vtool -arch "$arch" -show-build "$1" | awk '$1 == "sdk" { print $2 }')
    [[ "$built_with" == "$2" ]] || {
      echo "The $arch $(basename "$1") says it was built with the macOS $built_with SDK, not $2" >&2
      exit 1
    }
  done
}

# make_icon <picture> <icns>
make_icon() {
  local icons px
  icons=$(mktemp -d)/AppIcon.iconset
  mkdir -p "$icons"
  for px in 16 32 128 256 512; do
    sips -z $px $px "$1" --out "$icons/icon_${px}x${px}.png" >/dev/null
    sips -z $((px * 2)) $((px * 2)) "$1" --out "$icons/icon_${px}x${px}@2x.png" >/dev/null
  done
  iconutil -c icns "$icons" -o "$2"
  rm -rf "$(dirname "$icons")"
}
