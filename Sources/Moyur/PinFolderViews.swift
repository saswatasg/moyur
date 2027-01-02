import SwiftUI

// A pin folder's heading among the pinned rows (see PinFolders.swift): a
// fold mark, a folder and its name, set in by how deep it is. A click folds
// or opens it; its menu renames, nests, makes one inside, or deletes it.
// With icons only, the name's first letter and the fold mark, the name in
// its tooltip, as a group's heading has it.

struct PinFolderHeading: View {
    @Environment(\.greys) private var greys
    @ObservedObject var browser: Browser
    /// For the row's size: a tab's own, roomier tabs and all.
    @ObservedObject var prefs: Preferences
    let folder: PinFolder
    let depth: Int
    var compact = false
    /// Not to be pressed: another space's rows passing in a swipe.
    var interactive = true
    /// A pin carried over it would go in.
    var target = false
    /// Folded, with the open tab somewhere inside: it stands for it, joined
    /// to the page.
    var holds: Tab? = nil
    /// A smaller row whatever its depth: in a folder's list across the top.
    var slim = false
    @Environment(\.joinsPage) private var joins
    @Environment(\.colorScheme) private var scheme
    private var grown: Bool { holds != nil && joins && interactive && !compact }
    private var onTone: Bool? { grown ? holds?.topIsDark : nil }

    @State private var draft = ""
    @State private var hovering = false
    @FocusState private var focused: Bool

    /// Set in by each level, as a group's tabs are under its name.
    static let indent: CGFloat = 14
    /// How far a row starts in, down the side, by how deep it is: one inside
    /// a folder or a group, one inside a folder in it, and no further.
    static func inset(_ depth: Int) -> CGFloat { depth <= 0 ? 0 : depth == 1 ? 24 : 42 }

    /// A heading's height: a tab row's, so a folder sits among the pins as
    /// one more of them; with icons only, a group heading's.
    static func height(_ prefs: Preferences, compact: Bool, depth: Int = 0) -> CGFloat {
        compact ? GroupHeading.compactHeight : depth > 0 ? prefs.sideNest : prefs.sideRow
    }

    /// The width a tab row gives its site's icon (SideRow's Mark).
    private var mark: CGFloat { prefs.roomyTabs ? 17 : 15 }

    private var editing: Bool { interactive && browser.editingPinFolder == folder.id }

    var body: some View {
        Group {
            if compact { short } else { long }
        }
        .background {
            if grown, let id = browser.activeID {
                Color.clear.joined(id, nested: depth > 0).padding(.vertical, -1)
            } else {
                RoundedRectangle(cornerRadius: compact ? 6 : 9, style: .continuous)
                    .fill(target ? greys.wash : (hovering ? greys.hover : (compact ? greys.tile : .clear)))
            }
        }
        .padding(.leading, compact ? 0 : Self.inset(depth))
        .contentShape(RoundedRectangle(cornerRadius: compact ? 6 : 9, style: .continuous))
        .onTapGesture { if interactive && !editing { browser.togglePinFolder(folder.id) } }
        .onHover { hovering = interactive && $0 }
        .contextMenu { if interactive { menu } }
        .accessibilityElement(children: editing ? .contain : .ignore)
        .accessibilityLabel(folder.name)
        .accessibilityHint("Pinned folder")
        .accessibilityValue(folder.collapsed ? "folded" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if interactive { browser.togglePinFolder(folder.id) } }
    }

    private var short: some View {
        HStack(spacing: 2) {
            Text(folder.name.first.map { String($0).uppercased() } ?? "•")
                .font(.system(size: 10, weight: .semibold))
            Image(systemName: "chevron.down")
                .font(.system(size: 7, weight: .bold))
                .rotationEffect(.degrees(folder.collapsed ? -90 : 0))
        }
        .foregroundStyle(titleColour(hovering: hovering))
        .frame(maxWidth: .infinity)
        .frame(height: GroupHeading.compactHeight)
        .help(folder.collapsed ? "\(folder.name) — folded" : (tip.isEmpty ? folder.name : "\(folder.name) — \(tip)"))
        .popover(isPresented: Binding(get: { editing }, set: { if !$0 { browser.editingPinFolder = nil } }),
                 hangingFrom: browser.prefs.sidePosition == .right ? .leading : .trailing) {
            field
                .frame(width: 160)
                .padding(10)
                .onAppear {
                    draft = folder.name
                    DispatchQueue.main.async { focused = true }
                }
        }
    }

    private var long: some View {
        HStack(spacing: 6) {
            HStack(spacing: Metrics.sideIconGap) {
                // The folder where a tab's icon is, as large; its name as a tab's title.
                if let holds {
                    Mark(icon: prefs.glyph == .icons ? holds.icon : nil, letter: holds.monogram, size: mark)
                        .frame(width: Metrics.sideIcon)
                } else {
                    Image(systemName: glyph)
                        .font(.system(size: mark * 0.8))
                        .frame(width: Metrics.sideIcon, height: mark)
                }
                if editing {
                    field
                } else {
                    Text(folder.name)
                        .font(.system(size: prefs.sideTitle, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
            // As on a group's heading: at the far end, pointing sideways
            // while folded.
            if !editing {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .medium))
                    .rotationEffect(.degrees(folder.collapsed ? -90 : 0))
                    .opacity(hovering || folder.collapsed ? 1 : 0.45)
            }
        }
        .foregroundStyle(onTone.map { $0 ? Color.white.opacity(0.94) : .black.opacity(0.86) } ?? titleColour(hovering: grown))
        .environment(\.colorScheme, onTone.map { $0 ? .dark : .light } ?? scheme)
        .padding(.leading, Metrics.sideLead)
        .padding(.trailing, 12)
        .frame(height: slim ? prefs.sideNest : Self.height(prefs, compact: false, depth: depth))
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(tip)
        .onChange(of: editing) { _, now in
            if now {
                draft = folder.name
                DispatchQueue.main.async { focused = true }
            }
        }
        .onAppear {
            if editing {
                draft = folder.name
                DispatchQueue.main.async { focused = true }
            }
        }
    }

    /// A live folder's mark is the feed's, open or folded alike.
    private var glyph: String {
        if folder.isLive { return "dot.radiowaves.up.forward" }
        return folder.collapsed ? "folder" : "folder.fill"
    }

    /// Soft grey by default; full ink with Settings › Look › Tabs ›
    /// High contrast text, as a tab's title is.
    private func titleColour(hovering: Bool) -> Color {
        if prefs.highContrastText { return Palette.ink }
        return hovering ? Palette.ink.opacity(0.7) : Palette.muted
    }

    /// A live folder's feed, or that its last fetch failed: nothing louder.
    private var tip: String {
        guard let feed = folder.feed else { return "" }
        if LiveFolders.failed.contains(folder.id) { return "Couldn’t refresh" }
        return feed.host() ?? feed.absoluteString
    }

    private var field: some View {
        TextField("Folder name", text: $draft)
            .textFieldStyle(.plain)
            .font(.system(size: prefs.sideTitle, weight: .medium))
            .focused($focused)
            .onSubmit(commit)
            .onExitCommand { browser.editingPinFolder = nil }
    }

    private func commit() {
        browser.renamePinFolder(folder.id, to: draft)
        browser.editingPinFolder = nil
    }

    private var menu: some View { PinFolderActions(browser: browser, folder: folder) }
}

/// Everything to do with a folder: down the side and across the top.
struct PinFolderActions: View {
    @ObservedObject var browser: Browser
    let folder: PinFolder
    /// It folds in place; not across the top, where it opens its list.
    var folds = true

    @ViewBuilder
    var body: some View {
        let folders = browser.pinFolders
        Button("Rename Folder") {
            // Across the top the name is typed in the folder's own list.
            if !folds, let top = PinTree.sanitized(folders).first(where: { $0.id == folder.id }), top.parent == nil { browser.openTopFolder = folder.id }
            browser.editingPinFolder = folder.id
        }
        if folds { Button(folder.collapsed ? "Expand Folder" : "Collapse Folder") { browser.togglePinFolder(folder.id) } }
        if folder.isLive {
            Button("Refresh") { LiveFolders.refresh(folder.id, in: browser.spaceID) }
        } else {
            Button("New Folder Inside") { browser.newPinFolder(in: folder.id) }
                .disabled(!PinTree.canMake(in: folder.id, in: folders))
            Button("New Live Folder Inside…") { LiveFolders.ask(for: browser, in: folder.id) }
                .disabled(!PinTree.canMake(in: folder.id, in: folders))
        }
        Menu("Move Folder To") {
            Button("Top of Pinned Rows") { browser.movePinFolder(folder.id, into: nil) }
                .disabled(folder.parent == nil)
            let others = PinFolderMenu.entries(folders).filter { $0.folder.id != folder.id }
            if !others.isEmpty { Divider() }
            ForEach(others, id: \.folder.id) { entry in
                Button(entry.title) { browser.movePinFolder(folder.id, into: entry.folder.id) }
                    .disabled(folder.parent == entry.folder.id || !PinTree.canMove(folder.id, into: entry.folder.id, in: folders))
            }
        }
        Divider()
        Button("Delete Folder") { browser.deletePinFolder(folder.id) }
    }
}

/// One post of a live folder (LiveFolders.swift): its title, set in under
/// the folder's heading. A click opens it in a new tab; it is never a pin,
/// and nothing carries it. With icons only, a tile with the post's title in
/// its tooltip.
struct FeedItemRow: View {
    @Environment(\.greys) private var greys
    let browser: Browser
    @ObservedObject var prefs: Preferences
    let item: FeedItem
    let depth: Int
    var compact = false
    var interactive = true

    @State private var hovering = false

    var body: some View {
        Group {
            if compact {
                Image(systemName: "doc.text")
                    .font(.system(size: 11))
                    .frame(width: Metrics.iconTile, height: Metrics.iconTile)
            } else {
                HStack(spacing: Metrics.sideIconGap) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11))
                        .frame(width: Metrics.sideIcon)
                    Text(item.title)
                        .font(.system(size: prefs.sideTitle))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.leading, Metrics.sideLead)
                .padding(.trailing, 12)
                .padding(.leading, PinFolderHeading.inset(depth))
                .frame(height: prefs.sideNest)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(prefs.highContrastText || hovering ? Palette.ink : Palette.ink.opacity(0.75))
        .background(RoundedRectangle(cornerRadius: Round.button, style: .continuous).fill(hovering ? greys.hover : .clear))
        .contentShape(RoundedRectangle(cornerRadius: Round.button, style: .continuous))
        .onTapGesture { if interactive { browser.openFeedItem(item) } }
        .onHover { hovering = interactive && $0 }
        .help(compact ? item.title : item.link.absoluteString)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(.isLink)
    }
}

/// The folders as a menu lists them: in drawn order, each set in under the
/// one that holds it.
enum PinFolderMenu {
    struct Entry { let folder: PinFolder; let title: String }

    /// A live folder is left out: nothing is moved into one.
    static func entries(_ folders: [PinFolder]) -> [Entry] {
        let open = folders.filter { !$0.isLive }.map { folder -> PinFolder in
            var folder = folder
            folder.collapsed = false
            return folder
        }
        return PinTree.lines(pins: [], folders: open).compactMap { line in
            guard case .folder(let folder, let depth) = line else { return nil }
            return Entry(folder: folder, title: String(repeating: "    ", count: depth) + folder.name)
        }
    }
}

/// The lines a pinned row hangs from, one for each folder it is in, down
/// past the gap under it so that they run on into the next row's.
struct FolderLines: View {
    let depth: Int
    var gap: CGFloat = 0

    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(0..<min(depth, 2), id: \.self) { level in
                // Straight ends: each row's piece runs into the next one's.
                Rectangle().fill(GroupLine.colour(nil)).frame(width: GroupLine.width).offset(x: PinFolderHeading.inset(level) + GroupLine.x - GroupLine.width / 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, -gap)
        .allowsHitTesting(false)
    }
}

/// Where a carried pin would go beside another: a thin line over or under
/// that row.
struct PinFolderMark: View {
    var body: some View {
        Capsule()
            .fill(Color.accentColor)
            .frame(height: 2)
            .padding(.horizontal, 6)
            .allowsHitTesting(false)
    }
}

/// Where each line of the pinned rows was drawn, for where a pin let go
/// among them goes. Kept outside SwiftUI's state: measuring redraws nothing.
final class PinLineFrames {
    var rects: [UUID: CGRect] = [:]
}
