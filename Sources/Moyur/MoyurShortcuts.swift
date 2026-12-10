import SwiftUI
import Observation

// Every keyboard shortcut at once, over the window: ⌘/, the ⌘ button with the
// tabs' own, or Help › Keyboard Shortcuts. The keys are read from the same
// list the menus and Settings › Advanced use, so a key you changed
// shows as you changed it. Esc, a click outside, or ⌘/ again puts it away.

/// Which window has the overlay up.
@MainActor
@Observable
final class MoyurShortcuts {
    static let shared = MoyurShortcuts()
    private(set) var openIn: ObjectIdentifier?

    static func toggle(_ browser: Browser) {
        let id = ObjectIdentifier(browser)
        shared.openIn = shared.openIn == id ? nil : id
    }

    static func close() { shared.openIn = nil }

    func isOpen(_ browser: Browser) -> Bool { openIn == ObjectIdentifier(browser) }
}

/// The ⌘ door: the overlay, a click away.
struct ShortcutsDoor: View {
    @ObservedObject var browser: Browser

    var body: some View {
        Door(icon: "command", on: MoyurShortcuts.shared.isOpen(browser), help: "\(L.t("tool.shortcuts"))   ⌘/") {
            MoyurShortcuts.toggle(browser)
        }
        .accessibilityLabel(L.t("tool.shortcuts"))
    }
}

/// The overlay itself: the window dimmed, and a card of every command with a
/// key, by menu, in as many columns as fit.
struct ShortcutsOverlay: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var keys = ShortcutStore.shared
    @State private var query = ""
    @FocusState private var finding: Bool

    /// Keys that are always there and belong to no menu item.
    private static let always: [(String, String)] = [
        ("Next tab, in the order you used them", "⌃⇥"),
        ("Go to tab 1–8", "⌘1 – ⌘8"),
        ("Go to the last tab", "⌘9"),
        ("Back / Forward", "⌘[  ⌘]"),
        ("Find on page", "⌘F"),
        ("Close the overlay", "esc"),
    ]

    private struct Line: Identifiable {
        let id: String
        let title: String
        let key: String
    }

    private var sections: [(String, [Line])] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        func keep(_ title: String, _ key: String) -> Bool {
            words.allSatisfy { title.lowercased().contains($0) || key.lowercased().contains($0) }
        }
        var out: [(String, [Line])] = Command.Section.allCases.compactMap { section in
            let lines = Command.all.filter { $0.section == section }.compactMap { command -> Line? in
                guard let key = keys.key(for: command.id)?.display else { return nil }
                let title = command.title.replacingOccurrences(of: "…", with: "")
                return keep(title, key) ? Line(id: command.id, title: title, key: key) : nil
            }
            return lines.isEmpty ? nil : (section.rawValue, lines)
        }
        let always = Self.always.filter { keep($0.0, $0.1) }.map { Line(id: $0.0, title: $0.0, key: $0.1) }
        if !always.isEmpty { out.append(("Always", always)) }
        return out
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { MoyurShortcuts.close() }
            GeometryReader { window in
                let width = min(920, window.size.width - 48)
                card(width: width)
                    .frame(width: width, height: min(640, window.size.height - 64))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .transition(.opacity)
        .onAppear { DispatchQueue.main.async { finding = true } }
    }

    /// The groups in as many columns as `width` holds, each going to the
    /// shortest column so far: no gap under a short group.
    private func columns(_ found: [(String, [Line])], width: CGFloat) -> [[(String, [Line])]] {
        let count = max(1, Int((width - 40 + 28) / (250 + 28)))
        var cols = Array(repeating: [(String, [Line])](), count: count)
        var heights = Array(repeating: 0, count: count)
        for group in found {
            let at = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            cols[at].append(group)
            heights[at] += group.1.count + 3
        }
        return cols.filter { !$0.isEmpty }
    }

    private func card(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "command")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                Text(L.t("tool.shortcuts"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 12)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    TextField(L.t("shortcuts.find"), text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .focused($finding)
                        .onExitCommand { if query.isEmpty { MoyurShortcuts.close() } else { query = "" } }
                }
                .padding(.horizontal, 8)
                .frame(width: 220, height: 28)
                .background(Palette.wash, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Button { MoyurShortcuts.close() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("Close   esc")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            ScrollView {
                let found = sections
                if found.isEmpty {
                    Text("No shortcut called that")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    HStack(alignment: .top, spacing: 28) {
                      ForEach(Array(columns(found, width: width).enumerated()), id: \.offset) { _, column in
                       VStack(alignment: .leading, spacing: 22) {
                        ForEach(column, id: \.0) { title, lines in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(title)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Palette.muted)
                                    .padding(.bottom, 4)
                                ForEach(lines) { line in
                                    HStack(spacing: 10) {
                                        Text(line.title)
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(Palette.ink)
                                            .lineLimit(1)
                                        Spacer(minLength: 8)
                                        Text(line.key)
                                            .font(.system(size: 11.5, weight: .medium).monospaced())
                                            .foregroundStyle(Palette.ink.opacity(0.85))
                                            .padding(.horizontal, 6)
                                            .frame(minWidth: 26, minHeight: 20)
                                            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                                    }
                                    .frame(height: 24)
                                }
                            }
                        }
                       }
                       .frame(maxWidth: .infinity, alignment: .topLeading)
                      }
                    }
                    .padding(20)
                }
            }
            Rectangle().fill(Palette.hairline).frame(height: 1)
            HStack {
                Text("⌘/  ·  \(L.t("tool.shortcuts"))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                Spacer()
                Button(L.t("shortcuts.change")) {
                    MoyurShortcuts.close()
                    browser.settingsPage = .keyboard
                    SettingsTabs.shared.choose("shortcuts", on: .keyboard)
                    browser.show(InternalPage(.settings, SettingsPanel.Page.keyboard.rawValue))
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 40, y: 14)
    }
}

/// With the tabs across the top, or the column as icons, the button that
/// folds them away, as the column with titles has beside the window's
/// buttons (FoldDoor, Preferences.foldButton).
struct HideTabsDoor: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences

    init(browser: Browser) {
        self.browser = browser
        self.prefs = browser.prefs
    }

    /// Wherever the button is asked for (Settings › Tabs and spaces): the column with
    /// titles has it at its foot's far end (SideFoot), the rest among the
    /// tabs' own buttons.
    static func shows(_ prefs: Preferences) -> Bool {
        prefs.foldButton
    }

    var body: some View {
        let icon = !prefs.sidebar ? "rectangle.topthird.inset.filled" : prefs.sidePosition == .right ? "sidebar.right" : "sidebar.left"
        Door(icon: icon, help: "\(L.t("hideTabs"))   ⌘S") { browser.toggleFold() }
            .accessibilityLabel(L.t("hideTabs"))
    }
}
