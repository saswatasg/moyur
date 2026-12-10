import AppKit
import EventKit
import Foundation

// Todo: the person's to-dos, kept in Apple Reminders in a list called
// Moyur, so they are on their iPhone, Watch and other Macs without Moyur
// syncing anything itself. Moyur asks for Reminders the first time Todo is
// opened, and only then. A to-do added from a page can keep its address,
// and a date in its words ("Call the bank tomorrow") becomes its due date.

struct TodoItem: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var done: Bool
    var url: URL?
    /// The day it is due, and the time when one was given.
    var due: DateComponents?
    var completed: Date?
    var created: Date?

    /// When it is due, as a date, or nil.
    var dueDate: Date? { due.flatMap { Calendar.current.date(from: $0) } }
}

enum TodoAccess: Equatable {
    case notAsked, granted, refused
}

/// Where to-dos are kept: Reminders, or a list in memory for tests.
@MainActor
protocol TodoBackend: AnyObject {
    var access: TodoAccess { get }
    /// Asks the person, the first time; true once allowed.
    func ask() async -> Bool
    /// The open to-dos, and those done since the day began.
    func items() async -> [TodoItem]
    func add(_ title: String, url: URL?, due: DateComponents?) throws -> TodoItem
    func set(_ id: String, done: Bool) throws
    func rename(_ id: String, to title: String) throws
    func remove(_ id: String) throws
}

enum TodoParse {
    /// A to-do's words, with a date in them taken out as its due day:
    /// "Pay the electricity bill friday" is due Friday. A time is kept only
    /// when one was written ("at 5pm"); a date already gone is left as words.
    static func split(_ text: String, now: Date = Date()) -> (title: String, due: DateComponents?) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
              let match = detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
              let date = match.date, let range = Range(match.range, in: text)
        else { return (text, nil) }
        let calendar = Calendar.current
        guard date >= calendar.startOfDay(for: now) else { return (text, nil) }
        var rest = text
        rest.removeSubrange(range)
        // Words left hanging where the date was: "due", "on", "by", "at".
        let title = rest.replacingOccurrences(of: #"\s+(due|on|by|at)\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !title.isEmpty else { return (text, nil) }
        let timed = text[range].contains(where: \.isNumber)
        let parts: Set<Calendar.Component> = timed ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
        return (title, calendar.dateComponents(parts, from: date))
    }

    /// "Today", "Tomorrow", "Overdue", or the day: Fri 6 Dec.
    static func label(_ due: DateComponents, now: Date = Date()) -> String {
        let calendar = Calendar.current
        guard let date = calendar.date(from: due) else { return "" }
        let timed = due.hour != nil
        let time = timed ? " " + date.formatted(date: .omitted, time: .shortened) : ""
        if calendar.isDate(date, inSameDayAs: now) { return "Today" + time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow" + time
        }
        if date < calendar.startOfDay(for: now) { return "Overdue" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) + time
    }
}

@MainActor
final class TodoStore: ObservableObject {
    static let shared = TodoStore(backend: Store.testing ? MemoryTodos() : RemindersTodos())

    @Published private(set) var items: [TodoItem] = []
    @Published private(set) var access: TodoAccess
    /// Something Reminders refused, said once under the list.
    @Published var problem: String?
    private let backend: TodoBackend
    private var watching: NSObjectProtocol?
    private var returning: NSObjectProtocol?

    init(backend: TodoBackend) {
        self.backend = backend
        access = backend.access
        if access == .granted { Task { await refresh() } }
        if let reminders = backend as? RemindersTodos {
            watching = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: reminders.store,
                                                              queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { Task { await self?.refresh() } }
            }
            // Back from System Settings, where Reminders may just have been
            // allowed or taken away.
            returning = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                                               queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.access != backend.access else { return }
                    Task { await self.refresh() }
                }
            }
        }
    }

    /// The ones still to do: those due first, soonest first, then the rest
    /// as they were added.
    var open: [TodoItem] {
        items.filter { !$0.done }.sorted { a, b in
            switch (a.dueDate, b.dueDate) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return (a.created ?? .distantPast) < (b.created ?? .distantPast)
            }
        }
    }

    var doneToday: [TodoItem] { items.filter(\.done) }
    var left: Int { items.lazy.filter { !$0.done }.count }

    func ask() async {
        _ = await backend.ask()
        access = backend.access
        await refresh()
    }

    func refresh() async {
        access = backend.access
        guard access == .granted else { items = []; return }
        items = await backend.items()
    }

    /// Adds a to-do from what was typed, its date taken out of its words.
    @discardableResult
    func add(_ text: String, url: URL? = nil, now: Date = Date()) -> TodoItem? {
        let (title, due) = TodoParse.split(text, now: now)
        guard !title.isEmpty, access == .granted else { return nil }
        do {
            let item = try backend.add(title, url: url, due: due)
            items.append(item)
            problem = nil
            return item
        } catch {
            problem = "Reminders didn't take it: \(error.localizedDescription)"
            return nil
        }
    }

    func toggle(_ item: TodoItem) {
        attempt { try backend.set(item.id, done: !item.done) }
        if let at = items.firstIndex(where: { $0.id == item.id }) {
            items[at].done.toggle()
            items[at].completed = items[at].done ? Date() : nil
        }
    }

    func rename(_ item: TodoItem, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != item.title else { return }
        attempt { try backend.rename(item.id, to: title) }
        if let at = items.firstIndex(where: { $0.id == item.id }) { items[at].title = title }
    }

    func remove(_ item: TodoItem) {
        attempt { try backend.remove(item.id) }
        items.removeAll { $0.id == item.id }
    }

    private func attempt(_ work: () throws -> Void) {
        do {
            try work()
            problem = nil
        } catch {
            problem = "Reminders didn't take that: \(error.localizedDescription)"
        }
    }

    /// Opens Reminders itself, or the privacy pane that lets Moyur in.
    static func openReminders() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    static func openPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Reminders

/// The person's Reminders, through EventKit: a list called Moyur, made the
/// first time it's needed in the account new reminders go to.
@MainActor
final class RemindersTodos: TodoBackend {
    let store = EKEventStore()
    static let listKey = "moyur.todo.list"
    static let listName = "Moyur"

    var access: TodoAccess {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: return .granted
        case .notDetermined: return .notAsked
        default: return .refused
        }
    }

    func ask() async -> Bool {
        (try? await store.requestFullAccessToReminders()) ?? false
    }

    /// Moyur's list: the one it made, found again by its id, or by its name
    /// if that id is gone; made now if there is none.
    private func list() throws -> EKCalendar {
        let lists = store.calendars(for: .reminder)
        if let id = Store.settings.string(forKey: Self.listKey), let kept = lists.first(where: { $0.calendarIdentifier == id }) {
            return kept
        }
        if let named = lists.first(where: { $0.title == Self.listName }) {
            Store.settings.set(named.calendarIdentifier, forKey: Self.listKey)
            return named
        }
        let made = EKCalendar(for: .reminder, eventStore: store)
        made.title = Self.listName
        made.source = store.defaultCalendarForNewReminders()?.source
            ?? store.sources.first { $0.sourceType == .calDAV } ?? store.sources.first { $0.sourceType == .local }
        made.cgColor = NSColor(srgbRed: 11 / 255, green: 122 / 255, blue: 110 / 255, alpha: 1).cgColor
        try store.saveCalendar(made, commit: true)
        Store.settings.set(made.calendarIdentifier, forKey: Self.listKey)
        return made
    }

    func items() async -> [TodoItem] {
        guard access == .granted, let list = try? list() else { return [] }
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [list])
        let done = store.predicateForCompletedReminders(withCompletionDateStarting: Calendar.current.startOfDay(for: Date()),
                                                        ending: nil, calendars: [list])
        async let a = fetch(open)
        async let b = fetch(done)
        return await a + b
    }

    private func fetch(_ predicate: NSPredicate) async -> [TodoItem] {
        await withCheckedContinuation { (done: CheckedContinuation<[TodoItem], Never>) in
            store.fetchReminders(matching: predicate) { found in
                done.resume(returning: (found ?? []).map(Self.item))
            }
        }
    }

    nonisolated private static func item(_ r: EKReminder) -> TodoItem {
        TodoItem(id: r.calendarItemIdentifier, title: r.title ?? "", done: r.isCompleted, url: r.url,
                 due: r.dueDateComponents, completed: r.completionDate, created: r.creationDate)
    }

    func add(_ title: String, url: URL?, due: DateComponents?) throws -> TodoItem {
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = try list()
        reminder.url = url
        reminder.dueDateComponents = due
        try store.save(reminder, commit: true)
        return Self.item(reminder)
    }

    private func reminder(_ id: String) throws -> EKReminder {
        guard let found = store.calendarItem(withIdentifier: id) as? EKReminder else { throw CocoaError(.fileNoSuchFile) }
        return found
    }

    func set(_ id: String, done: Bool) throws {
        let r = try reminder(id)
        r.isCompleted = done
        try store.save(r, commit: true)
    }

    func rename(_ id: String, to title: String) throws {
        let r = try reminder(id)
        r.title = title
        try store.save(r, commit: true)
    }

    func remove(_ id: String) throws {
        try store.remove(try reminder(id), commit: true)
    }
}

/// To-dos in memory: test runs never touch the person's Reminders.
@MainActor
final class MemoryTodos: TodoBackend {
    var access: TodoAccess = .granted
    var kept: [TodoItem] = []

    func ask() async -> Bool { access == .granted }
    func items() async -> [TodoItem] { kept }

    func add(_ title: String, url: URL?, due: DateComponents?) throws -> TodoItem {
        let item = TodoItem(id: UUID().uuidString, title: title, done: false, url: url, due: due, created: Date())
        kept.append(item)
        return item
    }

    func set(_ id: String, done: Bool) throws {
        guard let at = kept.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        kept[at].done = done
        kept[at].completed = done ? Date() : nil
    }

    func rename(_ id: String, to title: String) throws {
        guard let at = kept.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        kept[at].title = title
    }

    func remove(_ id: String) throws { kept.removeAll { $0.id == id } }
}
