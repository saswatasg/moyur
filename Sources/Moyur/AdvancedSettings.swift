import AppKit
import SwiftUI
import WebKit

// Settings › Advanced: the developer tools, and the controls that had no
// switch anywhere. How pages are drawn, how many load at once, the private
// window's search and lock, every site with a choice of its own in one list,
// and two ways back: these to normal, or every setting.
//
// Each is read where it is used, so there is nothing here to keep in step.

@MainActor
final class Advanced: ObservableObject {
    static let shared = Advanced()

    nonisolated static let textKey = "advanced.smallestText"
    nonisolated static let scriptsKey = "advanced.scriptsOff"
    nonisolated static let tabLinksKey = "advanced.tabLinks"
    nonisolated static let printKey = "advanced.printBackgrounds"
    nonisolated static let turnsKey = "load.turns"
    nonisolated static let lockKey = "private.lock.minutes"
    nonisolated static let privateEngineKey = "private.engine"
    nonisolated static var keys: [String] { [textKey, scriptsKey, tabLinksKey, printKey, turnsKey, lockKey, privateEngineKey] }

    private let store = Store.settings

    /// 0: as each page has it.
    var smallestText: Int {
        get { store.integer(forKey: Self.textKey) }
        set { keep(newValue == 0 ? nil : newValue, Self.textKey); everywhere() }
    }
    var scriptsOff: Bool {
        get { store.bool(forKey: Self.scriptsKey) }
        set { keep(newValue ? true : nil, Self.scriptsKey) }
    }
    var tabLinks: Bool {
        get { store.bool(forKey: Self.tabLinksKey) }
        set { keep(newValue ? true : nil, Self.tabLinksKey); everywhere() }
    }
    var printsBackgrounds: Bool {
        get { store.bool(forKey: Self.printKey) }
        set { keep(newValue ? true : nil, Self.printKey); everywhere() }
    }
    /// 0: worked out from this Mac.
    var turns: Int {
        get { store.integer(forKey: Self.turnsKey) }
        set { keep(newValue == 0 ? nil : newValue, Self.turnsKey) }
    }
    /// Minutes away before the private window covers itself; 0, only as the
    /// Mac locks or sleeps.
    static let lockUsual = 5
    var lockMinutes: Int {
        get { store.object(forKey: Self.lockKey) as? Int ?? Self.lockUsual }
        set { keep(newValue == Self.lockUsual ? nil : newValue, Self.lockKey) }
    }
    static let privateUsual = Engine.duckduckgo
    var privateEngine: Engine {
        get { store.string(forKey: Self.privateEngineKey).flatMap(Engine.init).flatMap { $0 == .custom ? nil : $0 } ?? Self.privateUsual }
        set { keep(newValue == Self.privateUsual ? nil : newValue.rawValue, Self.privateEngineKey) }
    }

    /// Only a choice is written down; the usual leaves no line.
    private func keep(_ value: Any?, _ key: String) {
        objectWillChange.send()
        if let value { store.set(value, forKey: key) } else { store.removeObject(forKey: key) }
    }

    var changed: Bool { Self.keys.contains { store.object(forKey: $0) != nil } }

    func backToNormal() {
        objectWillChange.send()
        for key in Self.keys { store.removeObject(forKey: key) }
        everywhere()
    }

    // MARK: - on the pages

    /// For a page's view as it is made, and for each open one as these change.
    nonisolated static func apply(to preferences: WKPreferences) {
        let store = Store.settings
        preferences.minimumFontSize = CGFloat(store.integer(forKey: textKey))
        preferences.tabFocusesLinks = store.bool(forKey: tabLinksKey)
        if #available(macOS 13.3, *) { preferences.shouldPrintBackgrounds = store.bool(forKey: printKey) }
    }

    /// As a page loads: its own scripts, not Moyur's.
    nonisolated static func apply(to preferences: WKWebpagePreferences) {
        if Store.settings.bool(forKey: scriptsKey) { preferences.allowsContentJavaScript = false }
    }

    private func everywhere() {
        for page in Web.pages.allObjects { Self.apply(to: page.configuration.preferences) }
    }

    // MARK: - sizes and places

    private static let sizes = ["float.frame", "little.frame", "devices.width", "sitestyle.width", "sitestyle.height", "extensionPopupSizes"]

    /// The sidebar, the side panel, the floating video, small windows and
    /// extensions' popups, at the size and place they first had.
    func sizesBack(_ prefs: Preferences) {
        for key in Self.sizes { store.removeObject(forKey: key) }
        withAnimation(Motion.settle) {
            prefs.sideWidth = Metrics.side
            prefs.sidePanelWidth = Preferences.sidePanelStart
        }
    }

    // MARK: - every setting

    private static let beforeKey = "settings.beforeReset"

    /// Rows a reset leaves alone: what someone made rather than chose, what
    /// Moyur is connected to, and what keeps them safe or private. A reset
    /// never turns a lock off, or reports back on.
    static let kept: Set<String> = [
        "moyur.themeMaker", "search.keywords", "spaces", "spaces.links", "profiles", "moyur.focus.quiet", "home.theme",
        "icloud", "sync", "ai.on", "agents.profile", "agents.uploads", "extensions.sites", "extensions.safariApps",
        "privacy.lock", "passwords.thisMacOnly", "passwords.fill.prove", "passwords.leaks", "privacy.dangerous", "usage.reports", "developer.local",
    ]
    /// Read still, with no row in Settings to turn them back with: the links'
    /// addresses at the foot of the page, and the floating video's flick. And
    /// the Ask Moyur button, whose switch is on the AI page.
    static let rowless = ["links.show", "float.flicks", "foot.ask.hidden"]
    static var resets: [String] {
        Array(Set(SettingsIndex.items.filter { !kept.contains($0.id) }.flatMap(\.keys))
            .subtracting(SettingsIndex.items.filter { kept.contains($0.id) }.flatMap(\.keys))
            .union(keys).union(rowless)).sorted()
    }

    /// Takes every setting's line out, keeping them aside for Bring Back.
    /// Moyur starts again after: that is when they are read.
    func resetAll() {
        var before: [String: Any] = [:]
        for key in Self.resets { if let value = store.object(forKey: key) { before[key] = value; store.removeObject(forKey: key) } }
        store.set(before, forKey: Self.beforeKey)
    }

    var canBringBack: Bool { !(store.dictionary(forKey: Self.beforeKey) ?? [:]).isEmpty }

    func bringBack() {
        let before = store.dictionary(forKey: Self.beforeKey) ?? [:]
        for key in Self.resets { store.removeObject(forKey: key) }
        for (key, value) in before { store.set(value, forKey: key) }
        store.removeObject(forKey: Self.beforeKey)
    }

    func askToReset() {
        let alert = NSAlert()
        alert.messageText = "Put every setting back to how it first was?"
        alert.informativeText = "Your tabs, bookmarks, history, passwords, notes, themes, extensions and choices for single sites stay. So do iCloud, your AI service, and the settings that lock Moyur or protect passwords.\n\nMoyur restarts. You can bring your settings back from the same place."
        alert.addButton(withTitle: "Reset and Restart")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        resetAll()
        Updater.shared.relaunch()
    }
}

// MARK: - every site with a choice of its own

/// One thing chosen for one site, and how to let go of it.
struct SiteChoice: Identifiable {
    let host: String
    let what: String
    let forget: @MainActor () -> Void
    var id: String { host + "\u{0}" + what }

    @MainActor static func all(_ prefs: Preferences) -> [SiteChoice] {
        let store = Store.settings
        var out: [SiteChoice] = []
        for (key, value) in store.dictionaryRepresentation() {
            if key.hasPrefix("zoom."), let zoom = value as? Double {
                out.append(.init(host: String(key.dropFirst(5)), what: "Zoom \(Int((zoom * 100).rounded()))%") { store.removeObject(forKey: key) })
            } else if key.hasPrefix("autoplay."), value as? Bool == true {
                let host = String(key.dropFirst(9))
                out.append(.init(host: host, what: "Plays sound by itself") { Autoplay.set(false, for: host) })
            } else if key.hasPrefix(Grounded.prefix), value as? Bool == true {
                let host = String(key.dropFirst(Grounded.prefix.count))
                out.append(.init(host: host, what: "Videos don\u{2019}t float") { Grounded.set(false, for: host) })
            }
        }
        for site in Shield.shared.paused { out.append(.init(host: site, what: "Ads allowed") { Shield.shared.allow(site) }) }
        for site in prefs.popupSites { out.append(.init(host: site, what: "Pop-ups allowed") { prefs.popupSites.remove(site) }) }
        for site in prefs.awakeSites { out.append(.init(host: site, what: "Kept awake") { prefs.awakeSites.remove(site) }) }
        for site in CookieBanners.skipped {
            out.append(.init(host: site, what: "Cookie banners left to you") {
                store.set(CookieBanners.skipped.subtracting([site]).sorted(), forKey: CookieBanners.skipKey)
            })
        }
        for site in Vault.never { out.append(.init(host: site, what: "Passwords never saved") { Vault.never.remove(site) }) }
        for (site, dark) in Dusk.shared.sites {
            out.append(.init(host: site, what: dark ? "Darkened" : "Never darkened") { Dusk.shared.forget(site) })
        }
        for (site, on) in DevMode.shared.sites {
            out.append(.init(host: site, what: on ? "Developer Mode on" : "Developer Mode off") { DevMode.shared.forget(site) })
        }
        for site in VPN.shared.bypass { out.append(.init(host: site, what: "Goes around the VPN") { VPN.shared.setBypass(site, false) }) }
        return out
    }
}

/// The list: a site on each line, what is set there, and Forget.
struct SiteChoices: View {
    @ObservedObject var prefs: Preferences
    @State private var query = ""
    @State private var turn = 0
    @FocusState private var searching: Bool

    var body: some View {
        let _ = turn
        let all = Dictionary(grouping: SiteChoice.all(prefs), by: \.host)
        let words = query.trimmingCharacters(in: .whitespaces).lowercased()
        let hosts = all.keys.filter { host in
            words.isEmpty || host.contains(words) || all[host, default: []].contains { $0.what.lowercased().contains(words) }
        }.sorted()
        Card {
            if all.isEmpty {
                Nothing("No site has settings of its own yet. Change one from the site\u{2019}s card, under its address")
            } else {
                Hunt(text: $query, prompt: "Find a site", focus: $searching)
                    .accessibilityLabel("Find a site")
                    .padding(.horizontal, 14).padding(.vertical, 12)
                if hosts.isEmpty { Nothing("No matching sites") }
                ForEach(hosts, id: \.self) { host in
                    let choices = all[host, default: []].sorted { $0.what < $1.what }
                    Rule()
                    Line(host, choices.map(\.what).joined(separator: " \u{00B7} ")) {
                        Pill("Forget") { choices.forEach { $0.forget() }; turn += 1 }
                            .accessibilityLabel("Forget what is set for \(host)")
                    }
                }
            }
        }
        Text("Camera, microphone, location and notifications are under Privacy and security.")
            .font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.leading, 2)
    }
}

// MARK: - the rows

extension SettingsIndex {
    static let advancedItems: [SettingsItem] = [
        .init(id: "advanced.check", group: "developer", icon: "checklist",
              title: "Page Check", detail: "Speed, accessibility, good practice and search for the page you\u{2019}re on, and how to fix each",
              more: "Worked out on this Mac, with no AI and nothing sent. Also in Develop \u{203A} Page Check and under This Page in the \u{22EE} menu.",
              words: ["lighthouse", "audit", "seo", "performance", "accessibility", "score", "web vitals", "slow"]),
        .init(id: "advanced.smallestText", group: "webpages", icon: "textformat.size.smaller",
              title: "Smallest text", detail: "Nothing on a page is drawn smaller than this",
              keys: [Advanced.textKey], words: ["minimum font size", "tiny", "small text", "font", "readable"]),
        .init(id: "advanced.tabLinks", group: "webpages", icon: "arrow.right.to.line",
              title: "Tab key stops at links", detail: "Off, Tab goes between fields and buttons, and \u{2325}Tab stops at links too",
              keys: [Advanced.tabLinksKey], words: ["keyboard", "focus", "highlight", "accessibility", "tab key"]),
        .init(id: "advanced.print", group: "webpages", icon: "printer",
              title: "Print backgrounds", detail: "Colours and pictures behind the words are printed too",
              keys: [Advanced.printKey], words: ["print", "background", "colour", "color", "pdf"]),
        .init(id: "advanced.scripts", group: "webpages", icon: "curlybraces",
              title: "Allow JavaScript", detail: "Most sites need it. Off, pages stay still from the next time they load",
              keys: [Advanced.scriptsKey], words: ["javascript", "scripts", "disable", "js"]),
        .init(id: "advanced.turns", group: "loading", icon: "square.stack.3d.up",
              title: "Background pages loading at once", detail: "More is quicker when many tabs open together; fewer keeps the page in front smooth",
              keys: [Advanced.turnsKey], words: ["parallel", "simultaneous", "tabs loading", "speed", "limit"]),
        .init(id: "advanced.lock", group: "privatewindow", icon: "lock",
              title: "Lock after you leave it", detail: "It covers itself and asks for Touch ID or your password. It always locks with the Mac",
              keys: [Advanced.lockKey], words: ["private", "incognito", "touch id", "lock", "minutes", "timeout"]),
        .init(id: "advanced.privateEngine", group: "privatewindow", icon: "magnifyingglass",
              title: "Search privately with", detail: "Where a search from the private window goes",
              keys: [Advanced.privateEngineKey], words: ["private", "incognito", "duckduckgo", "search engine"]),
        .init(id: "advanced.sizes", group: "wayback", icon: "arrow.up.left.and.arrow.down.right",
              title: "Sizes and places", detail: "The sidebar, side panel, floating video and small windows as they first were",
              words: ["width", "reset size", "position", "layout"]),
        .init(id: "advanced.normal", group: "wayback", icon: "arrow.uturn.backward",
              title: "Advanced settings back to normal", detail: "How pages are drawn, loading, and the private window",
              words: ["reset", "default", "restore"]),
        .init(id: "advanced.reset", group: "wayback", icon: "arrow.counterclockwise",
              title: "Reset all settings", detail: "Everything in Settings as on the first day. Your tabs, bookmarks and passwords stay",
              more: "Your history, notes, themes and extensions stay as well, with iCloud, your AI service, and the settings that lock Moyur or protect passwords. What you had is kept, and can be brought back from here.",
              words: ["reset", "default", "factory", "start over", "restore settings", "broken"]),
    ]
}

/// The control of one of these rows.
struct AdvancedControl: View {
    let id: String
    @ObservedObject var browser: Browser
    @ObservedObject private var advanced = Advanced.shared

    var body: some View {
        switch id {
        case "advanced.check":
            Pill("Check a Page") { browser.checkFromSettings() }
        case "advanced.smallestText":
            choice($advanced.smallestText, [(0, "As the page has it"), (10, "10 points"), (12, "12 points"), (14, "14 points"), (16, "16 points"), (18, "18 points")])
        case "advanced.tabLinks": Switch(on: $advanced.tabLinks)
        case "advanced.print": Switch(on: $advanced.printsBackgrounds)
        case "advanced.scripts": Switch(on: Binding(get: { !advanced.scriptsOff }, set: { advanced.scriptsOff = !$0 }))
        case "advanced.turns":
            choice($advanced.turns, [(0, "Automatic"), (1, "1"), (2, "2"), (4, "4"), (8, "8"), (16, "16")])
        case "advanced.lock":
            choice($advanced.lockMinutes, [(1, "1 minute"), (5, "5 minutes"), (15, "15 minutes"), (60, "1 hour"), (0, "Only with the Mac")])
        case "advanced.privateEngine":
            Picker("", selection: $advanced.privateEngine) {
                ForEach(Engine.allCases.filter { $0 != .custom }) { Text($0.title).tag($0) }
            }
            .labelsHidden().pickerStyle(.menu).fixedSize()
        case "advanced.sizes":
            Pill("Put Back") { advanced.sizesBack(browser.prefs); browser.announce("Sizes and places are as they first were") }
        case "advanced.normal":
            Pill("Put Back") { advanced.backToNormal(); browser.announce("Advanced settings are back to normal") }
                .disabled(!advanced.changed).opacity(advanced.changed ? 1 : 0.45)
        case "advanced.reset":
            HStack(spacing: 8) {
                if advanced.canBringBack {
                    Pill("Bring Mine Back") { advanced.bringBack(); Updater.shared.relaunch() }
                }
                Pill("Reset\u{2026}") { advanced.askToReset() }
            }
        default: EmptyView()
        }
    }

    private func choice(_ value: Binding<Int>, _ all: [(Int, String)]) -> some View {
        Picker("", selection: value) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }
            .labelsHidden().pickerStyle(.menu).fixedSize()
    }
}

extension Browser {
    /// Check a Page, from Settings, where the page in front is Settings: the
    /// panel opens beside the last web page you were on.
    func checkFromSettings() {
        if active?.isWeb != true, let last = tabs.filter({ $0.isWeb && $0.page == nil }).max(by: { $0.touched < $1.touched }) { select(last) }
        if !checkShown { togglePageCheck() } else { pageCheck.run(on: active) }
    }
}

/// A switch for a choice read where it is used rather than published.
struct StoredSwitch: View {
    let get: () -> Bool
    let set: (Bool) -> Void
    @State private var on = false
    var body: some View {
        Switch(on: Binding(get: { on }, set: { on = $0; set($0) })).onAppear { on = get() }
    }
}
