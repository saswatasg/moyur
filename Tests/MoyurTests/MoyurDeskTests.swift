import XCTest
@testable import Moyur

/// Moyur's desk: Notes as they are kept and merged, Todo's words read for
/// a date, and Todo's list against a stand-in for Reminders.
@MainActor
final class MoyurDeskTests: XCTestCase {
    private var folder: URL!

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("desk-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    // MARK: Notes

    func testANotesTitleIsItsFirstLineWithWords() {
        let note = Note(text: "\n  Puri trip  \n\npack the camera\nand the charger")
        XCTAssertEqual(note.title, "Puri trip")
        XCTAssertEqual(note.preview, "pack the camera")
        XCTAssertEqual(Note(text: "   ").title, "")
        XCTAssertEqual(Note(text: "one line").preview, "")
    }

    func testNotesAreKeptAndComeBack() throws {
        let file = folder.appendingPathComponent("notes.json")
        let store = NotesStore(file: file)
        let a = store.add("First\nbody", source: URL(string: "https://example.com/a"), sourceTitle: "Example")
        let b = store.add("Second")
        store.update(b, text: "Second, changed")
        store.pin(a, true)
        store.flush()
        let again = NotesStore(file: file)
        XCTAssertEqual(again.notes.map(\.id), [a, b], "pinned first")
        XCTAssertEqual(again.note(b)?.text, "Second, changed")
        XCTAssertEqual(again.note(a)?.source, "https://example.com/a")
        XCTAssertEqual(again.note(a)?.sourceTitle, "Example")
    }

    func testTheLatestChangedComeFirstAfterThePinned() {
        let store = NotesStore(file: nil)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let old = store.add("old", now: start)
        let new = store.add("new", now: start.addingTimeInterval(5))
        XCTAssertEqual(store.notes.map(\.id), [new, old])
        store.update(old, text: "old, touched", now: start.addingTimeInterval(10))
        XCTAssertEqual(store.notes.map(\.id), [old, new])
    }

    func testADeletedNoteLeavesAMarkerThatIsLetGoInTime() throws {
        let file = folder.appendingPathComponent("notes.json")
        let store = NotesStore(file: file)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let id = store.add("secret plans", now: start)
        store.delete(id, now: start.addingTimeInterval(1))
        XCTAssertNil(store.note(id))
        XCTAssertTrue(store.notes.isEmpty)
        XCTAssertEqual(store.all.count, 1)
        XCTAssertEqual(store.all[0].text, "", "a marker keeps nothing of what it was")
        XCTAssertTrue(store.all[0].deleted)
        store.flush()
        XCTAssertEqual(NotesStore(file: file, now: start.addingTimeInterval(86_400)).all.count, 1)
        XCTAssertTrue(NotesStore(file: file, now: start.addingTimeInterval(NotesMerge.keepDeleted + 10)).all.isEmpty)
    }

    func testSearchFindsEveryWordInAnyCase() {
        let store = NotesStore(file: nil)
        store.add("Bhupali\nsa re ga pa dha")
        store.add("Shopping\nmilk, bread", sourceTitle: "Grocer")
        XCTAssertEqual(store.search("BHUPALI").map(\.title), ["Bhupali"])
        XCTAssertEqual(store.search("pa ga").map(\.title), ["Bhupali"])
        XCTAssertEqual(store.search("grocer").map(\.title), ["Shopping"], "the page's title counts too")
        XCTAssertTrue(store.search("bhupali milk").isEmpty)
        XCTAssertEqual(store.search("  ").count, 2)
    }

    func testANoteFromAnOlderOrNewerMoyurStillReads() throws {
        let id = UUID()
        let json = #"[{"id":"\#(id.uuidString)","created":800000000,"text":"hi","colour":"teal"}]"#
        let notes = try JSONDecoder().decode([Note].self, from: Data(json.utf8))
        XCTAssertEqual(notes.first?.id, id)
        XCTAssertEqual(notes.first?.modified, notes.first?.created)
        XCTAssertEqual(notes.first?.pinned, false)
        XCTAssertEqual(notes.first?.deleted, false)
    }

    func testUnreadableNotesAreSetAsideNotLost() throws {
        let file = folder.appendingPathComponent("notes.json")
        try Data("not json".utf8).write(to: file)
        let store = NotesStore(file: file)
        XCTAssertTrue(store.all.isEmpty)
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(left.contains { $0 != "notes.json" && $0.hasPrefix("notes") }, "kept aside: \(left)")
    }

    func testMergeKeepsEachNoteAsItWasLastChanged() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let a = UUID(), b = UUID(), c = UUID()
        let mine = [Note(id: a, text: "a, mine, newer", created: start, modified: start.addingTimeInterval(9)),
                    Note(id: b, text: "b, mine, older", created: start.addingTimeInterval(1), modified: start.addingTimeInterval(2))]
        let theirs = [Note(id: a, text: "a, theirs", created: start, modified: start.addingTimeInterval(3)),
                      Note(id: b, text: "", created: start.addingTimeInterval(1), modified: start.addingTimeInterval(4), deleted: true),
                      Note(id: c, text: "c", created: start.addingTimeInterval(2))]
        let merged = NotesMerge.merge(theirs, mine)
        XCTAssertEqual(merged.map(\.id), [a, b, c], "oldest first")
        XCTAssertEqual(merged[0].text, "a, mine, newer")
        XCTAssertTrue(merged[1].deleted)
        XCTAssertEqual(NotesMerge.merge(mine, theirs), merged, "the same either way round")
    }

    func testAdoptingWhatSyncBroughtDoesNotSendItBack() {
        let store = NotesStore(file: nil)
        var told = 0
        let watch = NotificationCenter.default.addObserver(forName: NotesStore.changed, object: nil, queue: nil) { _ in told += 1 }
        defer { NotificationCenter.default.removeObserver(watch) }
        store.adopt([Note(text: "from the other Mac")])
        XCTAssertEqual(store.notes.count, 1)
        XCTAssertEqual(told, 0)
        store.add("here")
        XCTAssertEqual(told, 1)
    }

    // MARK: Todo's words

    func testADateInTheWordsBecomesTheDueDay() throws {
        let now = Date()
        let (title, due) = TodoParse.split("Call the bank tomorrow", now: now)
        XCTAssertEqual(title, "Call the bank")
        let day = try XCTUnwrap(due)
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: now))
        XCTAssertTrue(Calendar.current.isDate(try XCTUnwrap(Calendar.current.date(from: day)), inSameDayAs: tomorrow))
        XCTAssertNil(day.hour, "no time was written, so none is set")
    }

    func testATimeIsKeptWhenOneIsWritten() throws {
        let (title, due) = TodoParse.split("Pay the electricity bill tomorrow at 5pm")
        XCTAssertEqual(title, "Pay the electricity bill")
        XCTAssertEqual(due?.hour, 17)
        XCTAssertEqual(due?.minute, 0)
    }

    func testWordsWithoutADateStayAsTheyAre() {
        let (title, due) = TodoParse.split("  Buy milk and bread ")
        XCTAssertEqual(title, "Buy milk and bread")
        XCTAssertNil(due)
    }

    func testOnlyADateIsNotATodo() {
        let (title, due) = TodoParse.split("tomorrow")
        XCTAssertEqual(title, "tomorrow", "nothing left to do: the words stay")
        XCTAssertNil(due)
    }

    func testDueDaysSayTodayTomorrowOrTheDay() throws {
        let calendar = Calendar.current
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 9)))
        func day(_ offset: Int) -> DateComponents {
            calendar.dateComponents([.year, .month, .day], from: calendar.date(byAdding: .day, value: offset, to: now)!)
        }
        XCTAssertEqual(TodoParse.label(day(0), now: now), "Today")
        XCTAssertEqual(TodoParse.label(day(1), now: now), "Tomorrow")
        XCTAssertEqual(TodoParse.label(day(-1), now: now), "Overdue")
        XCTAssertFalse(TodoParse.label(day(5), now: now).isEmpty)
        var timed = day(0)
        timed.hour = 17
        timed.minute = 30
        XCTAssertTrue(TodoParse.label(timed, now: now).hasPrefix("Today "))
    }

    // MARK: Todo's list

    private func settled(_ store: TodoStore) async {
        await store.refresh()
    }

    func testAddingTicksOffAndClearsAway() async {
        let backend = MemoryTodos()
        let store = TodoStore(backend: backend)
        await settled(store)
        XCTAssertEqual(store.left, 0)
        let bread = store.add("Buy bread")
        let bank = store.add("Call the bank tomorrow", url: URL(string: "https://bank.example/"))
        XCTAssertNotNil(bread)
        XCTAssertEqual(store.left, 2)
        XCTAssertEqual(store.open.first?.title, "Call the bank", "a due one comes before one without a day")
        XCTAssertEqual(store.open.first?.url?.host(), "bank.example")
        store.toggle(store.open.first!)
        XCTAssertEqual(store.left, 1)
        XCTAssertEqual(store.doneToday.map(\.title), ["Call the bank"])
        XCTAssertEqual(backend.kept.first { $0.id == bank?.id }?.done, true, "Reminders hears of it")
        store.rename(store.open[0], to: "  Buy brown bread ")
        XCTAssertEqual(backend.kept.first { $0.id == bread?.id }?.title, "Buy brown bread")
        store.remove(store.open[0])
        XCTAssertEqual(store.left, 0)
        XCTAssertEqual(backend.kept.count, 1)
    }

    func testNothingIsAddedWithoutReminders() async {
        let backend = MemoryTodos()
        backend.access = .refused
        let store = TodoStore(backend: backend)
        await settled(store)
        XCTAssertEqual(store.access, .refused)
        XCTAssertNil(store.add("Water the plants"))
        XCTAssertTrue(backend.kept.isEmpty)
        XCTAssertNil(store.add("   "))
    }

    func testAnEmptyRenameIsIgnored() async throws {
        let store = TodoStore(backend: MemoryTodos())
        await settled(store)
        let item = try XCTUnwrap(store.add("Book the tickets"))
        store.rename(item, to: "   ")
        XCTAssertEqual(store.open.first?.title, "Book the tickets")
    }

    // MARK: Keys

    func testTheDesksKeysAreFreeAndAsSaid() throws {
        let ids = ["file.quickAdd": "e", "view.todo": "u", "view.notes": "j", "edit.clipToNote": "e"]
        for (id, key) in ids {
            let command = try XCTUnwrap(Command.named(id), id)
            XCTAssertEqual(command.baseKey?.key, key, id)
            XCTAssertEqual(command.baseKey?.command, true, id)
        }
        XCTAssertEqual(Command.named("edit.clipToNote")?.baseKey?.shift, true)
        let keys = Command.all.compactMap(\.baseKey)
        XCTAssertEqual(keys.count, Set(keys).count, "no two commands share a key")
    }
}
