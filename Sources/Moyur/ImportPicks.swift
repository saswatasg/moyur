import SQLite3
import SwiftUI

// Choosing what comes over, one thing at a time. Every import starts with
// all of it ticked; each kind can open into a list (its sites, bookmarks and
// folders, extensions, open tabs or spaces) to untick what should stay
// behind. Used by the Bring Things Over sheet, the Welcome, and files
// another browser exported.

/// The kinds of thing an import brings.
enum ImportKind: String, CaseIterable, Identifiable {
    case passwords, bookmarks, history, tabs, spaces, extensions
    var id: String { rawValue }
}

/// What of one kind comes over: all of it, unless some was left out. The
/// keys left out are kept rather than the ones chosen, so anything the list
/// didn't hold when it was read still comes.
struct ImportPick: Equatable {
    var leftOut: Set<String> = []
    var takesAll: Bool { leftOut.isEmpty }
    func keeps(_ key: String) -> Bool { !leftOut.contains(key) }
}

/// One line to pick: a site, a bookmark or its folder, an extension, a tab
/// or a window of them, a space. A line with children is picked through
/// them; an empty folder is its own.
struct PickRow: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    var children: [PickRow] = []

    var isGroup: Bool { !children.isEmpty }
    /// The keys that are ticked and unticked: its own, or its children's.
    var leaves: [String] { children.isEmpty ? [id] : children.flatMap(\.leaves) }
}

extension Array where Element == PickRow {
    var leaves: [String] { flatMap(\.leaves) }

    /// How many of its leaves the pick keeps.
    func chosen(by pick: ImportPick) -> Int {
        pick.takesAll ? leaves.count : leaves.filter(pick.keeps).count
    }
}

// MARK: - the lists, and what the picks leave

enum ImportLists {
    private static func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String {
        n == 1 ? "1 \(one)" : "\(n.formatted()) \(many ?? one + "s")"
    }

    // MARK: bookmarks

    /// Folders and links, keyed by where they stand: the same file read
    /// twice gives the same keys.
    static func rows(bookmarks nodes: [Bookmark], path: String = "b") -> [PickRow] {
        nodes.enumerated().map { index, node in
            let key = "\(path)/\(index)"
            if node.isFolder {
                let children = rows(bookmarks: node.children ?? [], path: key)
                let count = Bookmarks.count(node.children ?? [])
                return PickRow(id: key, title: node.title.isEmpty ? "Untitled folder" : node.title,
                               detail: count == 0 ? "Empty" : plural(count, "bookmark"), children: children)
            }
            return PickRow(id: key, title: node.label, detail: node.host ?? "")
        }
    }

    /// The bookmarks the pick keeps: a folder stays while anything in it
    /// does, or, empty to begin with, unless it was unticked itself.
    static func pruned(_ nodes: [Bookmark], _ pick: ImportPick, path: String = "b") -> [Bookmark] {
        guard !pick.takesAll else { return nodes }
        return nodes.enumerated().compactMap { index, node in
            let key = "\(path)/\(index)"
            guard node.isFolder else { return pick.keeps(key) ? node : nil }
            let children = node.children ?? []
            if children.isEmpty { return pick.keeps(key) ? node : nil }
            let kept = pruned(children, pick, path: key)
            guard !kept.isEmpty else { return nil }
            var copy = node
            copy.children = kept
            return copy
        }
    }

    // MARK: history

    /// Places by site, most visited first.
    static func rows(places: [Chromium.Place]) -> [PickRow] {
        var pages: [String: Int] = [:]
        var visits: [String: Int] = [:]
        for place in places {
            let host = site(place.url)
            pages[host, default: 0] += 1
            visits[host, default: 0] += place.count
        }
        return pages.keys
            .sorted { (visits[$0] ?? 0, $1) > (visits[$1] ?? 0, $0) }
            .map { PickRow(id: "h:\($0)", title: $0, detail: plural(pages[$0] ?? 0, "page")) }
    }

    static func pruned(_ places: [Chromium.Place], _ pick: ImportPick) -> [Chromium.Place] {
        pick.takesAll ? places : places.filter { pick.keeps("h:\(site($0.url))") }
    }

    private static func site(_ url: URL) -> String {
        let host = url.host()?.lowercased() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: passwords

    /// The sites a browser keeps passwords for, read from its files alone:
    /// the addresses aren't behind its key, so listing them asks for nothing.
    static func passwordRows(_ source: ImportSource, profile: String?) -> [PickRow] {
        var hosts: [String] = []
        switch source {
        case .chromium(let s):
            for file in s.files(only: profile) {
                hosts += strings("""
                SELECT origin_url FROM logins WHERE blacklisted_by_user = 0 AND length(password_value) > 0
                """, in: file).map(Vault.host(of:))
            }
        case .mozilla(let s):
            for file in s.files(only: profile) {
                let folder = file.deletingLastPathComponent()
                guard let data = try? Data(contentsOf: folder.appendingPathComponent("logins.json")),
                      let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else { continue }
                hosts += ((doc["logins"] as? [[String: Any]]) ?? []).compactMap { login in
                    guard let host = login["hostname"] as? String,
                          (login["encryptedPassword"] as? String)?.isEmpty == false else { return nil }
                    return Vault.host(of: host)
                }
            }
        case .webkit:
            break
        }
        return rows(hosts: hosts.filter { !$0.isEmpty }, one: "password")
    }

    /// Sites from a passwords file another browser exported.
    static func passwordRows(csv texts: [String]) -> [PickRow] {
        rows(hosts: texts.flatMap(Vault.hosts(csv:)), one: "password")
    }

    private static func rows(hosts: [String], one: String) -> [PickRow] {
        var counts: [String: Int] = [:]
        hosts.forEach { counts[$0, default: 0] += 1 }
        return counts.keys
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { PickRow(id: "p:\($0)", title: $0, detail: plural(counts[$0] ?? 0, one)) }
    }

    static func pruned(_ found: Chromium.Found, _ pick: ImportPick) -> Chromium.Found {
        guard !pick.takesAll else { return found }
        var out = found
        out.logins = found.logins.filter { pick.keeps("p:\($0.host)") }
        out.never = found.never.filter { pick.keeps("p:\(Vault.host(of: $0))") }
        return out
    }

    /// The hosts a pick leaves out, for a passwords file.
    static func leftOutHosts(_ pick: ImportPick) -> Set<String> {
        Set(pick.leftOut.compactMap { $0.hasPrefix("p:") ? String($0.dropFirst(2)) : nil })
    }

    // MARK: open tabs

    /// The open tabs, by window when there is more than one.
    static func rows(session: SessionImport.Snapshot) -> [PickRow] {
        func tab(_ w: Int, _ i: Int, _ tab: SessionImport.Tab) -> PickRow {
            var detail = Address.pretty(tab.url)
            if let token = tab.group, let group = session.groups[token], !group.title.isEmpty {
                detail = "\(group.title) · \(detail)"
            }
            if tab.pinned { detail = "Pinned · \(detail)" }
            return PickRow(id: "t:\(w)/\(i)", title: tab.title.isEmpty ? Address.pretty(tab.url) : tab.title, detail: detail)
        }
        let windows = session.windows.enumerated().map { w, tabs in tabs.enumerated().map { tab(w, $0, $1) } }
        guard windows.count > 1 else { return windows.first ?? [] }
        return windows.enumerated().compactMap { w, tabs in
            tabs.isEmpty ? nil : PickRow(id: "t:\(w)", title: "Window \(w + 1)", detail: plural(tabs.count, "tab"), children: tabs)
        }
    }

    static func pruned(_ session: SessionImport.Snapshot, _ pick: ImportPick) -> SessionImport.Snapshot {
        guard !pick.takesAll else { return session }
        var out = session
        out.windows = session.windows.enumerated()
            .map { w, tabs in tabs.enumerated().filter { pick.keeps("t:\(w)/\($0.offset)") }.map(\.element) }
            .filter { !$0.isEmpty }
        let used = Set(out.windows.joined().compactMap(\.group))
        out.groups = session.groups.filter { used.contains($0.key) }
        out.found = out.tabs
        return out
    }

    // MARK: spaces

    /// Arc's or Zen's spaces, each with what is pinned in it, and the
    /// favourites (Zen's Essentials) shared by them.
    static func rows(sidebar: ArcSidebar, favourites: String) -> [PickRow] {
        func count(_ nodes: [ArcSidebar.Node]) -> Int {
            nodes.reduce(0) {
                switch $1 {
                case .item: return $0 + 1
                case .folder(let folder): return $0 + count(folder.items)
                }
            }
        }
        var out: [PickRow] = []
        let shared = sidebar.favorites.count + sidebar.favoritesByProfile.values.reduce(0) { $0 + $1.count }
        if shared > 0 {
            out.append(PickRow(id: "s:favorites", title: favourites, detail: plural(sidebar.favorites.isEmpty ? shared : sidebar.favorites.count, "pin")))
        }
        for (index, space) in sidebar.spaces.enumerated() {
            let pins = count(space.pinned) + (space.favorites?.count ?? 0)
            out.append(PickRow(id: "s:\(index)", title: space.name.isEmpty ? "Space \(index + 1)" : space.name,
                               detail: pins == 0 ? "Nothing pinned" : plural(pins, "pinned tab")))
        }
        return out
    }

    static func pruned(_ sidebar: ArcSidebar, _ pick: ImportPick) -> ArcSidebar {
        guard !pick.takesAll else { return sidebar }
        var out = sidebar
        out.spaces = sidebar.spaces.enumerated().filter { pick.keeps("s:\($0.offset)") }.map(\.element)
        if !pick.keeps("s:favorites") {
            out.favorites = []
            out.favoritesByProfile = [:]
        }
        return out
    }

    // MARK: extensions

    static func rows(extensions ids: [String], names: [String: String]) -> [PickRow] {
        ids.map { PickRow(id: "e:\($0)", title: names[$0] ?? "Extension \($0.prefix(6))", detail: "Chrome Web Store") }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    static func pruned(extensions ids: [String], _ pick: ImportPick) -> [String] {
        pick.takesAll ? ids : ids.filter { pick.keeps("e:\($0)") }
    }

    // MARK: reading

    /// Every row of one column from a copy of a SQLite file.
    private static func strings(_ sql: String, in file: URL) -> [String] {
        guard FileManager.default.fileExists(atPath: file.path), let copy = try? Snapshot(of: file) else { return [] }
        defer { withExtendedLifetime(copy) {} }
        var db: OpaquePointer?
        guard sqlite3_open_v2(copy.file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return [] }
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var out: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let text = sqlite3_column_text(statement, 0) { out.append(String(cString: text)) }
        }
        return out
    }

    /// A kind's list for a browser, read off the main thread when it is
    /// first opened. Bookmarks, history and passwords are read from the
    /// browser's files; the rest from what counting it already read.
    static func load(_ kind: ImportKind, from source: ImportSource, profile: String?,
                     preview: ImportSource.Preview?) -> [PickRow] {
        switch kind {
        case .bookmarks: return rows(bookmarks: source.bookmarks(profile: profile))
        case .history: return rows(places: source.places(profile: profile))
        case .passwords: return passwordRows(source, profile: profile)
        case .tabs: return preview.map { rows(session: $0.session) } ?? []
        case .spaces:
            guard !source.sidebarAsksKey, let sidebar = source.arcSidebar(profile: profile) else { return [] }
            return rows(sidebar: sidebar, favourites: source.name == "Zen" ? "Essentials" : "Favourites")
        case .extensions:
            guard case .chromium(let chromium) = source, let ids = preview?.extensions else { return [] }
            return rows(extensions: ids, names: Chromium.extensionNames(in: chromium, profile: profile))
        }
    }
}

extension Chromium {
    /// What each store extension a profile has is called, by id: its
    /// manifest's name, or, where that names a message, the message in
    /// English or the extension's own first language.
    static func extensionNames(in source: Source, profile: String?) -> [String: String] {
        var out: [String: String] = [:]
        for folder in source.profiles(only: profile) {
            for file in ["Preferences", "Secure Preferences"] {
                guard let data = try? source.data(file, in: folder),
                      let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let all = (top["extensions"] as? [String: Any])?["settings"] as? [String: Any]
                else { continue }
                for (id, entry) in all where out[id] == nil {
                    guard let manifest = (entry as? [String: Any])?["manifest"] as? [String: Any],
                          let name = manifest["name"] as? String, !name.isEmpty else { continue }
                    let shown = name.hasPrefix("__MSG_")
                        ? message(name, id: id, in: folder, of: source, locale: manifest["default_locale"] as? String)
                        : name
                    if let shown, !shown.isEmpty { out[id] = shown }
                }
            }
        }
        return out
    }

    /// "__MSG_appName__" read from the extension's _locales.
    private static func message(_ name: String, id: String, in folder: URL, of source: Source, locale: String?) -> String? {
        let key = name.dropFirst(6).dropLast(2).lowercased()
        guard let versions = source.file("Extensions/\(id)", in: folder),
              let version = (try? FileManager.default.contentsOfDirectory(atPath: versions.path))?.sorted().last
        else { return nil }
        for language in ["en", "en_US", "en_GB", locale].compactMap({ $0 }) {
            guard let data = try? source.data("Extensions/\(id)/\(version)/_locales/\(language)/messages.json", in: folder),
                  let messages = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            for (k, v) in messages where k.lowercased() == key {
                if let text = (v as? [String: Any])?["message"] as? String { return text }
            }
        }
        return nil
    }
}

// MARK: - the list

/// A list to tick and untick: All and None, a field to narrow a long one,
/// folders and windows that open, and a count of what will come.
struct PickList: View {
    let rows: [PickRow]
    @Binding var pick: ImportPick
    /// How many lines show before the list scrolls.
    var maxRows = 8
    /// The space at its sides: a card's own, or none outside one.
    var inset: CGFloat = 14
    @State private var query = ""
    @State private var open: Set<String> = []
    @FocusState private var hunting: Bool

    private static let rowHeight: CGFloat = 28

    private struct Shown: Identifiable {
        let row: PickRow
        let depth: Int
        var id: String { row.id }
    }

    /// What shows: the tree as opened, or, while narrowing, every line that
    /// matches, wherever it is.
    private var shown: [Shown] {
        let words = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !words.isEmpty {
            func matches(_ rows: [PickRow]) -> [Shown] {
                rows.flatMap { row -> [Shown] in
                    let own = row.title.lowercased().contains(words) || row.detail.lowercased().contains(words)
                    return (own ? [Shown(row: row, depth: 0)] : []) + (own && row.isGroup ? [] : matches(row.children))
                }
            }
            return matches(rows)
        }
        func walk(_ rows: [PickRow], _ depth: Int) -> [Shown] {
            rows.flatMap { row in
                [Shown(row: row, depth: depth)] + (open.contains(row.id) ? walk(row.children, depth + 1) : [])
            }
        }
        return walk(rows, 0)
    }

    var body: some View {
        let total = rows.leaves.count
        let chosen = rows.chosen(by: pick)
        let lines = shown
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if total > 12 {
                    Hunt(text: $query, prompt: "Find", focus: $hunting)
                        .frame(maxWidth: 220)
                }
                Spacer(minLength: 8)
                Text("\(chosen.formatted()) of \(total.formatted())")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .monospacedDigit()
                TextAction("All") { pick.leftOut = [] }
                    .disabled(chosen == total)
                TextAction("None") { pick.leftOut = Set(rows.leaves) }
                    .disabled(chosen == 0)
            }
            if lines.isEmpty {
                Text(query.isEmpty ? "Nothing to choose from" : "Nothing matches")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .frame(height: Self.rowHeight)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(lines) { line(for: $0) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(CGFloat(lines.count), CGFloat(maxRows)) * Self.rowHeight)
                .background(Palette.wash.opacity(0.5), in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
            }
        }
        .padding(.horizontal, inset)
        .padding(.bottom, inset == 0 ? 0 : 12)
    }

    private func state(of row: PickRow) -> Tick.State {
        let leaves = row.leaves
        let kept = leaves.filter(pick.keeps).count
        return kept == leaves.count ? .on : kept == 0 ? .off : .mixed
    }

    private func toggle(_ row: PickRow) {
        let leaves = row.leaves
        if state(of: row) == .on { pick.leftOut.formUnion(leaves) } else { pick.leftOut.subtract(leaves) }
    }

    private func line(for shown: Shown) -> some View {
        let row = shown.row
        let state = state(of: row)
        return HStack(spacing: 8) {
            if row.isGroup {
                Button {
                    if open.contains(row.id) { open.remove(row.id) } else { open.insert(row.id) }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(open.contains(row.id) && query.isEmpty ? 90 : 0))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 12, height: Self.rowHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!query.isEmpty)
                .accessibilityLabel(open.contains(row.id) ? "Close \(row.title)" : "Open \(row.title)")
            } else {
                Color.clear.frame(width: 12)
            }
            Tick(state: state)
            Text(row.title)
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            Text(row.detail)
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.leading, 8 + CGFloat(shown.depth) * 16)
        .padding(.trailing, 8)
        .frame(height: Self.rowHeight)
        .contentShape(Rectangle())
        .onTapGesture { toggle(row) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.detail.isEmpty ? row.title : "\(row.title), \(row.detail)")
        .accessibilityValue(state == .on ? "ticked" : state == .off ? "not ticked" : "some ticked")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle(row) }
    }
}

/// A tick box: the accent when on, a dash when some of a folder is, a
/// hairline when off.
struct Tick: View {
    enum State { case on, off, mixed }
    let state: State

    var body: some View {
        RoundedRectangle(cornerRadius: Round.mark, style: .continuous)
            .fill(state == .off ? Color.clear : Palette.accent)
            .overlay(
                RoundedRectangle(cornerRadius: Round.mark, style: .continuous)
                    .strokeBorder(state == .off ? Palette.faint : Color.clear, lineWidth: 1)
            )
            .overlay {
                if state != .off {
                    Image(systemName: state == .on ? "checkmark" : "minus")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 14, height: 14)
            .animation(Motion.quick, value: state)
    }
}

/// A quiet text button: what a list's All and None are, and Choose.
struct TextAction: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(enabled ? (hovering ? Palette.ink : Palette.muted) : Palette.faint)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// The control beside a kind's switch that opens its list: "Choose", or
/// how many of how many will come once some are left out.
struct ChooseButton: View {
    let chosen: Int?
    let total: Int?
    let open: Bool
    let action: () -> Void
    @State private var hovering = false

    private var label: String {
        if let chosen, let total, chosen != total { return "\(chosen.formatted()) of \(total.formatted())" }
        return "Choose"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label).monospacedDigit()
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .font(.system(size: 12))
            .foregroundStyle(hovering || open ? Palette.ink : Palette.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(open ? Palette.wash : (hovering ? Palette.hover : .clear),
                        in: RoundedRectangle(cornerRadius: Round.chip, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(open ? "Close the list" : "Choose which")
        .accessibilityValue(label)
    }
}
