import SwiftUI

// Pinned folders with the tabs across the top. Down the side a folder is a
// row that opens in place; across the top there is no room under it, so it
// is a button beside the pins that opens its list, of the same rows, with
// the same menu. The open tab's folder is the notch, as a folded one is
// down the side (PinFolderHeading.holds).

extension Browser {
    /// The folders shown across the top: the outermost ones.
    var topFolders: [PinFolder] {
        guard !prefs.sidebar, prefs.showsPinFolders else { return [] }
        return PinTree.sanitized(pinFolders).filter { $0.parent == nil }
    }

    /// The tabs of the row across the top: all but the pins in a folder,
    /// which are in its list.
    var topRow: [Tab] {
        guard !prefs.sidebar, prefs.showsPinFolders, !pinFolders.isEmpty else { return displayedTabs }
        return displayedTabs.filter { topFolder(of: $0) == nil }
    }

    /// The outermost folder a pin is in.
    func topFolder(of tab: Tab) -> UUID? {
        guard tab.pin != nil, tab.listed, !tab.everywhere, var at = tab.pinFolder else { return nil }
        let folders = PinTree.sanitized(pinFolders)
        guard folders.contains(where: { $0.id == at && !$0.isLive }) else { return nil }
        for _ in 0..<8 {
            guard let up = folders.first(where: { $0.id == at })?.parent else { break }
            at = up
        }
        return at
    }

    /// A tab carried along the row across the top, to the place `index` of
    /// the row as it is drawn there.
    func moveTopTab(_ tab: Tab, to index: Int) {
        let row = topRow
        guard row.indices.contains(index), let place = displayedTabs.firstIndex(where: { $0.id == row[index].id }) else { return }
        moveDisplayedTab(tab, to: place)
    }

    /// Whether a pin can go in a folder from its menu. Across the top a
    /// square and a row look the same, so either can: it is made a row.
    func canFile(_ tab: Tab) -> Bool {
        guard prefs.showsPinFolders else { return false }
        if takesFolder(tab) { return true }
        return !prefs.sidebar && tab.pin != nil && !tab.everywhere && !tab.shy && pinnedPair(of: tab) == nil
    }

    func file(_ tab: Tab, in folder: UUID) {
        if !tab.listed { setListed(tab, true) }
        movePin(tab, into: folder)
    }

    /// The lines of one folder's list, nested folders and all.
    func topLines(of folder: UUID) -> [PinRowLine] {
        var folders = pinFolders
        if let at = folders.firstIndex(where: { $0.id == folder }) { folders[at].collapsed = false }
        let lines = Browser.pinRowLines(tabs.filter { $0.pin != nil && $0.listed }, folders: folders, showing: nil)
        guard let start = lines.firstIndex(where: { $0.id == folder }) else { return [] }
        return Array(lines[(start + 1)...].prefix { $0.depth > 0 })
    }
}

extension PinRowLine {
    var depth: Int {
        switch self {
        case .folder(_, let depth), .pin(_, let depth), .item(_, _, let depth): depth
        }
    }
}

/// A folder among the pins across the top.
struct TopFolderButton: View {
    @Environment(\.greys) private var greys
    @Environment(\.joinsPage) private var joins
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var browser: Browser
    let folder: PinFolder
    /// A pin carried over it would go in.
    var target = false
    @State private var hovering = false

    /// Its name's room: enough to tell it, never a tab's width.
    static let longest: CGFloat = 96
    private static var measured: [String: CGFloat] = [:]
    private static let font = NSFont.systemFont(ofSize: 13, weight: .medium)

    static func width(for name: String) -> CGFloat {
        if let known = measured[name] { return known }
        if measured.count > 300 { measured.removeAll() }
        let text = min(longest, ceil((name as NSString).size(withAttributes: [.font: font]).width) + 1)
        let width = 9 + 15 + 6 + text + 10
        measured[name] = width
        return width
    }

    /// The open tab, when it is in this folder.
    private var holds: Tab? { browser.active.flatMap { browser.topFolder(of: $0) == folder.id ? $0 : nil } }
    private var open: Bool { browser.openTopFolder == folder.id }

    var body: some View {
        let holds = holds
        let grown = holds != nil && joins
        let onTone = grown ? holds?.topIsDark : nil
        HStack(spacing: 6) {
            if let holds {
                Mark(icon: browser.prefs.glyph == .icons ? holds.icon : nil, letter: holds.monogram, size: 15)
            } else {
                Image(systemName: folder.isLive ? "dot.radiowaves.up.forward" : open ? "folder.fill" : "folder")
                    .font(.system(size: 12))
                    .frame(width: 15, height: 15)
            }
            Text(folder.name)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundStyle(onTone.map { $0 ? Color.white.opacity(0.94) : .black.opacity(0.86) }
            ?? (holds != nil || hovering || open || browser.prefs.highContrastText ? Palette.ink : Palette.muted))
        .environment(\.colorScheme, onTone.map { $0 ? .dark : .light } ?? scheme)
        .padding(.leading, 9)
        .padding(.trailing, 10)
        .frame(width: Self.width(for: folder.name), height: 28, alignment: .leading)
        .background {
            if grown, let id = browser.activeID {
                Color.clear.joined(id)
            } else {
                RoundedRectangle(cornerRadius: Round.button, style: .continuous)
                    .fill(target || holds != nil ? greys.wash : hovering || open ? greys.hover : .clear)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Round.button, style: .continuous))
        .onTapGesture { browser.openTopFolder = open ? nil : folder.id }
        .onHover { hovering = $0 }
        .contextMenu { PinFolderActions(browser: browser, folder: folder, folds: false) }
        .popover(isPresented: Binding(get: { open }, set: { if !$0, open { browser.openTopFolder = nil } }), arrowEdge: .bottom) {
            TopFolderList(browser: browser, prefs: browser.prefs, id: folder.id)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("strip")) } action: { TopFolderFrames.rects[folder.id] = $0 }
        // Another tab picked, from the list or anywhere: the list is done.
        .onChange(of: browser.activeID) { _, _ in if browser.openTopFolder == folder.id { browser.openTopFolder = nil } }
        .help(folder.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(folder.name)
        .accessibilityHint("Pinned folder")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { browser.openTopFolder = open ? nil : folder.id }
    }
}

/// Where each folder's button lies in the row, for a pin let go on one.
/// Outside SwiftUI's state: measuring redraws nothing.
@MainActor enum TopFolderFrames {
    static var rects: [UUID: CGRect] = [:]

    static func folder(at point: CGPoint, in browser: Browser) -> UUID? {
        browser.topFolders.first { !$0.isLive && rects[$0.id]?.contains(CGPoint(x: point.x, y: rects[$0.id]?.midY ?? 0)) == true }?.id
    }
}

/// What is in a folder, as the sidebar shows it.
struct TopFolderList: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    let id: UUID
    @Namespace private var pill
    @State private var draft = ""
    @FocusState private var naming: Bool

    private var editing: Bool { browser.editingPinFolder == id }

    var body: some View {
        if let folder = browser.pinFolders.first(where: { $0.id == id }) {
            let lines = browser.topLines(of: id)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if editing {
                        TextField("Folder name", text: $draft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, weight: .semibold))
                            .focused($naming)
                            .onSubmit { browser.renamePinFolder(id, to: draft); browser.editingPinFolder = nil }
                            .onExitCommand { browser.editingPinFolder = nil }
                            .onAppear {
                                draft = folder.name
                                DispatchQueue.main.async { naming = true }
                            }
                    } else {
                        Text(folder.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Menu { PinFolderActions(browser: browser, folder: folder, folds: false) } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.muted)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Rename, nest or delete this folder")
                    .accessibilityLabel("Folder options")
                }
                .padding(.leading, 10)
                .padding(.trailing, 4)
                .frame(height: 28)
                if lines.isEmpty {
                    Text(folder.isLive ? "Nothing from this feed yet." : "Nothing here yet. Right-click a pinned tab and choose Move to Folder.")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 6)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: SideBar.gap) { rows(lines) }
                    }
                    .frame(height: min(420, CGFloat(lines.count) * (prefs.sideNest + SideBar.gap)))
                }
            }
            .padding(8)
            .frame(width: 280)
        }
    }

    private func rows(_ lines: [PinRowLine]) -> some View {
        ForEach(lines) { line in
            switch line {
            case .folder(let inner, let depth):
                PinFolderHeading(browser: browser, prefs: prefs, folder: inner, depth: depth - 1, slim: true)
            case .pin(let tab, let depth):
                SideRow(browser: browser, prefs: prefs, tab: tab, live: tab.id == browser.activeID, pill: pill,
                        close: { browser.close(tab) }, nested: true)
                    .padding(.leading, PinFolderHeading.inset(depth - 1))
                    .background { FolderLines(depth: depth - 1, gap: SideBar.gap) }
            case .item(let item, _, let depth):
                FeedItemRow(browser: browser, prefs: prefs, item: item, depth: depth - 1)
                    .background { FolderLines(depth: depth - 1, gap: SideBar.gap) }
            }
        }
    }
}
