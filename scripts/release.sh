#!/usr/bin/env bash
# Build a release of Nightshift: signed with a Developer ID, notarized, stapled, as a zip and a DMG.
#
#   scripts/release.sh                 # everything
#   scripts/release.sh --no-notarize   # build and sign only (a dry run)
#
# Needs a "Developer ID Application" certificate in the keychain, and (to notarize) notary credentials saved
# once with:  xcrun notarytool store-credentials nightshift-notary --apple-id <Apple ID> --team-id <team ID>
# Override with SIGN_IDENTITY=... and NOTARY_PROFILE=... . The version comes from Resources/Info.plist.
set -euo pipefail
cd "$(dirname "$0")/.."

NOTARIZE=1
[ "${1:-}" = "--no-notarize" ] && NOTARIZE=0
PROFILE="${NOTARY_PROFILE:-nightshift-notary}"
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)}"
if [ -z "$IDENTITY" ]; then
  echo "No Developer ID Application certificate found in the keychain." >&2
  exit 1
fi
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
APP="build/Nightshift.app"
OUT="build/release"
ZIP="$OUT/Nightshift-$VERSION.zip"
DMG="$OUT/Nightshift-$VERSION.dmg"

echo "▸ Building Nightshift $VERSION"
./build.sh >/dev/null
"$APP/Contents/MacOS/Nightshift" --self-test | tail -1

echo "▸ Signing with $IDENTITY (hardened runtime)"
codesign --force --timestamp --options runtime \
  --entitlements Resources/Nightshift.entitlements \
  --sign "$IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"

rm -rf "$OUT"; mkdir -p "$OUT"
zip_app() { rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"; }

if [ "$NOTARIZE" = 1 ]; then
  echo "▸ Notarizing the app (a few minutes)"
  zip_app
  xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
  xcrun stapler staple "$APP"
fi
zip_app   # Again, now with the ticket stapled to the app

echo "▸ Making the DMG"
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Nightshift $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
if [ "$NOTARIZE" = 1 ]; then
  echo "▸ Notarizing the DMG"
  xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
  xcrun stapler staple "$DMG"
  echo "▸ Gatekeeper"
  spctl -a -vv "$APP"
  spctl -a -vv -t open --context context:primary-signature "$DMG"
fi

echo "▸ Done"
shasum -a 256 "$ZIP" "$DMG"
