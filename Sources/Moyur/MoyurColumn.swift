import SwiftUI

// The foot of the tab column, with titles: the tools as rows while the tabs
// leave room for them, each with its name and what it is doing, and as the
// small icons of the bottom row once the tabs need the room (SideBar
// decides, with a margin so it doesn't flip back and forth). The bottom row
// keeps the spaces, downloads and extensions on the left, and Hide Tabs at
// the far end, where Show Tabs comes back when the tabs are hidden.

enum ColumnTools {
    /// Below this width the names don't fit: the tools stay as icons.
    static let narrowest: CGFloat = 180
    /// Between the rows and the bottom row.
    static let under: CGFloat = 6

    /// How many rows the tools make: bookmarks, when its button shows, and
    /// every tool beside the tabs.
    @MainActor static func count(_ prefs: Preferences) -> Int {
        (prefs.bookmarksDoorShown ? 1 : 0) + DockStore.shared.toolsWithTabs(prefs).count
    }

    /// What the rows add to the foot: each row, the gaps between, and the
    /// space under them.
    @MainActor static func height(_ prefs: Preferences) -> CGFloat {
        let n = count(prefs)
        guard n > 0 else { return 0 }
        return CGFloat(n) * prefs.sideRow + CGFloat(n - 1) * 2 + under
    }

    /// A command's key as it stands now (Settings › Advanced › Shortcuts), for a hint.
    @MainActor static func key(_ id: String) -> String? {
        ShortcutStore.shared.key(for: id)?.display
    }
}

/// The tools, a row each, in the column's foot.
struct ColumnToolRows: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    let arrowEdge: Edge
    /// The column's menu: a right-click on a row brings it up, as anywhere
    /// in the column with no menu of its own.
    var menu: (() -> NSMenu?)? = nil

    var body: some View {
        VStack(spacing: 2) {
            if prefs.bookmarksDoorShown {
                BookmarksRow(browser: browser, arrowEdge: arrowEdge)
                    .overlay { if let menu { RightClick(menu: menu) } }
            }
            ForEach(DockStore.shared.toolsWithTabs(prefs)) { tool in
                ToolRow(browser: browser, tool: tool)
                    .overlay { if let menu { RightClick(menu: menu) } }
            }
        }
        .padding(.bottom, ColumnTools.under)
    }
}

/// What a row looks like: the icon, the name, what it is doing, and its key
/// once the pointer is on it. As quiet as New tab, a shade stronger.
struct ColumnRowFace: View {
    @Environment(\.greys) private var greys
    let icon: String
    let title: String
    var detail: String? = nil
    var key: String? = nil
    var on = false
    let height: CGFloat
    let hovering: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(on ? Palette.accent : hovering ? Palette.ink.opacity(0.75) : greys.muted)
                .frame(width: 16)
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(on || hovering ? Palette.ink : greys.muted)
                .lineLimit(1)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(on ? Palette.accent : greys.muted.opacity(0.8))
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            if hovering, let key {
                Text(key)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(greys.muted)
                    .padding(.horizontal, 4)
                    .frame(height: 16)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(greys.hover))
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: height)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hovering || on ? greys.hover : .clear))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .animation(Motion.quick, value: hovering)
    }
}

/// A row that does one thing when clicked.
private struct ActionRow: View {
    let icon: String
    let title: String
    var detail: String? = nil
    var key: String? = nil
    var on = false
    let height: CGFloat
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            ColumnRowFace(icon: icon, title: title, detail: detail, key: key, on: on, height: height, hovering: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(key.map { "\(title)   \($0)" } ?? title)
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
        .accessibilityValue(on ? "on" : "")
    }
}

/// Bookmarks: the same list, card and key as its button (BookmarkDoor),
/// hanging from the row.
private struct BookmarksRow: View {
    @ObservedObject var browser: Browser
    let arrowEdge: Edge

    var body: some View {
        ActionRow(icon: kept ? "bookmark.fill" : "bookmark", title: L.t("dock.bookmarks"),
                  key: ColumnTools.key("bookmarks.add"), on: browser.bookmarksOpen, height: browser.prefs.sideRow) {
            browser.toggleBookmarks()
        }
        .popover(isPresented: $browser.bookmarksOpen, hangingFrom: arrowEdge) {
            if let id = browser.bookmarkCard {
                BookmarkCard(browser: browser, bookmarks: browser.bookmarks, id: id)
            } else {
                BookmarksDropdown(browser: browser, bookmarks: browser.bookmarks)
            }
        }
    }

    /// The page in front is kept: the bookmark fills, as on the button.
    private var kept: Bool {
        browser.active?.address.map(browser.bookmarks.contains) ?? false
    }
}

/// One of Moyur's tools as a row, saying what it is doing.
private struct ToolRow: View {
    @ObservedObject var browser: Browser
    let tool: DockStore.Tool

    var body: some View {
        let height = browser.prefs.sideRow
        switch tool {
        case .history:
            ActionRow(icon: tool.symbol, title: tool.title, key: ColumnTools.key("history.show"),
                      on: browser.recalling, height: height) { browser.recalling.toggle() }
        case .todo:
            TodoRow(browser: browser, height: height)
        case .notes:
            ActionRow(icon: tool.symbol, title: tool.title, key: ColumnTools.key("view.notes"),
                      on: browser.deskShown(.notes), height: height) { browser.toggleDesk(.notes) }
        case .reader:
            ActionRow(icon: tool.symbol, title: tool.title, key: ColumnTools.key("view.reader"), height: height) {
                browser.toggleReader()
            }
        case .readAloud:
            let reading = MoyurSpeech.shared.reading != nil
            ActionRow(icon: reading ? "stop.circle" : "waveform", title: L.t(reading ? "readAloud.stop" : "tool.readAloud"),
                      detail: reading ? L.t("readAloud.reading") : nil, on: reading, height: height) {
                MoyurSpeech.shared.toggle(browser)
            }
        case .vpn:
            VPNRow(height: height)
        case .shortcuts:
            ActionRow(icon: "command", title: tool.title, key: ColumnTools.key("view.shortcuts"),
                      on: MoyurShortcuts.shared.isOpen(browser), height: height) { MoyurShortcuts.toggle(browser) }
        case .settings:
            ActionRow(icon: tool.symbol, title: tool.title, key: ColumnTools.key("app.settings"),
                      on: browser.tuning, height: height) { browser.show(InternalPage(.settings)) }
        case .focus:
            FocusRow(height: height)
        case .theme:
            ThemeRow(height: height)
        }
    }
}

/// The VPN in the column: what it's doing, and a click turns it on or off.
private struct VPNRow: View {
    @ObservedObject private var vpn = VPN.shared
    let height: CGFloat

    var body: some View {
        ActionRow(icon: vpn.on ? "lock.shield.fill" : "lock.shield", title: L.t("tool.vpn"), detail: vpn.detail,
                  on: vpn.on, height: height) { vpn.toggle() }
            .help(vpn.help)
    }
}

/// Todo, saying how many are left.
private struct TodoRow: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var store = TodoStore.shared
    let height: CGFloat

    var body: some View {
        let left = store.access == .granted ? store.left : 0
        ActionRow(icon: DockStore.Tool.todo.symbol, title: L.t("tool.todo"),
                  detail: left > 0 ? L.t("todo.left", "\(left)") : nil, key: ColumnTools.key("view.todo"),
                  on: browser.deskShown(.todo), height: height) { browser.toggleDesk(.todo) }
    }
}

/// The focus timer: its length, or the minutes left while it runs; ended
/// here as the button ends it, whichever of the two is drawn.
private struct FocusRow: View {
    let height: CGFloat

    var body: some View {
        let store = DockStore.shared
        if let ends = store.focusEnds {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, ends.timeIntervalSince(context.date))
                let minutes = Int((left / 60).rounded(.up))
                ActionRow(icon: "timer", title: L.t("tool.focus"), detail: L.t("focus.left", "\(minutes)"),
                          on: true, height: height) { store.toggleFocus() }
                    .onChange(of: left <= 0) { _, done in if done { store.finishFocus() } }
            }
        } else {
            ActionRow(icon: "timer", title: L.t("tool.focus"), detail: L.t("focus.length", "\(store.focusLength)"),
                      height: height) { store.toggleFocus() }
        }
    }
}

/// The theme: its name, and every theme a click away.
private struct ThemeRow: View {
    let height: CGFloat
    @State private var hovering = false

    var body: some View {
        Menu {
            ThemePicker()
        } label: {
            ColumnRowFace(icon: "paintpalette", title: L.t("tool.theme"), detail: ThemeStore.shared.current.name,
                          height: height, hovering: hovering)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { hovering = $0 }
        .help("\(L.t("tool.theme")): \(ThemeStore.shared.current.name)")
        .accessibilityLabel("\(L.t("tool.theme")), \(ThemeStore.shared.current.name)")
    }
}
