import SwiftUI
import Observation

// Settings, simpler (0.3.1): six pages down the rail, General, Look, Tabs
// and spaces, Privacy, Tools and Advanced, each one short scroll of its
// groups under their headings, no tabs inside a page and nothing behind
// "More options". The rows most people never need are in Advanced, under
// the name of the group they belong to. Every option in the menu bar has a
// row too, by the same name. Moyur's own settings (language, theme, the
// dial, the tools, focus, gestures) are rows like any other, so Find a
// setting finds them too.

/// Which tab each section of Settings is on, and which cards have their
/// More options open: kept, so Settings opens where it was left.
@MainActor
@Observable
final class SettingsTabs {
    static let shared = SettingsTabs()
    private static let key = "settings.tabs"

    private var chosen: [String: String]
    /// Groups whose More options are open.
    private(set) var opened: Set<String> = []

    private init() {
        chosen = Store.settings.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    func tab(on page: SettingsPanel.Page) -> String? { chosen[page.rawValue] }

    /// A part of a page to bring into view as Settings draws it: a group,
    /// or a drawn part (shortcuts, moyurtheme, proxy, ai, extensions).
    var target: String?

    /// Settings at a group of a section: the page it is on is shown at it.
    func choose(_ tab: String, on page: SettingsPanel.Page) {
        target = tab
        guard chosen[page.rawValue] != tab else { return }
        chosen[page.rawValue] = tab
        Store.settings.set(chosen, forKey: Self.key)
    }

    func isOpen(_ group: String) -> Bool { opened.contains(group) }

    func toggle(_ group: String) {
        if opened.contains(group) { opened.remove(group) } else { opened.insert(group) }
    }

    /// A group with its More open, brought into view.
    func open(_ group: String) {
        opened.insert(group)
        target = group == "theme" ? "moyurtheme" : group
    }
}

/// A tab along the top of a section: one of its groups, or a part drawn by
/// itself (Shortcuts, Proxy).
struct SettingsTab: Identifiable, Equatable {
    let id: String
    let title: String
    let icon: String
}

extension SettingsIndex {
    /// Rows behind More options in their card: there for whoever wants
    /// them, out of the way of everyone else. A row whose parent is here
    /// goes with it.
    static let more: Set<String> = [
        // General
        "general.exportSpaces", "quit.confirm", "sync", "icloud.erase",
        "downloads.button", "downloads.screenshots", "downloads.open",
        // Appearance
        "inspector.chrome", "inspector.dark",
        "sidebar.slides", "sidebar.foldIcons", "layout.cardsFullScreen", "toolbar.left", "tabs.compact",
        "address.width", "scrollbars.fade",
        "sidebar.roomy", "sidebar.doorsUp", "sidebar.narrowIcons",
        "tabs.highContrast", "tabs.reading", "tabs.pinCounts", "tabs.give",
        "motion.light", "motion.downloads",
        // Tabs
        "tabs.frontBeside", "tabs.lazy", "tabs.popupWindows",
        "tabs.keepWindow", "tabs.closeGoesBack", "tabs.swipeBackCloses", "tabs.switcherBehindFirst", "tabs.switcherLeavesOutPins",
        "tabs.sleep.dim",
        "tabs.clickRenames",
        // Browsing
        "search.shift", "field.top",
        "links.little.tabs",
        "float.minimize", "meet.pip", "video.keys", "fullscreen.escapeTwice", "fullscreen.keepsWindow",
        "pages.capture", "hiding.shapes", "sites.styles", "pages.120",
        // Spaces & Pins
        "spaces.commandNumbers", "spaces.buttons", "spaces.links", "links.ask", "profiles.oneWindow",
        "pins.preview", "pins.folders", "pins.commandNewTab", "pins.linksNewTab",
        "commandbar",
        // Keyboard & Mouse
        "links.peek.stays", "links.optionSplit", "split.controls", "wheel.smooth", "pages.bounce", "swipe.history",
        "launcher.little",
    ]

    /// The older switches for the buttons beside the tabs, which Moyur's
    /// Tools row now holds with the rest (ToolChips): listed nowhere else.
    static let movedToTools: Set<String> = ["foot.shown", "downloads.button"]

    static func isMore(_ item: SettingsItem) -> Bool {
        if more.contains(item.id) { return true }
        guard let parent = item.parent, let above = SettingsIndex.item(parent), above.group == item.group else { return false }
        return isMore(above)
    }

    /// A group's name on its tab, where the heading is long.
    static let tabTitle: [String: String] = [
        "browser": "Your browser", "devices": "Sync", "theme": "Light and dark", "tablook": "Tabs",
        "themes": "New tab", "closing": "Closing", "tabbar": "Tab bar", "tabwindows": "Windows",
        "spaces": "Spaces", "opening": "Opening", "mouse": "Mouse and trackpad",
        "anywhere": "From any app", "permissions": "Permissions", "moyurtools": "Tools", "dial": "How much shows",
        "updates": "Feedback & news",
    ]

    /// The tabs along the top of a section.
    static func tabs(of page: SettingsPanel.Page) -> [SettingsTab] {
        var list = groups(of: page)
            // Light, dark or auto is drawn at the head of the Theme tab.
            .filter { $0.id != "theme" }
            .filter { $0.id == "moyurtheme" || !items(in: $0.id).isEmpty }
            .map { SettingsTab(id: $0.id, title: tabTitle[$0.id] ?? $0.title, icon: $0.icon) }
        if page == .keyboard {
            list.append(SettingsTab(id: "shortcuts", title: "Shortcuts", icon: "command"))
            list.append(SettingsTab(id: "proxy", title: "VPN and proxy", icon: "lock.shield"))
        }
        return list
    }

    /// The seven pages down the rail, and the groups each holds, in order. A
    /// part that isn't a group is drawn by itself: the theme gallery, VPN
    /// and proxy, AI, Extensions, Shortcuts. Advanced also holds, after its
    /// own, every row that waited behind More options elsewhere, under its
    /// group's name ("more.window").
    static let rooms: [(room: SettingsPanel.Room, parts: [String])] = [
        (.general, ["language", "browser", "downloads", "updates"]),
        (.look, ["moyurtheme", "dial", "window", "tablook", "themes", "motion"]),
        (.tabs, ["newtabs", "closing", "memory", "tabbar", "tabwindows", "spaces", "pins", "opening"]),
        (.browsing, ["search", "links", "reading", "video", "pages", "typing"]),
        (.privacy, ["blocking", "permissions", "clear", "usage", "passwords", "forms", "proxy"]),
        (.sync, ["devices"]),
        (.tools, ["moyurtools", "focus", "ai", "extensions", "developer"]),
        (.keyboard, ["mouse", "anywhere", "shortcuts"]),
        (.agents, ["agentsin", "agentwork", "agentdoor"]),
    ]

    /// The page a group is on. Light and dark is drawn with the theme.
    static func room(ofGroup id: String) -> SettingsPanel.Room {
        if id == "theme" { return .look }
        if let found = rooms.first(where: { $0.parts.contains(id) }) { return found.room }
        return group(id).map { SettingsPanel.Room.of($0.page) } ?? .general
    }

    /// The page a row is on: its group's.
    static func room(of item: SettingsItem) -> SettingsPanel.Room { room(ofGroup: item.group) }

    /// A page's parts, in order.
    static func parts(of room: SettingsPanel.Room) -> [String] {
        rooms.first { $0.room == room }?.parts ?? []
    }

    /// A part's heading: its group's name, the page it came from before an
    /// Advanced one's, or a drawn part's own.
    static func heading(_ part: String) -> (title: String, icon: String) {
        switch part {
        case "proxy": return ("VPN and proxy", "lock.shield")
        case "shortcuts": return ("Shortcuts", "command")
        case "ai": return ("AI", "text.bubble")
        case "extensions": return ("Extensions", "puzzlepiece.extension")
        case "updates": return ("About and updates", "info.circle")
        case "themes": return ("New tab", "photo.artframe")
        case "tablook": return ("Tabs", "textformat.size")
        default:
            if part.hasPrefix("more.") {
                let id = String(part.dropFirst(5))
                guard let group = group(id) else { return (id, "ellipsis") }
                return ("\(room(ofGroup: id).title) \u{203A} \(heading(id).title)", group.icon)
            }
            guard let group = group(part) else { return (part, "ellipsis") }
            return (group.title, group.icon)
        }
    }

    /// Moyur's own rows: the language, the theme and its maker, the dial,
    /// the tools, focus, and gestures.
    static let moyurItems: [SettingsItem] = [
        .init(id: "moyur.language", group: "language", icon: "character.bubble",
              title: "Language", detail: "Moyur's tools, the welcome and the greeting. The rest of the window is English for now",
              more: "English, twelve Indian languages (Hindi, Bengali, Marathi, Telugu, Tamil, Gujarati, Urdu, Kannada, Odia, Malayalam, Punjabi, Assamese) and Spanish, French, German, Portuguese, Italian, Russian, Japanese, Korean, Chinese, Arabic, Turkish, Indonesian, Vietnamese, Thai, Dutch, Polish, Ukrainian, Persian and Swahili. The words were written with care but not yet read by a native speaker of each.",
              keys: [DockStore.languageKey],
              words: ["language", "hindi", "bengali", "bangla", "marathi", "telugu", "tamil", "gujarati", "urdu", "kannada",
                      "odia", "oriya", "malayalam", "punjabi", "assamese", "indian", "translate", "interface",
                      "spanish", "español", "french", "français", "german", "deutsch", "portuguese", "português", "italian", "italiano",
                      "russian", "русский", "japanese", "日本語", "korean", "한국어", "chinese", "中文", "arabic", "العربية",
                      "turkish", "türkçe", "indonesian", "vietnamese", "thai", "dutch", "nederlands", "polish", "polski",
                      "ukrainian", "українська", "persian", "farsi", "فارسی", "swahili", "kiswahili"]
                  // Every language by its own name too, as the View menu lists it.
                  + L.languages.flatMap { [$0.native.lowercased(), $0.english.lowercased()] }),
        .init(id: "moyur.theme", group: "moyurtheme", icon: "paintpalette",
              title: "Theme", detail: "One look for the whole browser: pick one, or make your own",
              keys: [ThemeStore.key],
              // Each theme by its name too, as View › Theme lists them.
              words: ["theme", "colour", "color", "palette", "accent", "navarasa", "dark theme", "black", "oled"]
                  + MoyurTheme.all.map { $0.name.lowercased() }),
        .init(id: "moyur.themeMaker", group: "moyurtheme", icon: "paintbrush.pointed",
              title: "Make your own theme", detail: "Four colours for each look, worn by the window while you choose them",
              keys: [ThemeStore.customKey],
              words: ["custom theme", "create theme", "theme maker", "share theme", "import theme", "moyurtheme", "export theme"]),
        .init(id: "moyur.dial", group: "dial", icon: "dial.medium",
              title: "How much Moyur shows", detail: "From the page alone to every tool and the bookmarks bar, in one turn",
              more: "Each stop sets which tools show beside the tabs, the bookmarks bar, and whether the tabs are folded away. Change any of those after, and the rest stays as the stop left it.",
              keys: [DockStore.stopKey], words: ["dial", "preset", "minimal", "lean", "bloat", "loaded", "everything", "calm", "power", "simple"],
              kind: .wide),
        .init(id: "moyur.tools", group: "moyurtools", icon: "square.grid.2x2",
              title: "Buttons beside the tabs", detail: "Every button the tabs keep in reach, Moyur's tools and the tabs' own",
              more: "At the foot of the column, a row each with its name while there is room, or at the far end of the strip across the top. Bookmarks, Downloads, Extensions and Profile stay in the menus when their buttons are off; Downloads also shows while a file is coming in.",
              keys: [DockStore.toolsKey, "downloads.button", "foot.extensions.hidden", "foot.bookmarks.hidden", "foot.profile.hidden"],
              words: ["history", "focus", "theme", "reader", "read aloud", "settings button", "tools", "shortcuts", "keyboard",
                      "downloads button", "bookmarks button", "extensions button", "puzzle", "profile", "buttons under the column", "foot",
                      "dock", "toolbar"],
              kind: .wide),
        .init(id: "moyur.tools.menu", group: "moyurtools", icon: "square.grid.2x2",
              title: "Tools in one menu", detail: "One Tools button beside the tabs for History, Notes, Focus and the rest",
              more: "Off, each tool you picked has a button of its own. Bookmarks and Downloads keep theirs either way.",
              keys: [DockStore.menuKey], words: ["tools menu", "toolbar", "clutter", "buttons", "fewer buttons", "more"]),
        .init(id: "moyur.note.readAloud", group: "moyurtools", icon: "waveform",
              title: "Read aloud", detail: "A tool: the Mac's own voices read the page, in its own language",
              words: ["speak", "voice", "tts", "text to speech", "listen"], kind: .note, findOnly: true),
        .init(id: "moyur.focus", group: "focus", icon: "timer",
              title: "Focus session", detail: "A quiet stretch, with a ring that empties as the time goes",
              words: ["focus", "pomodoro", "timer", "concentrate", "study", "work"]),
        .init(id: "moyur.focus.minutes", group: "focus", icon: "hourglass",
              title: "Length", detail: "How long a focus session lasts",
              keys: [DockStore.focusLengthKey], words: ["minutes", "pomodoro", "duration"]),
        .init(id: "moyur.focus.quiet", group: "focus", icon: "speaker.slash",
              title: "Quiet during focus", detail: "Sites that don't open while a session runs",
              keys: [DockStore.quietKey], words: ["block", "distraction", "youtube", "social", "quiet", "instagram", "reddit"],
              kind: .wide),
        .init(id: "moyur.breaks", group: "focus", icon: "cup.and.saucer",
              title: "Remind me to take breaks", detail: "A word after an hour of steady use",
              keys: [DockStore.breaksKey], words: ["break", "rest", "health", "eyes", "reminder"]),
        .init(id: "moyur.greeting", group: "themes", icon: "sun.horizon",
              title: "Greeting on new tabs", detail: "Good morning, the time and the date over the address field",
              keys: [DockStore.greetingKey], words: ["greeting", "clock", "time", "date", "good morning", "new tab"]),
        .init(id: "moyur.gestures", group: "mouse", icon: "hand.draw",
              title: "Swipes and edge reveal", detail: "Off, everything has a button. On, swipes go back, change spaces, show tabs",
              more: "With this off, Back and Forward, the space buttons and Show Tabs do what the swipes and the window's edge did. Turn it on to have both.",
              keys: [DockStore.gesturesKey], words: ["gesture", "swipe", "trackpad", "edge", "reveal", "magic mouse", "two fingers"]),
    ]
}

/// The control of one of Moyur's own rows.
struct MoyurSettingControl: View {
    let id: String
    @ObservedObject var browser: Browser

    var body: some View {
        let store = DockStore.shared
        switch id {
        case "moyur.language":
            Picker("", selection: Binding(get: { store.language }, set: { store.speak($0) })) {
                LanguageChoices()
            }
            .labelsHidden()
            .fixedSize()
        case "moyur.theme":
            Picker("", selection: Binding(get: { ThemeStore.shared.chosenID }, set: { ThemeStore.shared.select($0) })) {
                ForEach(ThemeStore.shared.groups, id: \.self) { group in
                    Section(group) {
                        ForEach(ThemeStore.shared.themes.filter { $0.group == group }) { Text($0.name).tag($0.id) }
                    }
                }
            }
            .labelsHidden()
            .fixedSize()
        case "moyur.themeMaker":
            Pill("New Theme…") { ThemeGallery.makeNew() }
        case "moyur.dial":
            DialStops(browser: browser)
        case "moyur.tools":
            ToolChips(prefs: browser.prefs)
        case "moyur.tools.menu":
            Switch(on: Binding(get: { store.inMenu }, set: { store.collect($0) }))
        case "moyur.focus":
            if let ends = store.focusEnds {
                HStack(spacing: 8) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = max(0, Int(ends.timeIntervalSince(context.date)))
                        Text(String(format: "%d:%02d left", left / 60, left % 60))
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(Palette.muted)
                    }
                    Pill("Stop") { store.toggleFocus() }
                }
            } else {
                Pill("Start", filled: true) { store.toggleFocus() }
            }
        case "moyur.focus.minutes":
            Picker("", selection: Binding(get: { store.focusLength }, set: { store.setFocusLength($0) })) {
                ForEach(DockStore.focusLengths, id: \.self) { Text("\($0) minutes").tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        case "moyur.focus.quiet":
            QuietSites()
        case "moyur.breaks":
            Switch(on: Binding(get: { store.breaks }, set: { store.allowBreaks($0) }))
        case "moyur.greeting":
            Switch(on: Binding(get: { store.greets }, set: { store.greet($0) }))
        case "moyur.gestures":
            Switch(on: Binding(get: { store.gestures }, set: { store.allowGestures($0) }))
        default:
            EmptyView()
        }
    }
}

/// The dial's five stops as small pictures, from the page alone to
/// everything with its name.
struct DialStops: View {
    @ObservedObject var browser: Browser

    var body: some View {
        let store = DockStore.shared
        // Onto a second line in a narrow window, as Pictures does.
        FlowRow(spacing: 10) {
            ForEach(DockStore.Stop.allCases) { stop in
                let on = store.stop == stop
                Button { withAnimation(Motion.settle) { store.turn(to: stop, in: browser) } } label: {
                    VStack(spacing: 6) {
                        StopPicture(stop: stop)
                            .frame(width: 76, height: 50)
                            .background(Palette.frame, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(on ? Palette.accent : Palette.hairline, lineWidth: on ? 2 : 1))
                        HStack(spacing: 4) {
                            if on { ChosenEye(size: 9) }
                            Text(stop.title)
                                .font(.system(size: 11.5, weight: on ? .medium : .regular))
                                .foregroundStyle(on ? Palette.ink : Palette.muted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .frame(width: 80)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(stop.title)\(on ? ", chosen" : "")")
            }
        }
    }
}

/// A stop of the dial drawn: more of the column's tools the further it
/// goes, named rows from Power, and the bookmarks bar at Everything.
private struct StopPicture: View {
    let stop: DockStore.Stop

    var body: some View {
        let level = DockStore.Stop.allCases.firstIndex(of: stop) ?? 0
        HStack(spacing: 3) {
            if level >= 1 {
                VStack(alignment: .leading, spacing: 2.5) {
                    ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 1).fill(Palette.faint).frame(height: 3) }
                    Spacer(minLength: 0)
                    if level >= 3 {
                        ForEach(0..<3, id: \.self) { _ in
                            HStack(spacing: 2) {
                                Circle().fill(Palette.accent.opacity(0.8)).frame(width: 3, height: 3)
                                RoundedRectangle(cornerRadius: 1).fill(Palette.muted).frame(width: 9, height: 2)
                            }
                        }
                    } else {
                        HStack(spacing: 2) {
                            ForEach(0..<(level + 1), id: \.self) { _ in Circle().fill(Palette.muted).frame(width: 3, height: 3) }
                        }
                    }
                }
                .frame(width: 16)
                .padding(.vertical, 4)
            }
            VStack(spacing: 2) {
                if level == 4 { RoundedRectangle(cornerRadius: 1).fill(Palette.faint).frame(height: 3) }
                RoundedRectangle(cornerRadius: 3).fill(Palette.ground)
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 2) {
                            RoundedRectangle(cornerRadius: 1).fill(Palette.muted).frame(width: 18, height: 2.5)
                            RoundedRectangle(cornerRadius: 1).fill(Palette.faint).frame(width: 24, height: 2)
                        }
                        .padding(4)
                    }
            }
            .padding(.vertical, 4)
        }
        .padding(.horizontal, 4)
    }
}

/// Every button beside the tabs, as a chip that is on or off: the tabs'
/// own (bookmarks, downloads, extensions, profile), then Moyur's tools.
private struct ToolChips: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        let store = DockStore.shared
        FlowRow(spacing: 8) {
            chip("bookmark", L.t("dock.bookmarks"), on: !prefs.hidesBookmarksDoor) { prefs.hidesBookmarksDoor.toggle() }
            chip("arrow.down.circle", L.t("dock.downloads"), on: prefs.alwaysShowsDownloads) { prefs.alwaysShowsDownloads.toggle() }
            chip("puzzlepiece.extension", "Extensions", on: !prefs.hidesExtensionsDoor) { prefs.hidesExtensionsDoor.toggle() }
            chip("person.crop.circle", "Profile", on: !prefs.hidesProfileDoor) { prefs.hidesProfileDoor.toggle() }
            ForEach(DockStore.Tool.offered) { tool in
                chip(tool.symbol, tool.title, on: store.tools.contains(tool)) { store.toggle(tool) }
            }
        }
    }

    /// One button: a tick, its icon and its name, quiet either way, so a
    /// row of thirteen reads as a list to choose from rather than a wall.
    private func chip(_ symbol: String, _ title: String, on: Bool, _ flip: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.glide) { flip() } } label: {
            HStack(spacing: 8) {
                Tick(state: on ? .on : .off)
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(on ? Palette.ink : Palette.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(on ? Palette.wash : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "on" : "off")
    }
}

/// The sites a focus session keeps quiet: each with a button to let it
/// go, and a field to add another.
private struct QuietSites: View {
    @State private var adding = ""

    var body: some View {
        let store = DockStore.shared
        VStack(alignment: .leading, spacing: 8) {
            FlowRow(spacing: 6) {
                ForEach(store.quietSites, id: \.self) { site in
                    HStack(spacing: 4) {
                        Text(site).font(.system(size: 11.5)).foregroundStyle(Palette.ink)
                        Button { store.toggleQuiet(site) } label: {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Palette.muted)
                                .frame(width: 14, height: 14).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Let \(site) open during focus")
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 4)
                    .frame(height: 24)
                    .background(Palette.wash, in: Capsule())
                }
            }
            HStack(spacing: 6) {
                TextField("Add a site, like news.example.com", text: $adding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .frame(maxWidth: 260)
                    .onSubmit(add)
                Pill("Add") { add() }
                    .disabled(DockStore.site(of: URL(string: "https://" + typedHost)) == nil)
            }
        }
    }

    private var typedHost: String {
        var text = adding.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let url = URL(string: text), let host = url.host { text = host }
        return text.split(separator: "/").first.map(String.init) ?? ""
    }

    private func add() {
        guard let site = DockStore.site(of: URL(string: "https://" + typedHost)), site.contains("."),
              !DockStore.shared.isQuiet(site) else { adding = ""; return }
        DockStore.shared.toggleQuiet(site)
        adding = ""
    }
}

/// Views in rows that wrap to the width they are given.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { y += line + spacing; x = 0; line = 0 }
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { y += line + spacing; x = bounds.minX; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}

/// The tabs along the top of a section, as the rail's own white slides
/// from one to the next.
struct SettingsTabBar: View {
    let tabs: [SettingsTab]
    @Binding var selection: String
    @Namespace private var slide

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar
            ScrollView(.horizontal, showsIndicators: false) { bar }
        }
    }

    private var bar: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                let on = tab.id == selection
                Button { withAnimation(Motion.settle) { selection = tab.id } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.icon).font(.system(size: 10.5, weight: .medium))
                        Text(tab.title).font(.system(size: 12, weight: on ? .medium : .regular))
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(on ? Palette.ink : Palette.muted)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Palette.ground)
                                .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "tab", in: slide)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// The last line of a group's card: More, and how many rows wait under it.
/// Clicked, they open in the card below it; clicked again, they fold away.
struct MoreFold: View {
    let open: Bool
    let count: Int
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Text(open ? "Fewer" : "More")
                    .font(.system(size: 12, weight: .medium))
                if !open {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Palette.muted.opacity(0.14)))
                }
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(open ? "Fold these settings away" : "\(count) more setting\(count == 1 ? "" : "s") here")
        .accessibilityLabel(open ? "Fewer settings" : "\(count) more settings")
    }
}
