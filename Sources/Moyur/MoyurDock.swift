import SwiftUI
import AppKit
import Observation

// Moyur's tools: History, a focus timer, the theme, Reading Mode, Settings,
// and what's playing. One home for each, never two buttons for one thing.
//
// By default they join the buttons the tabs already have (the "doors"):
// the row at the foot of the column, or the far end of the strip with the
// tabs across the top. No bar of their own, so they cost the page nothing.
//
// Or they go in a Dock of their own, on the left, the right, the bottom or
// floating over the page. The Dock then takes bookmarks and downloads too,
// and the tabs' row lets them go, so nothing shows twice. A Dock on the same
// side as the column would only crowd it: there the tools stay with the tabs.

@MainActor
@Observable
final class DockStore {
    static let shared = DockStore()

    /// Where the tools go.
    enum Position: String, CaseIterable, Identifiable {
        case tabs, left, right, bottom, floating, off
        var id: String { rawValue }
        @MainActor var menuTitle: String { L.t("place.\(rawValue)") }
        var isDock: Bool { self == .left || self == .right || self == .bottom || self == .floating }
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

    nonisolated static let positionKey = "moyur.tools.place"
    nonisolated static let toolsKey = "moyur.tools"
    nonisolated static let labelsKey = "moyur.dock.labels"
    nonisolated static let gesturesKey = "moyur.gestures"
    nonisolated static let languageKey = "moyur.language"
    nonisolated static let stopKey = "moyur.stop"
    nonisolated static let quietKey = "moyur.focus.quiet"
    nonisolated static let breaksKey = "moyur.breaks"
    nonisolated static let focusLengthKey = "moyur.focus.minutes"
    nonisolated static let greetingKey = "moyur.greeting"
    /// How long a focus session can last.
    static let focusLengths = [15, 25, 45, 60, 90]
    /// Sites a focus session keeps quiet unless the list is changed.
    static let quietByDefault = ["youtube.com", "x.com", "twitter.com", "instagram.com",
                                 "facebook.com", "reddit.com", "netflix.com"]

    private(set) var position: Position
    private(set) var labels: Bool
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
        position = Position(rawValue: settings.string(forKey: Self.positionKey) ?? "") ?? .tabs
        labels = settings.bool(forKey: Self.labelsKey)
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
        gestures = settings.bool(forKey: Self.gesturesKey)
        language = settings.string(forKey: Self.languageKey).flatMap { id in L.languages.contains { $0.id == id } ? id : nil } ?? "en"
        stop = Stop(rawValue: settings.string(forKey: Self.stopKey) ?? "")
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

    func move(to position: Position) {
        self.position = position
        Store.settings.set(position.rawValue, forKey: Self.positionKey)
    }

    func showLabels(_ on: Bool) {
        labels = on
        Store.settings.set(on, forKey: Self.labelsKey)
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
        // A Dock goes on the side the column isn't on.
        let away: Position = prefs.sidebar && prefs.sidePosition == .right ? .left : .right
        let fold: Bool
        switch stop {
        case .page:
            tools = [.history, .focus, .theme, .shortcuts]; position = .tabs; labels = false; fold = true
        case .calm:
            tools = [.history, .focus, .theme, .shortcuts]; position = .tabs; labels = false; fold = false
        case .balanced:
            tools = [.history, .focus, .theme, .reader, .readAloud, .shortcuts]; position = .tabs; labels = false; fold = false
        case .power:
            tools = Set(Tool.allCases); position = away; labels = false; fold = false
        case .everything:
            tools = Set(Tool.allCases); position = away; labels = true; fold = false
        }
        keepTools()
        Store.settings.set(position.rawValue, forKey: Self.positionKey)
        Store.settings.set(labels, forKey: Self.labelsKey)
        let bar = stop == .power || stop == .everything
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

    /// Where the tools really are in a window laid out by `prefs`: a Dock on
    /// the column's own side would crowd it, so there they join the tabs.
    func placement(_ prefs: Preferences) -> Position {
        switch position {
        case .left where prefs.sidebar && prefs.sidePosition == .left: return .tabs
        case .right where prefs.sidebar && prefs.sidePosition == .right: return .tabs
        default: return position
        }
    }

    /// A Dock of its own is showing: it has bookmarks and downloads, and the
    /// tabs' row lets them go.
    func ownsDoors(_ prefs: Preferences) -> Bool { placement(prefs).isDock }

    /// The tools that join the tabs' own buttons, in their order.
    func toolsWithTabs(_ prefs: Preferences) -> [Tool] {
        placement(prefs) == .tabs ? Tool.offered.filter(tools.contains) : []
    }

    /// Starts a session, or stops the one that is running.
    func toggleFocus() {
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
        guard let slots else { return false }
        let tools = DockStore.shared.toolsWithTabs(browser.prefs).count
        let hides = hide && HideTabsDoor.shows(browser.prefs) ? 1 : 0
        return tools > 1 && tools + hides + (showsMedia(browser) ? 1 : 0) > slots
    }

    /// How many doors are drawn with `slots` of room.
    static func drawn(_ browser: Browser, slots: Int?, hide: Bool = true, bookmarks: Bool = false) -> Int {
        bookmarks || folds(browser, slots: slots, hide: hide)
            ? 1 + (hide && HideTabsDoor.shows(browser.prefs) ? 1 : 0) + (showsMedia(browser) ? 1 : 0)
            : count(browser, hide: hide)
    }

    /// The media button beside the tabs: something plays out of sight, the
    /// column's player row isn't showing it, and no Dock has it.
    static func showsMedia(_ browser: Browser) -> Bool {
        browser.nowPlaying != nil && browser.player == nil && !DockStore.shared.ownsDoors(browser.prefs)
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

// MARK: - The Dock, when the tools have one

/// The window's view with the Dock on its edge, when the tools have one, and
/// the theme's accent and look over all of it.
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
        let place = DockStore.shared.placement(prefs)
        let room = DockBar.thickness(labels: DockStore.shared.labels)
        content
            // Folded away, a button brings the tabs back: the edge alone
            // doesn't, unless gestures are on.
            .overlay { ShowTabsButton(browser: browser) }
            .animation(Motion.quick, value: browser.folded)
            // The page and its chrome laid out in what's left, as they always
            // were: never animated, so the page is resized once.
            .padding(.leading, place == .left ? room : 0)
            .padding(.trailing, place == .right ? room : 0)
            .padding(.bottom, place == .bottom ? room : 0)
            .overlay(alignment: Self.alignment(for: place)) {
                if place.isDock {
                    DockBar(browser: browser, position: place, labels: DockStore.shared.labels)
                }
            }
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

    private static func alignment(for place: DockStore.Position) -> Alignment {
        switch place {
        case .left: return .leading
        case .right: return .trailing
        default: return .bottom
        }
    }
}

/// The Dock itself: the tools, bookmarks, downloads and what's playing, in
/// the doors' own size, with names under them if asked.
struct DockBar: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    let position: DockStore.Position
    let labels: Bool

    init(browser: Browser, position: DockStore.Position, labels: Bool) {
        self.browser = browser
        self.prefs = browser.prefs
        self.position = position
        self.labels = labels
    }

    /// How much of the window an attached Dock takes.
    static func thickness(labels: Bool) -> CGFloat { labels ? 58 : 40 }

    private var vertical: Bool { position == .left || position == .right }
    /// Where a list opened from the Dock hangs: toward the page.
    private var edge: Edge { position == .left ? .trailing : position == .right ? .leading : .top }
    /// The window's buttons sit at its top left unless the column on the
    /// right holds them: a Dock on the left starts below them.
    private var lightsAbove: Bool { position == .left && !(prefs.sidebar && prefs.sidePosition == .right) }

    var body: some View {
        Group {
            if vertical {
                VStack(spacing: 6) {
                    items
                    Spacer(minLength: 8)
                    if DockStore.shared.tools.contains(.settings) { item(L.t("tool.settings")) { ToolDoor(browser: browser, tool: .settings) } }
                }
                // Below the window's buttons, and with the tabs across the
                // top, below their row: never in line with back and forward.
                .padding(.top, !prefs.sidebar ? Metrics.strip + 4 : lightsAbove ? 40 : 12)
                .padding(.bottom, 12)
                .frame(width: Self.thickness(labels: labels))
                .frame(maxHeight: .infinity)
            } else if position == .floating {
                HStack(spacing: 6) {
                    items
                    if DockStore.shared.tools.contains(.settings) {
                        Rectangle().fill(Palette.hairline).frame(width: 1, height: 18)
                        item(L.t("tool.settings")) { ToolDoor(browser: browser, tool: .settings) }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Palette.ground, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.14), radius: 16, y: 5)
                .padding(.bottom, 16)
            } else {
                HStack(spacing: 6) {
                    items
                    Spacer(minLength: 8)
                    if DockStore.shared.tools.contains(.settings) { item(L.t("tool.settings")) { ToolDoor(browser: browser, tool: .settings) } }
                }
                .padding(.horizontal, 12)
                .frame(height: Self.thickness(labels: labels))
                .frame(maxWidth: .infinity)
            }
        }
        .contextMenu { ToolsMenu() }
    }

    @ViewBuilder
    private var items: some View {
        let tools = DockStore.shared.tools
        if tools.contains(.history) { item(L.t("tool.history")) { ToolDoor(browser: browser, tool: .history) } }
        // The same switches as the tabs' own buttons (Settings › Tools &
        // Focus › Buttons beside the tabs): off there, off here.
        if !prefs.hidesBookmarksDoor { item(L.t("dock.bookmarks")) { BookmarkDoor(browser: browser, arrowEdge: edge) } }
        if prefs.alwaysShowsDownloads || browser.fetches.showing || !browser.fetches.entries.isEmpty || browser.fetches.laneRows > 0 || browser.hoarding {
            item(L.t("dock.downloads")) { Door(icon: "arrow.down.circle", on: browser.hoarding, help: L.t("dock.downloads")) { browser.showDownloads(toggles: true) } }
        }
        if tools.contains(.reader) { item(L.t("dock.reader")) { ToolDoor(browser: browser, tool: .reader) } }
        if tools.contains(.readAloud) { item(L.t("tool.readAloud")) { ReadAloudDoor(browser: browser) } }
        if tools.contains(.focus) { item(L.t("dock.focus")) { FocusDoor() } }
        if tools.contains(.theme) { item(L.t("tool.theme")) { ThemeDoor() } }
        if tools.contains(.vpn), VPN.shared.profile != nil { item(L.t("tool.vpn")) { VPNDoor() } }
        if tools.contains(.shortcuts) { item(L.t("dock.shortcuts")) { ShortcutsDoor(browser: browser) } }
        if browser.nowPlaying != nil { item(L.t("dock.playing")) { NowPlayingDoor(browser: browser, arrowEdge: edge) } }
    }

    /// A door, with its name under it when the Dock shows names.
    @ViewBuilder
    private func item<Face: View>(_ name: String, @ViewBuilder door: () -> Face) -> some View {
        if labels {
            VStack(spacing: 2) {
                door()
                Text(name)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(width: 52)
        } else {
            door()
        }
    }
}

// MARK: - Menus

/// Where the tools go, which there are, and the Dock's names: in View ›
/// Tools and the Dock's own right-click menu.
struct ToolsMenu: View {
    var body: some View {
        Picker("Tools", selection: Binding(
            get: { DockStore.shared.position },
            set: { DockStore.shared.move(to: $0) }
        )) {
            ForEach(DockStore.Position.allCases) { place in
                Text(place.menuTitle).tag(place)
            }
        }
        .pickerStyle(.inline)
        Divider()
        ForEach(DockStore.Tool.offered) { tool in
            Toggle(tool.title, isOn: Binding(
                get: { DockStore.shared.tools.contains(tool) },
                set: { _ in DockStore.shared.toggle(tool) }
            ))
        }
        Divider()
        Toggle("Show Names in the Dock", isOn: Binding(
            get: { DockStore.shared.labels },
            set: { DockStore.shared.showLabels($0) }
        ))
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
