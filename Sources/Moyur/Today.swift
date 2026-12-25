import SwiftUI
import WebKit

// Today: what a new tab shows under the address field (Moyur 0.3.1, in
// place of the plain grid of Home bookmarks).
//
//   - Eight sites: the ones in your bookmark folder called Home first (kept
//     there with the pin), then the sites you visit most, by the same
//     frecency the address field ranks its suggestions by. All of it is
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
    /// Sites on the board, at most.
    static let most = 8
    static let columns = 4
    static let chipHeight: CGFloat = 34
    static let gap: CGFloat = 8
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
        if browser.prefs.storeOnNewTabs, storePossible, out.count < most, hosts.insert(host(of: Browser.webStore)).inserted {
            out.append(Site(url: Browser.webStore, name: "Chrome Web Store", pinned: nil, store: true))
        }
        let hidden = self.hidden(in: history)
        for trace in history.topSites(most * 2, skipping: hidden.union(hosts)) where out.count < most {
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
    /// "GitHub: Let's build from here" that names the site, or its address.
    static func name(title: String, host: String) -> String {
        let labels = host.split(separator: ".").map(String.init)
        var core = labels.count >= 2 ? labels[labels.count - 2] : host
        // bbc.co.uk: the name is before the "co".
        if labels.count >= 3, core.count <= 3 { core = labels[labels.count - 3] }
        let parts = title.components(separatedBy: CharacterSet(charactersIn: "|–—·:•-"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 24 }
        let fits = parts.filter { $0.lowercased().filter { !$0.isWhitespace }.contains(core.lowercased()) }
        return fits.min { $0.count < $1.count } ?? host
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
        return rows * chipHeight + (rows - 1) * gap
    }

    /// Room under the field, from its bottom edge to the page's.
    static func room(_ pageHeight: CGFloat) -> CGFloat { pageHeight / 2 - 5 - 20 }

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
            return parts.reduce(0, +) + CGFloat(max(0, parts.count - 1)) * 14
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
        let count = sites(browser, history: history).count
        let cards = Today.cards(browser, history: history)
        return plan(sites: count, guide: guide(tab), cards: cards.count, rows: cards.map(\.rows.count).max() ?? 0,
                    foot: foot(sites: count, blocked: BlockedTally.shared.week), room: room).height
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
    @State private var hovered: String?

    private var shy: Bool { browser.active?.shy ?? false }

    var body: some View {
        let sites = Today.sites(browser, history: history)
        let cards = Today.cards(browser, history: history)
        let blocked = BlockedTally.shared.week
        GeometryReader { page in
            let width = min(Metrics.fieldWidth + 120, max(0, page.size.width - 28))
            let plan = Today.plan(sites: sites.count, guide: Today.guide(browser.active), cards: cards.count, rows: cards.map(\.rows.count).max() ?? 0, foot: Today.foot(sites: sites.count, blocked: blocked),
                                  room: Today.room(page.size.height))
            VStack(spacing: 14) {
                if plan.sites > 0 { grid(Array(sites.prefix(plan.sites))) }
                if plan.guide > 0 { PrimerCard(browser: browser, rows: plan.guide) }
                if plan.cards { row(cards) }
                if plan.foot { foot(blocked, sites: !sites.isEmpty) }
            }
            .frame(width: width)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, page.size.height / 2 - 30 + 25 + 10)
        }
        .onChange(of: browser.activeID) { editing = false }
    }

    // MARK: sites

    @ViewBuilder
    private func grid(_ sites: [Today.Site]) -> some View {
        // Every row as wide a chip each, centred under the field: a row
        // that isn't full sat at the left, out past the field's edge, with
        // the rest of it empty.
        let rows = stride(from: 0, to: sites.count, by: Today.columns).map { Array(sites[$0..<min($0 + Today.columns, sites.count)]) }
        let height = CGFloat(rows.count) * Today.chipHeight + CGFloat(max(0, rows.count - 1)) * Today.gap
        GeometryReader { box in
            // A few sites in a narrow window share all of it, up to the
            // width four have in a wide one: at a quarter each, their names
            // were cut short with room to spare.
            let across = CGFloat(min(Today.columns, max(1, sites.count)))
            let widest = (Metrics.fieldWidth + 120 - Today.gap * CGFloat(Today.columns - 1)) / CGFloat(Today.columns)
            let each = min(widest, (box.size.width - Today.gap * (across - 1)) / across)
            VStack(spacing: Today.gap) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: Today.gap) {
                        ForEach(row) { site in chip(site).frame(width: max(0, each)) }
                    }
                }
            }
            .frame(width: box.size.width)
        }
        .frame(height: height)
    }

    private func chip(_ site: Today.Site) -> some View {
        let lit = hovered == site.id
        return Button {
            if site.store { UsageReports.note("storeTile") }
            browser.openBookmark(site.url)
        } label: {
            HStack(spacing: 8) {
                Group {
                    if site.store {
                        Image(systemName: "puzzlepiece.extension")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(lit ? Palette.ink : Palette.muted)
                            .frame(width: 16, height: 16)
                    } else if let icon = Favicons.shared.cached(for: site.url) {
                        Mark(icon: icon, letter: "", size: 16)
                    } else {
                        Text(verbatim: String(site.name.prefix(1)).uppercased())
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(lit ? Palette.ink : Palette.muted)
                            .frame(width: 16, height: 16)
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Palette.ink.opacity(0.06)))
                    }
                }
                Text(verbatim: site.name)
                    .font(.system(size: 12))
                    .foregroundStyle(lit ? Palette.ink : Palette.ink.opacity(0.8))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: Today.chipHeight, maxHeight: Today.chipHeight)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(lit ? Palette.ink.opacity(0.07) : Palette.ink.opacity(0.035)))
            // Solid under the tint: in a small window the row lies on the
            // theme's picture, which came through the names.
            .background(Palette.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(site.store ? "Chrome extensions for Moyur" : site.host)
        .onHover { hovered = $0 ? site.id : (hovered == site.id ? nil : hovered) }
        .overlay(alignment: .trailing) {
            if editing { edits(site) }
        }
        .accessibilityLabel(site.name)
    }

    /// Edit sites: a pin to keep the site first (or let it go), and a × to
    /// stop showing it.
    private func edits(_ site: Today.Site) -> some View {
        HStack(spacing: 2) {
            if site.store {
                small("xmark", help: "Don\u{2019}t show the Chrome Web Store") {
                    browser.prefs.storeOnNewTabs = false
                    history.objectWillChange.send()
                }
            } else {
                small(site.pinned == nil ? "pin" : "pin.slash", help: site.pinned == nil ? "Keep on new tabs" : "Stop keeping") {
                    site.pinned == nil ? Today.pin(site, in: browser) : Today.unpin(site, in: browser)
                    history.objectWillChange.send()
                }
                if site.pinned == nil {
                    small("xmark", help: "Don\u{2019}t show this site") {
                        Today.hide(site, in: history)
                        history.objectWillChange.send()
                    }
                }
            }
        }
        .padding(.trailing, 5)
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
        HStack(alignment: .top, spacing: 10) {
            ForEach(cards) { card in self.card(card) }
        }
        .frame(height: Today.cardHeight(rows: cards.map(\.rows.count).max() ?? 0))
    }

    private func card(_ card: Today.Card) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: card.icon)
                    .font(.system(size: 10.5))
                Text(card.title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !card.trailing.isEmpty {
                    Text(card.trailing).font(.system(size: 10.5).monospacedDigit())
                }
            }
            .foregroundStyle(Palette.muted)
            .padding(.bottom, 2)
            ForEach(card.rows) { row in line(row, in: card) }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.ink.opacity(0.03)))
        // Solid under the tint, as the sites are: the picture came through.
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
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
        HStack(spacing: 6) {
            if blocked > 0 {
                Image(systemName: "shield").font(.system(size: 10))
                Text(blocked == 1 ? "1 ad or tracker blocked this week" : "\(blocked.formatted()) ads and trackers blocked this week")
                    .font(.system(size: 11).monospacedDigit())
            }
            // Together under the field, not at the far ends of the row,
            // where Edit sites lay on the theme's picture and was lost.
            if sites, !shy {
                if blocked > 0 { Text(verbatim: "·").font(.system(size: 11)) }
                Button(editing ? "Done" : "Edit sites") { editing.toggle() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: editing ? .semibold : .regular))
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
