import SwiftUI
import WebKit

// Today: what a new tab shows under the address field (Moyur 0.3.1, in
// place of the plain grid of Home bookmarks).
//
//   - A row of sites: the ones in your bookmark folder called Home first
//     (kept there with the pin), then the sites you visit most, by the same
//     frecency the address field ranks its suggestions by, and Add a site. All of it is
//     this profile's own history, on this Mac; nothing is fetched to draw
//     it, and icons come only from the cache browsing fills.
//   - Continue reading: long pages you left part of the way down, with how
//     far you got; opening one goes back to that place. A page you finish
//     leaves the list, and clearing history clears it.
//   - Today: the to-dos still open (Reminders, only once Todo has been
//     allowed; a new tab never asks) and your latest notes.
//   - On your iPhone: the tabs open on your newest other device, from
//     Sync with iCloud, when that is on.
//   - How many ads and trackers the blocker stopped this week.
//
// Every action is a visible button: Edit sites shows a pin and a × on each
// site, each card's rows are buttons, and a page can be taken off Continue
// with the × beside it. Private tabs show the board and change nothing, and
// nothing they read is remembered here.

// MARK: - the sites

enum Today {
    /// The sites you kept yourself, at most: with Add a site, two rows.
    static let most = 11
    /// Without any kept, or with a few: one row with Add a site.
    static let filled = columns - 1
    static let columns = 6
    /// A tile: its icon's square, and its name under it.
    static let square: CGFloat = 48
    static let tileWidth: CGFloat = 80
    static let tileHeight: CGFloat = square + 8 + 16
    /// Between two of them: six and five gaps are as wide as the field.
    static let gap: CGFloat = 16
    /// Between one part of the board and the next.
    static let parting: CGFloat = 24
    /// A card as tall as its rows, three at most: its name, then each row
    /// (a page's with the bar of how far it was read).
    static func cardHeight(rows: Int) -> CGFloat {
        let count = CGFloat(min(3, max(1, rows)))
        return 46 + count * 20 + (count - 1) * 6
    }
    static let footHeight: CGFloat = 18

    struct Site: Identifiable, Equatable {
        let url: URL
        let name: String
        /// Its bookmark in the Home folder, when it is pinned.
        let pinned: Bookmark.ID?
        /// The Chrome Web Store's own tile (Settings › Tabs and startup › Spaces and profiles ›
        /// New tabs), not one of your sites.
        var store = false
        var id: String { url.absoluteString }
        var host: String { Today.host(of: url) }
    }

    static func host(of url: URL) -> String {
        let host = (url.host ?? "").lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The Home folder's sites, then the most visited, one per site, none
    /// hidden, `most` at most.
    @MainActor static func sites(_ browser: Browser, history: History) -> [Site] {
        var out: [Site] = []
        var hosts = Set<String>()
        for mark in browser.bookmarks.tiles.prefix(most) {
            guard let url = mark.address else { continue }
            out.append(Site(url: url, name: HomeTiles.label(mark), pinned: mark.id))
            hosts.insert(host(of: url))
        }
        // The Chrome Web Store, after the sites you kept and before the most
        // visited, so it's there from the first new tab; its × turns it off.
        if browser.prefs.storeOnNewTabs, storePossible, out.count < filled, hosts.insert(host(of: Browser.webStore)).inserted {
            out.append(Site(url: Browser.webStore, name: "Web Store", pinned: nil, store: true))
        }
        let hidden = self.hidden(in: history)
        for trace in history.topSites(filled * 2, skipping: hidden.union(hosts)) where out.count < filled {
            let site = host(of: trace.url)
            guard !site.isEmpty, hosts.insert(site).inserted else { continue }
            out.append(Site(url: trace.url, name: name(title: trace.title, host: site), pinned: nil))
        }
        return out
    }

    /// Extensions, and so the store's tile, need macOS 15.4.
    static var storePossible: Bool {
        if #available(macOS 15.4, *) { return true }
        return false
    }

    /// A site's short name from its front page's title: the part of
    /// "GitHub: Let's build from here" that names the site, or its address's
    /// own word: en.wikipedia.org is Wikipedia, mail.google.com Mail.
    static func name(title: String, host: String) -> String {
        let labels = host.split(separator: ".").map(String.init)
        // 192.168.1.1, a machine at home: its address, there being no word in it.
        if let last = labels.last, last.allSatisfy(\.isNumber) || host.contains(":") { return host }
        var core = labels.count >= 2 ? labels[labels.count - 2] : host
        // bbc.co.uk: the name is before the "co".
        if labels.count >= 3, core.count <= 3 { core = labels[labels.count - 3] }
        let parts = title.components(separatedBy: CharacterSet(charactersIn: "|–—·:•-"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 24 }
        let fits = parts.filter { $0.lowercased().filter { !$0.isWhitespace }.contains(core.lowercased()) }
        // As wide as a tile shows whole; else the address's own word for it.
        if let short = fits.min(by: { $0.count < $1.count }), short.count <= 12 { return short }
        // mail.google.com: Mail, not one more Google.
        if labels.count >= 3, let first = labels.first, first != core, first.count > 3 { core = first }
        return core.count <= 3 ? core.uppercased() : core.prefix(1).uppercased() + core.dropFirst()
    }

    // Hidden sites: this profile's, kept on this Mac.

    @MainActor static func hiddenKey(_ history: History) -> String { "moyur.today.hidden." + history.name }

    @MainActor static func hidden(in history: History) -> Set<String> {
        Set(Store.settings.stringArray(forKey: hiddenKey(history)) ?? [])
    }

    @MainActor static func hide(_ site: Site, in history: History) {
        var now = hidden(in: history)
        now.insert(site.host)
        Store.settings.set(Array(now).sorted(), forKey: hiddenKey(history))
    }

    /// Edit sites › the pin: into the Home folder, where it stays first.
    @MainActor static func pin(_ site: Site, in browser: Browser) {
        if case let .failure(problem) = browser.bookmarks.addTile(name: site.name, url: site.url) {
            browser.announce(problem.said)
        }
    }

    /// Add a site: one typed in, kept with the others. Its icon is asked for
    /// this once. The reason when it can't be.
    @MainActor static func add(name: String, typed: String, in browser: Browser) -> TileAddress.Problem? {
        switch TileAddress.read(typed) {
        case let .failure(problem): return problem
        case let .success(url):
            if case let .failure(problem) = browser.bookmarks.addTile(name: name, url: url) { return problem }
            Favicons.shared.fetchOnce(for: url)
            return nil
        }
    }

    @MainActor static func unpin(_ site: Site, in browser: Browser) {
        guard let id = site.pinned else { return }
        browser.bookmarks.removeTile(id)
    }

    // MARK: the cards

    struct Row: Identifiable {
        enum Kind { case page(URL, read: Double?), todo, note(UUID) }
        let id: String
        let title: String
        let kind: Kind
    }

    struct Card: Identifiable {
        enum Kind: String { case reading, today, phone }
        let kind: Kind
        let title: String
        let icon: String
        let trailing: String
        let rows: [Row]
        var id: String { kind.rawValue }
    }

    @MainActor static func cards(_ browser: Browser, history: History) -> [Card] {
        var out: [Card] = []
        let open = Set(browser.tabs.compactMap { $0.address?.absoluteString })
        let places = HalfRead.shared.shown(in: history, open: open)
        if !places.isEmpty {
            out.append(Card(kind: .reading, title: "Continue reading", icon: "book", trailing: "",
                            rows: places.compactMap { place in
                                URL(string: place.url).map {
                                    Row(id: place.url, title: place.title.isEmpty ? host(of: $0) : place.title,
                                        kind: .page($0, read: place.read))
                                }
                            }))
        }
        let todos = TodoStore.shared
        var rows: [Row] = []
        if todos.access == .granted {
            rows = todos.open.prefix(3).map { Row(id: "todo." + $0.id, title: $0.title, kind: .todo) }
        }
        for note in NotesStore.shared.notes.prefix(3 - rows.count) {
            let line = note.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            rows.append(Row(id: "note." + note.id.uuidString, title: line, kind: .note(note.id)))
        }
        if !rows.isEmpty {
            let left = todos.access == .granted ? todos.left : 0
            out.append(Card(kind: .today, title: "Today", icon: "checklist",
                            trailing: left > 0 ? "\(left) left" : "", rows: rows))
        }
        let sync = ICloudSync.shared
        if sync.on, let (_, device) = sync.devices.first(where: { $0.tabs.platform == "ios" }) ?? sync.devices.first {
            let pages = device.tabs.prefix(3).compactMap { page -> Row? in
                guard let url = URL(string: page.url), ["http", "https"].contains(url.scheme ?? "") else { return nil }
                return Row(id: "phone." + page.url, title: page.title.isEmpty ? host(of: url) : page.title,
                           kind: .page(url, read: nil))
            }
            if !pages.isEmpty {
                out.append(Card(kind: .phone, title: "On " + ICloudSync.title(device),
                                icon: device.platform == "ios" ? "iphone" : "laptopcomputer", trailing: "", rows: pages))
            }
        }
        return out
    }

    // MARK: how tall

    static func sitesHeight(_ count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        let rows = CGFloat((count + columns - 1) / columns)
        return rows * tileHeight + (rows - 1) * gap
    }

    /// Room under the field, from its bottom edge to the page's.
    static func room(_ pageHeight: CGFloat) -> CGFloat { pageHeight - Omnibox.below(pageHeight) - 20 }

    /// Tiles drawn for these sites: Add a site after them, while there is
    /// room to keep one more. Never from a private tab.
    static func tiles(_ sites: [Site], shy: Bool) -> Int { sites.count + (adds(sites, shy: shy) ? 1 : 0) }
    static func adds(_ sites: [Site], shy: Bool) -> Bool { !shy && sites.filter { $0.pinned != nil }.count < most }

    /// What the board draws, in order, for a page this tall.
    struct Plan {
        var sites: Int
        /// Rows of "Get to know Moyur" (Primer.swift): all, one, or none.
        var guide = 0
        var cards: Bool
        var rows = 3
        var foot: Bool
        var height: CGFloat {
            var parts: [CGFloat] = []
            if sites > 0 { parts.append(Today.sitesHeight(sites)) }
            if guide > 0 { parts.append(PrimerCard.height(rows: guide)) }
            if cards { parts.append(Today.cardHeight(rows: rows)) }
            if foot { parts.append(Today.footHeight) }
            return parts.reduce(0, +) + CGFloat(max(0, parts.count - 1)) * Today.parting
        }
    }

    /// The line at the foot: this week's blocked count, and Edit sites when
    /// there are sites to edit. Nothing to say, no line.
    static func foot(sites: Int, blocked: Int) -> Bool { blocked > 0 || sites > 0 }

    /// `rows`: the most rows any card has.
    static func plan(sites: Int, guide: Int = 0, cards: Int, rows: Int = 3, foot: Bool, room: CGFloat?) -> Plan {
        var plan = Plan(sites: sites, guide: guide, cards: cards > 0, rows: rows, foot: foot)
        guard let room else { return plan }
        if plan.height > room { plan.cards = false }
        if plan.height > room { plan.sites = min(sites, columns) }
        if plan.height > room { plan.guide = min(guide, 1) }
        if plan.height > room { plan.foot = false }
        return plan
    }

    @MainActor static func shows(_ browser: Browser) -> Bool {
        browser.prefs.homeGrid && !browser.prefs.homeTiles && browser.active?.isBlank == true
            && browser.typing.typed.isEmpty
    }

    /// The list's rows on this tab: none in a private one, or once put away.
    @MainActor static func guide(_ tab: Tab?) -> Int {
        Primer.shared.on && tab?.shy == false ? Primer.Step.allCases.count : 0
    }

    /// How tall the board stands under the field: what goes under it (the
    /// iPhone line, the open tabs a Split View side offers) starts below.
    @MainActor static func height(_ browser: Browser) -> CGFloat {
        guard shows(browser), let tab = browser.active else { return 0 }
        let history = browser.history(of: tab)
        let room = browser.window?.contentView.map { room($0.bounds.height) }
        let sites = sites(browser, history: history)
        let cards = Today.cards(browser, history: history)
        return plan(sites: tiles(sites, shy: tab.shy), guide: guide(tab), cards: cards.count, rows: cards.map(\.rows.count).max() ?? 0,
                    foot: foot(sites: sites.count, blocked: BlockedTally.shared.week), room: room).height
    }

    /// For the bench.
    @MainActor static func describe(_ browser: Browser) -> [String: Any] {
        guard let tab = browser.active else { return ["shows": false] }
        let history = browser.history(of: tab)
        return [
            "shows": shows(browser),
            "sites": sites(browser, history: history).map { ["name": $0.name, "url": $0.id, "pinned": $0.pinned != nil] },
            "cards": cards(browser, history: history).map { card in
                ["kind": card.kind.rawValue, "title": card.title, "trailing": card.trailing,
                 "rows": card.rows.map(\.title)] as [String: Any]
            },
            "blocked": BlockedTally.shared.week,
            "guide": ["on": Primer.shared.on, "rows": guide(tab), "done": Primer.shared.done.map(\.rawValue).sorted()] as [String: Any],
            "height": Double(height(browser)),
            "hidden": Array(hidden(in: history)).sorted(),
        ]
    }
}

// MARK: - pages left part of the way down

/// Long pages read part of the way, newest first: from the scroll each tab
/// reports (Tab.scrolled), never a private tab's. Kept in Moyur's settings
/// on this Mac, by the history they belong to, two weeks at most.
@MainActor
final class HalfRead {
    static let shared = HalfRead()
    static let key = "moyur.today.halfRead"

    struct Place: Codable, Equatable {
        var url: String
        var title: String
        var read: Double
        var at: Date
        /// The history it was read in (History.name): each profile its own.
        var book: String
    }

    private(set) var places: [Place]
    private var saving: DispatchWorkItem?
    static let kept: TimeInterval = 14 * 86_400
    static let most = 30
    /// A page this many screens long, or longer, is one to come back to.
    static let long = 3.0

    init() {
        let data = Store.settings.data(forKey: Self.key)
        places = data.flatMap { try? JSONDecoder().decode([Place].self, from: $0) } ?? []
    }

    /// A tab's page scrolled to `read` (0 to 1) of its length.
    func note(_ url: URL, title: String, read: Double, screens: Double?, book: String) {
        guard let screens, screens >= Self.long, ["http", "https"].contains(url.scheme ?? "") else { return }
        let address = Self.address(url)
        let index = places.firstIndex { $0.url == address && $0.book == book }
        if read >= 0.92 {
            // Read to the end: done with.
            if let index { places.remove(at: index); save() }
            return
        }
        guard read >= 0.15 else { return }
        var place = index.map { places.remove(at: $0) } ?? Place(url: address, title: title, read: read, at: Date(), book: book)
        place.read = read
        place.at = Date()
        if !title.isEmpty { place.title = title }
        places.insert(place, at: 0)
        if places.count > Self.most { places.removeLast(places.count - Self.most) }
        save()
    }

    func forget(_ url: URL, in history: History) {
        let address = Self.address(url)
        places.removeAll { $0.url == address && $0.book == history.name }
        save()
    }

    /// The newest three of this history's, not open in the window, still in
    /// the history (clearing it clears these), from the last two weeks.
    func shown(in history: History, open: Set<String>, now: Date = Date()) -> [Place] {
        Array(places.lazy.filter { place in
            place.book == history.name && now.timeIntervalSince(place.at) < Self.kept && !open.contains(place.url)
                && URL(string: place.url).map(history.has) == true
        }.prefix(3))
    }

    static func address(_ url: URL) -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        parts.fragment = nil
        return parts.url?.absoluteString ?? url.absoluteString
    }

    private func save() {
        saving?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let now = Date()
            places.removeAll { now.timeIntervalSince($0.at) >= Self.kept }
            Store.settings.set(try? JSONEncoder().encode(places), forKey: Self.key)
        }
        saving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }
}

// MARK: - what the blocker stopped

/// Requests the blocker's lists stopped, by day, for "this week": a number
/// on this Mac and nothing else, never a private tab's. WebKit tells the
/// tab's navigation delegate each time a content rule list blocks a load.
@MainActor
final class BlockedTally {
    static let shared = BlockedTally()
    static let key = "moyur.today.blocked"
    private var days: [String: Int]
    private var saving: DispatchWorkItem?

    init() {
        days = Store.settings.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
    }

    static func day(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func add(_ count: Int = 1, now: Date = Date()) {
        days[Self.day(now), default: 0] += count
        guard saving == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            saving = nil
            let keep = Set((0..<8).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: Date()).map(Self.day) })
            days = days.filter { keep.contains($0.key) }
            Store.settings.set(days, forKey: Self.key)
        }
        saving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    /// Today and the six days before it.
    var week: Int {
        (0..<7).reduce(0) { sum, back in
            sum + (Calendar.current.date(byAdding: .day, value: -back, to: Date()).map { days[Self.day($0)] ?? 0 } ?? 0)
        }
    }
}

extension Browser {
    /// WebKit: one of the content rule lists acted on a load in a tab. Only
    /// a blocked load is counted, and never in a private tab.
    @objc(_webView:contentRuleListWithIdentifier:performedAction:forURL:)
    func ruleListActed(_ webView: WKWebView, identifier: String, action: NSObject, url: URL) {
        let key = "blockedLoad"
        guard action.responds(to: NSSelectorFromString(key)), (action.value(forKey: key) as? Bool) == true,
              let tab = tab(for: webView), !tab.shy else { return }
        BlockedTally.shared.add()
    }
}

// MARK: - drawn

struct TodayBoard: View {
    let browser: Browser
    @ObservedObject var history: History
    @ObservedObject private var todos = TodoStore.shared
    @ObservedObject private var notes = NotesStore.shared
    @ObservedObject private var sync = ICloudSync.shared
    @ObservedObject private var primer = Primer.shared
    @State private var editing = false
    @State private var adding = false
    @State private var hovered: String?

    private var shy: Bool { browser.active?.shy ?? false }

    var body: some View {
        let sites = Today.sites(browser, history: history)
        let cards = Today.cards(browser, history: history)
        let blocked = BlockedTally.shared.week
        GeometryReader { page in
            let width = min(Metrics.fieldWidth, max(0, page.size.width - 28))
            let plan = Today.plan(sites: Today.tiles(sites, shy: shy), guide: Today.guide(browser.active), cards: cards.count, rows: cards.map(\.rows.count).max() ?? 0, foot: Today.foot(sites: sites.count, blocked: blocked),
                                  room: Today.room(page.size.height))
            VStack(spacing: Today.parting) {
                if plan.sites > 0 { grid(Array(tiles(sites).prefix(plan.sites)), width: width) }
                if plan.guide > 0 { PrimerCard(browser: browser, rows: plan.guide) }
                if plan.cards { row(cards) }
                if plan.foot { foot(blocked, sites: !sites.isEmpty) }
            }
            .frame(width: width)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, Omnibox.below(page.size.height))
        }
        .onChange(of: browser.activeID) { editing = false; adding = false }
    }

    // MARK: sites

    private enum Tile: Identifiable {
        case site(Today.Site), add
        var id: String { if case let .site(site) = self { site.id } else { "add" } }
    }

    private func tiles(_ sites: [Today.Site]) -> [Tile] {
        sites.map(Tile.site) + (Today.adds(sites, shy: shy) ? [.add] : [])
    }

    private func grid(_ tiles: [Tile], width: CGFloat) -> some View {
        // Narrower than the field stands in a wide window, the tiles come
        // closer first and then get smaller: always six to a row.
        let gap = width < Metrics.fieldWidth ? 8 : Today.gap
        let each = max(0, min(Today.tileWidth, (width - gap * CGFloat(Today.columns - 1)) / CGFloat(Today.columns)))
        let rows = stride(from: 0, to: tiles.count, by: Today.columns).map { Array(tiles[$0..<min($0 + Today.columns, tiles.count)]) }
        return VStack(spacing: Today.gap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: gap) {
                    ForEach(row) { tile in
                        switch tile {
                        case let .site(site): self.tile(site, width: each)
                        case .add: add(width: each)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Today.sitesHeight(tiles.count))
    }

    /// A tile: a square of the field's own colour with the icon in it, and
    /// the name under it.
    private func face(_ name: String, width: CGFloat, lit: Bool, @ViewBuilder icon: () -> some View) -> some View {
        let square = min(Today.square, width)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(spacing: 8) {
            icon()
                .frame(width: square, height: Today.square)
                .background(shape.fill(Palette.ink.opacity(lit ? 0.06 : 0)))
                .background(shape.fill(Palette.field))
                .overlay(shape.strokeBorder(Palette.hairline))
            Text(verbatim: name)
                .font(.system(size: 12))
                .foregroundStyle(lit ? Palette.ink : Palette.ink.opacity(0.8))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: width, height: 16)
        }
        .frame(width: width, height: Today.tileHeight)
        .contentShape(Rectangle())
        .animation(Motion.quick, value: lit)
    }

    private func hover(_ id: String, _ over: Bool) { hovered = over ? id : (hovered == id ? nil : hovered) }

    private func tile(_ site: Today.Site, width: CGFloat) -> some View {
        let lit = hovered == site.id
        return Button {
            if site.store { UsageReports.note("storeTile") }
            browser.openBookmark(site.url)
        } label: {
            face(site.name, width: width, lit: lit) {
                if site.store {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(Palette.ink.opacity(0.75))
                } else if let icon = Favicons.shared.cached(for: site.url) {
                    Mark(icon: icon, letter: "", size: 22)
                } else {
                    Text(verbatim: HomeTiles.letter(site.name))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.ink.opacity(0.75))
                }
            }
        }
        .buttonStyle(.plain)
        .help(site.store ? "Chrome extensions for Moyur" : site.host)
        .onHover { hover(site.id, $0) }
        .overlay(alignment: .top) {
            if editing { edits(site).frame(width: min(Today.square, width) + 14).offset(y: -7) }
        }
        .contextMenu {
            Button("Open in New Tab") { browser.open(site.url, foreground: true, from: browser.active) }
            if !shy {
                if !site.store {
                    Button(site.pinned == nil ? "Keep on New Tabs" : "Stop Keeping") { keep(site) }
                }
                if site.pinned == nil { Button("Don\u{2019}t Show Here") { drop(site) } }
            }
        }
        .accessibilityLabel(site.name)
    }

    private func add(width: CGFloat) -> some View {
        let lit = hovered == "add" || adding
        return Button { adding = true } label: {
            face("Add a site", width: width, lit: lit) {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(lit ? Palette.ink : Palette.muted)
            }
        }
        .buttonStyle(.plain)
        .onHover { hover("add", $0) }
        .popover(isPresented: $adding, arrowEdge: .bottom) {
            SiteForm(browser: browser) {
                adding = false
                history.objectWillChange.send()
            }
        }
        .accessibilityLabel("Add a site")
    }

    private func keep(_ site: Today.Site) {
        site.pinned == nil ? Today.pin(site, in: browser) : Today.unpin(site, in: browser)
        history.objectWillChange.send()
    }

    private func drop(_ site: Today.Site) {
        if site.store { browser.prefs.storeOnNewTabs = false } else { Today.hide(site, in: history) }
        history.objectWillChange.send()
    }

    /// Edit sites: a pin to keep the site first (or let it go), and a × to
    /// stop showing it, on the square's two corners.
    private func edits(_ site: Today.Site) -> some View {
        HStack(spacing: 0) {
            if !site.store {
                small(site.pinned == nil ? "pin" : "pin.slash", help: site.pinned == nil ? "Keep on new tabs" : "Stop keeping") { keep(site) }
            }
            Spacer(minLength: 0)
            if site.pinned == nil {
                small("xmark", help: site.store ? "Don\u{2019}t show the Chrome Web Store" : "Don\u{2019}t show this site") { drop(site) }
            }
        }
    }

    private func small(_ symbol: String, help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Palette.ground))
                .overlay(Circle().strokeBorder(Palette.hairline))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: cards

    private func row(_ cards: [Today.Card]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(cards) { card in self.card(card) }
        }
        .frame(height: Today.cardHeight(rows: cards.map(\.rows.count).max() ?? 0))
    }

    private func card(_ card: Today.Card) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: card.icon)
                    .font(.system(size: 11))
                Text(card.title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !card.trailing.isEmpty {
                    Text(card.trailing).font(.system(size: 11).monospacedDigit())
                }
            }
            .foregroundStyle(Palette.muted)
            .padding(.bottom, 2)
            ForEach(card.rows) { row in line(row, in: card) }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Round.card, style: .continuous).fill(Palette.ink.opacity(0.03)))
        // Solid under the tint, as the sites are: the picture came through.
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: Round.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Round.card, style: .continuous).strokeBorder(Palette.hairline))
    }

    private func line(_ row: Today.Row, in card: Today.Card) -> some View {
        HStack(spacing: 6) {
            Button { open(row) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        switch row.kind {
                        case .todo: Image(systemName: "circle").font(.system(size: 9)).foregroundStyle(Palette.muted)
                        case .note: Image(systemName: "note.text").font(.system(size: 9)).foregroundStyle(Palette.muted)
                        case .page: EmptyView()
                        }
                        Text(verbatim: row.title)
                            .font(.system(size: 12))
                            .foregroundStyle(hovered == row.id ? Palette.ink : Palette.ink.opacity(0.85))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if case let .page(_, read?) = row.kind {
                        GeometryReader { bar in
                            Capsule().fill(Palette.ink.opacity(0.08))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Palette.accent).frame(width: bar.size.width * read)
                                }
                        }
                        .frame(height: 2.5)
                        .accessibilityLabel("\(Int(read * 100)) percent read")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 ? row.id : (hovered == row.id ? nil : hovered) }
            if card.kind == .reading, case let .page(url, _) = row.kind, !shy {
                Button { HalfRead.shared.forget(url, in: history); history.objectWillChange.send() } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Take off Continue reading")
                .accessibilityLabel("Take off Continue reading")
            }
        }
    }

    private func open(_ row: Today.Row) {
        switch row.kind {
        case let .page(url, read):
            browser.openBookmark(url)
            if let read, let tab = browser.active, tab.address == url { tab.resumeAt = read }
        case .todo:
            browser.showDesk(.todo)
        case let .note(id):
            MoyurDesk.shared.open(id, in: browser)
            browser.showDesk(.notes)
        }
    }

    // MARK: the line at the foot

    private func foot(_ blocked: Int, sites: Bool) -> some View {
        HStack(spacing: 8) {
            if blocked > 0 {
                Image(systemName: "shield").font(.system(size: 13))
                Text(blocked == 1 ? "1 ad or tracker blocked this week" : "\(blocked.formatted()) ads and trackers blocked this week")
                    .font(.system(size: 13).monospacedDigit())
            }
            // Together under the field, not at the far ends of the row,
            // where Edit sites lay on the theme's picture and was lost.
            if sites, !shy {
                if blocked > 0 { Text(verbatim: "·").font(.system(size: 13)) }
                Button(editing ? "Done" : "Edit sites") { editing.toggle() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: editing ? .semibold : .regular))
                    .foregroundStyle(editing ? Palette.ink : Palette.muted)
            }
        }
        // Ground of its own: the theme's picture runs under it.
        .padding(.horizontal, 10)
        .frame(height: Today.footHeight)
        .background(Palette.ground.opacity(0.88), in: Capsule())
        .frame(maxWidth: .infinity)
        .foregroundStyle(Palette.muted)
        .frame(height: Today.footHeight)
    }
}

/// Add a site: its address, and a name if you like. It goes into the Home
/// folder of your bookmarks, and stays first on every new tab.
private struct SiteForm: View {
    let browser: Browser
    let done: () -> Void
    @State private var address = ""
    @State private var name = ""
    @State private var problem: String?
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add a site")
                .font(.system(size: 13, weight: .semibold))
            TextField("Address", text: $address, prompt: Text("example.com"))
                .focused($typing)
                .onSubmit(save)
            TextField("Name", text: $name, prompt: Text("Name, if you like"))
                .onSubmit(save)
            if let problem {
                Text(verbatim: problem)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.unsafe)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Cancel", action: done)
                Button("Add", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 2)
        }
        .textFieldStyle(.roundedBorder)
        .padding(16)
        .frame(width: 280)
        .onAppear { typing = true }
        .onExitCommand(perform: done)
    }

    private func save() {
        if let failed = Today.add(name: name, typed: address, in: browser) {
            problem = failed.said
            typing = true
        } else {
            done()
        }
    }
}
