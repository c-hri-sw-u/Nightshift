#!/usr/bin/env bash
# Build a release of Nightshift: signed with a Developer ID, notarized, stapled, as a zip and a DMG.
#
#   scripts/release.sh                 # everything
#   scripts/release.sh --no-notarize   # build and sign only (a dry run)
#
# Needs a "Developer ID Application" certificate in the keychain, and (to notarize) notary credentials saved
# once with:  xcrun notarytool store-credentials nightshift-notary --apple-id <Apple ID> --team-id <team ID>
# Updates are signed with the Sparkle key in the keychain (made by Sparkle's generate_keys, account "nightshift"),
# whose public half is in Resources/Info.plist. Without it, installed copies can never be updated again: keep a backup.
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
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Resources/Info.plist)
# What can only go wrong once it is out: no notes to show, or a build number that installed copies don't see as newer
python3 scripts/appcast.py --notes "$VERSION" >/dev/null
FEED=$(/usr/libexec/PlistBuddy -c "Print :SUFeedURL" Resources/Info.plist)
LIVE=$(curl -sfL "$FEED" | sed -n 's/.*<sparkle:version>\([0-9]*\)<.*/\1/p' | head -1 || true)
if [ -n "$LIVE" ] && [ "$BUILD" -le "$LIVE" ]; then
  echo "CFBundleVersion is $BUILD, and the published release is already $LIVE: raise it in Resources/Info.plist." >&2
  exit 1
fi
APP=".build/Nightshift.app"
OUT="build/release"
ZIP="$OUT/Nightshift-$VERSION.zip"
DMG="$OUT/Nightshift-$VERSION.dmg"

echo "▸ Building Nightshift $VERSION"
./build.sh >/dev/null
"$APP/Contents/MacOS/Nightshift" --self-test | tail -1

echo "▸ Signing with $IDENTITY (hardened runtime)"
FW="$APP/Contents/Frameworks/Sparkle.framework"
for part in "$FW/Versions/B/Autoupdate" "$FW/Versions/B/Updater.app" "$FW"; do
  codesign --force --timestamp --options runtime --sign "$IDENTITY" "$part"
done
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
# The window (background, icon places, size) is laid out by dmgbuild (MIT, Python), kept in build/venv
DMGBUILD="${DMGBUILD:-$(command -v dmgbuild || true)}"
if [ -z "$DMGBUILD" ]; then
  [ -x build/venv/bin/dmgbuild ] || { python3 -m venv build/venv && build/venv/bin/pip -q install dmgbuild; }
  DMGBUILD=build/venv/bin/dmgbuild
fi
BG=$(mktemp -d)
swift scripts/make-icon.swift dmg "$BG/bg.png" 1
swift scripts/make-icon.swift dmg "$BG/bg@2x.png" 2
tiffutil -cathidpicheck "$BG/bg.png" "$BG/bg@2x.png" -out "$BG/bg.tiff" >/dev/null
"$DMGBUILD" -s scripts/dmg-settings.py -D app="$APP" -D background="$BG/bg.tiff" "Nightshift $VERSION" "$DMG" >/dev/null
rm -rf "$BG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
if [ "$NOTARIZE" = 1 ]; then
  echo "▸ Notarizing the DMG"
  xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
  xcrun stapler staple "$DMG"
  echo "▸ Gatekeeper"
  spctl -a -vv "$APP"
  spctl -a -vv -t open --context context:primary-signature "$DMG"
fi

echo "▸ Signing the update"
SPARKLE=.build/artifacts/sparkle/Sparkle/bin
KEY=$("$SPARKLE/generate_keys" --account nightshift -p)
[ "$KEY" = "$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" Resources/Info.plist)" ] || { echo "The keychain's Sparkle key isn't the one in Info.plist." >&2; exit 1; }
SIGNATURE=$("$SPARKLE/sign_update" --account nightshift -p "$ZIP")
"$SPARKLE/sign_update" --account nightshift --verify "$ZIP" "$SIGNATURE"
python3 scripts/appcast.py "$VERSION" "$BUILD" "$ZIP" "$SIGNATURE" > "$OUT/appcast.xml"

echo "▸ Done. Publish all three with the release: installed copies look for appcast.xml in the latest one"
shasum -a 256 "$ZIP" "$DMG"
echo "$OUT/appcast.xml"
