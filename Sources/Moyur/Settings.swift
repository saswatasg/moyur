import SwiftUI

/// Everything there is to set. Sections down the left, under a field that
/// finds any setting by its words (⌘F); one section at a time on the right,
/// in titled groups, each a card of rows. A row says what it is with a small
/// icon and a line of plain words, the rest behind its (i). Every row of a
/// card stands at the same level, hairlines from edge to edge; a row that
/// only counts while another is on is only there while it counts. Every
/// row comes from SettingsIndex, so what the find field finds is exactly
/// what the sections hold.
struct SettingsPanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// The section the tab's address names (moyur://settings/privacy),
    /// when Settings is a tab: asked for again, it moves there.
    var asked: String? = nil
    /// Words already in Find a setting when it opens (previews).
    var found: String? = nil
    /// The Settings tab this is drawn in: what Find a setting holds is kept
    /// for it, as only the tab on screen is drawn and going to another tab
    /// took the panel, and the words, away (#1655).
    var tabID: UUID? = nil
    @Environment(\.asTab) private var asTab

    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var shield = Shield.shared
    @ObservedObject private var sync = Sync.shared
    @ObservedObject private var icloud = ICloudSync.shared
    @ObservedObject private var usage = UsageReports.shared
    /// The keys rows name, as Settings › Advanced › Shortcuts has them now.
    @ObservedObject private var shortcuts = ShortcutStore.shared
    @State private var isDefault = Links.isDefault
    /// Whether Moyur opens email links, and which app does now.
    @State private var mailDefault = Mail.isDefault
    @State private var mailHandler = Mail.handlerName
    /// A site shortcut being written, kept out of Preferences until it's saved.
    @State private var draft: Keyword?
    @State private var page: Page = Page.named(Store.settings.string(forKey: "settings.page") ?? "") ?? .general
    /// The chosen section's white, slid from one to the next as the tab
    /// column slides its live tab's (Side.swift).
    @Namespace private var chosen
    /// What is typed in Find a setting.
    @State private var query = ""
    @FocusState private var finding: Bool
    /// A row gone to from a result, lit for a moment.
    @State private var lit: String?

    enum Page: String, CaseIterable, Identifiable {
        case general, appearance, tools, tabs, browsing, spaces, passwords, privacy, sync, ai, extensions, keyboard, agents, about
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return "General"
            case .appearance: return "Appearance"
            case .tools: return "Tools & Focus"
            case .tabs: return "Tabs"
            case .browsing: return "Browsing"
            case .spaces: return "Spaces & Pins"
            case .passwords: return "Passwords"
            case .privacy: return "Privacy"
            case .sync: return "Sync and backup"
            case .ai: return "AI"
            case .extensions: return "Extensions"
            case .keyboard: return "Keyboard & Mouse"
            case .agents: return "Agents"
            case .about: return "About"
            }
        }
        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .appearance: return "paintbrush"
            case .tools: return "slider.horizontal.3"
            case .tabs: return "square.on.square"
            case .browsing: return "globe"
            case .spaces: return "square.stack"
            case .passwords: return "key"
            case .privacy: return "hand.raised"
            case .sync: return "icloud"
            case .ai: return "text.bubble"
            case .extensions: return "puzzlepiece.extension"
            case .keyboard: return "keyboard"
            case .agents: return "cursorarrow.rays"
            case .about: return "info.circle"
            }
        }
        /// A section by its name in an address or in the settings file,
        /// the old names included: Downloads is in General now, Shortcuts
        /// is Keyboard & Mouse.
        static func named(_ name: String) -> Page? {
            switch name.lowercased() {
            case "downloads", "language": return .general
            case "shortcuts", "mouse": return .keyboard
            // Moyur: Themes went into Appearance; the tools and focus have a section.
            case "themes", "theme": return .appearance
            case "dial": return .appearance
            case "focus", "dock": return .tools
            case "icloud", "backup", "devices": return .sync
            case "proxy", "vpn": return .privacy
            default: return Page(rawValue: name.lowercased())
            }
        }
        /// The rail's three blocks: the browser, your data and tools, About.
        static var blocks: [[Page]] {
            [[.general, .appearance, .tools, .tabs, .browsing, .spaces],
             [.passwords, .privacy, .sync] + (AI.shipped ? [.ai] : []) + [.extensions, .keyboard, .agents],
             [.about]]
        }
    }

    /// The pages down the rail: six (0.3.1), and Agents (0.4). Each
    /// gathers the groups of the sections above, in one short scroll, with
    /// no tabs inside it and nothing behind More options: what was there is
    /// in Advanced. The
    /// sections still name a row's family (its control) and the page asked
    /// for by name (moyur://settings/passwords opens Privacy).
    /// Each page is named for what it is about, in plain words, and holds
    /// everything on that and nothing else (2026-12-14). A group's rows most
    /// people never need wait under More in the group's own card, not on a
    /// page of leftovers.
    enum Room: String, CaseIterable, Identifiable {
        case general, look, tabs, browsing, privacy, sync, tools, keyboard, agents
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return "Basics"
            case .look: return "How it looks"
            case .tabs: return "Tabs and windows"
            case .browsing: return "Browsing the web"
            case .privacy: return "Privacy and passwords"
            case .sync: return "Sync and backup"
            case .tools: return "Tools"
            case .keyboard: return "Keyboard and mouse"
            case .agents: return "Agents"
            }
        }
        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .look: return "paintbrush"
            case .tabs: return "square.on.square"
            case .browsing: return "globe"
            case .privacy: return "hand.raised"
            case .sync: return "icloud"
            case .tools: return "slider.horizontal.3"
            case .keyboard: return "keyboard"
            case .agents: return "cursorarrow.rays"
            }
        }
        /// The section that stands for it, kept as the page Settings is on.
        var home: Page {
            switch self {
            case .general: return .general
            case .look: return .appearance
            case .tabs: return .tabs
            case .browsing: return .browsing
            case .privacy: return .privacy
            case .sync: return .sync
            case .tools: return .tools
            case .keyboard: return .keyboard
            case .agents: return .agents
            }
        }
        /// Where a section asked for by name is.
        static func of(_ page: Page) -> Room {
            switch page {
            case .general, .about: return .general
            case .appearance: return .look
            case .tabs, .spaces: return .tabs
            case .browsing: return .browsing
            case .passwords, .privacy: return .privacy
            case .sync: return .sync
            case .tools, .ai, .extensions: return .tools
            case .keyboard: return .keyboard
            case .agents: return .agents
            }
        }
        /// The rail's two blocks: the everyday pages, then the ones for
        /// tools, keys and agents.
        static let blocks: [[Room]] = [[.general, .look, .tabs, .browsing, .privacy, .sync], [.tools, .keyboard, .agents]]
    }

    /// The page on screen.
    private var room: Room { Room.of(page) }

    private static let rail: CGFloat = 232
    private static let column: CGFloat = 600
    private static let width: CGFloat = 720
    private static let height: CGFloat = 540
    /// Where a row's words start, past its icon. What goes under a row's
    /// words (pictures, lists, fields) starts there too.
    static let textInset: CGFloat = 52
    /// A list under a row's words starts this far in, its lines adding
    /// their own 14 to reach textInset.
    static let listInset: CGFloat = textInset - 14

    var body: some View {
        Group {
            if asTab { tabbed } else { card }
        }
        .onChange(of: browser.settingsFind) { _, _ in finding = true }
        // Find a setting takes the keys as Settings opens, as System
        // Settings' search does: type a setting's name at once (#1611).
        // A turn later, once the tab has taken the window's keys.
        .onAppear {
            if let found { query = found } else if let tabID, let kept = browser.settingsQueries[tabID] { query = kept }
            DispatchQueue.main.async { finding = true }
        }
        .onChange(of: query) { _, words in
            if let tabID { browser.settingsQueries[tabID] = words.isEmpty ? nil : words }
        }
    }

    /// In a tab of its own (see InternalPages.swift): the sections down the
    /// left, the window's whole height, and the section down the middle of
    /// the rest.
    private var tabbed: some View {
        HStack(spacing: 0) {
            pages
            Rectangle().fill(Palette.hairline).frame(width: 1)
            content
                .padding(.top, 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { follow(asked) }
        .onChange(of: asked) { _, asked in follow(asked) }
        .onChange(of: page) { _, page in
            Store.settings.set(page.rawValue, forKey: "settings.page")
            browser.settingsMoved(to: page)
        }
    }

    private func follow(_ asked: String?) {
        guard let asked, let wanted = Page.named(asked), wanted != .ai || AI.shipped else { return }
        // A section that is a part of its page (AI, Extensions, Shortcuts)
        // is scrolled to there.
        switch asked.lowercased() {
        case "ai", "extensions", "shortcuts", "proxy", "vpn", "passwords", "about":
            SettingsTabs.shared.target = ["vpn": "proxy", "about": "updates"][asked.lowercased()] ?? asked.lowercased()
        default: break
        }
        guard wanted != page else { return }
        page = wanted
    }

    private var card: some View {
        HStack(spacing: 0) {
            pages
            Rectangle().fill(Palette.hairline).frame(width: 1)
            content
        }
        .frame(width: SettingsPanel.width, height: SettingsPanel.height)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 34, y: 12)
        .onChange(of: page) { _, page in Store.settings.set(page.rawValue, forKey: "settings.page") }
    }

    // MARK: - the rail

    private var hits: [SettingsItem] { SettingsIndex.find(query) }
    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var pages: some View {
        let counts = Dictionary(grouping: hits, by: { SettingsIndex.room(of: $0) }).mapValues(\.count)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Settings")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 10)
                .padding(.top, 14)
                .padding(.bottom, 10)
            FindField(text: $query, focus: $finding)
                .padding(.bottom, 10)
            ForEach(Array(Room.blocks.enumerated()), id: \.offset) { index, block in
                if index > 0 {
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                }
                ForEach(block) { item in
                    PageRow(title: item.title, icon: item.icon, on: !searching && room == item,
                            count: searching ? counts[item] ?? 0 : nil, chosen: chosen) {
                        query = ""
                        page = item.home
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .animation(slide, value: page)
        .padding(8)
        .frame(width: SettingsPanel.rail, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.wash.opacity(0.45), in: Rectangle())
    }

    /// The white's move: the tab column's glide, a touch longer, settling
    /// without a bounce, so the eye follows it down the rail. None with
    /// Reduce Motion, and a plain ease in Low Power Mode, as glide.
    private var slide: Animation? {
        Motion.reduced ? nil : Motion.light ? .easeOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.86)
    }

    /// Find a setting: the wash, the glass, ⌘F beside it until something
    /// is typed. Escape empties it, and then lets go.
    private struct FindField: View {
        @Binding var text: String
        var focus: FocusState<Bool>.Binding

        var body: some View {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.muted)
                ZStack(alignment: .leading) {
                    if text.isEmpty {
                        Text("Find a setting").foregroundStyle(Palette.muted.opacity(0.8))
                    }
                    TextField("", text: $text)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Palette.ink)
                        .focused(focus)
                        // Escape empties it; empty, it lets go of the keys,
                        // for Tab and the arrows to move around Settings.
                        .onExitCommand { if text.isEmpty { focus.wrappedValue = false } else { text = "" } }
                        .accessibilityLabel("Find a setting")
                }
                .font(.system(size: 12.5))
                if text.isEmpty {
                    Text("⌘F")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(Palette.muted.opacity(0.8))
                } else {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.faint)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(Palette.ground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        }
    }

    private struct PageRow: View {
        let title: String
        let icon: String
        let on: Bool
        /// While searching: how many rows of this section match.
        let count: Int?
        let chosen: Namespace.ID
        let act: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: act) {
                HStack(spacing: 9) {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 16)
                    Text(title)
                        .font(.system(size: 13, weight: on ? .medium : .regular))
                    Spacer(minLength: 0)
                    if let count, count > 0 {
                        Text("\(count)")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(Palette.ground, in: Capsule())
                    }
                }
                .foregroundStyle(on ? Palette.ink : (hovering ? Palette.ink.opacity(0.75) : Palette.muted))
                .opacity(count == 0 ? 0.4 : 1)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background {
                    if on {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Palette.ground)
                            .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
                            .matchedGeometryEffect(id: "chosen", in: chosen)
                    } else if hovering {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Palette.hover)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }

    // MARK: - the page

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if !searching {
                    Image(systemName: room.icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                }
                Text(searching ? "Settings matching “\(query.trimmingCharacters(in: .whitespaces))”" : room.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer()
                if !asTab {
                    Door(icon: "xmark", help: "Done   esc") { browser.tuning = false }
                }
            }
            .padding(.bottom, 14)
            .padding(.horizontal, 24)
            .frame(maxWidth: asTab ? SettingsPanel.column : .infinity)
            .frame(maxWidth: .infinity)

            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if searching { results } else { roomBody(room) }
                    }
                    .environment(\.ruleInset, 0)
                    .padding(.bottom, 24)
                    // Keep the rows narrow, not the scroll view: the empty
                    // space beside them must receive scrolling too.
                    .padding(.horizontal, 24)
                    .frame(maxWidth: asTab ? SettingsPanel.column : .infinity)
                    .frame(maxWidth: .infinity)
                }
                .onAppear { DispatchQueue.main.async { arrive(reader) } }
                .onChange(of: SettingsTabs.shared.target) { _, _ in DispatchQueue.main.async { arrive(reader) } }
            }
            // A page of its own opens at its top. One scroll view kept for
            // them all opened Tabs as far down as General had been read.
            .id(searching ? "found" : room.rawValue)
        }
        .padding(.top, 18)
        .padding(.bottom, 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// A row gone to, or a part asked for (Change shortcuts…, a theme
    /// being made, moyurtheme), brought into view once the page is drawn.
    private func arrive(_ reader: ScrollViewProxy) {
        if let lit {
            reader.scrollTo(lit, anchor: .center)
        } else if let target = SettingsTabs.shared.target {
            reader.scrollTo("part." + target, anchor: .top)
            SettingsTabs.shared.target = nil
        }
    }

    /// A page: its parts one under another, each under its heading.
    @ViewBuilder
    private func roomBody(_ room: Room) -> some View {
        ForEach(SettingsIndex.parts(of: room), id: \.self) { id in
            part(id, in: room)
        }
    }

    @ViewBuilder
    private func part(_ id: String, in room: Room) -> some View {
        let head = SettingsIndex.heading(id)
        switch id {
        case "ai":
            if AI.shipped {
                titled(id, head) { AISettings(browser: browser, prefs: prefs) }
            }
        case "extensions":
            titled(id, head) { ExtensionsPage(browser: browser) }
        case "shortcuts":
            titled(id, head) { ShortcutsPage(browser: browser, store: .shared, prefs: prefs) }
        case "proxy":
            titled(id, head) {
                Card { VPNSettings() }
                Card { ProxySettings() }
            }
        case "moyurtheme":
            // Light, dark or auto first, then every theme.
            titled(id, head) {
                if let looks = SettingsIndex.group("theme"), !rows(of: looks.id, in: room).isEmpty { card(looks, in: room) }
                ThemeGallery()
                    .padding(.top, 6)
            }
        case "updates":
            if let group = SettingsIndex.group(id) {
                titled(id, head) {
                    aboutHeader
                    card(group, in: room)
                }
            }
        default:
            let groupID = id.hasPrefix("more.") ? String(id.dropFirst(5)) : id
            if let group = SettingsIndex.group(groupID), !rows(of: groupID, in: room).isEmpty {
                titled(id, head) { card(group, in: room) }
            }
        }
    }

    /// A part under its heading, marked for arrive(_:).
    private func titled<Body: View>(_ id: String, _ head: (title: String, icon: String),
                                    @ViewBuilder _ body: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: head.icon).font(.system(size: 10.5, weight: .medium))
                Text(head.title).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(Palette.muted)
            .padding(.leading, 2)
            .accessibilityAddTraits(.isHeader)
            body()
        }
        .id("part." + id)
    }

    /// A group's rows: every one of them, on the group's own page.
    private func rows(of group: String, in room: Room) -> [SettingsItem] {
        SettingsIndex.items(in: group).filter(shown)
    }

    /// One group's card: the rows most people want, then More, which opens
    /// on the rest in the same card.
    private func card(_ group: SettingsGroup, in room: Room) -> some View {
        let all = rows(of: group.id, in: room)
        let main = all.filter { !SettingsIndex.isMore($0) }
        let extra = all.filter(SettingsIndex.isMore)
        let open = SettingsTabs.shared.isOpen(group.id)
        return Card {
            rows(main, searched: false)
            if !extra.isEmpty {
                if !main.isEmpty { Rule() }
                MoreFold(open: open, count: extra.count) {
                    withAnimation(Motion.quick) { SettingsTabs.shared.toggle(group.id) }
                }
                if open {
                    Rule()
                    rows(extra, searched: false)
                }
            }
        }
    }

    /// In its section, a dependent row is there only while it counts.
    private func shown(_ item: SettingsItem) -> Bool { SettingsIndex.applies(item, prefs) }

    private func rows(_ items: [SettingsItem], searched: Bool) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            if index > 0 { Rule() }
            row(item)
            after(item, searched: searched)
        }
    }

    private func row(_ item: SettingsItem) -> some View {
        let counts = SettingsIndex.applies(item, prefs)
        // The switch that swaps ⌘1–⌘9 and ⌃1–⌃9 names both as they were.
        let relabel: (String) -> String = item.id == "spaces.commandNumbers" ? { $0 } : shortcuts.relabel
        return SettingRow(
            icon: item.icon,
            title: relabel(title(of: item)),
            detail: relabel(counts ? detail(of: item) : SettingsIndex.needs(item)),
            more: counts ? item.more.map(relabel) : nil,
            wide: item.kind == .wide,
            lit: lit == item.id
        ) {
            control(item)
        }
        .disabled(!counts)
        .opacity(counts ? 1 : 0.5)
        .id(item.id)
    }

    // MARK: - found

    @ViewBuilder
    private var results: some View {
        let all = hits
        if all.isEmpty {
            Card { Nothing("No setting called that. Try other words, like dark, tabs or video") }
        }
        // What is always there and has nothing to set comes apart, after
        // the settings: among them its row with no switch read as a setting
        // gone missing (idea 483).
        let found = all.filter { $0.kind != .note }
        let always = all.filter { $0.kind == .note }
        let byGroup = Dictionary(grouping: found, by: \.group)
        ForEach(SettingsIndex.groups.filter { byGroup[$0.id] != nil }) { group in
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    let first = byGroup[group.id]?.first
                    let there = first.map(SettingsIndex.room(of:)) ?? SettingsIndex.room(ofGroup: group.id)
                    query = ""
                    page = there.home
                    if let first, SettingsIndex.isMore(first) { SettingsTabs.shared.open(group.id) }
                    SettingsTabs.shared.target = group.id == "theme" ? "moyurtheme" : group.id
                    lit = first?.findOnly == false ? first?.id : nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { withAnimation(Motion.quick) { lit = nil } }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: group.icon).font(.system(size: 10.5, weight: .medium))
                        Text("\(SettingsIndex.room(ofGroup: group.id).title) › \(group.title)")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).opacity(0.6)
                    }
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(SettingsIndex.room(ofGroup: group.id).title) at \(group.title)")
                Card { rows(byGroup[group.id] ?? [], searched: true) }
            }
        }
        if !always.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle").font(.system(size: 10.5, weight: .medium))
                    Text("Always on, nothing to set")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Palette.muted)
                .padding(.leading, 2)
                Card { rows(always, searched: true) }
            }
        }
    }

    // MARK: - words that change

    private func title(of item: SettingsItem) -> String {
        switch item.id {
        case "updates.version": return versionTitle
        // ⌃ while it picks the tabs (Settings › Tabs and spaces).
        case "tabs.shortcuts" where prefs.usesSpaces && prefs.spacesOnCommand: return "Show tab numbers while ⌃ is held"
        // Moyur: with gestures off the edge brings nothing; the button does.
        case "sidebar.hides" where !DockStore.shared.gestures: return "Keep the column folded away"
        default: return item.title
        }
    }

    private func detail(of item: SettingsItem) -> String {
        switch item.id {
        case "general.default":
            return isDefault ? "Moyur is the default browser on this Mac" : item.detail
        case "mail.default":
            if mailDefault { return "Email links from other apps open here" }
            return mailHandler.map { "Email links from other apps go to \($0) now" } ?? item.detail
        case "downloads.folder":
            return prefs.downloads.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        case "sync": return icloud.on ? "Off while Sync with iCloud is on" : sync.on ? sync.summary : item.detail
        case "icloud": return icloud.summary(folderSyncOn: sync.on, otherwise: item.detail)
        case "search.engine": return searchDetail
        case "search.shift": return shiftDetail
        case "search.suggest": return suggestDetail
        case "search.keywords": return keywordDetail
        case "passwords.save": return savingDetail
        case "passkeys":
            return !prefs.passkeysPossible
                ? "Needs an Apple entitlement this build doesn't have"
                : Passkeys.access == .denied
                ? "macOS was told no: System Settings › Privacy & Security › Passkeys"
                : item.detail
        case "shield": return shield.trouble ?? item.detail
        case "privacy.lock": return AppLock.shared.problem ?? item.detail
        case "updates.version": return versionDetail
        case "sidebar.hides" where !DockStore.shared.gestures: return "The page gets the whole window; Show Tabs or ⌘S brings the tabs out"
        // Moyur: a theme with one look sets it, whatever is chosen here.
        case "look" where ThemeStore.shared.current.forcedAppearance != nil:
            return "\(ThemeStore.shared.current.name) has one look and keeps it. This applies to themes with both"
        default: return item.detail
        }
    }

    // MARK: - controls

    @ViewBuilder
    private func control(_ item: SettingsItem) -> some View {
        if item.id.hasPrefix("moyur.") {
            MoyurSettingControl(id: item.id, browser: browser)
        } else if item.id == "home.theme" {
            ThemesPage(prefs: prefs)
        } else {
            pageControl(item)
        }
    }

    @ViewBuilder
    private func pageControl(_ item: SettingsItem) -> some View {
        switch item.page {
        case .general: generalControl(item.id)
        case .appearance: appearanceControl(item.id)
        case .tabs: tabsControl(item.id)
        case .browsing: browsingControl(item.id)
        case .spaces: spacesControl(item.id)
        case .passwords, .privacy: keptControl(item.id)
        case .keyboard, .about: otherControl(item.id)
        case .agents: AgentSettingControl(id: item.id, prefs: prefs, browser: browser)
        case .ai: Switch(on: $prefs.ai)
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func generalControl(_ id: String) -> some View {
        switch id {
        case "general.default":
            if isDefault {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 24)
            } else {
                Pill("Make default", filled: true) {
                    Links.becomeDefault { worked in
                        isDefault = Links.isDefault
                        browser.announce(worked && isDefault ? "Links now open here" : "macOS didn't change it")
                    }
                }
            }
        case "mail.webmail":
            Picker("", selection: $prefs.webmail) {
                ForEach(Webmail.allCases) { mail in
                    Text(mail.title).tag(mail)
                    if mail == .none { Divider() }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "mail.default":
            if mailDefault {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 24)
            } else {
                // Only ever from this click: macOS asks to confirm.
                Pill("Make default", filled: true) {
                    Mail.becomeDefault { worked in
                        mailDefault = Mail.isDefault
                        mailHandler = Mail.handlerName
                        browser.announce(worked && mailDefault ? "Email links now open here" : "macOS didn't change it")
                    }
                }
            }
        case "general.welcome": Pill("Show\u{2026}") { browser.tuning = false; browser.welcoming = true }
        case "general.import":
            // Coming from another browser, now or any time later: the same
            // page as File › Bring Things Over… and the Welcome's.
            Pill("Bring Things Over…") { browser.lead(to: InternalPage(.importing)) }
        case "general.exportSpaces":
            Pill("Export Spaces…") { browser.exportSpaces() }
        case "sync":
            // On asks for the folder first; cancelled, it stays off.
            // Never with Sync with iCloud: the two would undo each other.
            Switch(on: Binding(get: { sync.on }, set: { $0 ? sync.choose() : sync.turnOff() }))
                .disabled(icloud.on && !sync.on)
                .opacity(icloud.on && !sync.on ? 0.4 : 1)
        case "handoff": Switch(on: $prefs.handoff)
        case "icloud":
            // Off limits in a build not signed for iCloud, and while the
            // folder sync is on.
            let locked = !icloud.on && (!icloud.available || sync.on)
            Switch(on: Binding(get: { icloud.on }, set: { $0 ? icloud.turnOn() : icloud.turnOff() }))
                .disabled(locked)
                .opacity(locked ? 0.4 : 1)
        case "icloud.erase":
            Pill("Delete…") {
                let alert = NSAlert()
                alert.messageText = "Delete Moyur's data from iCloud?"
                alert.informativeText = "Open tabs, pins, spaces, bookmarks, history, themes and settings leave iCloud for every device. What is on each device stays. Sync with iCloud turns off here and on your other devices."
                alert.addButton(withTitle: "Delete")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() == .alertFirstButtonReturn { icloud.erase() }
            }
        case "backup":
            HStack(spacing: 8) {
                Pill("Restore…") { BackupPanel.restore(browser) }
                Pill("Back Up…", filled: true) { BackupPanel.backUp(browser) }
            }
        case "quit.confirm": Switch(on: $prefs.confirmsQuit)
        case "hints.on": Switch(on: Binding(get: { Hints.shared.on }, set: { Hints.shared.on = $0 }))
        case "downloads.folder": Pill("Change…") { chooseFolder() }
        case "downloads.lanes": LanesPicker()
        case "downloads.ask": Switch(on: $prefs.asksWhereToSave)
        case "downloads.button": Switch(on: $prefs.alwaysShowsDownloads)
        case "downloads.screenshots": ScreenshotsSwitch(prefs: prefs)
        case "downloads.open":
            Picker("Open Downloads", selection: $prefs.downloadsOpening) {
                ForEach(DownloadsOpening.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func appearanceControl(_ id: String) -> some View {
        switch id {
        case "look":
            Pictures(options: Look.allCases.map { look in
                (look, look == .system ? "Auto" : look.title, AnyView(LookPicture(look: look)))
            }, selection: $prefs.look)
        case "pages.dusk": Switch(on: $prefs.darkensPages)
        case "inspector.chrome":
            Picker("Web Inspector", selection: Binding(
                get: { InspectorLook(chrome: prefs.inspectorChrome, dark: prefs.inspectorDark) },
                set: { prefs.inspectorChrome = $0.chrome; prefs.inspectorDark = $0.dark }
            )) {
                ForEach(InspectorLook.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "tabs.layout":
            Pictures(options: TabsLayout.allCases.map { ($0, $0.title, AnyView(LayoutPicture(layout: $0))) },
                     selection: Binding(
                        get: { prefs.tabsLayout },
                        set: { layout in withAnimation(Motion.glide) { prefs.tabsLayout = layout } }
                     ))
        case "sidebar.hides":
            Picker("Putting the column away", selection: Binding(
                get: { ColumnAway(prefs) },
                set: { $0.apply(to: prefs) }
            )) {
                ForEach(ColumnAway.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "sidebar.slides": Switch(on: $prefs.slidesColumn)
        case "layout.cards":
            Pictures(options: [(true, "As a card", AnyView(CardPicture(card: true))),
                               (false, "Edge to edge", AnyView(CardPicture(card: false)))],
                     selection: Binding(
                        get: { prefs.cards },
                        set: { on in withAnimation(Motion.glide) { prefs.cards = on } }
                     ))
        case "layout.cardsFullScreen": Switch(on: $prefs.cardsInFullScreen)
        case "address.shown": Switch(on: $prefs.addressLine)
        case "scrollbars.fade": Switch(on: $prefs.scrollbarsFade)
        case "address.width": Segmented(options: AddressWidth.allCases.map { ($0, $0.title) }, selection: $prefs.addressWidth)
        case "window.glass": Switch(on: $prefs.glass)
        case "toolbar.left": Switch(on: $prefs.navigationLeft)
        case "tabs.compact":
            Switch(on: Binding(
                get: { prefs.compactStrip },
                set: { on in withAnimation(Motion.glide) { prefs.compactStrip = on } }
            ))
        case "sidebar.roomy":
            Switch(on: Binding(
                get: { prefs.roomyTabs },
                set: { on in withAnimation(Motion.glide) { prefs.roomyTabs = on } }
            ))
        case "sidebar.player": Switch(on: $prefs.showsPlayer)
        case "sidebar.foldButton": Switch(on: $prefs.foldButton)
        case "sidebar.narrowIcons":
            Switch(on: Binding(
                get: { prefs.narrowsToIcons },
                // Off, the column has its titles back, and on again it starts
                // with them rather than as a strip from long ago.
                set: { on in withAnimation(Motion.glide) { prefs.narrowsToIcons = on; if !on { prefs.narrowed = false } } }
            ))
        case "sidebar.doorsUp":
            Switch(on: Binding(
                get: { prefs.doorsUp },
                set: { on in withAnimation(Motion.glide) { prefs.doorsUp = on } }
            ))
        case "helm.shown":
            Ticks(items: [("Back", Binding(get: { !prefs.hidesBack }, set: { on in withAnimation(Motion.glide) { prefs.hidesBack = !on } })),
                          ("Forward", Binding(get: { !prefs.hidesForward }, set: { on in withAnimation(Motion.glide) { prefs.hidesForward = !on } })),
                          ("Reload", Binding(get: { !prefs.hidesReload }, set: { on in withAnimation(Motion.glide) { prefs.hidesReload = !on } }))])
        case "foot.shown":
            Ticks(items: [("Extensions", Binding(get: { !prefs.hidesExtensionsDoor }, set: { on in withAnimation(Motion.glide) { prefs.hidesExtensionsDoor = !on } })),
                          ("Bookmarks", Binding(get: { !prefs.hidesBookmarksDoor }, set: { on in withAnimation(Motion.glide) { prefs.hidesBookmarksDoor = !on } })),
                          ("Profile", Binding(get: { !prefs.hidesProfileDoor }, set: { on in withAnimation(Motion.glide) { prefs.hidesProfileDoor = !on } }))])
        case "glyph": Segmented(options: Glyph.allCases.map { ($0, $0.title) }, selection: $prefs.glyph)
        case "tabs.highContrast": Switch(on: $prefs.highContrastText)
        case "tabs.reading": Switch(on: $prefs.showsReading)
        case "tabs.pinCounts": Switch(on: $prefs.showsPinCounts)
        case "tabs.give": Switch(on: $prefs.tabsGive)
        case "bookmarks.bar":
            Segmented(options: [(0, "Off"), (1, "Above the page")] + (prefs.sidebar ? [(2, "In the sidebar")] : []),
                      selection: Binding(
                get: { !prefs.bookmarksBar ? 0 : prefs.sideBookmarks ? 2 : 1 },
                set: { place in
                    withAnimation(Motion.glide) {
                        prefs.bookmarksBar = place > 0
                        if place > 0 { prefs.bookmarksInSidebar = place == 2 }
                    }
                }))
        case "motion.light": Switch(on: $prefs.lightMotion)
        case "motion.instant": Switch(on: $prefs.instantMotion)
        case "motion.downloads": Switch(on: $prefs.animatesDownloads)
        case "note.split": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func tabsControl(_ id: String) -> some View {
        switch id {
        case "tabs.newPlace":
            Picker("New tab position", selection: $prefs.newTabPlace) {
                Text("After current").tag(NewTabPlace.next)
                Text(prefs.sidebar ? "Top" : "Leftmost").tag(NewTabPlace.top)
                Text(prefs.sidebar ? "Bottom" : "Rightmost").tag(NewTabPlace.end)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "tabs.newAfterLast": Switch(on: $prefs.newTabAfterLast)
        case "tabs.keepWindow": Switch(on: $prefs.keepWindowAfterLast)
        case "tabs.closeGoesBack": Switch(on: $prefs.closeGoesBack)
        case "home.grid": Switch(on: $prefs.homeGrid)
        case "home.tiles": Switch(on: $prefs.homeTiles)
        case "home.store": Switch(on: $prefs.storeOnNewTabs)
        case "tabs.undoReopens": Switch(on: $prefs.undoReopensTab)
        case "tabs.switcherBehindFirst": Switch(on: $prefs.switcherBehindFirst)
        case "tabs.switcherLeavesOutPins": Switch(on: $prefs.switcherLeavesOutPins)
        case "tabs.frontBeside": Switch(on: $prefs.frontLinksBeside)
        case "tabs.swipeBackCloses": Switch(on: $prefs.swipeBackCloses)
        case "tabs.mirror": Switch(on: $prefs.mirrorsTabs)
        case "tabs.lazy": Switch(on: $prefs.lazyTabs)
        case "tabs.popupWindows": Switch(on: $prefs.popupWindows)
        case "tabs.sleep":
            VStack(alignment: .leading, spacing: 7) {
                Segmented(options: SleepChoice.allCases.map { ($0, $0.title) }, selection: $prefs.sleepChoice, wide: true)
                    .frame(maxWidth: 340)
                Text(prefs.sleepChoice.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            }
        case "tabs.sleep.dim": Switch(on: $prefs.dimsSleepingTabs)
        case "tabs.close.after":
            Picker("", selection: $prefs.tabLife) {
                ForEach(TabLife.allCases) { life in
                    Text(life.title).tag(life)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "tabs.shortcuts": Switch(on: $prefs.showsTabShortcuts)
        case "tabs.address":
            Switch(on: Binding(
                get: { prefs.showsAddress },
                set: { on in withAnimation(Motion.glide) { prefs.showsAddress = on } }
            ))
        case "tabs.clickRenames":
            Segmented(options: [(false, "Edits its address"), (true, "Renames it")], selection: $prefs.tabClickRenames)
        case "note.groups", "note.awake": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func browsingControl(_ id: String) -> some View {
        switch id {
        case "search.engine":
            Picker("", selection: $prefs.engine) {
                ForEach(Engine.allCases) { engine in
                    Text(engine.title).tag(engine)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "search.shift":
            Picker("", selection: $prefs.shiftEngine) {
                Text("Off").tag(Engine?.none)
                Divider()
                ForEach(Engine.allCases) { engine in
                    Text(engine.title).tag(Engine?.some(engine))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "search.suggest": Switch(on: $prefs.engineSuggests)
        case "field.top": Switch(on: $prefs.returnTakesTop)
        case "search.keywords":
            if draft == nil {
                Pill("Add") { draft = Keyword() }
            } else {
                HStack(spacing: 6) {
                    Pill("Cancel") { draft = nil }
                    Pill("Save", filled: true) { saveDraft() }
                        .disabled(draftProblem != nil)
                        .opacity(draftProblem == nil ? 1 : 0.4)
                }
            }
        case "links.little": Switch(on: $prefs.littleLinks)
        case "links.little.tabs": Switch(on: $prefs.linksFindTabs)
        case "reader.twins": Switch(on: $prefs.readsTwins)
        case "reader.follows": Switch(on: $prefs.readerFollowsLook)
        case "float.style": Segmented(options: FloatStyle.allCases.map { ($0, $0.title) }, selection: $prefs.floatStyle)
        case "float.own":
            Segmented(options: FloatOwn.allCases.map { ($0, $0.title) }, selection: $prefs.floatOwn, wide: true)
                .frame(maxWidth: 340)
        case "float.minimize": Switch(on: $prefs.floatMinimizes)
        case "media.click": Switch(on: $prefs.waitsForPlay)
        case "video.keys": Switch(on: $prefs.videoKeys)
        case "meet.pip": Switch(on: $prefs.meetPiP)
        case "fullscreen.escapeTwice": Switch(on: $prefs.escapeTwice)
        case "fullscreen.keepsWindow": Switch(on: $prefs.keepsWindow)
        case "translate.target":
            if PageTranslator.available { TranslateTargetPicker(prefs: prefs) }
            else { Text("Requires macOS 15").foregroundStyle(Palette.muted) }
        case "pageZoom":
            // The number itself takes it back to 100%.
            Steps(stops: Preferences.zooms, value: $prefs.pageZoom, home: 1) { "\(Int(($0 * 100).rounded()))%" }
        case "pages.120": Segmented(options: FastPages.allCases.map { ($0, $0.title) }, selection: $prefs.fastPages)
        case "pages.capture": Switch(on: $prefs.capturesPages)
        case "pages.capture.copyOnly": Switch(on: $prefs.copiesCapturesOnly)
        case "hiding.shapes": Switch(on: $prefs.hidingShapes)
        case "sites.styles": SiteStylesControl(prefs: prefs)
        case "autocorrect": Switch(on: $prefs.autocorrect)
        case "inlinePredictions": Switch(on: $prefs.inlinePredictions)
        case "typing.quotes": substitution(.quotes)
        case "typing.dashes": substitution(.dashes)
        case "typing.replacement": substitution(.replacement)
        case "note.panel", "note.translate", "note.sitesearch", "note.links", "note.flick": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func spacesControl(_ id: String) -> some View {
        switch id {
        case "spaces": Switch(on: $prefs.usesSpaces)
        case "spaces.commandNumbers": Switch(on: $prefs.spacesOnCommand)
        case "profiles": Pill("New Profile…") { ProfileMenu.askNew() }
        case "profiles.oneWindow": Switch(on: $prefs.profilesInOneWindow)
        case "spaces.links": Switch(on: $prefs.sendsLinksToSpaces)
        case "spaces.buttons": Switch(on: $prefs.spaceButtons)
        case "links.ask": Switch(on: $prefs.asksSpaceForLinks)
        case "pins.keep": Switch(on: $prefs.pinsKeepSite)
        case "pins.list": Switch(on: $prefs.listsPins)
        case "pins.preview": Switch(on: $prefs.pinPreviews)
        case "pins.folders": Switch(on: $prefs.pinFolders)
        case "pins.commandNewTab": Switch(on: $prefs.pinCommandOpensTab)
        case "pins.linksNewTab": Switch(on: $prefs.pinLinksOpenTabs)
        case "newtab.floating": Switch(on: $prefs.floatingNewTab)
        case "newtab.arc": Switch(on: $prefs.arcTabPopup)
        case "commandbar": Switch(on: $prefs.commandBar)
        case "start.fresh": Switch(on: $prefs.startsFresh)
        case "note.sharedpins", "note.pinback": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func keptControl(_ id: String) -> some View {
        switch id {
        case "passwords.open": Pill("Open…") { browser.lead(to: InternalPage(.passwords)) }
        case "passwords.save": Switch(on: $prefs.savesPasswords)
        case "passwords.fill": Switch(on: $prefs.fillsPasswords)
        case "passwords.fill.prove": Switch(on: $prefs.asksBeforeFilling)
        case "passkeys": Switch(on: $prefs.passkeys)
        case "passwords.apple": Switch(on: $prefs.applePasswords)
        case "passwords.thisMacOnly": Switch(on: $prefs.passwordsThisMacOnly)
        // Turned on, macOS is asked whether Moyur may read Contacts; a no,
        // or no card of yours, leaves it off and says why.
        case "contacts.fill":
            Switch(on: Binding(get: { prefs.fillsContacts }, set: { on in
                guard on else { prefs.fillsContacts = false; return }
                Task { @MainActor in
                    guard await MeCard.shared.ask() else {
                        browser.announce("Moyur may not read Contacts: System Settings › Privacy & Security › Contacts")
                        return
                    }
                    guard await MeCard.shared.reload() else {
                        browser.announce("No card of yours in Contacts: pick yours there, then Card › Make This My Card")
                        return
                    }
                    prefs.fillsContacts = true
                }
            }))
        case "shield": Switch(on: $prefs.shielded)
        case "sites.keep": Switch(on: Binding(get: { !prefs.keepsSignIns }, set: { prefs.keepsSignIns = !$0 }))
        case "privacy.clickIDs": Switch(on: $prefs.removesClickIDs)
        case "privacy.gpc": Switch(on: $prefs.sendsPrivacySignal)
        case "usage.reports":
            HStack(spacing: 10) {
                Pill("See what's sent") { UsageReports.shared.showReport() }
                Switch(on: $usage.on)
            }
        case "privacy.cookieBanners": Switch(on: $prefs.answersCookieBanners)
        case "privacy.lock": Switch(on: Binding(get: { AppLock.shared.enabled }, set: { AppLock.shared.set($0) }))
        case "privacy.httpsFirst": Switch(on: $prefs.triesHTTPSFirst)
        case "notifications.ask": Switch(on: $prefs.siteNotifications)
        case "privacy.forget": Pill("Forget choices") { browser.forgetCaptureChoices() }
        case "clear.history": Pill("Clear") { browser.clearHistory() }
        case "clear.cookies": Pill("Sign out of everything") { browser.clearSites() }
        case "clear.cache": Pill("Clear") { browser.clearCache() }
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func otherControl(_ id: String) -> some View {
        switch id {
        case "links.peek":
            Picker("Peek at a link", selection: $prefs.peekChoice) {
                ForEach(PeekChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "links.peek.stays": Switch(on: $prefs.peekStays)
        case "links.optionSplit": Switch(on: $prefs.optionClickSplits)
        case "split.controls": Switch(on: $prefs.splitControls)
        case "keys.backspaceBack": Switch(on: $prefs.backspaceGoesBack)
        case "autoscroll": Switch(on: $prefs.autoScroll)
        case "wheel.smooth": Switch(on: $prefs.wheelGlides)
        case "pages.bounce": Switch(on: $prefs.bounces)
        case "swipe.history": Switch(on: $prefs.holdsHistory)
        case "launcher.on": Switch(on: $prefs.launcher)
        case "launcher.key": LauncherKeyBox(prefs: prefs)
        case "launcher.little": Switch(on: $prefs.launcherLittle)
        case "note.switcher": Always()
        case "updates.version": versionControl
        case "updates.auto": Switch(on: $prefs.installsUpdates)
        case "updates.notice": Switch(on: $prefs.showsUpdateReady)
        case "about.feedback": Pill("Send Feedback") { Links.writeFeedback() }
        case "about.notes": Pill("What's New…") { browser.lead(to: InternalPage(.notes)) }
        case "developer.local": Switch(on: $prefs.developerLocal)
        case "bench": Switch(on: $prefs.bench)
        default: EmptyView()
        }
    }

    // MARK: - what goes under a row

    // Rows here are siblings of the one above, at its level; lists sit
    // under its words, as pictures do, their hairlines still edge to edge.

    @ViewBuilder
    private func after(_ item: SettingsItem, searched: Bool) -> some View {
        switch item.id {
        case "search.engine":
            if prefs.engine == .custom {
                templateField($prefs.customEngine, suggest: $prefs.customSuggest)
            }
        case "search.shift":
            if prefs.shiftEngine == .custom { templateField($prefs.shiftCustom) }
        case "search.keywords":
            keywordEditor
        case "home.tiles":
            // What a new tab opens to, and the way back after an extension
            // took it, with the rest of the new tab. Only there while an
            // extension offers a page.
            if !searched { HomePageLine() }
        case "shield":
            if let trouble = shield.trouble {
                Rule()
                Line(trouble, "Nothing is being blocked until this clears. Try again, or restart Moyur") {
                    Pill("Try again") { shield.compile() }
                }
                .under()
            }
            // Another blocker among the extensions: both block, and a site one
            // breaks needs both turned off. Said once, here, never on a page.
            if !searched, let other = Shield.otherBlocker {
                Line(L.t("shield.settings.another", other), L.t("shield.settings.anotherDetail")) { EmptyView() }
                    .under()
            }
            // The one place to undo Always on This Site (Moyur 0.3.0): each
            // site, and Remove, which blocks there again from its next page.
            if !searched, !shield.paused.isEmpty {
                Group {
                    ForEach(shield.paused.sorted(), id: \.self) { site in
                        Rule()
                        Line(site, L.t("shield.settings.allowed")) {
                            Pill(L.t("shield.settings.remove")) { shield.allow(site) }
                        }
                    }
                }
                .under()
            }
        case "privacy.forget":
            if !searched {
                Group {
                    PermissionSites(browser: browser, prefs: prefs)
                    PopupSiteList(prefs: prefs)
                }
                .under()
            }
        case "passkeys":
            if !searched, !Vault.never.isEmpty {
                Rule()
                SettingRow(icon: "hand.raised.slash", title: "Sites never asked",
                           detail: "\(Vault.never.count) sites told to stop offering") {
                    Pill("Forget") {
                        Vault.never = []
                        browser.announce("Every site can ask again")
                    }
                }
            }
        case "agents":
            if !searched, prefs.agents { RememberedAgents() }
        case "agents.tools":
            AgentSettingUnder(id: item.id, browser: browser).under()
        case "agents.profile", "agents.uploads", "agents.http", "agents.activity":
            if !searched { AgentSettingUnder(id: item.id, browser: browser).under() }
        case "agents.connect":
            // Four names side by side don't fit beside the row's words:
            // they sit under them, as a picture would.
            AgentConnectChips(prefs: prefs)
                .padding(.leading, SettingsPanel.textInset)
                .padding(.trailing, 14)
                .padding(.bottom, 11)
        case "devtools":
            DevToolsPackageList().under()
        case "passwords.apple":
            ApplePasswordsCard(prefs: prefs, bare: true)
                .under()
        case "profiles":
            if !searched {
                ProfileList(browser: browser)
                    .under()
            }
        case "spaces.links":
            if !searched, prefs.usesSpaces, prefs.sendsLinksToSpaces {
                SpaceRouteList(prefs: prefs)
                    .under()
            }
        case "pages.120":
            if !searched, PageTranslator.available, !prefs.translateAlways.isEmpty {
                TranslateLanguageList(prefs: prefs)
                    .under()
            }
        default:
            EmptyView()
        }
    }

    /// A custom engine's address, under the row that chose Custom; and, under
    /// it, where its suggestions may come from (EngineSuggest.swift).
    private func templateField(_ text: Binding<String>, suggest: Binding<String>? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            addressField(text, placeholder: "https://example.com/search?q=%s")
            if let suggest {
                Text("Suggestions address (optional)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 10)
                    .padding(.top, 2)
                addressField(suggest, placeholder: "https://example.com/suggest?q=%s")
            }
        }
        .padding(.leading, SettingsPanel.textInset)
        .padding(.trailing, 14)
        .padding(.bottom, 11)
    }

    private func addressField(_ text: Binding<String>, placeholder: String) -> some View {
        ZStack(alignment: .leading) {
            if text.wrappedValue.isEmpty {
                Text(placeholder)
                    .foregroundStyle(Palette.muted.opacity(0.8))
            }
            TextField("", text: text)
                .textFieldStyle(.plain)
                .foregroundStyle(Palette.ink)
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    @ViewBuilder
    private var keywordEditor: some View {
        if let current = draft {
            HStack(spacing: 8) {
                // Plainly examples, not an entry already there (idea 810):
                // "word" and "address", in italics, with "e.g.".
                TextField("", text: Binding(
                    get: { current.keyword },
                    set: { draft?.keyword = $0 }
                ), prompt: Text("word"))
                .textFieldStyle(.plain)
                .frame(width: 50)
                Text("→").foregroundStyle(Palette.muted)
                TextField("", text: Binding(
                    get: { current.template },
                    set: { draft?.template = $0 }
                ), prompt: Text("e.g. https://youtube.com/results?search_query=%s"))
                .textFieldStyle(.plain)
                .onSubmit(saveDraft)
            }
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .padding(.leading, SettingsPanel.textInset)
            .padding(.trailing, 14)
            .padding(.bottom, 6)
        }
        // The one being changed is up in the editor, not here as well.
        ForEach(prefs.keywords.filter { $0.id != draft?.id }) { entry in
            HStack(spacing: 8) {
                // Clicked, a saved shortcut opens in the editor to be
                // changed, rather than deleted and written again.
                HStack(spacing: 8) {
                    Text(entry.keyword)
                        .frame(width: 50, alignment: .leading)
                    Text("→").foregroundStyle(Palette.muted)
                    Text(entry.template)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
                .onTapGesture { draft = entry }
                .help("Click to change")
                Button {
                    prefs.keywords.removeAll { $0.id == entry.id }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.faint)
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .padding(.leading, SettingsPanel.textInset)
            .padding(.trailing, 14)
            .padding(.bottom, 6)
        }
    }

    /// Checked when it's saved, not as it's typed into the list: a shortcut
    /// only exists once its address is one it's safe to send words to.
    private var draftProblem: String? {
        guard let draft else { return nil }
        return Keyword.problem(word: draft.keyword, template: draft.template,
                               among: prefs.keywords.filter { $0.id != draft.id })
    }

    private var keywordDetail: String {
        guard let draft else { return SettingsIndex.item("search.keywords")?.detail ?? "" }
        if draft.keyword.isEmpty, draft.template.isEmpty {
            return "Type a word, like yt, then the site's search address with %s where the words you type go"
        }
        return draftProblem ?? "\(draft.keyword.trimmingCharacters(in: .whitespacesAndNewlines)) will search \(draft.name)"
    }

    private func saveDraft() {
        guard let current = draft, draftProblem == nil else { return }
        let saved = Keyword(
            id: current.id,
            keyword: current.keyword.trimmingCharacters(in: .whitespacesAndNewlines),
            template: Keyword.address(current.template)
        )
        // One being changed keeps its place in the list.
        if let index = prefs.keywords.firstIndex(where: { $0.id == saved.id }) {
            prefs.keywords[index] = saved
        } else {
            prefs.keywords.append(saved)
        }
        draft = nil
    }

    /// Said plainly: turned on, what you type leaves the Mac as you type it.
    private var suggestDetail: String {
        guard EngineSuggest.endpoint(for: prefs.engine, custom: prefs.customSuggest) != nil else {
            guard prefs.engine == .custom else { return "No suggestions address is set, so nothing is sent" }
            return prefs.customSuggest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "A custom engine has no suggestions until you give it an address, so nothing is sent"
                : "A custom engine's suggestions need an https address with %s, so nothing is sent"
        }
        if prefs.engine == .custom { return "What you type is sent to the suggestions address as you type" }
        let name = prefs.engine.name(custom: prefs.customEngine)
        return "What you type is sent to \(name) as you type"
    }

    private var searchDetail: String {
        guard prefs.engine == .custom else { return "Where words that aren't an address go" }
        guard Engine.accepts(Engine.written(prefs.customEngine)) else {
            return "An http or https address with %s where the words go. Until then, Google"
        }
        return "Words go to \(prefs.engine.name(custom: prefs.customEngine))"
    }

    private var shiftDetail: String {
        guard let engine = prefs.shiftEngine else {
            return SettingsIndex.item("search.shift")?.detail ?? ""
        }
        guard engine == .custom else { return "Shift-Return sends what you typed to \(engine.title)" }
        guard Engine.accepts(Engine.written(prefs.shiftCustom)) else {
            return "An http or https address with %s where the words go. Until then, Google"
        }
        return "Shift-Return sends what you typed to \(engine.name(custom: prefs.shiftCustom))"
    }

    /// Says so when a password manager extension has taken the saving over.
    private var savingDetail: String {
        if #available(macOS 15.4, *), let name = Extensions.shared.passwordSavingTakenBy {
            return "\(name) does the saving; it asked Moyur not to offer"
        }
        return "Asked once per site, never again for a site you refuse"
    }

    /// Edit › Substitutions as a switch: one answer for every page, as the
    /// menu's (Browser.substitutes), the window drawn again on a change.
    private func substitution(_ kind: Substitution) -> some View {
        Switch(on: Binding(get: { browser.substitutes(kind) },
                           set: { on in if on != browser.substitutes(kind) { browser.toggleSubstitution(kind) } }))
    }

    // MARK: - about

    private var aboutHeader: some View {
        HStack(spacing: 14) {
            // In the theme's accent and highlight: teal and gold in Moyur's own.
            MoyurMark()
                .frame(height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text("Moyur")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                HStack(spacing: 8) {
                    Text("Version \(Updater.version)")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                    AboutView.Links(size: 12)
                }
                Text(AboutView.terms)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    /// The version line follows the newer build from found to fetched to
    /// in place; with none, it is simply this one.
    private var versionTitle: String {
        switch updater.stage {
        case .none: return "Updates"
        case .fetching(let next): return "Moyur \(next.version) is downloading…"
        case .ready(let next): return "Moyur \(next.version) is ready"
        case .offered(let next), .waiting(let next): return "Moyur \(next.version) is out"
        }
    }

    private var versionDetail: String {
        switch updater.stage {
        case .none:
            return updater.lastChecked.map { "Checked \($0.formatted(.relative(presentation: .named))), every hour on its own" }
                ?? "Checked every hour on its own"
        case .fetching(let next):
            return next.notes ?? "Quietly, in the background. Nothing you have set is touched"
        case .ready(let next):
            return next.notes ?? "It's there the next time you open Moyur"
        case .offered(let next):
            return next.notes ?? "Open the disk image, the same as the first time"
        case .waiting(let next):
            return next.notes ?? "Checked and put in place when you press Install"
        }
    }

    @ViewBuilder
    private var versionControl: some View {
        switch updater.stage {
        case .none:
            Pill(updater.checking ? "Checking…" : "Check now") {
                updater.check { found in
                    if found == nil { browser.announce("This is the latest one") }
                }
            }
            .disabled(updater.checking)
        case .fetching:
            Ring(size: 12)
        case .ready:
            Pill("Relaunch now", filled: true) { updater.relaunch() }
        case .offered:
            Pill(updater.fetchingDisk ? "Downloading…" : "Download", filled: true) { updater.openDisk() }
                .disabled(updater.fetchingDisk)
        case .waiting:
            Pill("Install", filled: true) { updater.install() }
        }
    }

    // MARK: - doing

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = prefs.downloads
        panel.prompt = "Use this folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        prefs.downloads = url
    }
}

// MARK: - pieces

private extension View {
    /// A list under a row's words (sites, profiles, languages): its lines
    /// start where the row's title does, and its hairlines are pulled back
    /// out to the card's left edge, as every other one in Settings.
    func under() -> some View {
        padding(.leading, SettingsPanel.listInset)
            .environment(\.ruleInset, -SettingsPanel.listInset)
    }
}

/// A group of a section: its small heading with an icon, then its card.
/// No line under the heading: the rows say what they do.
struct GroupBlock<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(Palette.muted)
            .padding(.leading, 2)
            content()
        }
    }
}

/// One setting: its icon in a soft tile, what it is, one line on what it
/// does (the rest behind the (i)), and its control. A wide control goes
/// under the words.
struct SettingRow<Control: View>: View {
    let icon: String
    let title: String
    let detail: String
    var more: String? = nil
    var wide = false
    var lit = false
    @ViewBuilder let control: () -> Control

    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink.opacity(0.78))
                    .frame(width: 26, height: 26)
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if more != nil {
                            Button { withAnimation(Motion.quick) { open.toggle() } } label: {
                                Image(systemName: open ? "info.circle.fill" : "info.circle")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Palette.muted.opacity(0.8))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(more ?? "")
                            .accessibilityLabel("More about \(title)")
                        }
                    }
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if open, let more {
                        Text(more)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 3)
                            .transition(.opacity)
                    }
                }
                Spacer(minLength: 8)
                if !wide { control() }
            }
            if wide {
                control()
                    .padding(.leading, 38)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 14)
        .padding(.vertical, 10)
        .background(lit ? Palette.hover : .clear)
    }
}

/// For a feature that is simply there: no switch, a quiet word.
struct Always: View {
    var text = "Always on"
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Palette.wash, in: Capsule())
    }
}

/// Choices shown as small pictures, as macOS's own Appearance pane has
/// them: a ring around the one picked, its name under each.
struct Pictures<Option: Hashable>: View {
    let options: [(Option, String, AnyView)]
    @Binding var selection: Option

    var body: some View {
        // Onto a second line where one is too narrow: five of them in a
        // row pushed all of Settings off both its edges.
        FlowRow(spacing: 14) {
            ForEach(options, id: \.0) { option, title, picture in
                let on = option == selection
                Button { withAnimation(Motion.settle) { selection = option } } label: {
                    VStack(spacing: 6) {
                        picture
                            .frame(width: 76, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Palette.hairline, lineWidth: 1)
                            )
                            .padding(3)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                                    .strokeBorder(on ? Palette.ink : .clear, lineWidth: 2)
                            )
                        Text(title)
                            .font(.system(size: 11.5, weight: on ? .medium : .regular))
                            .foregroundStyle(on ? Palette.ink : Palette.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// A window in miniature with the tabs where a layout puts them.
private struct LayoutPicture: View {
    let layout: TabsLayout

    var body: some View {
        let tab = Palette.ink.opacity(0.22)
        let lit = Palette.ink.opacity(0.55)
        ZStack {
            Palette.wash
            switch layout {
            case .top:
                VStack(spacing: 4) {
                    HStack(spacing: 3) {
                        lights
                        Capsule().fill(lit).frame(width: 14, height: 4)
                        Capsule().fill(tab).frame(width: 14, height: 4)
                        Capsule().fill(tab).frame(width: 10, height: 4)
                        Spacer(minLength: 0)
                    }
                    page
                }
                .padding(5)
            case .left, .right:
                HStack(spacing: 4) {
                    if layout == .right { page }
                    VStack(alignment: .leading, spacing: 3) {
                        if layout == .left { lights } else { Color.clear.frame(height: 3) }
                        Capsule().fill(lit).frame(width: 16, height: 3.5)
                        Capsule().fill(tab).frame(width: 16, height: 3.5)
                        Capsule().fill(tab).frame(width: 12, height: 3.5)
                        Spacer(minLength: 0)
                    }
                    .frame(width: 18)
                    if layout == .left { page }
                }
                .padding(5)
            case .icons:
                // A narrow column of squares, one under the other: the
                // tabs' icons, no titles.
                HStack(spacing: 4) {
                    VStack(spacing: 3) {
                        VStack(spacing: 1.5) {
                            ForEach(0..<3) { _ in Circle().fill(Palette.ink.opacity(0.25)).frame(width: 3, height: 3) }
                        }
                        .padding(.bottom, 1)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(lit).frame(width: 6, height: 6)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(tab).frame(width: 6, height: 6)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(tab).frame(width: 6, height: 6)
                        Spacer(minLength: 0)
                    }
                    .frame(width: 8)
                    page
                }
                .padding(5)
            }
        }
    }

    private var lights: some View {
        HStack(spacing: 1.5) {
            ForEach(0..<3) { _ in Circle().fill(Palette.ink.opacity(0.25)).frame(width: 3, height: 3) }
        }
    }

    private var page: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(Palette.ground)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Capsule().fill(Palette.ink.opacity(0.18)).frame(width: 22, height: 3)
                    Capsule().fill(Palette.ink.opacity(0.1)).frame(width: 30, height: 2.5)
                    Capsule().fill(Palette.ink.opacity(0.1)).frame(width: 26, height: 2.5)
                }
                .padding(5)
            }
    }
}

/// The page as a card, or reaching the window's edges.
private struct CardPicture: View {
    let card: Bool

    var body: some View {
        HStack(spacing: card ? 4 : 0) {
            VStack(alignment: .leading, spacing: 3) {
                Capsule().fill(Palette.ink.opacity(0.55)).frame(width: 15, height: 3.5)
                Capsule().fill(Palette.ink.opacity(0.22)).frame(width: 15, height: 3.5)
                Capsule().fill(Palette.ink.opacity(0.22)).frame(width: 11, height: 3.5)
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            .padding(.leading, card ? 0 : 5)
            .frame(width: card ? 17 : 22, alignment: .leading)
            if !card { Rectangle().fill(Palette.hairline).frame(width: 1) }
            RoundedRectangle(cornerRadius: card ? 4 : 0, style: .continuous)
                .fill(Palette.ground)
                .shadow(color: .black.opacity(card ? 0.12 : 0), radius: 1.5, y: 0.5)
        }
        .padding(card ? 5 : 0)
        .background(card ? Palette.wash : Palette.ground)
    }
}

/// Light, dark, or both halves for Auto: drawn in the look itself, not in
/// the one Moyur is in now.
private struct LookPicture: View {
    let look: Look

    var body: some View {
        switch look {
        case .light: Window(dark: false)
        case .dark: Window(dark: true)
        default:
            ZStack {
                Window(dark: false)
                Window(dark: true).mask(HStack(spacing: 0) { Color.clear; Color.black })
            }
        }
    }

    private struct Window: View {
        let dark: Bool
        var body: some View {
            let ground = Color(white: dark ? 0.11 : 1)
            let wash = Color(white: dark ? 0.17 : 0.93)
            let ink = Color(white: dark ? 0.93 : 0.09)
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(ink.opacity(0.55)).frame(width: 14, height: 3.5)
                    Capsule().fill(ink.opacity(0.2)).frame(width: 14, height: 3.5)
                    Spacer(minLength: 0)
                }
                .padding(.top, 8)
                .frame(width: 16)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(ground)
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Capsule().fill(ink.opacity(0.4)).frame(width: 20, height: 3)
                            Capsule().fill(ink.opacity(0.18)).frame(width: 28, height: 2.5)
                        }
                        .padding(5)
                    }
            }
            .padding(5)
            .background(wash)
        }
    }
}

/// A row of choices in a grey track, one of them lifted out in white. The
/// white slides to the one you pick rather than appearing there.
struct Segmented<Option: Hashable>: View {
    let options: [(Option, String)]
    @Binding var selection: Option
    /// True when the control has the whole width to itself, so the choices
    /// share it evenly instead of each taking only what its word needs.
    var wide = false

    @Namespace private var slide

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option, title in
                Text(title)
                    .font(.system(size: 11.5, weight: option == selection ? .medium : .regular))
                    .foregroundStyle(option == selection ? Palette.ink : Palette.muted)
                    .lineLimit(1)
                    .fixedSize(horizontal: !wide, vertical: false)
                    .frame(maxWidth: wide ? .infinity : nil)
                    .padding(.horizontal, wide ? 4 : 10)
                    .padding(.vertical, 5)
                    .background {
                        if option == selection {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Palette.ground)
                                .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "chosen", in: slide)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .onTapGesture {
                        withAnimation(Motion.settle) { selection = option }
                    }
            }
        }
        .padding(2)
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .animation(Motion.settle, value: selection)
    }
}

/// On or off, in ink rather than in blue.
/// A few things each shown or not, side by side: a tick for each
/// (Back, Forward, Reload…).
struct Ticks: View {
    let items: [(String, Binding<Bool>)]

    var body: some View {
        HStack(spacing: 14) {
            ForEach(items.indices, id: \.self) { index in
                Toggle(items[index].0, isOn: items[index].1)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12.5))
            }
        }
    }
}

struct Switch: View {
    @Binding var on: Bool

    var body: some View {
        Capsule()
            .fill(on ? Palette.ink : Palette.faint)
            .frame(width: 30, height: 18)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle()
                    .fill(Palette.ground)
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                    .padding(2)
            }
            .contentShape(Capsule())
            .onTapGesture { withAnimation(Motion.settle) { on.toggle() } }
            .animation(Motion.settle, value: on)
    }
}

/// A value moved one stop at a time: − and + either side of it, in the same
/// outlined capsule as a pill. Pressing the value itself takes it home.
struct Steps: View {
    let stops: [Double]
    @Binding var value: Double
    let home: Double
    let label: (Double) -> String

    /// The nearest stop either way — a value between stops, from before
    /// there were stops, still moves to a round one.
    private var below: Double? { stops.last { $0 < value - 0.001 } }
    private var above: Double? { stops.first { $0 > value + 0.001 } }

    var body: some View {
        HStack(spacing: 0) {
            Step(icon: "minus", to: below) { value = $0 }
            Button { value = home } label: {
                Text(label(value))
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
                    .frame(minWidth: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Back to \(label(home))")
            Step(icon: "plus", to: above) { value = $0 }
        }
        .padding(.horizontal, 2)
        .frame(height: 24)
        .background(Palette.ground, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
    }

    private struct Step: View {
        let icon: String
        let to: Double?
        let act: (Double) -> Void
        @State private var hovering = false

        var body: some View {
            Button { if let to { act(to) } } label: {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(to == nil ? Palette.faint : Palette.ink)
                    .frame(width: 20, height: 20)
                    .background(hovering && to != nil ? Palette.hover : .clear, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(to == nil)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }
}

/// A small capsule that does one thing. Outlined by default; filled in ink
/// when it is the thing you came here to press.
struct Pill: View {
    let title: String
    var filled = false
    var tint: Color = Palette.ink
    let action: () -> Void

    @State private var hovering = false

    init(_ title: String, filled: Bool = false, tint: Color = Palette.ink, action: @escaping () -> Void) {
        self.title = title
        self.filled = filled
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(filled ? Palette.ground : tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(filled ? Palette.ink : (hovering ? Palette.hover : Palette.ground), in: Capsule())
                .overlay(Capsule().strokeBorder(filled ? .clear : Palette.hairline, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}

/// Settings › Privacy: saved choices, reset one permission at a time.
private struct PermissionSites: View {
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject private var notifications = SiteNotifications.shared
    @State private var query = ""
    @FocusState private var searching: Bool
    @State private var kind: CaptureChoices.Kind?

    var body: some View {
        let saved = CaptureChoices.saved()
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sites = Dictionary(grouping: saved.filter {
            (kind == nil || $0.kind == kind) &&
            (search.isEmpty || $0.origin.localizedCaseInsensitiveContains(search))
        }, by: \.origin)
        if !saved.isEmpty {
            Rule()
            VStack(alignment: .leading, spacing: 10) {
                Text("Reset asks again next time. Devices already in use keep running.")
                    .font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Hunt(text: $query, prompt: "Find a site", focus: $searching)
                        .accessibilityLabel("Find a site")
                    Picker("Filter by permission", selection: $kind) {
                        Text("All permissions").tag(Optional<CaptureChoices.Kind>.none)
                        ForEach(CaptureChoices.listedKinds) { permission in
                            Text(permission.title).tag(Optional(permission))
                        }
                    }
                    .labelsHidden().fixedSize()
                    .accessibilityLabel("Filter by permission")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            if sites.isEmpty { Nothing("No matching sites") }
            ForEach(sites.keys.sorted(), id: \.self) { origin in
                Rule()
                PermissionSiteRow(origin: origin, entries: sites[origin, default: []],
                                  notificationsEnabled: prefs.siteNotifications) { entry in
                    browser.setSitePermission(nil, kind: entry.kind, origin: entry.origin)
                }
            }
        }
    }
}

private struct PermissionSiteRow: View {
    let origin: String
    let entries: [CaptureChoices.Saved]
    let notificationsEnabled: Bool
    let reset: (CaptureChoices.Saved) -> Void
    @State private var expanded = false
    @State private var hovering = false

    var body: some View {
        let count = entries.count == 1 ? "1 permission" : "\(entries.count) permissions"
        Button { expanded.toggle() } label: {
            HStack(spacing: 8) {
                Text(origin).font(.system(size: 13)).foregroundStyle(Palette.ink)
                Spacer(minLength: 8)
                Text(count).font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.muted)
            }
            .padding(.leading, 14 + SettingsPanel.listInset)
            .padding(.trailing, 14).frame(minHeight: 44)
            .contentShape(Rectangle())
            .background(hovering ? Palette.hover : .clear)
        }
        .buttonStyle(.plain)
        .padding(.leading, -SettingsPanel.listInset)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(origin), \(count)")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")

        if expanded {
            ForEach(entries) { entry in
                let action = entry.alternativeSpelling ? "Remove record" : "Reset"
                Line(entry.kind.title, detail(entry)) {
                    Pill(action) { reset(entry) }
                        .accessibilityLabel("\(action): \(entry.kind.title) for \(entry.origin)")
                }
            }
        }
    }

    private func detail(_ entry: CaptureChoices.Saved) -> String {
        let status = entry.alternativeSpelling
            ? "Saved \(entry.choice.title) · May differ from current permission"
            : entry.choice == .different ? "Different answers; refusal applies" : entry.choice.title
        if entry.kind == .notifications && !notificationsEnabled {
            return status + " · Notifications are off"
        }
        return status
    }
}

/// The coding agents you said to always allow (AgentTrust), each with who
/// signed the program that starts it and when it was last let in, and
/// Forget. Under "Let coding agents use Moyur".
private struct RememberedAgents: View {
    @ObservedObject private var trust = AgentTrust.shared

    var body: some View {
        ForEach(trust.remembered) { entry in
            Rule()
            SettingRow(icon: "checkmark.shield", title: entry.client,
                       detail: (entry.suspended == true ? "Asked again since you stopped it" : "Allowed without asking")
                           + " · signed by \(entry.signer) · last used \(Self.when(entry.used)) · until \(Self.day(entry.expires))",
                       more: entry.path.isEmpty ? nil : "Started by \((entry.path as NSString).lastPathComponent) (\(entry.identifier), team \(entry.team)), last seen at \(entry.path). Let in only while that program still passes its code signature and it calls itself “\(entry.client)”.") {
                Pill("Forget") { trust.forget(entry.id) }
            }
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated))
    }

    private static func when(_ date: Date) -> String {
        let format = RelativeDateTimeFormatter()
        format.unitsStyle = .full
        return Date().timeIntervalSince(date) < 60 ? "just now" : format.localizedString(for: date, relativeTo: Date())
    }
}

/// The last line of a card with rows held back: how many, and a chevron
/// that opens them.
struct MoreOptions: View {
    let count: Int
    let open: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text(open ? "Fewer options" : "More options")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.ink.opacity(0.8))
                if !open {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 6)
                        .frame(height: 16)
                        .background(Palette.wash, in: Capsule())
                }
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(hovering ? Palette.hover : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(open ? "Fewer options" : "\(count) more options")
    }
}

/// Settings › Look › Window › Putting the column away: the two switches it
/// once was, as one choice (they never both counted).
enum ColumnAway: String, CaseIterable, Identifiable {
    case hide, icons, edge
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hide: "⌘S hides it"
        case .icons: "⌘S leaves icons"
        case .edge: "Hidden until the edge"
        }
    }
    @MainActor init(_ prefs: Preferences) {
        self = prefs.sideHides ? .edge : (prefs.foldsToIcons ? .icons : .hide)
    }
    @MainActor func apply(to prefs: Preferences) {
        prefs.sideHides = self == .edge
        prefs.foldsToIcons = self == .icons
    }
}

/// Settings › Look › Light and dark › Web Inspector: its two switches as one.
enum InspectorLook: String, CaseIterable, Identifiable {
    case plain, dark, chrome, chromeDark
    var id: String { rawValue }
    init(chrome: Bool, dark: Bool) {
        self = chrome ? (dark ? .chromeDark : .chrome) : (dark ? .dark : .plain)
    }
    var chrome: Bool { self == .chrome || self == .chromeDark }
    var dark: Bool { self == .dark || self == .chromeDark }
    var title: String {
        switch self {
        case .plain: "As it comes"
        case .dark: "Always dark"
        case .chrome: "Chrome's colors"
        case .chromeDark: "Chrome's colors, always dark"
        }
    }
}
