import SwiftUI
import AppKit
import Observation

// Moyur's tools: History, a focus timer, the theme, Reading Mode, Settings,
// and what's playing. One home for each, never two buttons for one thing.
//
// They join the buttons the tabs already have (the "doors"): a named row
// each at the foot of the column while it has room, or the far end of the
// strip with the tabs across the top. No bar of their own, so they cost the
// page nothing. (A Dock of their own, on any side, went in 1.1: a second
// column of faint icons beside the page, saying what the first one did.)

@MainActor
@Observable
final class DockStore {
    static let shared = DockStore()

    /// Where the tools go: with the tabs, or, for tests laying out the
    /// tabs alone, nowhere. Not kept, and not a setting.
    enum Position: String {
        case tabs, off
    }

    /// The tools there are. Bookmarks, downloads and extensions are the
    /// tabs' own buttons, and go with them.
    enum Tool: String, CaseIterable, Identifiable {
        case history, todo, notes, focus, theme, reader, readAloud, vpn, shortcuts, settings
        var id: String { rawValue }
        /// The tools there are to choose from: the VPN once a
        /// configuration has been brought in (VPN.swift), not before.
        @MainActor static var offered: [Tool] { allCases.filter { $0 != .vpn || VPN.shared.profile != nil } }
        @MainActor var title: String { L.t("tool.\(rawValue)") }
        var symbol: String {
            switch self {
            case .history: return "clock.arrow.circlepath"
            case .todo: return "checklist"
            case .notes: return "note.text"
            case .focus: return "timer"
            case .theme: return "paintpalette"
            case .reader: return "doc.plaintext"
            case .readAloud: return "waveform"
            case .vpn: return "lock.shield"
            case .shortcuts: return "command"
            case .settings: return "gearshape"
            }
        }
    }

    /// The lean-to-loaded dial: five stops, from the page alone to every
    /// tool with its name. A stop sets the tools, their place, the
    /// bookmarks bar and the fold at once; each can still be changed after.
    enum Stop: String, CaseIterable, Identifiable {
        case page, calm, balanced, power, everything
        var id: String { rawValue }
        @MainActor var title: String { L.t("stop.\(rawValue)") }
    }

    /// Where the tools went before 1.1, read once and let go.
    nonisolated static let positionKey = "moyur.tools.place"
    nonisolated static let toolsKey = "moyur.tools"
    nonisolated static let gesturesKey = "moyur.gestures"
    nonisolated static let languageKey = "moyur.language"
    nonisolated static let stopKey = "moyur.stop"
    /// Moyur 1.4: the tools beside the tabs as one Tools button, a menu of
    /// them all, so the row keeps to bookmarks, downloads and that one.
    nonisolated static let menuKey = "moyur.tools.menu"
    nonisolated static let quietKey = "moyur.focus.quiet"
    nonisolated static let breaksKey = "moyur.breaks"
    nonisolated static let focusLengthKey = "moyur.focus.minutes"
    nonisolated static let greetingKey = "moyur.greeting"
    /// How long a focus session can last.
    static let focusLengths = [15, 25, 45, 60, 90]
    /// Sites a focus session keeps quiet unless the list is changed.
    static let quietByDefault = ["youtube.com", "x.com", "twitter.com", "instagram.com",
                                 "facebook.com", "reddit.com", "netflix.com"]

    private(set) var position: Position = .tabs
    private(set) var tools: Set<Tool>
    /// When the running focus session ends; nil when none is running.
    private(set) var focusEnds: Date?
    /// How long the running session was set to last, for its ring.
    private(set) var focusTotal: TimeInterval = 25 * 60
    /// How long the next focus session lasts, in minutes.
    private(set) var focusLength: Int
    /// Swipes and the window's edge: off unless turned on, since everything
    /// they do has a button (Gestures).
    private(set) var gestures: Bool
    /// The language of Moyur's own words (MoyurText.swift).
    private(set) var language: String
    /// The dial's last stop; nil before it is first turned.
    private(set) var stop: Stop?
    /// The tools in one Tools menu instead of a button each. On unless
    /// turned off (Settings › Tools › Buttons beside the tabs).
    private(set) var inMenu: Bool
    /// Sites a running focus session doesn't open.
    private(set) var quietSites: [String]
    /// A word after an hour of steady use.
    private(set) var breaks: Bool
    /// Good morning and the time over a new tab's field.
    private(set) var greets: Bool

    /// Minutes of use since the last break, counted while Moyur is in front
    /// and someone is at the keys.
    private var usedMinutes = 0
    private var clock: Timer?

    private init() {
        let settings = Store.settings
        if let kept = settings.string(forKey: Self.toolsKey) {
            var list = Set(kept.split(separator: ",").compactMap { Tool(rawValue: String($0)) })
            // The ⌘ door came after some lists were kept: added to them
            // once, and left alone if taken off after.
            if !settings.bool(forKey: "moyur.tools.shortcutsOffered") {
                list.insert(.shortcuts)
                settings.set(Tool.allCases.filter(list.contains).map(\.rawValue).joined(separator: ","), forKey: Self.toolsKey)
                settings.set(true, forKey: "moyur.tools.shortcutsOffered")
            }
            // Todo and Notes came with the name Moyur: offered once the same way.
            if !settings.bool(forKey: "moyur.tools.deskOffered") {
                list.formUnion([.todo, .notes])
                settings.set(Tool.allCases.filter(list.contains).map(\.rawValue).joined(separator: ","), forKey: Self.toolsKey)
                settings.set(true, forKey: "moyur.tools.deskOffered")
            }
            tools = list
        } else {
            tools = [.history, .todo, .notes, .focus, .theme, .shortcuts]
        }
        // Before 1.1 the tools could be hidden, or go in a Dock. Hidden,
        // they stay hidden as tools taken off one by one, which Settings ›
        // Tools can put back; in a Dock, they come in with the tabs.
        if let place = settings.string(forKey: Self.positionKey) {
            if place == "off" {
                tools = []
                settings.set("", forKey: Self.toolsKey)
            }
            settings.removeObject(forKey: Self.positionKey)
            settings.removeObject(forKey: "moyur.dock.labels")
        }
        gestures = settings.bool(forKey: Self.gesturesKey)
        language = settings.string(forKey: Self.languageKey).flatMap { id in L.languages.contains { $0.id == id } ? id : nil } ?? "en"
        stop = Stop(rawValue: settings.string(forKey: Self.stopKey) ?? "")
        inMenu = settings.object(forKey: Self.menuKey) as? Bool ?? true
        quietSites = settings.stringArray(forKey: Self.quietKey) ?? Self.quietByDefault
        breaks = settings.object(forKey: Self.breaksKey) as? Bool ?? true
        greets = settings.object(forKey: Self.greetingKey) as? Bool ?? true
        let length = settings.integer(forKey: Self.focusLengthKey)
        focusLength = Self.focusLengths.contains(length) ? length : 25
        Gestures.on = gestures
        clock = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { DockStore.shared.minutePassed() }
        }
    }

    /// For tests: the tabs laid out with or without the tools.
    func move(to position: Position) {
        self.position = position
    }

    func toggle(_ tool: Tool) {
        if tools.contains(tool) { tools.remove(tool) } else { tools.insert(tool) }
        keepTools()
    }

    /// On among the tools, as when a VPN configuration is brought in.
    func include(_ tool: Tool) {
        guard !tools.contains(tool) else { return }
        tools.insert(tool)
        keepTools()
    }

    private func keepTools() {
        Store.settings.set(Tool.allCases.filter(tools.contains).map(\.rawValue).joined(separator: ","), forKey: Self.toolsKey)
    }

    func allowGestures(_ on: Bool) {
        gestures = on
        Gestures.on = on
        Store.settings.set(on, forKey: Self.gesturesKey)
    }

    func speak(_ language: String) {
        self.language = language
        Store.settings.set(language, forKey: Self.languageKey)
    }

    func setFocusLength(_ minutes: Int) {
        focusLength = minutes
        Store.settings.set(minutes, forKey: Self.focusLengthKey)
    }

    func collect(_ on: Bool) {
        inMenu = on
        Store.settings.set(on, forKey: Self.menuKey)
    }

    func greet(_ on: Bool) {
        greets = on
        Store.settings.set(on, forKey: Self.greetingKey)
    }

    func allowBreaks(_ on: Bool) {
        breaks = on
        if !on { usedMinutes = 0 }
        Store.settings.set(on, forKey: Self.breaksKey)
    }

    /// The dial turned to `stop`, for the window `browser` is.
    func turn(to stop: Stop, in browser: Browser) {
        self.stop = stop
        Store.settings.set(stop.rawValue, forKey: Self.stopKey)
        let prefs = browser.prefs
        let fold = stop == .page
        switch stop {
        case .page, .calm:
            tools = [.history, .focus, .theme, .shortcuts]
        case .balanced:
            tools = [.history, .focus, .theme, .reader, .readAloud, .shortcuts]
        case .power, .everything:
            tools = Set(Tool.allCases)
        }
        position = .tabs
        keepTools()
        let bar = stop == .everything
        if prefs.bookmarksBar != bar { withAnimation(Motion.glide) { prefs.bookmarksBar = bar } }
        if browser.folded != fold { browser.toggleFold() }
    }

    // MARK: Focus

    /// Whether a focus session keeps `host` from opening now.
    func quiets(_ host: String) -> Bool {
        guard focusEnds != nil else { return false }
        let host = host.lowercased()
        return quietSites.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// A site as the quiet list keeps it: its host without "www.".
    static func site(of url: URL?) -> String? {
        guard let host = url?.host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    func isQuiet(_ site: String) -> Bool { quietSites.contains(site) }

    func toggleQuiet(_ site: String) {
        if let at = quietSites.firstIndex(of: site) { quietSites.remove(at: at) } else { quietSites.append(site) }
        Store.settings.set(quietSites, forKey: Self.quietKey)
    }

    /// Once a minute: an hour of steady use earns a word about a break.
    /// Five minutes away from the keys, or with Moyur behind, is a break.
    private func minutePassed() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if NSApp.isActive, idle < 300 {
            usedMinutes += 1
        } else if idle >= 300 {
            usedMinutes = 0
        }
        guard breaks, focusEnds == nil, usedMinutes >= 60 else { return }
        usedMinutes = 0
        Browsers.front?.announce(L.t("break.hour"))
    }

    /// The tools that join the tabs' own buttons, in their order.
    func toolsWithTabs(_ prefs: Preferences) -> [Tool] {
        position == .tabs ? Tool.offered.filter(tools.contains) : []
    }

    /// Starts a session, or stops the one that is running.
    func toggleFocus() {
        UsageReports.note("focus")
        if focusEnds == nil {
            focusTotal = TimeInterval(focusLength * 60)
            focusEnds = Date().addingTimeInterval(focusTotal)
        } else {
            focusEnds = nil
        }
    }

    func finishFocus() {
        guard focusEnds != nil else { return }
        focusEnds = nil
        usedMinutes = 0
        NSSound(named: "Glass")?.play()
        Browsers.front?.announce(L.t("focus.done"))
    }
}

// MARK: - With the tabs

/// Moyur's tools in the tabs' own row of buttons, beside bookmarks and
/// downloads, sized and drawn as those are (Door). And what's playing out of
/// sight, wherever the column's own player row isn't there to show it.
struct MoyurDoors: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    let arrowEdge: Edge
    /// How many doors the row has room for, where it is counted (the
    /// column's foot): past that, the tools fold into one Tools door, as
    /// pinned extensions give way. Nil: room for all.
    var slots: Int?
    /// Hide Tabs first among them; not where it has a place of its own (the
    /// column's foot keeps it at the far end).
    var hide = true
    /// Bookmarks in the Tools menu too, where the row has no room for its
    /// door (SideFoot.tight).
    var bookmarks = false

    init(browser: Browser, arrowEdge: Edge = .bottom, slots: Int? = nil, hide: Bool = true, bookmarks: Bool = false) {
        self.browser = browser
        self.prefs = browser.prefs
        self.arrowEdge = arrowEdge
        self.slots = slots
        self.hide = hide
        self.bookmarks = bookmarks
    }

    var body: some View {
        let tools = DockStore.shared.toolsWithTabs(prefs)
        if hide && HideTabsDoor.shows(prefs) { HideTabsDoor(browser: browser) }
        if bookmarks || Self.folds(browser, slots: slots, hide: hide) {
            ToolsMenuDoor(browser: browser, tools: tools, bookmarks: bookmarks)
        } else {
            ForEach(tools) { tool in
                ToolDoor(browser: browser, tool: tool)
            }
        }
        if Self.showsMedia(browser) {
            NowPlayingDoor(browser: browser, arrowEdge: arrowEdge)
        }
    }

    /// Whether the tools fold into one door for want of room.
    static func folds(_ browser: Browser, slots: Int?, hide: Bool = true) -> Bool {
        let tools = DockStore.shared.toolsWithTabs(browser.prefs).count
        if DockStore.shared.inMenu && tools > 1 { return true }
        guard let slots else { return false }
        let hides = hide && HideTabsDoor.shows(browser.prefs) ? 1 : 0
        return tools > 1 && tools + hides + (showsMedia(browser) ? 1 : 0) > slots
    }

    /// How many doors are drawn with `slots` of room.
    static func drawn(_ browser: Browser, slots: Int?, hide: Bool = true, bookmarks: Bool = false) -> Int {
        bookmarks || folds(browser, slots: slots, hide: hide)
            ? 1 + (hide && HideTabsDoor.shows(browser.prefs) ? 1 : 0) + (showsMedia(browser) ? 1 : 0)
            : count(browser, hide: hide)
    }

    /// The media button beside the tabs: something plays out of sight and
    /// the column's player row isn't showing it.
    static func showsMedia(_ browser: Browser) -> Bool {
        browser.nowPlaying != nil && browser.player == nil
    }

    /// How many buttons this adds to the row, for the room it is laid out in.
    static func count(_ browser: Browser, hide: Bool = true) -> Int {
        DockStore.shared.toolsWithTabs(browser.prefs).count + (showsMedia(browser) ? 1 : 0)
            + (hide && HideTabsDoor.shows(browser.prefs) ? 1 : 0)
    }
}

/// One tool as a door: a 26-point square, as bookmarks and downloads are.
struct ToolDoor: View {
    @ObservedObject var browser: Browser
    let tool: DockStore.Tool

    var body: some View {
        switch tool {
        case .history:
            Door(icon: tool.symbol, on: browser.recalling, help: tool.title) { browser.recalling.toggle() }
        case .todo:
            TodoDoor(browser: browser)
        case .notes:
            Door(icon: tool.symbol, on: browser.deskShown(.notes), help: tool.title, shortcut: "view.notes") { browser.toggleDesk(.notes) }
        case .reader:
            Door(icon: tool.symbol, help: tool.title) { browser.toggleReader() }
        case .readAloud:
            ReadAloudDoor(browser: browser)
        case .vpn:
            VPNDoor()
        case .shortcuts:
            ShortcutsDoor(browser: browser)
        case .settings:
            Door(icon: tool.symbol, on: browser.tuning, help: tool.title) { browser.show(InternalPage(.settings)) }
        case .focus:
            FocusDoor()
        case .theme:
            ThemeDoor()
        }
    }
}

/// Todo's door, with a small count of what is left when there is any.
private struct TodoDoor: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var store = TodoStore.shared

    var body: some View {
        let tool = DockStore.Tool.todo
        let left = store.access == .granted ? store.left : 0
        Door(icon: tool.symbol, on: browser.deskShown(.todo), help: left > 0 ? "\(tool.title) · \(L.t("todo.left", "\(left)"))" : tool.title,
             shortcut: "view.todo") { browser.toggleDesk(.todo) }
            .overlay(alignment: .topTrailing) {
                if left > 0 {
                    Text("\(min(left, 99))")
                        .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Palette.ground)
                        .padding(.horizontal, 3)
                        .frame(minWidth: 12, minHeight: 12)
                        .background(Capsule().fill(Palette.accent))
                        .offset(x: 2, y: -1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// The tools in one door, where the row has no room for each: a menu of
/// them all, so none is ever out of reach.
struct ToolsMenuDoor: View {
    @ObservedObject var browser: Browser
    let tools: [DockStore.Tool]
    /// Bookmarks first among them, its door having no room (SideFoot.tight).
    var bookmarks = false
    @Environment(\.greys) private var greys
    @State private var hovering = false

    var body: some View {
        let store = DockStore.shared
        Menu {
            if bookmarks {
                Button(L.t("dock.bookmarks")) { browser.bookmarking = true }
                Divider()
            }
            ForEach(tools) { tool in
                switch tool {
                case .history: Button(tool.title) { browser.recalling.toggle() }
                case .todo: Button(tool.title) { browser.toggleDesk(.todo) }
                case .notes: Button(tool.title) { browser.toggleDesk(.notes) }
                case .focus:
                    Button(store.focusEnds == nil ? "\(tool.title) · \(store.focusLength) min" : "Stop Focus") { store.toggleFocus() }
                case .theme: Menu(tool.title) { ThemePicker() }
                case .reader: Button(tool.title) { browser.toggleReader() }
                case .readAloud:
                    Button(L.t(MoyurSpeech.shared.reading != nil ? "readAloud.stop" : "tool.readAloud")) { MoyurSpeech.shared.toggle(browser) }
                case .vpn: Button(L.t(VPN.shared.on ? "vpn.turnOffVPN" : "vpn.turnOnVPN")) { VPN.shared.toggle() }
                case .shortcuts: Button("\(tool.title)   ⌘/") { MoyurShortcuts.toggle(browser) }
                case .settings: Button(tool.title) { browser.show(InternalPage(.settings)) }
                }
            }
            PageToolsSection(browser: browser)
        } label: {
            Image(systemName: store.focusEnds != nil ? "timer" : "square.grid.2x2")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(store.focusEnds != nil ? Palette.accent : hovering ? Palette.ink.opacity(0.7) : greys.muted)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? greys.hover : .clear))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Tools")
        .accessibilityLabel("Tools")
        .onHover { hovering = $0 }
    }
}

/// A 25-minute focus session. Running, a ring empties as the time goes,
/// with the minutes left inside; a soft chime when it's done.
struct FocusDoor: View {
    @Environment(\.greys) private var greys
    @State private var hovering = false

    var body: some View {
        let store = DockStore.shared
        Button { store.toggleFocus() } label: {
            Group {
                if let ends = store.focusEnds {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = max(0, ends.timeIntervalSince(context.date))
                        let total = store.focusTotal
                        ZStack {
                            Circle().stroke(Palette.accent.opacity(0.22), lineWidth: 1.8)
                            Circle()
                                .trim(from: 0, to: left / total)
                                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text("\(Int((left / 60).rounded(.up)))")
                                .font(.system(size: 8, weight: .bold).monospacedDigit())
                                .foregroundStyle(Palette.accent)
                        }
                        .frame(width: 17, height: 17)
                        .onChange(of: left <= 0) { _, done in if done { store.finishFocus() } }
                    }
                } else {
                    Image(systemName: "timer")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(hovering ? Palette.ink.opacity(0.7) : greys.muted)
                }
            }
            .frame(width: 26, height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? greys.hover : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(store.focusEnds == nil ? "\(L.t("tool.focus")) · \(store.focusLength) min" : L.t("tool.focus"))
    }
}

/// The palette: every theme, a click away.
struct ThemeDoor: View {
    @Environment(\.greys) private var greys
    @State private var hovering = false

    var body: some View {
        Menu {
            ThemePicker()
        } label: {
            Image(systemName: "paintpalette")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(hovering ? Palette.ink.opacity(0.7) : greys.muted)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? greys.hover : .clear))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("\(L.t("tool.theme")): \(ThemeStore.shared.current.name)")
        .onHover { hovering = $0 }
    }
}

// MARK: - What's playing

/// A tab playing out of sight, as a door: a click shows the card with its
/// controls. Gone when nothing plays out of sight.
struct NowPlayingDoor: View {
    @ObservedObject var browser: Browser
    var arrowEdge: Edge = .bottom
    @State private var open = false

    var body: some View {
        if let tab = browser.nowPlaying {
            PlayingFace(tab: tab) { open.toggle() }
                .popover(isPresented: $open, arrowEdge: arrowEdge) {
                    NowPlayingCard(browser: browser, tab: tab) { open = false }
                }
        }
    }

    private struct PlayingFace: View {
        @ObservedObject var tab: Tab
        let act: () -> Void
        var body: some View {
            Door(icon: tab.stilled ? "play.circle" : "speaker.wave.2.fill", on: !tab.stilled,
                 help: "\(L.t(tab.stilled ? "media.paused" : "dock.playing")): \(tab.label)", act: act)
        }
    }
}

/// What plays, and everything to do with it: play or pause, float the video
/// over every app, mute, or go to its tab.
struct NowPlayingCard: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Mark(icon: tab.icon, letter: tab.monogram, size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tab.label)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                    Text(L.t(tab.stilled ? "media.paused" : "media.playing"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }
            }
            HStack(spacing: 6) {
                CardButton(symbol: tab.stilled ? "play.fill" : "pause.fill", title: L.t(tab.stilled ? "media.play" : "media.pause")) {
                    if tab.stilled { tab.playAgain() } else { tab.still() }
                }
                CardButton(symbol: "pip.enter", title: L.t("media.float")) { close(); browser.floatOut(tab) }
                CardButton(symbol: tab.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", title: L.t(tab.muted ? "media.unmute" : "media.mute")) {
                    tab.toggleMute()
                }
                CardButton(symbol: "arrow.up.forward.square", title: L.t("media.goto")) { close(); browser.select(tab) }
            }
        }
        .padding(14)
        .frame(width: 292, alignment: .leading)
    }

    private struct CardButton: View {
        let symbol: String
        let title: String
        let act: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: act) {
                VStack(spacing: 4) {
                    Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                    Text(title).font(.system(size: 10.5))
                }
                .foregroundStyle(Palette.ink)
                .frame(width: 62, height: 46)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hovering ? Palette.hover : Palette.wash))
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
        }
    }
}

// MARK: - Over the window

/// The window's view with what opens over all of it (every shortcut, a
/// quick to-do), and the theme's accent and look.
struct DockHost<Content: View>: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    var content: Content

    init(browser: Browser, @ViewBuilder content: () -> Content) {
        self.browser = browser
        self.prefs = browser.prefs
        self.content = content()
    }

    var body: some View {
        content
            // Folded away, a button brings the tabs back: the edge alone
            // doesn't, unless gestures are on.
            .overlay { ShowTabsButton(browser: browser) }
            .animation(Motion.quick, value: browser.folded)
            // Every shortcut at once (MoyurShortcuts.swift): ⌘/ or the ⌘ door.
            .overlay {
                if MoyurShortcuts.shared.isOpen(browser) { ShortcutsOverlay(browser: browser) }
            }
            .animation(Motion.quick, value: MoyurShortcuts.shared.isOpen(browser))
            // A to-do or a note without leaving the page (MoyurDesk.swift): ⌘E.
            .overlay {
                if MoyurDesk.shared.quickAdding(browser) { QuickAddCard(browser: browser).transition(.opacity) }
            }
            .animation(Motion.quick, value: MoyurDesk.shared.quickAdding(browser))
            .background(Palette.frame)
            .ignoresSafeArea()
            .tint(Palette.accent)
            // A theme with only one look sets the app's from the first window.
            .onAppear { prefs.look.apply() }
    }
}

// MARK: - Menus

/// Which tools there are: in View › Tools.
struct ToolsMenu: View {
    var body: some View {
        ForEach(DockStore.Tool.offered) { tool in
            Toggle(tool.title, isOn: Binding(
                get: { DockStore.shared.tools.contains(tool) },
                set: { _ in DockStore.shared.toggle(tool) }
            ))
        }
        Divider()
        // Off unless asked for: every one has a button (Gestures).
        Toggle("Swipes and Edge Reveal", isOn: Binding(
            get: { DockStore.shared.gestures },
            set: { DockStore.shared.allowGestures($0) }
        ))
        Toggle("Remind Me to Take Breaks", isOn: Binding(
            get: { DockStore.shared.breaks },
            set: { DockStore.shared.allowBreaks($0) }
        ))
    }
}

/// Every theme, grouped, with the one that's on ticked: in the palette
/// button and in View › Theme. Then the way to make one.
struct ThemePicker: View {
    var body: some View {
        let store = ThemeStore.shared
        Picker("Theme", selection: Binding(
            get: { store.chosenID },
            set: { store.select($0) }
        )) {
            ForEach(store.groups, id: \.self) { group in
                Section(group) {
                    ForEach(store.themes.filter { $0.group == group }) { theme in
                        Text("\(theme.name) · \(theme.note)").tag(theme.id)
                    }
                }
            }
        }
        .pickerStyle(.inline)
        Divider()
        Button("Make a Theme…") { ThemeGallery.makeNew() }
        Button("All Themes…") { ThemeGallery.open() }
    }
}


/// What can be done with the page in front, at the foot of the Tools menu
/// in the window: the browser's own home for what the menu bar's View and
/// File menus hold too (2026-12-14).
struct PageToolsSection: View {
    @ObservedObject var browser: Browser

    var body: some View {
        if let tab = browser.active, tab.isWeb, !browser.isPopup {
            Section("This Page") {
                if browser.prefs.capturesPages {
                    Button("Capture Whole Page") { browser.captureWholePage() }
                }
                RecordPageItem(browser: browser)
                Button("Device Preview") { DevicePreview.shared.show(from: browser) }
                Button("Add to Dock\u{2026}") { WebApps.add(tab, in: browser) }
                if tab.showsPDF {
                    Button("Mark Up PDF\u{2026}") { PDFMarkup.open(tab, in: browser) }
                }
            }
        }
    }
}
