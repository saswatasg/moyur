import SwiftUI
import Observation

// Todo and Notes, Moyur's desk: both in the side panel beside the page, one
// tab each at its top, so neither covers what you are reading. Each has a
// row with the tools in the tab column (Todo says how many are left), a
// door in a Dock, a menu item and a key:
//   ⌘E   New To-do or Note…: a small card over the page, Return for a to-do,
//        ⌘Return for a note, either keeping the page's link if you tick it;
//   ⌘U   Todo;
//   ⌘J   Notes;
//   ⇧⌘E  Clip Selection to a Note: what is selected on the page, as a new
//        note that remembers the page.
// Every one of these has a visible button too; none is a gesture.

enum DeskPage: String {
    case todo, notes

    var content: SidePanelContent { self == .todo ? .todo : .notes }
    @MainActor var title: String { L.t(self == .todo ? "tool.todo" : "tool.notes") }
}

/// Which window has the quick-add card up, and which note each window has open.
@MainActor
@Observable
final class MoyurDesk {
    static let shared = MoyurDesk()
    private(set) var quickAddIn: ObjectIdentifier?
    private var editing: [ObjectIdentifier: UUID] = [:]
    static let linkKey = "moyur.quickAdd.link"

    static func toggleQuickAdd(_ browser: Browser) {
        let id = ObjectIdentifier(browser)
        shared.quickAddIn = shared.quickAddIn == id ? nil : id
    }

    static func closeQuickAdd() { shared.quickAddIn = nil }

    func quickAdding(_ browser: Browser) -> Bool { quickAddIn == ObjectIdentifier(browser) }

    func editing(in browser: Browser) -> UUID? { editing[ObjectIdentifier(browser)] }

    func open(_ note: UUID?, in browser: Browser) { editing[ObjectIdentifier(browser)] = note }
}

extension Browser {
    /// Todo or Notes in the side panel; again, and it goes.
    func toggleDesk(_ page: DeskPage) {
        if sidePanelShown, sidePanel == page.content { return closeSidePanel() }
        showDesk(page)
    }

    func showDesk(_ page: DeskPage) {
        guard !isPopup else { return }
        if case .page(_, _, let tab?) = sidePanel { SidePanelPages.shared.unbind(tab, in: self) }
        SidePanelPages.shared.drop(in: self)
        sidePanel = page.content
        sidePanelShown = true
    }

    func deskShown(_ page: DeskPage) -> Bool { sidePanelShown && sidePanel == page.content }

    /// Edit › Clip Selection to a Note: the words selected on the page as a
    /// new note, open in Notes, keeping the page it came from. A private
    /// tab's words are clipped, its address isn't.
    func clipToNote() {
        guard let tab = active, let web = tab.built else { return announce("Open a page to clip from") }
        web.evaluateJavaScript("String(window.getSelection ? window.getSelection() : '')") { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let words = (result as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !words.isEmpty else { return self.announce("Select some words on the page first") }
                let id = NotesStore.shared.add(words, source: tab.shy ? nil : tab.address,
                                               sourceTitle: tab.shy ? nil : tab.title)
                MoyurDesk.shared.open(id, in: self)
                self.showDesk(.notes)
                self.announce("Clipped to Notes")
            }
        }
    }
}

// MARK: - the panel

struct DeskPanel: View {
    @ObservedObject var browser: Browser
    let page: DeskPage

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                DeskTab(title: DeskPage.todo.title, on: page == .todo) { browser.showDesk(.todo) }
                DeskTab(title: DeskPage.notes.title, on: page == .notes) { browser.showDesk(.notes) }
                Spacer(minLength: 0)
                Door(icon: "xmark", help: "Close") { browser.closeSidePanel() }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            switch page {
            case .todo: TodoPane(browser: browser)
            case .notes: NotesPane(browser: browser)
            }
        }
        .background(Palette.ground)
    }
}

/// One of the panel's two tabs.
private struct DeskTab: View {
    let title: String
    let on: Bool
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            Text(title)
                .font(.system(size: 12.5, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Palette.ink : Palette.muted)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(on ? Palette.wash : hovering ? Palette.hover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A short card asking for something, with one button.
private struct AskCard: View {
    let title: String
    let line: String
    let button: String
    let act: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "checklist").font(.system(size: 22, weight: .light)).foregroundStyle(Palette.accent)
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
            Text(line).font(.system(size: 12.5)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            Button(button, action: act).controlSize(.regular).padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Todo

private struct TodoPane: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var store = TodoStore.shared
    @State private var draft = ""
    @State private var showDone = false
    @FocusState private var adding: Bool

    var body: some View {
        switch store.access {
        case .notAsked:
            AskCard(title: "Your to-dos, on every device",
                    line: "Todo keeps them in Apple Reminders, in a list called Moyur, so they're on your iPhone and other Macs too. Moyur reads only that list.",
                    button: "Allow Reminders") { Task { await store.ask() } }
        case .refused:
            AskCard(title: "Moyur can't reach Reminders",
                    line: "Let it in under System Settings › Privacy & Security › Reminders, then come back here.",
                    button: "Open Privacy Settings") { TodoStore.openPrivacy() }
                .task { await store.refresh() }
        case .granted:
            list
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if store.open.isEmpty {
                        Text("Nothing to do. Add one below, or press ⌘E on any page.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Palette.muted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 12)
                    }
                    ForEach(store.open) { TodoRow(browser: browser, item: $0) }
                    if !store.doneToday.isEmpty {
                        Button {
                            withAnimation(Motion.quick) { showDone.toggle() }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: showDone ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold))
                                Text("Done today · \(store.doneToday.count)")
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Palette.muted)
                            .padding(.horizontal, 8)
                            .padding(.top, 12)
                            .padding(.bottom, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if showDone { ForEach(store.doneToday) { TodoRow(browser: browser, item: $0) } }
                    }
                }
                .padding(6)
            }
            if let problem = store.problem {
                Text(problem).font(.system(size: 11)).foregroundStyle(Palette.muted).padding(.horizontal, 12).padding(.bottom, 6)
            }
            Rectangle().fill(Palette.hairline).frame(height: 1)
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.accent)
                TextField("Add a to-do", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($adding)
                    .onSubmit(add)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            HStack {
                Text("Try “Call the bank tomorrow”")
                Spacer(minLength: 0)
                Button("Open Reminders") { TodoStore.openReminders() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.accent)
            }
            .font(.system(size: 11))
            .foregroundStyle(Palette.faint)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .task { await store.refresh() }
    }

    private func add() {
        guard store.add(draft) != nil else { return }
        draft = ""
        adding = true
    }
}

private struct TodoRow: View {
    @ObservedObject var browser: Browser
    let item: TodoItem
    @State private var hovering = false
    @State private var renaming = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let store = TodoStore.shared
        HStack(alignment: .top, spacing: 8) {
            Button { withAnimation(Motion.quick) { store.toggle(item) } } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(item.done ? Palette.accent : Palette.muted)
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .help(item.done ? "Mark as not done" : "Mark as done")
            VStack(alignment: .leading, spacing: 3) {
                if renaming {
                    TextField("", text: $text)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($focused)
                        .onSubmit { store.rename(item, to: text); renaming = false }
                        .onExitCommand { renaming = false }
                        .onAppear { text = item.title; focused = true }
                } else {
                    Text(item.title)
                        .font(.system(size: 13))
                        .strikethrough(item.done, color: Palette.muted)
                        .foregroundStyle(item.done ? Palette.muted : Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if item.due != nil || item.url != nil {
                    HStack(spacing: 8) {
                        if let due = item.due {
                            let label = TodoParse.label(due)
                            Text(label).foregroundStyle(!item.done && (label.hasPrefix("Today") || label == "Overdue") ? Palette.accent : Palette.muted)
                        }
                        if let url = item.url {
                            Button { browser.open(url, foreground: true) } label: {
                                Label(Address.withoutWWW(url.host() ?? url.absoluteString), systemImage: "link")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Palette.muted)
                            .help(url.absoluteString)
                        }
                    }
                    .font(.system(size: 11))
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if hovering && !renaming {
                HStack(spacing: 0) {
                    Door(icon: "pencil", help: "Rename") { renaming = true }
                    Door(icon: "trash", help: "Delete") { withAnimation(Motion.quick) { store.remove(item) } }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(minHeight: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.hover : .clear))
        .onHover { hovering = $0 }
    }
}

// MARK: - Notes

private struct NotesPane: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var store = NotesStore.shared
    @State private var hunt = ""

    var body: some View {
        if let id = MoyurDesk.shared.editing(in: browser), store.note(id) != nil {
            NoteEditor(browser: browser, id: id)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                TextField("Search notes", text: $hunt).textFieldStyle(.plain).font(.system(size: 13))
                Door(icon: "square.and.pencil", help: "New Note") { newNote() }
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            if store.notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Jot something down").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("Notes stay on this Mac and, with Sync with iCloud on, your other Macs. ⇧⌘E clips what you've selected on a page, with its link.")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                    Button("New Note") { newNote() }.padding(.top, 4)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                let found = store.search(hunt)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if found.isEmpty {
                            Text("No note has “\(hunt)”").font(.system(size: 12.5)).foregroundStyle(Palette.muted).padding(12)
                        }
                        ForEach(found) { note in
                            NoteRow(note: note) { MoyurDesk.shared.open(note.id, in: browser) }
                        }
                    }
                    .padding(6)
                }
            }
        }
    }

    private func newNote() {
        MoyurDesk.shared.open(store.add(""), in: browser)
    }
}

private struct NoteRow: View {
    let note: Note
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if note.pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Palette.accent) }
                    Text(note.title.isEmpty ? "New note" : note.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(note.title.isEmpty ? Palette.muted : Palette.ink)
                        .lineLimit(1)
                }
                let when = note.modified.formatted(Calendar.current.isDateInToday(note.modified)
                                                   ? .dateTime.hour().minute() : .dateTime.day().month(.abbreviated))
                Text(note.preview.isEmpty ? (note.sourceTitle.map { "\(when) · \($0)" } ?? when) : "\(when) · \(note.preview)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct NoteEditor: View {
    @ObservedObject var browser: Browser
    let id: UUID
    @ObservedObject private var store = NotesStore.shared
    @FocusState private var writing: Bool

    var body: some View {
        let note = store.note(id)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button { close() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                        Text(DeskPage.notes.title)
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.accent)
                    .padding(.horizontal, 6)
                    .frame(height: 26)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("All notes")
                Spacer(minLength: 0)
                let pinned = note?.pinned ?? false
                Door(icon: pinned ? "pin.slash" : "pin", on: pinned, help: pinned ? "Unpin" : "Pin to the Top") { store.pin(id, !pinned) }
                Door(icon: "trash", help: "Delete Note") {
                    store.delete(id)
                    MoyurDesk.shared.open(nil, in: browser)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            if let source = note?.source, let url = URL(string: source) {
                Button { browser.open(url, foreground: true) } label: {
                    Label(note?.sourceTitle ?? Address.withoutWWW(url.host() ?? source), systemImage: "link")
                        .font(.system(size: 11.5))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.muted)
                .help(source)
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
            }
            Rectangle().fill(Palette.hairline).frame(height: 1)
            TextEditor(text: Binding(get: { store.note(id)?.text ?? "" }, set: { store.update(id, text: $0) }))
                .font(.system(size: 13.5))
                .foregroundStyle(Palette.ink)
                .scrollContentBackground(.hidden)
                .focused($writing)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
        }
        .onAppear { writing = true }
        .onExitCommand { close() }
    }

    /// Back to the list; a note left empty isn't kept.
    private func close() {
        if let note = store.note(id), note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { store.delete(id) }
        MoyurDesk.shared.open(nil, in: browser)
    }
}

// MARK: - quick add

/// ⌘E: a small card over the page for a to-do or a note, without leaving it.
struct QuickAddCard: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var todo = TodoStore.shared
    @State private var text = ""
    @State private var link = Store.settings.bool(forKey: MoyurDesk.linkKey)
    @FocusState private var focused: Bool

    var body: some View {
        let page = browser.active.flatMap { tab in tab.shy ? nil : tab.address }.flatMap { PanelSites.allowed($0) ? $0 : nil }
        ZStack(alignment: .top) {
            Color.black.opacity(0.12)
                .contentShape(Rectangle())
                .onTapGesture { MoyurDesk.closeQuickAdd() }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("New to-do or note").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.muted)
                    Spacer(minLength: 0)
                    Door(icon: "xmark", help: "Close   esc") { MoyurDesk.closeQuickAdd() }
                }
                .padding(.top, -6)
                .padding(.trailing, -8)
                TextField("Book the Puri tickets by Friday", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($focused)
                    .onSubmit { addTodo(page) }
                HStack(spacing: 10) {
                    if page != nil {
                        Toggle("Link this page", isOn: $link)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11.5))
                            .onChange(of: link) { _, on in Store.settings.set(on, forKey: MoyurDesk.linkKey) }
                    }
                    Spacer(minLength: 0)
                    Button("Save as Note") { addNote(page) }
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("⌘Return")
                    // Return in the field adds it (onSubmit), so this one
                    // carries no key of its own: both would fire.
                    Button("Add to Todo") { addTodo(page) }
                        .buttonStyle(.borderedProminent)
                        .help("Return")
                }
                .controlSize(.regular)
                if todo.access == .refused {
                    Text("Moyur can't reach Reminders: let it in under System Settings › Privacy & Security › Reminders.")
                        .font(.system(size: 11)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(width: 440)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.ground))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 24, y: 10)
            .padding(.top, 96)
        }
        .onAppear { focused = true }
        .onExitCommand { MoyurDesk.closeQuickAdd() }
    }

    private func addTodo(_ page: URL?) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        let url = link ? page : nil
        Task { @MainActor in
            if todo.access == .notAsked { await todo.ask() }
            guard todo.add(words, url: url) != nil else {
                if todo.access != .granted { browser.showDesk(.todo) }
                return
            }
            MoyurDesk.closeQuickAdd()
            browser.announce("Added to Todo")
        }
    }

    private func addNote(_ page: URL?) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        let tab = browser.active
        NotesStore.shared.add(words, source: link ? page : nil, sourceTitle: link ? tab?.title : nil)
        MoyurDesk.closeQuickAdd()
        browser.announce("Saved to Notes")
    }
}
