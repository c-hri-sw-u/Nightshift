#!/usr/bin/env bash
# 编译并打包成 Nightshift.app（需要 Xcode 15.2+ / macOS 14.2+ SDK）
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="build/Nightshift.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Nightshift "$APP/Contents/MacOS/Nightshift"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "✅ 已生成 $APP ，运行: open $APP"
