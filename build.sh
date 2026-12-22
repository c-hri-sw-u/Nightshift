#!/usr/bin/env bash
# Build and package Nightshift.app (requires Xcode 15.2+ / the macOS 14.2+ SDK)
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
# In a hidden folder, so that Spotlight and the list of apps show only the installed copy
APP=".build/Nightshift.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Nightshift "$APP/Contents/MacOS/Nightshift"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# SwiftPM puts the target's resources (the String Catalog) in a bundle next to the binary
BUNDLE=".build/release/Nightshift_Nightshift.bundle"
if [ -d "$BUNDLE" ]; then
  mkdir -p "$APP/Contents/Resources"
  cp -R "$BUNDLE" "$APP/Contents/Resources/"
fi
# Sparkle, the updater. Its XPC services are only for sandboxed apps, and its headers only for building
SPARKLE="$(find .build/artifacts/sparkle -type d -name Sparkle.framework | head -1)"
mkdir -p "$APP/Contents/Frameworks"
ditto "$SPARKLE" "$APP/Contents/Frameworks/Sparkle.framework"
FW="$APP/Contents/Frameworks/Sparkle.framework"
for part in XPCServices Headers PrivateHeaders Modules; do rm -rf "$FW/$part" "$FW/Versions/B/$part"; done
# The app icon: Icon Composer's .icon file, compiled by actool into Assets.car (with an .icns for older macOS)
mkdir -p "$APP/Contents/Resources"
ICONS="$(mktemp -d)"
# The whole path: actool's background process looks for a relative one in the folder it was first started from
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$ICONS" --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 14.2 --target-device mac --output-partial-info-plist "$ICONS/partial.plist" >/dev/null
cp "$ICONS/Assets.car" "$ICONS/AppIcon.icns" "$APP/Contents/Resources/"
rm -rf "$ICONS"
mkdir -p "$APP/Contents/Resources/Licenses"
cp Resources/Sparkle-LICENSE.txt Resources/FusionPixel-LICENSE.txt "$APP/Contents/Resources/Licenses/"
# Inside out: each signature covers the ones within it
for part in "$FW/Versions/B/Autoupdate" "$FW/Versions/B/Updater.app" "$FW" "$APP"; do codesign --force --sign - "$part" 2>/dev/null; done
codesign --verify --strict --deep "$APP"
echo "✅ Built $APP — run: open $APP"
