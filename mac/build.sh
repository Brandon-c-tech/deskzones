#!/bin/zsh
# 编译 → 打包成 DeskZones.app → 安装到 ~/Applications → 启动
set -e
cd "$(dirname "$0")"
swift build -c release
APP="build/DeskZones.app"
rm -rf "build/DeskZones.app"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/DeskZones "$APP/Contents/MacOS/DeskZones"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
pkill -x DeskZones 2>/dev/null || true
pkill -x TriTime 2>/dev/null || true
rm -rf ~/Applications/三地时刻.app   # 旧版本
mkdir -p ~/Applications
rm -rf ~/Applications/DeskZones.app
cp -R "$APP" ~/Applications/
open ~/Applications/DeskZones.app
echo "installed: ~/Applications/DeskZones.app"
