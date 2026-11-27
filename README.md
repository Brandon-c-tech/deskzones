# 三地时刻 · Tri-Time

一个放在 Mac 桌面左上角的时区速查表：北京、美西、美东三地时间逐小时对照，淡淡显示日历占用，点一下就能在那个时段建日程。

A tiny macOS desktop widget for people who live across **Beijing / San Francisco / New York**: an hour-by-hour cheat sheet of all three zones, with your calendar's busy times faintly overlaid and click-to-create events.

<img src="docs/screenshot.png" width="330" alt="screenshot">

在线概念演示 / Web concept: https://tri-time-widget.vercel.app

## 功能

- **三列对照**：BEI / SFO / NYC，第一行是此刻，往下每小时一行（36 小时）
- **白天浅、夜里深**：7:00–19:00 浅色，一眼看出哪边醒着
- **跨天分段**：每列到 0 点断成新的一段，标上星期和日期（`Sat 11/28`）
- **日历占用**：通过 EventKit 读取「日历」App 里的所有账户（iCloud、Google 等），已占用时段淡淡叠一层（蓝 = Google，红 = 苹果日历），悬停显示标题
- **点一下建日程**：按半小时对齐，选时长、写进 Google 还是苹果日历，和已有日程重叠会提示
- **不打扰**：平时半透明、贴在桌面层，鼠标移上来才变清楚；不占 Dock
- 菜单栏图标：始终置顶 / 开机自动启动 / 放回左上角 / 日历权限设置

## 安装（从源码构建）

需要 macOS 14+ 和 Xcode（或 Command Line Tools，带 Swift 5.9+）。

```bash
git clone https://github.com/Brandon-c-tech/tri-time-widget.git
cd tri-time-widget/mac
./build.sh
```

`build.sh` 会编译、打包成 `三地时刻.app`、做本地临时签名，装到 `~/Applications` 并启动。首次启动请允许访问日历。

> Google 日历需要先在「系统设置 → 互联网账户」里添加 Google 账户，才能被读到。
> 因为是临时签名，每次重新编译后系统可能会再次询问日历权限。

## 自定义

时区、行高、显示小时数都在 [`mac/Sources/main.swift`](mac/Sources/main.swift) 顶部附近：

```swift
let ZONES = [
    Zone(code: "BEI", tz: TimeZone(identifier: "Asia/Shanghai")!),
    Zone(code: "SFO", tz: TimeZone(identifier: "America/Los_Angeles")!),
    Zone(code: "NYC", tz: TimeZone(identifier: "America/New_York")!),
]
```

`Model` 里的 `rows`（小时数）和 `rowH`（行高）可以直接改。

调试：不需要屏幕录制权限也能看到渲染结果——

```bash
TRITIME_SNAPSHOT=/tmp/out.png TRITIME_SNAP_TAP=5 mac/.build/release/TriTime
```

## 结构

```
index.html        网页版概念演示（单文件）
mac/              macOS 应用（SwiftPM + SwiftUI + EventKit）
  Sources/main.swift
  Info.plist
  build.sh
```

实现上是一个无边框、不抢焦点的 `NSPanel`，放在桌面图标层之上；不是 WidgetKit 小组件，所以可以悬停变亮、直接在里面打字建日程。

## License

MIT
