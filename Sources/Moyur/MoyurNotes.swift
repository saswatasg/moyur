import Foundation
import Combine

// Notes: Moyur's own, kept in notes.json beside its other files and, with
// Sync with iCloud on, carried to the person's other Macs as one record,
// "notes" (ICloudSync). A note is plain text; its first line is its title.
// A note clipped from a page keeps where it came from. Deleting one keeps a
// marker for a while, so the delete reaches the other Macs instead of the
// note coming back from them.

struct Note: Codable, Equatable, Identifiable, Hashable {
    var id: UUID
    var text: String
    var created: Date
    var modified: Date
    var pinned = false
    /// The page it was clipped from, and that page's title.
    var source: String?
    var sourceTitle: String?
    /// Deleted: kept, empty, until other Macs have had time to hear.
    var deleted = false

    init(id: UUID = UUID(), text: String, created: Date = Date(), modified: Date? = nil, pinned: Bool = false,
         source: String? = nil, sourceTitle: String? = nil, deleted: Bool = false) {
        self.id = id
        self.text = text
        self.created = created
        self.modified = modified ?? created
        self.pinned = pinned
        self.source = source
        self.sourceTitle = sourceTitle
        self.deleted = deleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        created = try c.decode(Date.self, forKey: .created)
        modified = try c.decodeIfPresent(Date.self, forKey: .modified) ?? created
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        source = try c.decodeIfPresent(String.self, forKey: .source)
        sourceTitle = try c.decodeIfPresent(String.self, forKey: .sourceTitle)
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
    }

    /// Its first line with words on it.
    var title: String {
        let line = text.split(whereSeparator: \.isNewline).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return line.map { String($0.trimmingCharacters(in: .whitespaces).prefix(80)) } ?? ""
    }

    /// The next line with words on it, for the list.
    var preview: String {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.count > 1 ? String(lines[1].prefix(120)) : ""
    }
}

enum NotesMerge {
    /// Two lists of the same notes, as one: each note as it was last
    /// changed, wherever that was. A delete is a change like any other.
    static func merge(_ theirs: [Note], _ mine: [Note]) -> [Note] {
        var byID: [UUID: Note] = [:]
        for note in mine { byID[note.id] = note }
        for note in theirs {
            if let here = byID[note.id], here.modified >= note.modified { continue }
            byID[note.id] = note
        }
        return byID.values.sorted { $0.created == $1.created ? $0.id.uuidString < $1.id.uuidString : $0.created < $1.created }
    }

    /// Delete markers older than this are let go.
    static let keepDeleted: TimeInterval = 60 * 24 * 3600
}

@MainActor
final class NotesStore: ObservableObject {
    /// In its own world on a test run, as every other file is (Store.folder).
    static let shared = NotesStore(file: Store.file("notes.json"))
    /// Posted when a note changes here, so sync can send it.
    static let changed = Notification.Name("MoyurNotesChanged")

    /// Every note, the deleted ones' markers too, oldest first.
    @Published private(set) var all: [Note] = []
    private let file: URL?
    private var pending: DispatchWorkItem?

    init(file: URL?, now: Date = Date()) {
        self.file = file
        guard let file, let data = try? Data(contentsOf: file) else { return }
        guard let list = try? JSONDecoder().decode([Note].self, from: data) else {
            Store.quarantine(file)
            return
        }
        all = list.filter { !$0.deleted || now.timeIntervalSince($0.modified) < NotesMerge.keepDeleted }
    }

    /// The notes to show: pinned first, then the latest changed.
    var notes: [Note] {
        all.filter { !$0.deleted }.sorted { a, b in
            a.pinned != b.pinned ? a.pinned : a.modified > b.modified
        }
    }

    /// The notes with `words` in them, every word, in any case.
    func search(_ words: String) -> [Note] {
        let terms = words.lowercased().split(separator: " ").map(String.init)
        guard !terms.isEmpty else { return notes }
        return notes.filter { note in
            let text = (note.text + " " + (note.sourceTitle ?? "")).lowercased()
            return terms.allSatisfy(text.contains)
        }
    }

    func note(_ id: UUID) -> Note? { all.first { $0.id == id && !$0.deleted } }

    @discardableResult
    func add(_ text: String, source: URL? = nil, sourceTitle: String? = nil, now: Date = Date()) -> UUID {
        let note = Note(text: text, created: now, source: source?.absoluteString,
                        sourceTitle: sourceTitle?.isEmpty == false ? sourceTitle : nil)
        all.append(note)
        changedHere()
        return note.id
    }

    func update(_ id: UUID, text: String, now: Date = Date()) {
        guard let at = all.firstIndex(where: { $0.id == id }), all[at].text != text else { return }
        all[at].text = text
        all[at].modified = now
        changedHere()
    }

    func pin(_ id: UUID, _ on: Bool, now: Date = Date()) {
        guard let at = all.firstIndex(where: { $0.id == id }), all[at].pinned != on else { return }
        all[at].pinned = on
        all[at].modified = now
        changedHere()
    }

    func delete(_ id: UUID, now: Date = Date()) {
        guard let at = all.firstIndex(where: { $0.id == id }), !all[at].deleted else { return }
        all[at] = Note(id: id, text: "", created: all[at].created, modified: now, deleted: true)
        changedHere()
    }

    /// What sync brought, already merged with what is here.
    func adopt(_ list: [Note]) {
        guard list != all else { return }
        all = list
        save(soon: false)
    }

    private func changedHere() {
        save(soon: true)
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    /// Written a moment after the last keystroke rather than on every one.
    private func save(soon: Bool) {
        pending?.cancel()
        guard let file else { return }
        let list = all
        let work = DispatchWorkItem {
            guard let data = try? JSONEncoder().encode(list) else { return }
            try? data.write(to: file, options: .atomic)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (soon ? 0.6 : 0), execute: work)
    }

    /// Written now: the app is quitting.
    func flush() {
        guard let work = pending else { return }
        work.perform()
        work.cancel()
        pending = nil
    }
}
