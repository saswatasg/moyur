import SwiftUI
import AppKit
import Observation

// Moyur's own tools: Todo, Notes, a focus timer, the theme, the VPN, and
// what's playing. One home for each, never two buttons for one thing: the ⋮
// menu (MoreMenu.swift), the last button of the row in either layout. One
// that is doing something (a session running, a page being read out, the VPN
// on) stands beside the menu as a button of its own until it stops.

@MainActor
@Observable
final class DockStore {
    static let shared = DockStore()

    /// Where the tools went before 1.1, read once and let go.
    nonisolated static let positionKey = "moyur.tools.place"
    nonisolated static let gesturesKey = "moyur.gestures"
    nonisolated static let languageKey = "moyur.language"
    nonisolated static let quietKey = "moyur.focus.quiet"
    nonisolated static let breaksKey = "moyur.breaks"
    nonisolated static let focusLengthKey = "moyur.focus.minutes"
    nonisolated static let greetingKey = "moyur.greeting"
    /// How long a focus session can last.
    static let focusLengths = [15, 25, 45, 60, 90]
    /// Sites a focus session keeps quiet unless the list is changed.
    static let quietByDefault = ["youtube.com", "x.com", "twitter.com", "instagram.com",
                                 "facebook.com", "reddit.com", "netflix.com"]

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
        // Which tools had a button, how much showed and where they went:
        // choices from before the ⋮ menu held them all.
        for old in [Self.positionKey, "moyur.dock.labels", "moyur.tools", "moyur.tools.menu", "moyur.stop",
                    "moyur.tools.shortcutsOffered", "moyur.tools.deskOffered"] { settings.removeObject(forKey: old) }
        gestures = settings.bool(forKey: Self.gesturesKey)
        language = settings.string(forKey: Self.languageKey).flatMap { id in L.languages.contains { $0.id == id } ? id : nil } ?? "en"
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

    /// Starts a session, or stops the one that is running.
    func toggleFocus() {
        UsageReports.note("focus")
        if focusEnds == nil {
            focusTotal = TimeInterval(focusLength * 60)
            let ends = Date().addingTimeInterval(focusTotal)
            focusEnds = ends
            // Its ring ends it too, where it is in sight; this, wherever.
            DispatchQueue.main.asyncAfter(deadline: .now() + focusTotal) {
                MainActor.assumeIsolated {
                    if DockStore.shared.focusEnds == ends { DockStore.shared.finishFocus() }
                }
            }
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

/// The ⋮ menu, the last of the row's buttons, and before it what is going
/// on: a focus session, a page read out, the VPN on, something playing out of
/// sight. Drawn as the buttons beside them are (Door).
struct MoyurDoors: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject private var vpn = VPN.shared
    let arrowEdge: Edge
    /// Hide Tabs after them; not where it has a place of its own (the far
    /// end of the row and of the sidebar's foot).
    var hide = true
    /// Ask Moyur in the menu, its button having no room (SideFoot.tight).
    var ask = false
    /// And Downloads (SideFoot.tighter).
    var downloads = false
    /// The menu comes up over its button (the sidebar's foot).
    var up = false

    init(browser: Browser, arrowEdge: Edge = .bottom, hide: Bool = true, ask: Bool = false, downloads: Bool = false, up: Bool = false) {
        self.browser = browser
        self.prefs = browser.prefs
        self.arrowEdge = arrowEdge
        self.hide = hide
        self.ask = ask
        self.downloads = downloads
        self.up = up
    }

    var body: some View {
        if Self.showsMedia(browser) { NowPlayingDoor(browser: browser, arrowEdge: arrowEdge) }
        if DockStore.shared.focusEnds != nil { FocusDoor() }
        if MoyurSpeech.shared.reading != nil { ReadAloudDoor(browser: browser) }
        if vpn.on { VPNDoor() }
        MoreDoor(browser: browser, ask: ask, downloads: downloads, up: up)
        if hide && HideTabsDoor.shows(prefs) { HideTabsDoor(browser: browser) }
    }

    /// The media button beside the tabs: something plays out of sight and
    /// the column's player row isn't showing it.
    static func showsMedia(_ browser: Browser) -> Bool {
        browser.nowPlaying != nil && browser.player == nil
    }

    /// How many buttons this is, for the room it is laid out in.
    static func count(_ browser: Browser, hide: Bool = true) -> Int {
        1 + (showsMedia(browser) ? 1 : 0) + (DockStore.shared.focusEnds != nil ? 1 : 0)
            + (MoyurSpeech.shared.reading != nil ? 1 : 0) + (VPN.shared.on ? 1 : 0)
            + (hide && HideTabsDoor.shows(browser.prefs) ? 1 : 0)
    }
}

/// Moyur's AI, one click away beside the address, or at the sidebar's foot:
/// its chat in the side panel, and the same click puts it away.
struct AskDoor: View {
    @ObservedObject var browser: Browser

    static let symbol = "sparkles"

    static func shows(_ prefs: Preferences) -> Bool {
        (AI.shipped || Store.testing) && !prefs.hidesAskDoor
    }

    var body: some View {
        Door(icon: Self.symbol, on: browser.sidePanelShown && browser.sidePanel == .chat,
             help: "Ask Moyur", shortcut: "view.chat") { browser.toggleChat() }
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
                        .font(.system(size: Metrics.doorGlyph))
                        .foregroundStyle(hovering ? Palette.ink.opacity(0.7) : greys.muted)
                }
            }
            .frame(width: Metrics.door, height: Metrics.door)
            .background(RoundedRectangle(cornerRadius: Round.button, style: .continuous).fill(hovering ? greys.hover : .clear))
            .contentShape(RoundedRectangle(cornerRadius: Round.button, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(store.focusEnds == nil ? "\(L.t("tool.focus")) · \(store.focusLength) min" : L.t("tool.focus"))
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
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                }
                if tab.stilled {
                    // Not wanted again: gone until the tab plays, as its row
                    // down the side (PlayerRow).
                    Spacer(minLength: 0)
                    PlayerButton(symbol: "xmark", help: "Put Away") { close(); tab.handPause() }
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
                    Text(title).font(.system(size: 11))
                }
                .foregroundStyle(Palette.ink)
                .frame(width: 62, height: 46)
                .background(RoundedRectangle(cornerRadius: Round.button, style: .continuous).fill(hovering ? Palette.hover : Palette.wash))
                .contentShape(RoundedRectangle(cornerRadius: Round.button, style: .continuous))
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
            // Every shortcut at once (MoyurShortcuts.swift): ⌘/ or the ⋮ menu.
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
