import AppKit
import SwiftUI
import EventKit
import Combine
import ServiceManagement

// MARK: - 时区

struct Zone { let code: String; let tz: TimeZone }
let ZONES = [
    Zone(code: "BEI", tz: TimeZone(identifier: "Asia/Shanghai")!),
    Zone(code: "SFO", tz: TimeZone(identifier: "America/Los_Angeles")!),
    Zone(code: "NYC", tz: TimeZone(identifier: "America/New_York")!),
]
var calCache: [String: Calendar] = [:]
var wdCache: [String: DateFormatter] = [:]
struct Parts { let h: Int; let m: Int; let day: Int; let wd: String; let md: String }
func parts(_ d: Date, _ z: Zone) -> Parts {
    let cal = calCache[z.code] ?? { var c = Calendar(identifier: .gregorian); c.timeZone = z.tz; calCache[z.code] = c; return c }()
    let f = wdCache[z.code] ?? { let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.timeZone = z.tz; f.dateFormat = "EEE"; wdCache[z.code] = f; return f }()
    let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: d)
    return Parts(h: c.hour!, m: c.minute!, day: c.year! * 10000 + c.month! * 100 + c.day!, wd: f.string(from: d), md: "\(c.month!)/\(c.day!)")
}
func two(_ n: Int) -> String { String(format: "%02d", n) }
func hm(_ d: Date) -> String { let c = Calendar.current.dateComponents([.hour, .minute], from: d); return two(c.hour!) + ":" + two(c.minute!) }
let isDay: (Int) -> Bool = { $0 >= 7 && $0 < 19 }

// MARK: - 数据

struct Busy: Identifiable { let id: String; let title: String; let start: Date; let end: Date; let google: Bool }
struct Draft { var start: Date; var minutes: Int = 60; var title = ""; var google = true
    var end: Date { start.addingTimeInterval(Double(minutes) * 60) } }

final class Model: ObservableObject {
    @Published var now = Date()
    @Published var active = false
    @Published var busy: [Busy] = []
    @Published var draft: Draft?
    @Published var hoverY: CGFloat?
    @Published var access = false
    @Published var error: String?
    let rows = 36
    let rowH: CGFloat = 27
    let store = EKEventStore()
    var googleCal: EKCalendar?
    var appleCal: EKCalendar?
    var makeKey: () -> Void = {}
    private var sleepWork: DispatchWorkItem?
    private var lastHour = -1

    var start: Date { Calendar.current.dateInterval(of: .hour, for: now)!.start }
    func y(_ d: Date) -> CGFloat { CGFloat(d.timeIntervalSince(start) / 3600) * rowH }

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.pickCalendars(); self?.reload()
        }
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
        requestAccess()
    }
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

// MARK: - 视图

let gBlue = Color(red: 0.50, green: 0.70, blue: 1.0)
let aRed = Color(red: 1.0, green: 0.48, blue: 0.43)
let nightFill = Color(red: 4 / 255, green: 30 / 255, blue: 70 / 255).opacity(0.34)

struct Cell: View {
    let text: String; let chip: (String, String)?; let day: Bool; let s: Bool; let e: Bool; let bold: Bool; let h: CGFloat
    var body: some View {
        ZStack {
            UnevenRoundedRectangle(topLeadingRadius: s ? 10 : 0, bottomLeadingRadius: e ? 10 : 0,
                                   bottomTrailingRadius: e ? 10 : 0, topTrailingRadius: s ? 10 : 0)
                .fill(day ? Color.white.opacity(0.27) : nightFill)
                .padding(.top, s ? 3 : 0).padding(.bottom, e ? 3 : 1)
            Text(text)
                .font(.system(size: 15, weight: bold ? .heavy : .medium).monospacedDigit())
                .foregroundStyle(Color.white.opacity(day || bold ? 1 : 0.85))
                .padding(.trailing, chip != nil ? 30 : 0)
            if let chip {
                HStack {
                    Spacer()
                    VStack(spacing: -1) {
                        Text(chip.0).font(.system(size: 9, weight: .bold))
                        Text(chip.1).font(.system(size: 9, weight: .semibold).monospacedDigit())
                    }
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Color.white.opacity(0.24), in: RoundedRectangle(cornerRadius: 5))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .padding(.trailing, 4)
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: h)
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
                    ForEach(ZONES, id: \.code) { z in
                        let a = parts(d.start, z), b = parts(d.end, z)
                        VStack(spacing: 1) {
                            Text("\(z.code) \(a.wd) \(a.md)").font(.system(size: 10, weight: .bold)).opacity(0.7)
                            Text("\(two(a.h)):\(two(a.m))–\(two(b.h)):\(two(b.m))").font(.system(size: 12, weight: .semibold).monospacedDigit())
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
    let height: CGFloat

    var body: some View {
        let start = m.start
        let grid: [[Parts]] = (0..<m.rows).map { i in ZONES.map { parts(start.addingTimeInterval(Double(i) * 3600), $0) } }
        let nowP = ZONES.map { parts(m.now, $0) }
        let total = CGFloat(m.rows) * m.rowH
        let endT = start.addingTimeInterval(Double(m.rows) * 3600)

        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(ZONES, id: \.code) { z in
                    Text(z.code).font(.system(size: 13, weight: .heavy)).tracking(0.8).frame(maxWidth: .infinity)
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

                        VStack(spacing: 0) {
                            ForEach(0..<m.rows, id: \.self) { i in
                                HStack(spacing: 4) {
                                    ForEach(0..<3, id: \.self) { k in
                                        let p = grid[i][k]
                                        let s = i == 0 || p.day != grid[i - 1][k].day
                                        let e = i == m.rows - 1 || p.day != grid[i + 1][k].day
                                        Cell(text: i == 0 ? "\(two(nowP[k].h)):\(two(nowP[k].m))" : "\(two(p.h)):00",
                                             chip: s ? (p.wd, p.md) : nil, day: isDay(p.h), s: s, e: e, bold: i == 0, h: m.rowH)
                                    }
                                }
                                .id(i)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .local) { loc in m.tap(y: loc.y) }

                        // 已占用：淡淡一层
                        ForEach(m.busy.filter { $0.end > start && $0.start < endT }) { b in
                            let t = m.y(max(b.start, start)), bt = m.y(min(b.end, endT))
                            let c = b.google ? gBlue : aRed
                            RoundedRectangle(cornerRadius: 3).fill(c.opacity(0.24))
                                .overlay(alignment: .leading) { Rectangle().fill(c).frame(width: 3) }
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                                .frame(height: max(bt - t - 2, 4)).offset(y: t + 1)
                                .allowsHitTesting(false)
                        }
                        // 悬停半小时格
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
        .padding(8)
        .frame(width: 330, height: height, alignment: .top)
        .background(
            ZStack {
                Blur()
                Color(red: 14 / 255, green: 52 / 255, blue: 104 / 255).opacity(m.active ? 0.55 : 0.25)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.28), lineWidth: 1))
        .background(Tracker(enter: { m.activate() }, exit: { m.hoverY = nil; m.scheduleSleep() }))
        .animation(.easeOut(duration: 0.25), value: m.active)
        .environment(\.colorScheme, .dark)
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
    var status: NSStatusItem!
    var bag = Set<AnyCancellable>()
    let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    var pinned: Bool { get { UserDefaults.standard.bool(forKey: "pinned") } set { UserDefaults.standard.set(newValue, forKey: "pinned") } }

    func applicationDidFinishLaunching(_ n: Notification) {
        let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let h = min(vf.height - 24, 780)
        let w: CGFloat = 330
        var origin = NSPoint(x: vf.minX + 14, y: vf.maxY - h - 12)
        if let s = UserDefaults.standard.string(forKey: "origin") { let p = NSPointFromString(s); if p != .zero { origin = p } }

        panel = Panel(contentRect: NSRect(origin: origin, size: NSSize(width: w, height: h)),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.level = pinned ? .floating : desktopLevel
        panel.contentView = Host(rootView: WidgetView(m: m, height: h))
        panel.delegate = self
        panel.alphaValue = 0.6
        panel.orderFrontRegardless()

        m.makeKey = { [weak self] in self?.panel.makeKey() }
        m.$active.removeDuplicates().sink { [weak self] on in
            NSAnimationContext.runAnimationGroup { c in c.duration = 0.35; self?.panel.animator().alphaValue = on ? 1 : 0.6 }
        }.store(in: &bag)

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "globe.asia.australia", accessibilityDescription: "三地时刻")
        buildMenu()

        // 调试：TRITIME_SNAPSHOT=/path.png 把窗口内容存成图片（可加 TRITIME_SNAP_TAP=行号 演示新建）
        if let path = ProcessInfo.processInfo.environment["TRITIME_SNAPSHOT"] {
            m.active = true
            if let r = ProcessInfo.processInfo.environment["TRITIME_SNAP_TAP"], let row = Double(r) { m.tap(y: CGFloat(row) * m.rowH + 2) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [self] in
                let v = panel.contentView!
                if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                print("access=\(m.access) busy=\(m.busy.count) google=\(m.googleCal?.title ?? "-") apple=\(m.appleCal?.title ?? "-")")
                NSApp.terminate(nil)
            }
        }
    }

    func windowDidResignKey(_ n: Notification) {
        if m.draft != nil { m.cancel() }
        m.scheduleSleep(0.3)
    }
    func windowDidMove(_ n: Notification) {
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: "origin")
    }

    func buildMenu() {
        let menu = NSMenu()
        let pin = NSMenuItem(title: "始终在最上层", action: #selector(togglePin), keyEquivalent: "")
        pin.state = pinned ? .on : .off; pin.target = self; menu.addItem(pin)
        let login = NSMenuItem(title: "开机自动启动", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off; login.target = self; menu.addItem(login)
        let reset = NSMenuItem(title: "放回左上角", action: #selector(resetPos), keyEquivalent: ""); reset.target = self; menu.addItem(reset)
        let cal = NSMenuItem(title: "日历权限设置…", action: #selector(openPrivacy), keyEquivalent: ""); cal.target = self; menu.addItem(cal)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        status.menu = menu
    }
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
