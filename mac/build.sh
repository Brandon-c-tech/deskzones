#!/bin/zsh
# 编译 → 打包成 三地时刻.app → 安装到 ~/Applications → 启动
set -e
cd "$(dirname "$0")"
swift build -c release
APP="build/三地时刻.app"
rm -rf "build/三地时刻.app"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/TriTime "$APP/Contents/MacOS/TriTime"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
pkill -x TriTime 2>/dev/null || true
mkdir -p ~/Applications
rm -rf ~/Applications/三地时刻.app
cp -R "$APP" ~/Applications/
open ~/Applications/三地时刻.app
echo "installed: ~/Applications/三地时刻.app"
