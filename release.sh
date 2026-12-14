#!/bin/bash
# Makes release/TVCap-<version>.dmg, signed with a Developer ID, notarized and stapled.
#   TVCAP_RELEASE_IDENTITY  the "Developer ID Application" certificate (default: the one in the keychain)
#   TVCAP_NOTARY_PROFILE    the name given to `xcrun notarytool store-credentials` (default: tvcap)
#   --skip-notarize         build and sign only
set -euo pipefail
cd "$(dirname "$0")"
PROFILE="${TVCAP_NOTARY_PROFILE:-tvcap}"
IDENTITY="${TVCAP_RELEASE_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Developer ID Application/ { print $2; exit }')}"
[ -n "$IDENTITY" ] || { echo "release: no Developer ID Application certificate in the keychain" >&2; exit 1; }

./build.sh >/dev/null
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
rm -rf release
mkdir -p release/dmg
ditto TVCap.app release/dmg/TVCap.app
APP=release/dmg/TVCap.app
if grep -rqF "$HOME" "$APP"; then echo "release: the app contains this Mac's home folder path:" >&2; grep -rlF "$HOME" "$APP" | head -5 >&2; exit 1; fi
./test.sh >/dev/null || { echo "release: tests failed; run ./test.sh" >&2; exit 1; }

# Notarization needs each binary signed inside out with the hardened runtime and a secure timestamp.
find "$APP/Contents/Resources" -type f \( -name '*.so' -o -name '*.dylib' \) -print0 \
  | xargs -0 codesign --force --options runtime --timestamp -s "$IDENTITY" 2>/dev/null
codesign --force --options runtime --timestamp -s "$IDENTITY" "$APP/Contents/Resources/python/bin/python3.13"
codesign --force --options runtime --timestamp --entitlements Resources/entitlements.plist -s "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
"$APP/Contents/Resources/python/bin/python3" -I -B -c 'import pyatv' || { echo "release: the bundled Python does not run once signed" >&2; exit 1; }

ln -s /Applications release/dmg/Applications
DMG="release/TVCap-$VERSION.dmg"
hdiutil create -quiet -volname TVCap -srcfolder release/dmg -fs HFS+ -format UDZO -imagekey zlib-level=9 "$DMG"
codesign --force --timestamp -s "$IDENTITY" "$DMG"
rm -rf release/dmg
echo "signed $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"

if [ "${1:-}" = "--skip-notarize" ]; then
  mv "$DMG" "${DMG%.dmg}-unnotarized.dmg"
  exit 0
fi
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait | tee release/notary.log
grep -q 'status: Accepted' release/notary.log || {
  ID="$(awk '/^ *id:/ { print $2; exit }' release/notary.log)"
  echo "release: Apple didn't accept it. Details: xcrun notarytool log $ID --keychain-profile $PROFILE" >&2
  exit 1
}
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "released $(pwd)/$DMG"
