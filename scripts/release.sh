#!/bin/bash
# Publishes a release of tinySA Screen that macOS opens after asking once, as for any app from the internet, saying
# Apple checked it: built, signed with a Developer ID, notarized by Apple and stapled, zipped, put on the GitHub release
# v<VERSION> in place of the workflow's build, the release published, and the Homebrew cask brought up to date
# (tolgabalci/homebrew-tap).
#
# The Release workflow drafts the release when the tag is pushed (or it's drafted here). A draft is seen only by
# maintainers, so nobody downloads a build before the notarized one is in it. It's published here, after the upload.
#
#   scripts/release.sh
#   NOTARY_SUBMISSION=<id> scripts/release.sh    carries on with a submission already sent (the build in build/ that was
#                                                 sent), when the wait for Apple's answer was cut off
#
# Apple usually answers in minutes; a team's first submission took over an hour. The wait asks again every half minute
# and rides over network drops.
#
# Needs, on this Mac:
#   - a "Developer ID Application" certificate in the keychain (Xcode › Settings › Accounts › Manage Certificates);
#   - an App Store Connect API key for notarizing: NOTARY_KEY_ID, NOTARY_ISSUER_ID and NOTARY_KEY (the .p8 file) in the
#     environment, or in ~/.config/tinysa-screen/notary.env;
#   - gh, logged in, for the release and the tap.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(cat VERSION)
TAG="v$VERSION"
ZIP="build/tinySA-Screen-$VERSION.zip"
source scripts/edition.sh
NAME=$(edition download name)
APP="build/$NAME.app"
CONFIG="$HOME/.config/tinysa-screen/notary.env"
[[ -f "$CONFIG" ]] && source "$CONFIG"

IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)
[[ -n "$IDENTITY" ]] || { echo "No Developer ID Application certificate in the keychain" >&2; exit 1; }
: "${NOTARY_KEY_ID:?set NOTARY_KEY_ID (App Store Connect API key)}" "${NOTARY_ISSUER_ID:?set NOTARY_ISSUER_ID}"
: "${NOTARY_KEY:?set NOTARY_KEY to the path of the .p8 file}"
git diff --quiet HEAD -- || { echo "Commit first: the release is built from what is committed" >&2; exit 1; }

NOTARY=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
if [[ -n "${NOTARY_SUBMISSION:-}" ]]; then
  [[ -d "$APP" && -f "$ZIP" ]] || { echo "No build to carry on with in build/" >&2; exit 1; }
  SUBMISSION=$NOTARY_SUBMISSION
  echo "Carrying on with submission $SUBMISSION"
else
  echo "Building $VERSION, signed by $IDENTITY"
  SIGN_IDENTITY="$IDENTITY" scripts/build-app.sh
  # A release has both looks. Built with an SDK before macOS 26's, the app would have its own look alone and no
  # Liquid Glass among Settings' themes, as CI's zip has.
  [[ -x "$APP/Contents/MacOS/tinysa-screen-glass" ]] || {
    echo "No Liquid Glass in this build: its SDK is before macOS 26's. Build with a current Xcode (xcode-select -p)" >&2
    exit 1
  }
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  echo "Sending it to Apple to notarize"
  SUBMISSION=$(xcrun notarytool submit "$ZIP" "${NOTARY[@]}" --output-format json | sed -n 's/.*"id" *: *"\([^"]*\)".*/\1/p')
  [[ -n "$SUBMISSION" ]] || { echo "Apple didn't take the submission" >&2; exit 1; }
  echo "Submission $SUBMISSION (if this stops: NOTARY_SUBMISSION=$SUBMISSION scripts/release.sh)"
fi
while true; do
  STATUS=$(xcrun notarytool info "$SUBMISSION" "${NOTARY[@]}" 2>/dev/null | sed -n 's/^ *status: //p' || true)
  case "$STATUS" in
    Accepted) break ;;
    Invalid | Rejected)
      xcrun notarytool log "$SUBMISSION" "${NOTARY[@]}" >&2 || true
      echo "Apple didn't notarize it ($STATUS): the log above says why" >&2
      exit 1
      ;;
    *) echo "$(date +%H:%M) ${STATUS:-no answer (the network?)}, asking again in 30 s"; sleep 30 ;;
  esac
done
echo "Notarized"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"   # again, with the ticket stapled in

echo "Uploading $ZIP"
if gh release view "$TAG" >/dev/null 2>&1; then
  gh release upload "$TAG" "$ZIP" --clobber
else
  awk -v v="## $VERSION" 'index($0, v) == 1 {on=1; next} /^## / {on=0} on' CHANGELOG.md > build/notes.md
  gh release create "$TAG" "$ZIP" --draft --title "$NAME $VERSION" --notes-file build/notes.md
fi
# Only now, with the notarized zip in it, is the release published (a release published already stays so).
echo "Publishing the release"
gh release edit "$TAG" --draft=false

echo "Updating the Homebrew cask"
SHA=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)
TAP=$(mktemp -d)/homebrew-tap
# Commits to the tap under this repository's identity (the GitHub no-reply address), not whatever the Mac's is.
WHO=(-c "user.name=$(git config user.name)" -c "user.email=$(git config user.email)")
if ! gh repo view tolgabalci/homebrew-tap >/dev/null 2>&1; then
  # The first release: the tap, from packaging/homebrew.
  mkdir -p "$TAP/Casks"
  cp packaging/homebrew/README.md "$TAP/README.md"
  cp packaging/homebrew/tinysa-screen.rb "$TAP/Casks/tinysa-screen.rb"
  git -C "$TAP" init -q -b main
  git -C "$TAP" add README.md Casks/tinysa-screen.rb
  git "${WHO[@]}" -C "$TAP" commit -q -m "tinysa-screen"
  gh repo create tolgabalci/homebrew-tap --public --description "Homebrew casks: tinySA Screen" --source "$TAP" --push
fi
rm -rf "$TAP"
gh repo clone tolgabalci/homebrew-tap "$TAP" -- --quiet
sed -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" \
  "$TAP/Casks/tinysa-screen.rb" > "$TAP/Casks/tinysa-screen.rb.new"
mv "$TAP/Casks/tinysa-screen.rb.new" "$TAP/Casks/tinysa-screen.rb"
git -C "$TAP" add Casks/tinysa-screen.rb
if git -C "$TAP" diff --cached --quiet; then
  echo "The cask is up to date"
else
  git "${WHO[@]}" -C "$TAP" commit -q -m "tinysa-screen $VERSION"
  git -C "$TAP" push -q
fi
echo "Released $VERSION: brew install --cask tolgabalci/tap/tinysa-screen"
