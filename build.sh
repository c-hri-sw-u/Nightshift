#!/usr/bin/env bash
# Build and package Nightshift.app (requires Xcode 15.2+ / the macOS 14.2+ SDK)
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="build/Nightshift.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Nightshift "$APP/Contents/MacOS/Nightshift"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "✅ Built $APP — run: open $APP"
