import SwiftUI

// Settings, laid out as Chrome lays out its own (Moyur 1.9): fifteen pages
// named for what someone would look for, each a short list of what most
// people change, and everything else on small pages of its own behind a row
// with a ›. Nothing is folded away on a page, and no setting is left out: the
// tests hold every row of SettingsIndex to exactly one place here.

extension SettingsPanel {
    /// The pages down the rail.
    enum Room: String, CaseIterable, Identifiable {
        case you, passwords, privacy, look, search, tabs, performance, ai
        case downloads, languages, media, keyboard, extensions, advanced, about
        var id: String { rawValue }
        var title: String {
            switch self {
            case .you: return "You and Moyur"
            case .passwords: return "Passwords and autofill"
            case .privacy: return "Privacy and security"
            case .look: return "Appearance"
            case .search: return "Search"
            case .tabs: return "Tabs and startup"
            case .performance: return "Performance"
            case .ai: return "AI and agents"
            case .downloads: return "Downloads"
            case .languages: return "Languages and typing"
            case .media: return "Pages and video"
            case .keyboard: return "Keyboard and mouse"
            case .extensions: return "Extensions"
            case .advanced: return "Advanced"
            case .about: return "About Moyur"
            }
        }
        var icon: String {
            switch self {
            case .you: return "person.crop.circle"
            case .passwords: return "key"
            case .privacy: return "shield"
            case .look: return "paintbrush"
            case .search: return "magnifyingglass"
            case .tabs: return "square.on.square"
            case .performance: return "gauge.with.dots.needle.50percent"
            case .ai: return "sparkles"
            case .downloads: return "arrow.down.circle"
            case .languages: return "character.bubble"
            case .media: return "play.rectangle"
            case .keyboard: return "keyboard"
            case .extensions: return "puzzlepiece.extension"
            case .advanced: return "slider.horizontal.3"
            case .about: return "info.circle"
            }
        }
        /// The rail's two blocks: what people come for, then the rest.
        static let blocks: [[Room]] = [
            [.you, .passwords, .privacy, .look, .search, .tabs, .performance, .ai],
            [.downloads, .languages, .media, .keyboard, .extensions, .advanced, .about],
        ]
    }

    /// Where Settings is: a page, or one of the small pages behind it. Its
    /// path is the tab's address (moyur://settings/privacy/permissions) and
    /// what is kept for the next time.
    struct Place: Equatable {
        var room: Room
        var sub: String?

        init(_ room: Room, _ sub: String? = nil) {
            self.room = room
            self.sub = sub
        }

        var path: String { sub.map { "\(room.rawValue)/\($0)" } ?? room.rawValue }
        var page: SettingsSub? { sub.flatMap { id in SettingsIndex.plan(room).subs.first { $0.id == id } } }

        /// A place by its path, or by a name an older Moyur, a menu or an
        /// address had for it: a group of settings, a small page, a page.
        init?(named name: String) {
            let words = name.lowercased().split(separator: "/").map(String.init)
            guard let first = words.first else { return nil }
            if let room = Room(rawValue: first) {
                self.init(room)
                if words.count > 1 {
                    if SettingsIndex.plan(room).subs.contains(where: { $0.id == words[1] }) { sub = words[1] }
                    else if let there = Place(named: words[1]) { self = there }
                }
                return
            }
            if words.count > 1, let there = Place(named: words.last ?? "") { self = there; return }
            if let old = Self.former[first] { self = old; return }
            for room in Room.allCases where SettingsIndex.plan(room).subs.contains(where: { $0.id == first }) {
                self.init(room, first)
                return
            }
            if let there = SettingsIndex.place(ofGroup: first) { self = there; return }
            return nil
        }

        /// The names before 1.9 that aren't a page, small page or group now.
        private static let former: [String: Place] = [
            "general": Place(.you), "basics": Place(.you), "sync": Place(.you), "icloud": Place(.you),
            "backup": Place(.you), "devices": Place(.you),
            "appearance": Place(.look), "theme": Place(.look, "themes"), "moyurtheme": Place(.look, "themes"),
            "tools": Place(.look, "buttons"), "dock": Place(.look, "buttons"),
            "dial": Place(.look, "buttons"), "moyurtools": Place(.look, "buttons"),
            "browsing": Place(.media), "agents": Place(.ai, "agents"),
            "vpn": Place(.privacy, "proxy"), "language": Place(.languages), "mouse": Place(.keyboard),
        ]
    }
}

/// A card of a page: rows by id, a small page by ">id", and a part drawn by
/// itself by "part:name". "group:name" is every row of a group not named
/// anywhere else.
struct SettingsSection: Identifiable {
    var title: String? = nil
    let rows: [String]
    var id: String { (title ?? "") + rows.joined(separator: ",") }

    init(_ title: String, _ rows: [String]) {
        self.title = title
        self.rows = rows
    }
    init(_ rows: [String]) { self.rows = rows }
}

/// A small page behind a row with a ›.
struct SettingsSub: Identifiable {
    let id: String
    let title: String
    let icon: String
    /// What the row says is behind it.
    let detail: String
    let sections: [SettingsSection]
}

struct SettingsPlan {
    let sections: [SettingsSection]
    var subs: [SettingsSub] = []
}

extension SettingsIndex {
    /// Every page: what is on it, and the small pages behind it.
    static let plans: [SettingsPanel.Room: SettingsPlan] = [
        .you: SettingsPlan(sections: [
            SettingsSection(["general.default", "general.import"]),
            SettingsSection("Your other devices", ["icloud", "handoff", "backup", ">othersync"]),
            SettingsSection([">email", ">focus"]),
        ], subs: [
            SettingsSub(id: "othersync", title: "More about sync", icon: "arrow.triangle.2.circlepath",
                        detail: "Take what Moyur keeps out of iCloud",
                        sections: [SettingsSection(["group:devices"])]),
            SettingsSub(id: "email", title: "Email links", icon: "envelope",
                        detail: "Open them in Gmail or another webmail",
                        sections: [SettingsSection(["mail.webmail", "mail.default"])]),
            SettingsSub(id: "focus", title: "Focus and breaks", icon: "timer",
                        detail: "Quiet the sites that distract you for a while",
                        sections: [SettingsSection(["group:focus"])]),
        ]),
        .passwords: SettingsPlan(sections: [
            SettingsSection(["passwords.open", "passwords.save", "passwords.fill", "passwords.leaks", "contacts.fill"]),
            SettingsSection([">touchid", ">passkeys"]),
        ], subs: [
            SettingsSub(id: "touchid", title: "Touch ID and safekeeping", icon: "touchid",
                        detail: "When to ask for Touch ID, and where passwords are kept",
                        sections: [SettingsSection(["passwords.fill.prove", "privacy.lock", "passwords.thisMacOnly"])]),
            SettingsSub(id: "passkeys", title: "Passkeys and Apple Passwords", icon: "person.badge.key",
                        detail: "Sign in without a password, or with Apple's app",
                        sections: [SettingsSection(["passkeys", "passwords.apple"])]),
        ]),
        .privacy: SettingsPlan(sections: [
            SettingsSection([">clear", "shield", "privacy.cookieBanners"]),
            SettingsSection([">tracking", ">permissions", ">proxy", ">securedns", ">usage"]),
        ], subs: [
            SettingsSub(id: "clear", title: "Clear browsing data", icon: "trash",
                        detail: "History, cookies, sign-ins and cache",
                        sections: [SettingsSection(["group:clear"])]),
            SettingsSub(id: "tracking", title: "Tracking protection", icon: "eye.slash",
                        detail: "What sites can learn about you, and secure connections",
                        sections: [SettingsSection(["group:blocking"])]),
            SettingsSub(id: "permissions", title: "Site permissions", icon: "hand.raised",
                        detail: "Camera, microphone, location and notifications",
                        sections: [SettingsSection(["group:permissions"])]),
            SettingsSub(id: "proxy", title: "VPN and proxy", icon: "lock.shield",
                        detail: "Send Moyur's traffic another way",
                        sections: [SettingsSection(["part:proxy"])]),
            SettingsSub(id: "securedns", title: "Secure DNS", icon: "network.badge.shield.half.filled",
                        detail: "Keep the names of the sites you visit from the network",
                        sections: [SettingsSection(["part:securedns"])]),
            SettingsSub(id: "usage", title: "Usage reports", icon: "chart.bar",
                        detail: "What Moyur sends to help fix it, and the switch",
                        sections: [SettingsSection(["group:usage"])]),
        ]),
        .look: SettingsPlan(sections: [
            SettingsSection(["look", ">themes"]),
            SettingsSection(["tabs.layout", "bookmarks.bar", "pageZoom"]),
            SettingsSection([">newtab", ">buttons", ">sidebar", ">window"]),
        ], subs: [
            SettingsSub(id: "themes", title: "Themes", icon: "paintpalette",
                        detail: "Nineteen looks: arts, cities and plain",
                        sections: [SettingsSection(["part:themes"])]),
            SettingsSub(id: "newtab", title: "New tab page", icon: "plus.square",
                        detail: "Its picture, greeting, and what is on it",
                        sections: [SettingsSection(["group:themes"]),
                                   SettingsSection("On the page", ["home.grid", "home.store", "home.tiles"])]),
            SettingsSub(id: "buttons", title: "Buttons", icon: "square.grid.2x2",
                        detail: "Which buttons sit beside the address and the tabs",
                        sections: [SettingsSection(["helm.shown", "downloads.button", "sidebar.foldButton"])]),
            SettingsSub(id: "sidebar", title: "Tabs and sidebar", icon: "sidebar.left",
                        detail: "Site icons, taller rows, and hiding the sidebar",
                        sections: [SettingsSection("Tabs", ["glyph", "sidebar.hides", "sidebar.player", "tabs.highContrast", "tabs.pinCounts"]),
                                   SettingsSection("Tabs in the sidebar", ["sidebar.roomy"])]),
            SettingsSub(id: "window", title: "Window and motion", icon: "macwindow",
                        detail: "Glass, the page as a card, and animation",
                        sections: [SettingsSection(["window.glass", "layout.cards", "pages.dusk", "motion.instant"])]),
        ]),
        .search: SettingsPlan(sections: [
            SettingsSection(["search.engine", "search.suggest", "search.keywords"]),
            SettingsSection([">addressbar", ">anywhere"]),
        ], subs: [
            SettingsSub(id: "addressbar", title: "Address bar", icon: "character.cursor.ibeam",
                        detail: "What it shows, and what Return does",
                        sections: [SettingsSection("What it shows", ["address.shown", "tabs.address", "tabs.clickRenames"]),
                                   SettingsSection("Typing in it", ["group:search", "newtab.floating", "newtab.arc"])]),
            SettingsSub(id: "anywhere", title: "Search from any app", icon: "macwindow.on.rectangle",
                        detail: "A key that brings the address field up anywhere",
                        sections: [SettingsSection(["group:anywhere"])]),
        ]),
        .tabs: SettingsPlan(sections: [
            SettingsSection("Startup", ["start.fresh", "quit.confirm"]),
            SettingsSection("Tabs", ["tabs.newPlace", "tabs.newAfterLast", "tabs.undoReopens", "pins.preview", "tabs.shortcuts"]),
            SettingsSection([">opening", ">spaces", ">pins", ">links"]),
        ], subs: [
            SettingsSub(id: "opening", title: "Opening and closing", icon: "xmark.square",
                        detail: "Where you land when a tab opens or closes",
                        sections: [SettingsSection("Opening", ["group:newtabs"]), SettingsSection("Closing", ["tabs.keepWindow", "tabs.closeGoesBack"])]),
            SettingsSub(id: "spaces", title: "Spaces and profiles", icon: "rectangle.3.group",
                        detail: "Separate sets of tabs, or separate sign-ins",
                        sections: [SettingsSection(["group:spaces", "general.exportSpaces"])]),
            SettingsSub(id: "pins", title: "Pinned tabs", icon: "pin",
                        detail: "What a pin does when you click it or leave its site",
                        sections: [SettingsSection(["group:pins"])]),
            SettingsSub(id: "links", title: "Links from other apps", icon: "link",
                        detail: "Where a link from Mail or Slack opens",
                        sections: [SettingsSection(["group:links"])]),
        ]),
        .performance: SettingsPlan(sections: [
            SettingsSection("Memory", ["group:memory", "tabs.lazy"]),
            SettingsSection("Battery and speed", ["motion.light", "pages.120"]),
        ]),
        .ai: SettingsPlan(sections: [
            SettingsSection(["part:ai"]),
            SettingsSection([">agents"]),
        ], subs: [
            SettingsSub(id: "agents", title: "Coding agents", icon: "cursorarrow.rays",
                        detail: "Let Claude Code, Codex and others browse with your say-so",
                        sections: [SettingsSection("Letting agents in", ["group:agentsin"]),
                                   SettingsSection("While they work", ["group:agentwork"]),
                                   SettingsSection("Other programs", ["group:agentdoor"])]),
        ]),
        .downloads: SettingsPlan(sections: [
            SettingsSection(["downloads.folder", "downloads.ask", "downloads.open", "downloads.screenshots"]),
        ]),
        .languages: SettingsPlan(sections: [
            SettingsSection(["moyur.language", "translate.target"]),
            SettingsSection("Typing", ["group:typing"]),
        ]),
        .media: SettingsPlan(sections: [
            SettingsSection(["media.click", "float.own"]),
            SettingsSection([">video", ">reading", ">pagetools"]),
        ], subs: [
            SettingsSub(id: "video", title: "Video player", icon: "play.rectangle",
                        detail: "The floating video and its keys",
                        sections: [SettingsSection(["group:video"])]),
            SettingsSub(id: "reading", title: "Reading mode", icon: "doc.plaintext",
                        detail: "How an article looks with everything else gone",
                        sections: [SettingsSection(["group:reading"])]),
            SettingsSub(id: "pagetools", title: "Page tools", icon: "wrench.and.screwdriver",
                        detail: "Capturing a page",
                        sections: [SettingsSection(["group:pages"])]),
        ]),
        .keyboard: SettingsPlan(sections: [
            SettingsSection([">shortcuts", "group:mouse", "moyur.gestures"]),
            SettingsSection([">peek"]),
        ], subs: [
            SettingsSub(id: "shortcuts", title: "Keyboard shortcuts", icon: "command",
                        detail: "See every shortcut, and change any of them",
                        sections: [SettingsSection(["part:shortcuts"])]),
            SettingsSub(id: "peek", title: "Peek and Split View", icon: "rectangle.split.2x1",
                        detail: "Look at a link without leaving the page",
                        sections: [SettingsSection(["links.peek", "links.optionSplit"])]),
        ]),
        .extensions: SettingsPlan(sections: [SettingsSection(["part:extensions"])]),
        .about: SettingsPlan(sections: [
            SettingsSection(["part:about", "group:updates"]),
            SettingsSection("Finding your way", ["primer.on", "general.welcome", "hints.on"]),
        ]),
        .advanced: SettingsPlan(sections: [
            SettingsSection("For developers", ["advanced.check", "group:developer", "inspector.chrome"]),
            SettingsSection([">webpages", ">scrolling", ">pageextras", ">privatewindow", ">sites"]),
            SettingsSection("Start over", ["group:wayback"]),
        ], subs: [
            SettingsSub(id: "webpages", title: "Web pages", icon: "doc.richtext",
                        detail: "Smallest text, the Tab key, printing, JavaScript and loading",
                        sections: [SettingsSection("How pages are drawn", ["group:webpages"]),
                                   SettingsSection("Loading", ["group:loading", "downloads.lanes"])]),
            SettingsSub(id: "scrolling", title: "Scrolling and windows", icon: "computermouse",
                        detail: "The middle button, bounce, scroll bars, full screen and shared tabs",
                        sections: [SettingsSection("Scrolling and keys", ["autoscroll", "pages.bounce", "scrollbars.fade", "keys.backspaceBack"]),
                                   SettingsSection("Windows and full screen", ["tabs.mirror", "fullscreen.escapeTwice", "fullscreen.keepsWindow"]),
                                   SettingsSection("Several Macs", ["sync"])]),
            SettingsSub(id: "pageextras", title: "Page extras", icon: "paintbrush",
                        detail: "Your own styles, Hide Elements and Markdown copies",
                        sections: [SettingsSection(["sites.styles", "hiding.shapes", "reader.twins"])]),
            SettingsSub(id: "privatewindow", title: "Private window", icon: "eyeglasses",
                        detail: "When it locks, and where it searches",
                        sections: [SettingsSection(["group:privatewindow"])]),
            SettingsSub(id: "sites", title: "Sites with their own settings", icon: "globe",
                        detail: "Every site you changed something for, and Forget",
                        sections: [SettingsSection(["part:sites"])]),
        ]),
    ]

    static func plan(_ room: SettingsPanel.Room) -> SettingsPlan { plans[room] ?? SettingsPlan(sections: []) }

    /// The groups a part draws by itself, so their rows are on its page.
    private static let drawn: [String: String] = ["themes": "moyurtheme", "ai": "ai", "extensions": "extensions"]

    /// Every row named by its own id somewhere, so "group:" leaves it out.
    private static let named: Set<String> = Set(plans.values.flatMap { plan in
        (plan.sections + plan.subs.flatMap(\.sections)).flatMap(\.rows)
    }.filter { !$0.hasPrefix(">") && !$0.contains(":") })

    /// The rows a section's word stands for.
    static func items(for word: String) -> [SettingsItem] {
        if word.hasPrefix(">") { return [] }
        if word.hasPrefix("group:") { return items(in: String(word.dropFirst(6))).filter { !named.contains($0.id) } }
        if word.hasPrefix("part:") { return drawn[String(word.dropFirst(5))].map(items(in:)) ?? [] }
        return item(word).map { [$0] } ?? []
    }

    /// Where each row is.
    private static let places: [String: SettingsPanel.Place] = {
        var all: [String: SettingsPanel.Place] = [:]
        for room in SettingsPanel.Room.allCases {
            let plan = plan(room)
            all["privacy.dns"] = .init(.privacy, "securedns")
            for word in plan.sections.flatMap(\.rows) { for item in items(for: word) { all[item.id] = .init(room) } }
            for sub in plan.subs {
                for word in sub.sections.flatMap(\.rows) { for item in items(for: word) { all[item.id] = .init(room, sub.id) } }
            }
        }
        return all
    }()

    /// Where a row is; one only the find field shows, with its group.
    static func place(of item: SettingsItem) -> SettingsPanel.Place {
        places[item.id] ?? place(ofGroup: item.group) ?? .init(.you)
    }

    /// Where a group's rows are: the page of what is left of it when some
    /// went elsewhere, else of its first.
    static func place(ofGroup id: String) -> SettingsPanel.Place? {
        if let part = drawn.first(where: { $0.value == id })?.key { return place(ofWord: "part:" + part) }
        if let whole = place(ofWord: "group:" + id) { return whole }
        return items(in: id).lazy.compactMap { places[$0.id] }.first
    }

    private static func place(ofWord word: String) -> SettingsPanel.Place? {
        for room in SettingsPanel.Room.allCases {
            let plan = plan(room)
            if plan.sections.contains(where: { $0.rows.contains(word) }) { return .init(room) }
            if let sub = plan.subs.first(where: { $0.sections.contains { $0.rows.contains(word) } }) { return .init(room, sub.id) }
        }
        return nil
    }

    /// Every page and small page's path, in the rail's order.
    static let paths: [String] = SettingsPanel.Room.blocks.flatMap { $0 }.flatMap { room in
        [room.rawValue] + plan(room).subs.map { "\(room.rawValue)/\($0.id)" }
    }

    static func room(of item: SettingsItem) -> SettingsPanel.Room { place(of: item).room }

    /// The words on the way to a row: its page, and the small page if any.
    static func trail(_ place: SettingsPanel.Place) -> String {
        place.page.map { "\(place.room.title) \u{203A} \($0.title)" } ?? place.room.title
    }
}

/// A row that opens a small page: what it is, what is behind it, and ›.
struct SettingsLink: View {
    let icon: String
    let title: String
    let detail: String
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink.opacity(0.78))
                    .frame(width: 26, height: 26)
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: Round.chip, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.ink)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(hovering ? Palette.hover : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}
