// DeskZones · 桌面时区表
// A configurable desktop time-zone sheet for macOS (2–6 zones), with calendar busy overlay and click-to-create events.

import AppKit
import SwiftUI
import EventKit
import Combine
import ServiceManagement

// MARK: - 城市 & 时区

struct City: Hashable { let code: String; let name: String; let tz: String }

/// 常用城市（选择器里排在最前面；也可以搜索任意 IANA 时区）
let CITIES: [City] = [
    City(code: "BEI", name: "北京 Beijing", tz: "Asia/Shanghai"),
    City(code: "SHA", name: "上海 Shanghai", tz: "Asia/Shanghai"),
    City(code: "SZX", name: "深圳 Shenzhen", tz: "Asia/Shanghai"),
    City(code: "HKG", name: "香港 Hong Kong", tz: "Asia/Hong_Kong"),
    City(code: "TPE", name: "台北 Taipei", tz: "Asia/Taipei"),
    City(code: "SIN", name: "新加坡 Singapore", tz: "Asia/Singapore"),
    City(code: "TYO", name: "东京 Tokyo", tz: "Asia/Tokyo"),
    City(code: "SEL", name: "首尔 Seoul", tz: "Asia/Seoul"),
    City(code: "BKK", name: "曼谷 Bangkok", tz: "Asia/Bangkok"),
    City(code: "JKT", name: "雅加达 Jakarta", tz: "Asia/Jakarta"),
    City(code: "DEL", name: "新德里 New Delhi", tz: "Asia/Kolkata"),
    City(code: "BLR", name: "班加罗尔 Bengaluru", tz: "Asia/Kolkata"),
    City(code: "DXB", name: "迪拜 Dubai", tz: "Asia/Dubai"),
    City(code: "IST", name: "伊斯坦布尔 Istanbul", tz: "Europe/Istanbul"),
    City(code: "MOW", name: "莫斯科 Moscow", tz: "Europe/Moscow"),
    City(code: "LON", name: "伦敦 London", tz: "Europe/London"),
    City(code: "PAR", name: "巴黎 Paris", tz: "Europe/Paris"),
    City(code: "BER", name: "柏林 Berlin", tz: "Europe/Berlin"),
    City(code: "AMS", name: "阿姆斯特丹 Amsterdam", tz: "Europe/Amsterdam"),
    City(code: "ZRH", name: "苏黎世 Zurich", tz: "Europe/Zurich"),
    City(code: "MAD", name: "马德里 Madrid", tz: "Europe/Madrid"),
    City(code: "SFO", name: "旧金山 San Francisco", tz: "America/Los_Angeles"),
    City(code: "LAX", name: "洛杉矶 Los Angeles", tz: "America/Los_Angeles"),
    City(code: "SEA", name: "西雅图 Seattle", tz: "America/Los_Angeles"),
    City(code: "VAN", name: "温哥华 Vancouver", tz: "America/Vancouver"),
    City(code: "DEN", name: "丹佛 Denver", tz: "America/Denver"),
    City(code: "AUS", name: "奥斯汀 Austin", tz: "America/Chicago"),
    City(code: "CHI", name: "芝加哥 Chicago", tz: "America/Chicago"),
    City(code: "NYC", name: "纽约 New York", tz: "America/New_York"),
    City(code: "BOS", name: "波士顿 Boston", tz: "America/New_York"),
    City(code: "TOR", name: "多伦多 Toronto", tz: "America/Toronto"),
    City(code: "MEX", name: "墨西哥城 Mexico City", tz: "America/Mexico_City"),
    City(code: "SAO", name: "圣保罗 São Paulo", tz: "America/Sao_Paulo"),
    City(code: "HNL", name: "檀香山 Honolulu", tz: "Pacific/Honolulu"),
    City(code: "SYD", name: "悉尼 Sydney", tz: "Australia/Sydney"),
    City(code: "MEL", name: "墨尔本 Melbourne", tz: "Australia/Melbourne"),
    City(code: "AKL", name: "奥克兰 Auckland", tz: "Pacific/Auckland"),
    City(code: "UTC", name: "协调世界时 UTC", tz: "UTC"),
]

struct ZoneCfg: Codable, Identifiable, Hashable {
    var id = UUID()
    var label: String   // 表头显示的名字，用户可改
    var city: String    // 选择器里的城市名
    var tz: String      // IANA 时区
    init(_ c: City) { label = c.code; city = c.name; tz = c.tz }
    init(label: String, city: String, tz: String) { self.label = label; self.city = city; self.tz = tz }
}
let DEFAULT_ZONES = ["BEI", "SFO", "NYC"].map { code in ZoneCfg(CITIES.first { $0.code == code }!) }
let MIN_ZONES = 2, MAX_ZONES = 6

struct Config: Codable {
    var zones = DEFAULT_ZONES
    var hours = 36
    var dayStart = 7
    var dayEnd = 19
}

var calCache: [String: Calendar] = [:]
var wdCache: [String: DateFormatter] = [:]
struct Parts { let h: Int; let m: Int; let day: Int; let wd: String; let md: String }
func parts(_ d: Date, _ tz: String) -> Parts {
    let cal = calCache[tz] ?? { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: tz) ?? .current; calCache[tz] = c; return c }()
    let f = wdCache[tz] ?? { let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.timeZone = TimeZone(identifier: tz) ?? .current; f.dateFormat = "EEE"; wdCache[tz] = f; return f }()
    let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: d)
    return Parts(h: c.hour!, m: c.minute!, day: c.year! * 10000 + c.month! * 100 + c.day!, wd: f.string(from: d), md: "\(c.month!)/\(c.day!)")
}
func two(_ n: Int) -> String { String(format: "%02d", n) }
func hm(_ d: Date) -> String { let c = Calendar.current.dateComponents([.hour, .minute], from: d); return two(c.hour!) + ":" + two(c.minute!) }
func utcOffset(_ tz: String) -> String {
    let s = TimeZone(identifier: tz)?.secondsFromGMT(for: Date()) ?? 0
    let h = abs(s) / 3600, mm = abs(s) % 3600 / 60
    return "UTC" + (s >= 0 ? "+" : "−") + "\(h)" + (mm > 0 ? ":\(two(mm))" : "")
}

// MARK: - 数据

struct Busy: Identifiable { let id: String; let title: String; let start: Date; let end: Date; let google: Bool }
struct Draft { var start: Date; var minutes: Int = 60; var title = ""; var google = true
    var end: Date { start.addingTimeInterval(Double(minutes) * 60) } }

final class Model: ObservableObject {
    @Published var cfg: Config { didSet { save(); if oldValue.hours != cfg.hours { reload() } } }
    @Published var now = Date()
    @Published var active = false
    @Published var busy: [Busy] = []
    @Published var draft: Draft?
    @Published var hoverY: CGFloat?
    @Published var access = false
    @Published var error: String?
    @Published var height: CGFloat = 700
    let rowH: CGFloat = 27
    let store = EKEventStore()
    var googleCal: EKCalendar?
    var appleCal: EKCalendar?
    var makeKey: () -> Void = {}
    var openSettings: () -> Void = {}
    var resizeTo: (CGFloat) -> Void = { _ in }
    var resizeEnd: () -> Void = {}
    private var sleepWork: DispatchWorkItem?
    private var lastHour = -1

    var zones: [ZoneCfg] { cfg.zones }
    var rows: Int { cfg.hours }
    var start: Date { Calendar.current.dateInterval(of: .hour, for: now)!.start }
    func y(_ d: Date) -> CGFloat { CGFloat(d.timeIntervalSince(start) / 3600) * rowH }
    func isDay(_ h: Int) -> Bool { h >= cfg.dayStart && h < cfg.dayEnd }

    // 列宽随时区数量变化
    static func colW(_ n: Int) -> CGFloat { n <= 3 ? 102 : n == 4 ? 90 : n == 5 ? 80 : 72 }
    static func width(_ n: Int) -> CGFloat { 16 + CGFloat(n) * colW(n) + CGFloat(n - 1) * 4 }
    var fontSize: CGFloat { zones.count <= 3 ? 15 : zones.count == 4 ? 14 : 13 }

    init() {
        if let d = UserDefaults.standard.data(forKey: "config"), let c = try? JSONDecoder().decode(Config.self, from: d), c.zones.count >= MIN_ZONES {
            cfg = c
        } else { cfg = Config() }
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.pickCalendars(); self?.reload()
        }
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
        requestAccess()
    }
    func save() { if let d = try? JSONEncoder().encode(cfg) { UserDefaults.standard.set(d, forKey: "config") } }
    func tick() {
        now = Date()
        let h = Calendar.current.component(.hour, from: now)
        if h != lastHour { lastHour = h; reload() }
    }
    func requestAccess() {
        store.requestFullAccessToEvents { ok, _ in
            DispatchQueue.main.async { self.access = ok; self.pickCalendars(); self.reload() }
        }
    }
    static func isGoogle(_ c: EKCalendar) -> Bool {
        guard let s = c.source else { return false }
        let t = s.title.lowercased()
        if t.contains("google") || t.contains("gmail") { return true }
        return s.sourceType == .calDAV && !t.contains("icloud")
    }
    func pickCalendars() {
        guard access else { return }
        let w = store.calendars(for: .event).filter { $0.allowsContentModifications }
        googleCal = w.first { Model.isGoogle($0) && $0.title == $0.source?.title } ?? w.first { Model.isGoogle($0) }
        if let d = store.defaultCalendarForNewEvents, !Model.isGoogle(d) { appleCal = d }
        else { appleCal = w.first { !Model.isGoogle($0) } }
    }
    func reload() {
        guard access else { busy = []; return }
        let s = start, e = s.addingTimeInterval(Double(rows) * 3600)
        let evs = store.events(matching: store.predicateForEvents(withStart: s, end: e, calendars: nil))
        busy = evs.filter { ev in
            if ev.isAllDay || ev.availability == .free { return false }
            if ev.attendees?.first(where: { $0.isCurrentUser })?.participantStatus == .declined { return false }
            return true
        }.map { Busy(id: ($0.eventIdentifier ?? UUID().uuidString) + "\($0.startDate.timeIntervalSince1970)",
                     title: $0.title ?? "", start: $0.startDate, end: $0.endDate, google: Model.isGoogle($0.calendar)) }
    }

    // 配置
    func addZone() {
        guard zones.count < MAX_ZONES else { return }
        let used = Set(zones.map(\.tz))
        let c = CITIES.first { !used.contains($0.tz) } ?? CITIES.last!
        cfg.zones.append(ZoneCfg(c))
    }
    func removeZone(_ id: UUID) { guard zones.count > MIN_ZONES else { return }; cfg.zones.removeAll { $0.id == id } }
    func moveZone(_ id: UUID, by d: Int) {
        guard let i = zones.firstIndex(where: { $0.id == id }), zones.indices.contains(i + d) else { return }
        cfg.zones.swapAt(i, i + d)
    }
    func setZone(_ id: UUID, label: String? = nil, city: String? = nil, tz: String? = nil) {
        guard let i = zones.firstIndex(where: { $0.id == id }) else { return }
        if let label { cfg.zones[i].label = label }
        if let city { cfg.zones[i].city = city }
        if let tz { cfg.zones[i].tz = tz }
    }

    // 交互
    func activate() { sleepWork?.cancel(); if !active { active = true } }
    func scheduleSleep(_ s: Double = 1.4) {
        sleepWork?.cancel()
        let w = DispatchWorkItem { [weak self] in guard let self, self.draft == nil else { return }; self.active = false }
        sleepWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
    }
    func tap(y: CGFloat) {
        activate()
        let slot = max(0, min(rows * 2 - 1, Int(floor(y / (rowH / 2)))))
        var s = start.addingTimeInterval(Double(slot) * 1800)
        let q: Double = 900
        let minS = Date(timeIntervalSince1970: ceil(Date().timeIntervalSince1970 / q) * q)
        if s < minS { s = minS }
        error = nil
        draft = Draft(start: s, google: draft?.google ?? (googleCal != nil))
        makeKey()
    }
    func cancel() { draft = nil; error = nil }
    func commit() {
        guard let d = draft else { return }
        guard access else { error = "未获得日历权限"; return }
        guard let cal = (d.google ? googleCal : appleCal) ?? store.defaultCalendarForNewEvents else { error = "没有可写入的日历"; return }
        let ev = EKEvent(eventStore: store)
        ev.title = d.title.trimmingCharacters(in: .whitespaces).isEmpty ? "新日程" : d.title
        ev.startDate = d.start; ev.endDate = d.end; ev.calendar = cal
        do { try store.save(ev, span: .thisEvent, commit: true); draft = nil; reload(); scheduleSleep() }
        catch { self.error = "创建失败：\(error.localizedDescription)" }
    }
}

// MARK: - AppKit 小零件

final class TrackNSView: NSView {
    var onEnter: () -> Void = {}; var onMove: (CGPoint) -> Void = { _ in }; var onExit: () -> Void = {}
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { onEnter(); onMove(convert(e.locationInWindow, from: nil)) }
    override func mouseMoved(with e: NSEvent) { onMove(convert(e.locationInWindow, from: nil)) }
    override func mouseExited(with e: NSEvent) { onExit() }
}
struct Tracker: NSViewRepresentable {
    var enter: () -> Void = {}; var move: (CGPoint) -> Void = { _ in }; var exit: () -> Void = {}
    func makeNSView(context: Context) -> TrackNSView { let v = TrackNSView(); updateNSView(v, context: context); return v }
    func updateNSView(_ v: TrackNSView, context: Context) { v.onEnter = enter; v.onMove = move; v.onExit = exit }
}
final class DragNSView: NSView {
    override func mouseDown(with e: NSEvent) { window?.performDrag(with: e) }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}
/// 底部拖动条：上下拖改变组件高度（顶边不动）
final class ResizeNSView: NSView {
    var onResize: (CGFloat) -> Void = { _ in }
    var onEnd: () -> Void = {}
    private var startH: CGFloat = 0, startY: CGFloat = 0
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func cursorUpdate(with e: NSEvent) { NSCursor.resizeUpDown.set() }
    override func mouseEntered(with e: NSEvent) { NSCursor.resizeUpDown.set() }
    override func mouseExited(with e: NSEvent) { NSCursor.arrow.set() }
    override func mouseDown(with e: NSEvent) { startH = window?.frame.height ?? 0; startY = NSEvent.mouseLocation.y }
    override func mouseDragged(with e: NSEvent) { onResize(startH + (startY - NSEvent.mouseLocation.y)) }
    override func mouseUp(with e: NSEvent) { onEnd() }
}
struct ResizeArea: NSViewRepresentable {
    var resize: (CGFloat) -> Void; var end: () -> Void
    func makeNSView(context: Context) -> ResizeNSView { let v = ResizeNSView(); updateNSView(v, context: context); return v }
    func updateNSView(_ v: ResizeNSView, context: Context) { v.onResize = resize; v.onEnd = end }
}

struct DragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragNSView { DragNSView() }
    func updateNSView(_ v: DragNSView, context: Context) {}
}
struct Blur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView(); v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active; return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

// MARK: - 小组件视图

let gBlue = Color(red: 0.50, green: 0.70, blue: 1.0)
let aRed = Color(red: 1.0, green: 0.48, blue: 0.43)
let nightFill = Color(red: 4 / 255, green: 30 / 255, blue: 70 / 255).opacity(0.34)

struct Cell: View {
    let text: String; let chip: (String, String)?; let day: Bool; let s: Bool; let e: Bool; let bold: Bool; let h: CGFloat; let size: CGFloat; var compact = false
    var bg = true; var fg = true   // 分层画：底色 → 占用斜线 → 文字
    var body: some View {
        ZStack {
            if bg { UnevenRoundedRectangle(topLeadingRadius: s ? 10 : 0, bottomLeadingRadius: e ? 10 : 0,
                                   bottomTrailingRadius: e ? 10 : 0, topTrailingRadius: s ? 10 : 0)
                .fill(day ? Color.white.opacity(0.27) : nightFill)
                .padding(.top, s ? 3 : 0).padding(.bottom, e ? 3 : 1) }
            if fg { Text(text)
                .font(.system(size: size, weight: bold ? .heavy : .medium).monospacedDigit())
                .foregroundStyle(Color.white.opacity(day || bold ? 1 : 0.85))
                .padding(.trailing, chip != nil ? (compact ? 24 : 30) : 0) }
            if fg, let chip {
                HStack {
                    Spacer()
                    VStack(spacing: -1) {
                        Text(chip.0).font(.system(size: compact ? 7.5 : 9, weight: .bold))
                        Text(chip.1).font(.system(size: compact ? 7.5 : 9, weight: .semibold).monospacedDigit())
                    }
                    .padding(.horizontal, compact ? 2.5 : 4).padding(.vertical, 1)
                    .background(Color.white.opacity(0.24), in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .padding(.trailing, compact ? 3 : 4)
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: h)
    }
}

/// 占用时段的斜线阴影
struct Hatch: View {
    let c: Color
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            var x: CGFloat = -size.height
            while x < size.width { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x + size.height, y: size.height)); x += 6 }
            ctx.stroke(p, with: .color(c.opacity(0.7)), lineWidth: 1.4)
        }
    }
}

struct Seg<T: Hashable>: View {
    let items: [(T, String)]; @Binding var sel: T; var tint: (T) -> Color = { _ in Color.white.opacity(0.24) }
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { v, l in
                Text(l).font(.system(size: 11)).padding(.horizontal, 6).padding(.vertical, 3)
                    .background(sel == v ? tint(v) : .clear, in: RoundedRectangle(cornerRadius: 5))
                    .opacity(sel == v ? 1 : 0.75)
                    .contentShape(Rectangle()).onTapGesture { sel = v }
            }
        }
        .padding(2).background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
    }
}

struct Composer: View {
    @ObservedObject var m: Model
    @FocusState private var focus: Bool
    var body: some View {
        if let d = m.draft {
            let clash = m.busy.first { $0.start < d.end && $0.end > d.start }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    ForEach(m.zones) { z in
                        let a = parts(d.start, z.tz), b = parts(d.end, z.tz)
                        VStack(spacing: 1) {
                            Text("\(z.label) \(a.wd) \(a.md)").font(.system(size: 9.5, weight: .bold)).opacity(0.7).lineLimit(1)
                            Text("\(two(a.h)):\(two(a.m))–\(two(b.h)):\(two(b.m))").font(.system(size: m.zones.count > 4 ? 10.5 : 12, weight: .semibold).monospacedDigit()).lineLimit(1)
                        }.frame(maxWidth: .infinity)
                    }
                }
                TextField("新日程", text: Binding(get: { m.draft?.title ?? "" }, set: { m.draft?.title = $0 }))
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(focus ? 0.55 : 0.2)))
                    .focused($focus)
                    .onSubmit { m.commit() }
                HStack {
                    Seg(items: [(30, "30分"), (60, "1小时"), (90, "1.5小时"), (120, "2小时")],
                        sel: Binding(get: { m.draft?.minutes ?? 60 }, set: { m.draft?.minutes = $0 }))
                    Spacer(minLength: 4)
                    Seg(items: [(true, "Google"), (false, "日历")],
                        sel: Binding(get: { m.draft?.google ?? true }, set: { m.draft?.google = $0 }),
                        tint: { $0 ? gBlue.opacity(0.6) : aRed.opacity(0.6) })
                }
                if let e = m.error { Text(e).font(.system(size: 10.5)).foregroundStyle(Color(red: 1, green: 0.83, blue: 0.47)) }
                else if let c = clash { Text("与「\(c.title)」重叠").font(.system(size: 10.5)).foregroundStyle(Color(red: 1, green: 0.83, blue: 0.47)) }
                HStack(spacing: 6) {
                    Spacer()
                    Text("取消").font(.system(size: 12)).padding(.horizontal, 11).padding(.vertical, 4)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle()).onTapGesture { m.cancel() }
                    Text("创建").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(red: 0.04, green: 0.16, blue: 0.33))
                        .padding(.horizontal, 11).padding(.vertical, 4)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle()).onTapGesture { m.commit() }
                }
            }
            .foregroundStyle(.white)
            .padding(10)
            .background(Color(red: 10 / 255, green: 30 / 255, blue: 62 / 255), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.2)))
            .contentShape(Rectangle()).onTapGesture {}
            .onExitCommand { m.cancel() }
            .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focus = true } }
        }
    }
}

struct WidgetView: View {
    @ObservedObject var m: Model

    func gridLayer(grid: [[Parts]], nowP: [Parts], n: Int, bg: Bool, fg: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<m.rows, id: \.self) { i in
                HStack(spacing: 4) {
                    ForEach(0..<n, id: \.self) { k in
                        let p = grid[i][k]
                        let s = i == 0 || p.day != grid[i - 1][k].day
                        let e = i == m.rows - 1 || p.day != grid[i + 1][k].day
                        Cell(text: i == 0 ? "\(two(nowP[k].h)):\(two(nowP[k].m))" : "\(two(p.h)):\(two(p.m))",
                             chip: s ? (p.wd, p.md) : nil, day: m.isDay(p.h), s: s, e: e, bold: i == 0,
                             h: m.rowH, size: m.fontSize, compact: n >= 4, bg: bg, fg: fg)
                    }
                }
                .id(bg ? i : -1 - i)
            }
        }
    }

    var body: some View {
        let start = m.start
        let zs = m.zones
        let n = zs.count
        let grid: [[Parts]] = (0..<m.rows).map { i in zs.map { parts(start.addingTimeInterval(Double(i) * 3600), $0.tz) } }
        let nowP = zs.map { parts(m.now, $0.tz) }
        let total = CGFloat(m.rows) * m.rowH
        let endT = start.addingTimeInterval(Double(m.rows) * 3600)

        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(zs) { z in
                    Text(z.label).font(.system(size: 13, weight: .heavy)).tracking(0.6)
                        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
                }
            }
            .foregroundStyle(.white)
            .padding(.top, 4).padding(.bottom, 6)
            .background(DragArea())

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    ZStack(alignment: .topLeading) {
                        Tracker(move: { p in m.hoverY = p.y }, exit: { m.hoverY = nil })
                            .frame(height: total)

                        gridLayer(grid: grid, nowP: nowP, n: n, bg: true, fg: false)
                            .contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { loc in m.tap(y: loc.y) }

                        // 已占用：淡淡一层
                        ForEach(m.busy.filter { $0.end > start && $0.start < endT }) { b in
                            let t = m.y(max(b.start, start)), bt = m.y(min(b.end, endT))
                            let c = b.google ? gBlue : aRed
                            RoundedRectangle(cornerRadius: 4).fill(c.opacity(0.16))
                                .overlay(Hatch(c: c))
                                .overlay(alignment: .leading) { Rectangle().fill(c).frame(width: 3) }
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(c.opacity(0.75), lineWidth: 1))
                                .frame(height: max(bt - t - 2, 4)).offset(y: t + 1)
                                .allowsHitTesting(false)
                        }
                        gridLayer(grid: grid, nowP: nowP, n: n, bg: false, fg: true).allowsHitTesting(false)
                        // 悬停半小时格 + 占用标题
                        if m.active, m.draft == nil, let hy = m.hoverY {
                            let slot = floor(hy / (m.rowH / 2))
                            RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.16))
                                .frame(height: m.rowH / 2).offset(y: slot * m.rowH / 2)
                                .allowsHitTesting(false)
                            let t = start.addingTimeInterval(Double(hy / m.rowH) * 3600)
                            if let hit = m.busy.first(where: { $0.start <= t && t < $0.end }) {
                                HStack { Spacer()
                                    Text("\(hit.title)  \(hm(hit.start))–\(hm(hit.end))")
                                        .font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color(red: 8 / 255, green: 28 / 255, blue: 60 / 255).opacity(0.92), in: RoundedRectangle(cornerRadius: 6))
                                        .padding(.trailing, 4)
                                }
                                .foregroundStyle(.white)
                                .offset(y: max(m.y(hit.start), 0) + 2).allowsHitTesting(false)
                            }
                        }
                        // 草稿 + 新建卡片
                        if let d = m.draft {
                            let t = m.y(d.start), bt = m.y(d.end)
                            RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.16))
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                                .frame(height: bt - t - 2).offset(y: t + 1).allowsHitTesting(false)
                            let ch: CGFloat = 150
                            let top = bt + 6 + ch > total ? t - ch - 6 : bt + 6
                            Composer(m: m).offset(y: top).id("cmp")
                                .onAppear { withAnimation { proxy.scrollTo("cmp") } }
                        }
                    }
                    .frame(height: total, alignment: .top)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 12)
        .frame(width: Model.width(n), height: m.height, alignment: .top)
        .overlay(alignment: .bottom) {
            ZStack {
                Capsule().fill(Color.white.opacity(m.active ? 0.5 : 0.25)).frame(width: 36, height: 4)
                ResizeArea(resize: { m.resizeTo($0) }, end: { m.resizeEnd() })
            }
            .frame(width: 120, height: 12)
        }
        .background(
            ZStack {
                Blur()
                Color(red: 14 / 255, green: 52 / 255, blue: 104 / 255).opacity(m.active ? 0.55 : 0.25)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.28), lineWidth: 1))
        .background(Tracker(enter: { m.activate() }, exit: { m.hoverY = nil; m.scheduleSleep() }))
        .contextMenu { Button("设置…") { m.openSettings() } }
        .animation(.easeOut(duration: 0.25), value: m.active)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - 设置

struct PickItem: Hashable { let code: String; let name: String; let tz: String }

struct TZPicker: View {
    var pick: (PickItem) -> Void
    @State private var q = ""
    var results: [PickItem] {
        let ql = q.lowercased().trimmingCharacters(in: .whitespaces)
        let localTZ = TimeZone.current.identifier
        let localCity = localTZ.split(separator: "/").last.map { String($0).replacingOccurrences(of: "_", with: " ") } ?? localTZ
        var out = [PickItem(code: String(localCity.prefix(3)).uppercased(), name: "本机 · \(localCity)", tz: localTZ)]
        out += CITIES.map { PickItem(code: $0.code, name: $0.name, tz: $0.tz) }
        if !ql.isEmpty {
            out = out.filter { $0.name.lowercased().contains(ql) || $0.code.lowercased().contains(ql) || $0.tz.lowercased().contains(ql) }
            let known = Set(CITIES.map(\.tz))
            out += TimeZone.knownTimeZoneIdentifiers
                .filter { $0.lowercased().replacingOccurrences(of: "_", with: " ").contains(ql) && !known.contains($0) }
                .prefix(40)
                .map { id in
                    let city = id.split(separator: "/").last.map { String($0).replacingOccurrences(of: "_", with: " ") } ?? id
                    return PickItem(code: city, name: id.replacingOccurrences(of: "_", with: " "), tz: id)
                }
        }
        return out
    }
    var body: some View {
        VStack(spacing: 8) {
            TextField("搜索城市或时区，如 Singapore、Europe/…", text: $q).textFieldStyle(.roundedBorder)
            List(results, id: \.self) { r in
                Button { pick(r) } label: {
                    HStack {
                        Text(r.name).lineLimit(1)
                        Spacer()
                        Text(utcOffset(r.tz)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(height: 300)
        }
        .padding(10).frame(width: 340)
    }
}

struct ZoneRow: View {
    @ObservedObject var m: Model
    let z: ZoneCfg
    let index: Int
    @State private var picking = false
    var body: some View {
        HStack(spacing: 8) {
            VStack(spacing: 0) {
                Button { m.moveZone(z.id, by: -1) } label: { Image(systemName: "chevron.up").font(.system(size: 9, weight: .bold)) }
                    .disabled(index == 0)
                Button { m.moveZone(z.id, by: 1) } label: { Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
                    .disabled(index == m.zones.count - 1)
            }
            .buttonStyle(.borderless)
            TextField("标签", text: Binding(get: { z.label }, set: { m.setZone(z.id, label: $0) }))
                .textFieldStyle(.roundedBorder).frame(width: 90)
            Button { picking = true } label: {
                HStack {
                    Text(z.city).lineLimit(1)
                    Spacer()
                    Text(utcOffset(z.tz)).foregroundStyle(.secondary).monospacedDigit()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .popover(isPresented: $picking, arrowEdge: .trailing) {
                TZPicker { r in m.setZone(z.id, label: r.code, city: r.name, tz: r.tz); picking = false }
            }
            Button { m.removeZone(z.id) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
                .buttonStyle(.borderless)
                .disabled(m.zones.count <= MIN_ZONES)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("时区").font(.headline)
            Text("左边是表头上显示的名字，可以随便改；右边选城市或时区。").font(.caption).foregroundStyle(.secondary)
            VStack(spacing: 6) {
                ForEach(Array(m.zones.enumerated()), id: \.element.id) { i, z in ZoneRow(m: m, z: z, index: i) }
            }
            Button { m.addZone() } label: { Label("添加时区", systemImage: "plus") }
                .disabled(m.zones.count >= MAX_ZONES)
            Divider()
            HStack {
                Text("显示")
                Picker("", selection: Binding(get: { m.cfg.hours }, set: { m.cfg.hours = $0 })) {
                    ForEach([24, 36, 48, 72], id: \.self) { Text("\($0) 小时").tag($0) }
                }.labelsHidden().frame(width: 110)
            }
            HStack {
                Text("白天时段（浅色）")
                Picker("", selection: Binding(get: { m.cfg.dayStart }, set: { m.cfg.dayStart = $0 })) {
                    ForEach(4...12, id: \.self) { Text("\($0):00").tag($0) }
                }.labelsHidden().frame(width: 80)
                Text("–")
                Picker("", selection: Binding(get: { m.cfg.dayEnd }, set: { m.cfg.dayEnd = $0 })) {
                    ForEach(15...24, id: \.self) { Text("\($0):00").tag($0) }
                }.labelsHidden().frame(width: 80)
            }
            HStack {
                Button("恢复默认") { m.cfg = Config() }
                Spacer()
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

// MARK: - 窗口 & 菜单栏

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}
final class Host<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let m = Model()
    var panel: Panel!
    var settings: NSWindow?
    var status: NSStatusItem!
    var bag = Set<AnyCancellable>()
    var height: CGFloat = 700
    let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    var pinned: Bool { get { UserDefaults.standard.bool(forKey: "pinned") } set { UserDefaults.standard.set(newValue, forKey: "pinned") } }

    func applicationDidFinishLaunching(_ n: Notification) {
        let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        height = min(vf.height - 24, 780)
        let savedH = UserDefaults.standard.double(forKey: "height")
        if savedH >= 120 { height = min(savedH, vf.height - 24) }
        m.height = height
        let w = Model.width(m.zones.count)
        var origin = NSPoint(x: vf.minX + 14, y: vf.maxY - height - 12)
        if let s = UserDefaults.standard.string(forKey: "origin") { let p = NSPointFromString(s); if p != .zero { origin = p } }

        panel = Panel(contentRect: NSRect(origin: origin, size: NSSize(width: w, height: height)),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.level = pinned ? .floating : desktopLevel
        panel.contentView = Host(rootView: WidgetView(m: m))
        panel.delegate = self
        panel.alphaValue = 0.6
        panel.orderFrontRegardless()

        m.makeKey = { [weak self] in self?.panel.makeKey() }
        m.openSettings = { [weak self] in self?.openSettings() }
        m.resizeTo = { [weak self] h in
            guard let self else { return }
            let vf = panel.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
            let f = panel.frame
            let nh = max(150, min(h, f.maxY - vf.minY))
            m.height = nh
            panel.setFrame(NSRect(x: f.minX, y: f.maxY - nh, width: f.width, height: nh), display: true)
        }
        m.resizeEnd = { [weak self] in
            guard let self else { return }
            UserDefaults.standard.set(Double(m.height), forKey: "height")
            UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: "origin")
        }
        m.$active.removeDuplicates().sink { [weak self] on in
            NSAnimationContext.runAnimationGroup { c in c.duration = 0.35; self?.panel.animator().alphaValue = on ? 1 : 0.6 }
        }.store(in: &bag)
        // 时区数量变化 → 调整宽度，左上角不动
        m.$cfg.map(\.zones.count).removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] n in
            guard let self else { return }
            let f = panel.frame
            panel.setFrame(NSRect(x: f.minX, y: f.minY, width: Model.width(n), height: f.height), display: true, animate: true)
        }.store(in: &bag)

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "globe", accessibilityDescription: "DeskZones")
        buildMenu()

        // 调试：DESKZONES_SNAPSHOT=/path.png 把窗口内容存成图片（可加 DESKZONES_SNAP_TAP=行号 演示新建）
        let env = ProcessInfo.processInfo.environment
        if let path = env["DESKZONES_SNAPSHOT"] {
            m.active = true
            if let codes = env["DESKZONES_SNAP_ZONES"] {   // 如 "BEI,SIN,LON,SFO,NYC"，只用于截图，不保存
                let zs = codes.split(separator: ",").compactMap { c in CITIES.first { $0.code == c }.map(ZoneCfg.init) }
                if zs.count >= MIN_ZONES { m.cfg.zones = zs }
            }
            if let hs = env["DESKZONES_SNAP_HEIGHT"], let hv = Double(hs) { m.resizeTo(CGFloat(hv)) }
            if env["DESKZONES_SNAP_DEMO"] != nil {
                let b = m.start
                m.busy = [(1.0, 1.5, "Stand-up", true), (2.5, 4, "设计评审", true), (5, 6, "健身", false), (8, 9, "对齐", true), (8.5, 9.5, "接孩子", false)]
                    .map { Busy(id: $0.2, title: $0.2, start: b.addingTimeInterval($0.0 * 3600), end: b.addingTimeInterval($0.1 * 3600), google: $0.3) }
            }
            if let r = env["DESKZONES_SNAP_TAP"], let row = Double(r) { m.tap(y: CGFloat(row) * m.rowH + 2) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [self] in
                let v = panel.contentView!
                if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                if env["DESKZONES_SNAP_SETTINGS"] != nil {
                    openSettings()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
                        if let sv = settings?.contentView, let rep = sv.bitmapImageRepForCachingDisplay(in: sv.bounds) {
                            sv.cacheDisplay(in: sv.bounds, to: rep)
                            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-settings.png")))
                        }
                        NSApp.terminate(nil)
                    }
                } else { NSApp.terminate(nil) }
            }
        }
    }

    func windowDidResignKey(_ n: Notification) {
        guard (n.object as? NSWindow) === panel else { return }
        if m.draft != nil { m.cancel() }
        m.scheduleSleep(0.3)
    }
    func windowDidMove(_ n: Notification) {
        guard (n.object as? NSWindow) === panel else { return }
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: "origin")
    }

    func openSettings() {
        if settings == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 420),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "DeskZones 设置"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(m: m))
            w.center()
            settings = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    func buildMenu() {
        let menu = NSMenu()
        let set = NSMenuItem(title: "设置…", action: #selector(openSettingsAction), keyEquivalent: ","); set.target = self; menu.addItem(set)
        menu.addItem(.separator())
        let pin = NSMenuItem(title: "始终在最上层", action: #selector(togglePin), keyEquivalent: "")
        pin.state = pinned ? .on : .off; pin.target = self; menu.addItem(pin)
        let login = NSMenuItem(title: "开机自动启动", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off; login.target = self; menu.addItem(login)
        let reset = NSMenuItem(title: "放回左上角", action: #selector(resetPos), keyEquivalent: ""); reset.target = self; menu.addItem(reset)
        let cal = NSMenuItem(title: "日历权限…", action: #selector(openPrivacy), keyEquivalent: ""); cal.target = self; menu.addItem(cal)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 DeskZones", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        status.menu = menu
    }
    @objc func openSettingsAction() { openSettings() }
    @objc func togglePin() { pinned.toggle(); panel.level = pinned ? .floating : desktopLevel; buildMenu() }
    @objc func toggleLogin() {
        do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } }
        catch { NSSound.beep() }
        buildMenu()
    }
    @objc func resetPos() {
        let vf = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrameOrigin(NSPoint(x: vf.minX + 14, y: vf.maxY - panel.frame.height - 12))
    }
    @objc func openPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
