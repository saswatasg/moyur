import SwiftUI

// Saved tab groups (Moyur 1.4), as Chrome and Safari keep them: a group put
// away with Save and Close Group, its tabs closed and their memory given
// back, and opened again later from Tabs › Saved Groups, as it was. Kept in
// groups.json beside the session and, with Sync with iCloud on, on the
// user's other Macs too (the "groups" record). A removed one is kept as a
// marker, its pages gone, so the removal reaches the other Macs rather than
// the group coming back from them.

struct SavedGroup: Codable, Equatable, Identifiable {
    struct Page: Codable, Equatable {
        var url: String
        var title: String
    }

    var id: UUID
    var name: String
    var colour: Int?
    /// When it was saved, or last changed: the newer of two copies wins.
    var saved: Date
    var pages: [Page]
    /// Removed: a marker, so the removal travels.
    var gone = false

    private enum Keys: String, CodingKey { case id, name, colour, saved, pages, gone }

    init(id: UUID = UUID(), name: String, colour: Int?, saved: Date = Date(), pages: [Page], gone: Bool = false) {
        self.id = id
        self.name = name
        self.colour = colour
        self.saved = saved
        self.pages = pages
        self.gone = gone
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = (try? c.decode(String.self, forKey: .name)) ?? "Group"
        colour = try? c.decodeIfPresent(Int.self, forKey: .colour)
        saved = (try? c.decode(Date.self, forKey: .saved)) ?? .distantPast
        pages = (try? c.decode([Page].self, forKey: .pages)) ?? []
        gone = (try? c.decodeIfPresent(Bool.self, forKey: .gone)) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(colour, forKey: .colour)
        try c.encode(saved, forKey: .saved)
        try c.encode(pages, forKey: .pages)
        if gone { try c.encode(true, forKey: .gone) }
    }
}

enum SavedGroupsMerge {
    /// Every group either side knows, the newer copy of each; markers of
    /// removals older than 90 days go.
    static func merge(_ theirs: [SavedGroup], _ mine: [SavedGroup], now: Date = Date()) -> [SavedGroup] {
        var byID: [UUID: SavedGroup] = [:]
        for group in mine + theirs {
            if let known = byID[group.id], known.saved >= group.saved { continue }
            byID[group.id] = group
        }
        let cutoff = now.addingTimeInterval(-90 * 86_400)
        return byID.values
            .filter { !$0.gone || $0.saved > cutoff }
            .sorted { $0.saved == $1.saved ? $0.id.uuidString < $1.id.uuidString : $0.saved > $1.saved }
    }
}

@MainActor
final class SavedGroups: ObservableObject {
    static let shared = SavedGroups(file: Store.file("groups.json"))

    /// Every group known, removal markers included, newest first.
    @Published private(set) var all: [SavedGroup]
    private let file: URL

    init(file: URL) {
        self.file = file
        if let data = try? Data(contentsOf: file) {
            if let list = try? JSONDecoder.moyur.decode([SavedGroup].self, from: data) {
                all = list
            } else {
                Store.quarantine(file)
                all = []
            }
        } else {
            all = []
        }
    }

    /// The ones to offer, newest first.
    var shown: [SavedGroup] { all.filter { !$0.gone } }

    func add(_ group: SavedGroup) {
        all.removeAll { $0.id == group.id }
        all.insert(group, at: 0)
        keep()
    }

    func remove(_ id: UUID) {
        guard let at = all.firstIndex(where: { $0.id == id }) else { return }
        all[at].gone = true
        all[at].pages = []
        all[at].saved = Date()
        keep()
    }

    /// From iCloud: the merged list, as it is.
    func adopt(_ list: [SavedGroup]) {
        guard list != all else { return }
        all = list
        keep()
    }

    private func keep() {
        let list = all
        Disk.write(file) { try? JSONEncoder.moyur.encode(list) }
    }
}

extension JSONEncoder {
    /// Dates as seconds, as Moyur's other files keep them.
    static var moyur: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }
}

extension JSONDecoder {
    static var moyur: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}

extension Browser {
    /// Save and Close Group: the group's pages kept in Tabs › Saved Groups,
    /// then the group closed as Close Group closes it (⇧⌘T still brings it
    /// back at once).
    func saveAndCloseTabGroup(_ id: UUID) {
        guard let group = tabGroups.first(where: { $0.id == id }) else { return }
        let pages = tabs.filter { $0.groupID == id && kept($0) }.compactMap { tab -> SavedGroup.Page? in
            guard let url = tab.pending ?? tab.address ?? tab.page?.url else { return nil }
            return SavedGroup.Page(url: url.absoluteString, title: tab.title)
        }
        guard !pages.isEmpty else { closeTabGroup(id); return }
        SavedGroups.shared.add(SavedGroup(name: group.name, colour: group.colour, pages: pages))
        closeTabGroup(id)
        announce("Saved “\(group.name)” — Tabs › Saved Groups opens it again")
    }

    /// A saved group opened again: its tabs at the end of the row, as a
    /// group with its name and colour, the first in front. It stays saved
    /// until removed, as in Chrome.
    func openSavedGroup(_ saved: SavedGroup) {
        let urls = saved.pages.compactMap { URL(string: $0.url) }
        guard !urls.isEmpty, prefs.usesTabGroups else {
            for url in urls { _ = open(url, foreground: false, atEnd: true) }
            return
        }
        var opened: [Tab] = []
        for (index, url) in urls.enumerated() {
            opened.append(open(url, foreground: index == 0, atEnd: true, loose: true))
        }
        guard let first = opened.first else { return }
        let group = addTabGroup(containing: first)
        editingGroupID = nil
        renameTabGroup(group, to: saved.name)
        if let colour = saved.colour { setTabGroupColour(group, to: colour) }
        for tab in opened.dropFirst() { move(tab, toGroup: group) }
        writeSession(now: true)
    }
}

/// Tabs › Saved Groups: each saved group, to open or remove.
struct SavedGroupsMenu: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var store = SavedGroups.shared

    var body: some View {
        if store.shown.isEmpty {
            Text("No Saved Groups")
            Text("Right-click a group › Save and Close Group")
        } else {
            ForEach(store.shown) { group in
                Menu("\(group.name) (\(group.pages.count))") {
                    Button("Open Group") { browser.openSavedGroup(group) }
                    Divider()
                    ForEach(Array(group.pages.prefix(12).enumerated()), id: \.offset) { _, page in
                        Button(page.title.isEmpty ? page.url : page.title) {
                            if let url = URL(string: page.url) { _ = browser.open(url, foreground: true) }
                        }
                    }
                    if group.pages.count > 12 { Text("and \(group.pages.count - 12) more") }
                    Divider()
                    Button("Remove Saved Group") { store.remove(group.id) }
                }
            }
        }
    }
}
