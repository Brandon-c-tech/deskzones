# DeskZones · 桌面时区表

一张贴在 Mac 桌面上的时区速查表：2–6 个时区逐小时对照，白天浅、夜里深，日历里被占用的时段用色块标出来，点一下就能在那个时段建日程。

A desktop time-zone cheat sheet for macOS. Line up 2–6 time zones hour by hour, see at a glance who's awake, with busy slots from your calendars blocked in, and click any slot to create an event.

<p>
<img src="docs/screenshot.png" width="300" alt="DeskZones, three zones">
<img src="docs/six-zones.png" width="420" alt="DeskZones, six zones">
</p>

在线演示 / Live demo: **https://deskzones.vercel.app**（菜单栏地球图标里可以改时区 / click the globe in the fake menu bar to configure）

## 功能 Features

- **任意时区，2–6 个**：从常用城市里选，或者搜索任意 IANA 时区；表头标签随便改（`北京`、`BEI`、`HQ`、`妈妈` 都行）。默认是北京 / 旧金山 / 纽约。
- **一眼看出谁醒着**：白天时段浅色、夜里深色，时段可以在设置里调。
- **跨天分段**：每列到 0 点断成新的一段，标上星期和日期（`Sat 11/28`）。
- **日历占用**：通过 EventKit 读取「日历」App 里的所有账户（iCloud、Google、Exchange…），被占用的时段用半透明色块加边框标出（蓝 = Google，红 = 其他日历），时间数字始终在色块上方，悬停显示标题。
- **点一下建日程**：按半小时对齐，选时长、写进 Google 还是本地日历，和已有日程重叠会提示。
- **不打扰**：平时半透明、贴在桌面层，鼠标移上来才变清楚；不占 Dock。
- **高度可调**：拖底部的小横条把表拉长或缩短，顶边不动，高度会记住。
- 菜单栏图标：设置 / 始终在最上层 / 开机自动启动 / 放回左上角 / 日历权限。

## 安装 Install

需要 macOS 14+ 和 Xcode 或 Command Line Tools（Swift 5.9+）。

```bash
git clone https://github.com/Brandon-c-tech/deskzones.git
cd deskzones/mac
./build.sh
```

`build.sh` 会编译、打包成 `DeskZones.app`、做本地临时签名，装到 `~/Applications` 并启动。首次启动请允许访问日历。

> - Google 日历需要先在「系统设置 → 互联网账户」里添加 Google 账户才能被读到。
> - 因为是临时签名，每次重新编译后系统可能会再次询问日历权限。

## 设置 Settings

菜单栏地球图标 →「设置…」（或在表上右键）。

<img src="docs/settings.png" width="420" alt="settings">

- 左边是表头上显示的名字，右边选城市或时区，可以上下调顺序
- 显示 24 / 36 / 48 / 72 小时
- 白天时段（浅色）的起止
- 配置保存在 `UserDefaults`

## 结构 Layout

```
index.html        网页演示（单文件，配置存在 localStorage）
mac/              macOS 应用（SwiftPM + SwiftUI + EventKit）
  Sources/main.swift
  Info.plist
  build.sh
docs/             截图
```

实现上是一个无边框、不抢焦点的 `NSPanel`，放在桌面图标层之上。它不是 WidgetKit 小组件，所以可以悬停变亮、滚动，也可以直接在里面打字建日程。

调试时不需要屏幕录制权限也能看到渲染结果：

```bash
cd mac && swift build -c release
DESKZONES_SNAPSHOT=/tmp/out.png DESKZONES_SNAP_ZONES=BEI,SIN,LON,SFO,NYC DESKZONES_SNAP_DEMO=1 .build/release/DeskZones
```

## License

MIT
