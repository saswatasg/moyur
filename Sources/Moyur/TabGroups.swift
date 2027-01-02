import SwiftUI
import AppKit

/// Unshifted heading and member frames in the layout's named coordinate space.
struct GroupDropFrame: Equatable {
    let group: UUID
    var tab: UUID? = nil
    let rect: CGRect
}

struct GroupDropTarget: Equatable {
    let group: UUID
    var member: UUID? = nil
    var after = false
}

struct GroupDropFrames: PreferenceKey {
    static var defaultValue: [UUID: GroupDropFrame] = [:]

    static func reduce(value: inout [UUID: GroupDropFrame], nextValue: () -> [UUID: GroupDropFrame]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }

    static func resolve(_ point: CGPoint, frames: [UUID: GroupDropFrame],
                        groups: [TabGroup], excluding source: UUID, vertical: Bool) -> GroupDropTarget? {
        // Model group order gives overlapping regions a deterministic priority.
        for group in groups {
            let heading = frames[group.id]?.rect
            let members = frames.values.filter { $0.group == group.id && $0.tab != nil && $0.tab != source }
                .sorted { vertical ? $0.rect.minY < $1.rect.minY : $0.rect.minX < $1.rect.minX }
            let extent = members.reduce(heading ?? .null) { $0.union($1.rect) }
            guard extent.contains(point) else { continue }
            if heading?.contains(point) == true || group.collapsed || members.isEmpty {
                return GroupDropTarget(group: group.id)
            }
            let position = vertical ? point.y : point.x
            if let next = members.first(where: { position < (vertical ? $0.rect.midY : $0.rect.midX) }) {
                return GroupDropTarget(group: group.id, member: next.tab)
            }
            return GroupDropTarget(group: group.id, member: members.last?.tab, after: true)
        }
        return nil
    }
}

/// Where each tab in no group is drawn, in the row's space, for where a tab
/// carried out of its group lands among them (#1009). Written as the rows
/// are laid out and read once, when the tab is let go: a box rather than a
/// preference, so a row that moves redraws nothing (see ColumnFrames).
final class LooseFrames {
    var rects: [UUID: CGRect] = [:]
}

/// A tab of a group let go outside every group: in front of the tab in no
/// group it lands before, or after them all.
struct LooseDrop: Equatable {
    var before: UUID? = nil
}

extension GroupDropFrames {
    /// Where a tab carried out of its group lands, or nil when it stays:
    /// let go anywhere along its own group's run, its own place included
    /// (a hand that barely moved leaves nothing), level with another
    /// group's, or off to the side of the row. `loose` is the tabs in no
    /// group, by where they are drawn.
    static func leaving(_ point: CGPoint, frames: [UUID: GroupDropFrame], loose: [UUID: CGRect],
                        groups: [TabGroup], source: UUID, vertical: Bool) -> LooseDrop? {
        guard frames[source]?.tab == source else { return nil }
        let drawn = frames.values.map(\.rect) + Array(loose.values)
        let row = drawn.reduce(CGRect.null) { $0.union($1) }
        guard !row.isNull,
              vertical ? (row.minX...row.maxX).contains(point.x) : (row.minY...row.maxY).contains(point.y)
        else { return nil }
        let position = vertical ? point.y : point.x
        for group in groups {
            let run = frames.values.filter { $0.group == group.id }.reduce(CGRect.null) { $0.union($1.rect) }
            if !run.isNull, (vertical ? run.minY...run.maxY : run.minX...run.maxX).contains(position) { return nil }
        }
        let next = loose.filter { position < (vertical ? $0.value.midY : $0.value.midX) }
            .min { vertical ? $0.value.minY < $1.value.minY : $0.value.minX < $1.value.minX }
        return LooseDrop(before: next?.key)
    }
}

/// A quiet name above the tabs it contains, in either layout.
struct GroupHeading: View {
    @Environment(\.greys) private var greys
    @Environment(\.tabShortcutNumbers) private var shortcutNumbers
    @ObservedObject var browser: Browser
    let group: TabGroup
    var horizontal = false
    var dragSpace: String? = nil
    /// In the column of icons (SideIcons.swift): the name's first letter in
    /// a short heading, the name itself in its tooltip.
    var compact = false
    /// Down the side, folded, with the open tab inside: the heading stands
    /// for it, joined to the page as its row would be.
    var holds: Tab? = nil
    @Environment(\.joinsPage) private var joins
    @Environment(\.colorScheme) private var scheme
    private var grown: Bool { holds != nil && joins && !inMap && !horizontal && !compact }
    private var onTone: Bool? { grown ? holds?.topIsDark : nil }

    @State private var draft = ""
    @State private var hovering = false
    @State private var dropping = false
    @FocusState private var focused: Bool
    /// Drawn in the map of every space's rows, not the column: renamed only
    /// in the column, or a second field takes the keys (see SideRow's editing).
    @Environment(\.inSpaceMap) private var inMap

    private var editing: Bool { !inMap && browser.editingGroupID == group.id }

    /// Soft grey by default; full ink with Settings › Look › Tabs ›
    /// High contrast text, as a tab's title is.
    private func titleColour(hovering: Bool) -> Color {
        if browser.prefs.highContrastText { return Palette.ink }
        return hovering ? Palette.ink.opacity(0.7) : Palette.muted
    }

    /// Its height in the column, a tab's.
    @MainActor static var height: CGFloat { Shared.prefs.roomyTabs ? 34 : 28 }
    /// And in the column of icons.
    static let compactHeight: CGFloat = 18

    /// A test run's stand-in for a name drawn wider than measured here, as on
    /// another macOS (TabBar.measures): taken off every heading's width.
    static var testShortfall: CGFloat = 0

    /// Measured once a name: the row asks for every heading's on every redraw.
    private static var measured: [String: CGFloat] = [:]
    private static let font = NSFont.systemFont(ofSize: 13, weight: .medium)
    /// A folded group's count of tabs, in a little capsule after the name.
    static let countWidth: CGFloat = 24
    static func width(for name: String, numbered: Bool = false, folded: Bool = false) -> CGFloat {
        let text: CGFloat
        if let known = measured[name] {
            text = known
        } else {
            text = ceil((name as NSString).size(withAttributes: [.font: font]).width)
            if measured.count > 500 { measured.removeAll() }
            measured[name] = text
        }
        return text + 20 + (numbered ? 23 : 0) + (folded ? countWidth : 0) - testShortfall
    }

    var body: some View {
        if compact { short } else { long }
    }

    /// The column of icons' heading: the letter, a fold mark beside it.
    private var short: some View {
        HStack(spacing: 2) {
            Text(group.name.first.map { String($0).uppercased() } ?? "•")
                .font(.system(size: 10, weight: .semibold))
            Image(systemName: "chevron.down")
                .font(.system(size: 7, weight: .bold))
                .rotationEffect(.degrees(group.collapsed ? -90 : 0))
        }
        .foregroundStyle(titleColour(hovering: hovering))
        .frame(maxWidth: .infinity)
        .frame(height: Self.compactHeight)
        .background(RoundedRectangle(cornerRadius: Round.chip, style: .continuous)
            .fill(dropping ? greys.wash : (hovering ? greys.hover : greys.tile)))
        .contentShape(RoundedRectangle(cornerRadius: Round.chip, style: .continuous))
        .onTapGesture { browser.toggleTabGroup(group.id) }
        .modifier(GroupHeadingShared(browser: browser, group: group, dragSpace: dragSpace, dropping: $dropping))
        .onHover { hovering = $0 }
        .help(group.collapsed ? "\(group.name) — folded" : group.name)
        .accessibilityLabel(group.name)
        // Rename Group: no room for the name here, so it is typed beside.
        .popover(isPresented: Binding(get: { editing }, set: { if !$0 { browser.editingGroupID = nil } }),
                 hangingFrom: browser.prefs.sidePosition == .right ? .leading : .trailing) {
            TextField("Group name", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 160)
                .padding(10)
                .focused($focused)
                .onSubmit(commit)
                .onExitCommand { browser.editingGroupID = nil }
                .onAppear {
                    draft = group.name
                    DispatchQueue.main.async { focused = true }
                }
        }
    }

    private var long: some View {
        HStack(spacing: 8) {
            // Its colour, over the line its tabs hang from.
            if !horizontal {
                Group {
                    if let holds {
                        Mark(icon: browser.prefs.glyph == .icons ? holds.icon : nil, letter: holds.monogram, size: 16)
                    } else {
                        Circle().fill(GroupLine.colour(group.colour)).frame(width: 8, height: 8)
                    }
                }
                .frame(width: Metrics.sideIcon)
            }
            if editing {
                TextField("Group name", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: horizontal ? max(60, Self.width(for: group.name) - 20) : nil)
                    .focused($focused)
                    .onSubmit(commit)
                    .onExitCommand { browser.editingGroupID = nil }
            } else {
                Text(group.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if !editing, group.collapsed, horizontal { count }
            if !horizontal { Spacer(minLength: 0) }
            if !editing, group.collapsed, !horizontal { count }
            if !editing, group.collapsed {
                if let number = shortcutNumbers[group.id] {
                    TabShortcutNumber(number: number)
                } else if horizontal, browser.prefs.showsTabShortcuts {
                    Color.clear.frame(width: 15, height: 15)
                }
            }
            // Always there, so a group plainly folds: fainter until the
            // pointer comes, pointing sideways while folded.
            if !editing && !horizontal {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .medium))
                    .rotationEffect(.degrees(group.collapsed ? -90 : 0))
                    .opacity(hovering || group.collapsed ? 1 : 0.45)
            }
        }
        .foregroundStyle(onTone.map { $0 ? Color.white.opacity(0.94) : .black.opacity(0.86) } ?? titleColour(hovering: grown))
        .environment(\.colorScheme, onTone.map { $0 ? .dark : .light } ?? scheme)
        .padding(.leading, horizontal ? 10 : Metrics.sideLead)
        .padding(.trailing, horizontal ? 10 : 12)
        .frame(height: horizontal ? 28 : Self.height)
        .frame(maxWidth: horizontal ? nil : .infinity, alignment: .leading)
        .fixedSize(horizontal: horizontal, vertical: false)
        .background {
            if grown, let id = browser.activeID {
                Color.clear.joined(id, nested: true).padding(.vertical, -1)
            } else {
                RoundedRectangle(cornerRadius: Round.button, style: .continuous)
                    .fill(dropping ? greys.wash : (hovering ? greys.hover : .clear))
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Round.button, style: .continuous))
        .onTapGesture { if !editing { browser.toggleTabGroup(group.id) } }
        .modifier(GroupHeadingShared(browser: browser, group: group, dragSpace: dragSpace, dropping: $dropping,
                                     horizontal: horizontal))
        .onHover { hovering = $0 }
        .accessibilityElement(children: editing ? .contain : .ignore)
        .accessibilityLabel(group.name)
        .accessibilityHint("Tab group")
        .accessibilityValue(group.collapsed ? "folded" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { browser.toggleTabGroup(group.id) }
        .onChange(of: editing) { _, now in
            if now {
                draft = group.name
                DispatchQueue.main.async { focused = true }
            }
        }
        .onAppear {
            if editing {
                draft = group.name
                DispatchQueue.main.async { focused = true }
            }
        }
    }

    /// How many tabs a folded group holds, so folding one visibly changes it
    /// even while the tab in front, one of its own, stays in sight.
    private var count: some View {
        let tabs = browser.tabs.filter { $0.groupID == group.id }.count
        return Text(verbatim: "\(tabs)")
            .font(.system(size: 10, weight: .semibold).monospacedDigit())
            .foregroundStyle(Palette.muted)
            .frame(minWidth: 18, minHeight: 15)
            .padding(.horizontal, 1)
            .background(Capsule().fill(greys.tile))
            .accessibilityLabel(tabs == 1 ? "1 tab, folded" : "\(tabs) tabs, folded")
    }

    private func commit() {
        browser.renameTabGroup(group.id, to: draft)
        browser.editingGroupID = nil
    }
}

/// What both headings answer to: their place for a drop, a tab or a
/// group let go on them, being picked up, and their menu.
/// The line a group's tabs hang from, down the side: in the group's colour,
/// neutral for a folder and for a group without one.
struct GroupLine: View {
    let colour: Int?
    static let width: CGFloat = 2
    /// Its middle, from where the rows start.
    static let x: CGFloat = Metrics.sideLead + Metrics.sideIcon / 2

    static func colour(_ index: Int?) -> Color {
        index.flatMap { Spaces.colours.indices.contains($0) ? Spaces.colours[$0] : nil } ?? Palette.ink.opacity(0.22)
    }

    var body: some View {
        Capsule()
            .fill(Self.colour(colour))
            .frame(width: Self.width)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct GroupHeadingShared: ViewModifier {
    @ObservedObject var browser: Browser
    let group: TabGroup
    let dragSpace: String?
    @Binding var dropping: Bool
    /// Across the top, where its colour is the group's band (GroupBand):
    /// the swatches hang below the name.
    var horizontal = false
    @State private var choosingColour = false

    func body(content: Content) -> some View {
        content
            .background {
                if let dragSpace {
                    GeometryReader { geometry in
                        Color.clear.preference(key: GroupDropFrames.self,
                                               value: [group.id: GroupDropFrame(group: group.id, rect: geometry.frame(in: .named(dragSpace)))])
                    }
                }
            }
            .onDrop(of: [.text], isTargeted: $dropping) { providers in
                guard let provider = providers.first(where: { $0.canLoadObject(ofClass: String.self) }) else { return false }
                _ = provider.loadObject(ofClass: String.self) { value, _ in
                    guard let value else { return }
                    DispatchQueue.main.async {
                        if value.hasPrefix("moyur-group:"),
                           let id = UUID(uuidString: String(value.dropFirst("moyur-group:".count))),
                           let index = browser.tabGroups.firstIndex(where: { $0.id == group.id }) {
                            browser.moveTabGroup(id, to: index)
                        }
                    }
                }
                return true
            }
            .onDrag { NSItemProvider(object: "moyur-group:\(group.id.uuidString)" as NSString) }
            .contextMenu {
                // First, as Chrome has it: a tab at the group's end, in front.
                Button("New Tab in Group") { browser.newTab(inGroup: group.id) }
                Divider()
                Button("Rename Group") { browser.editingGroupID = group.id }
                Button(group.collapsed ? "Expand Group" : "Collapse Group") { browser.toggleTabGroup(group.id) }
                Button("Colour…") { choosingColour = true }
                // The whole group into another space, still a group there: Arc's
                // folders came in wherever Arc had them.
                if browser.prefs.usesSpaces, browser.spaces.count > 1 {
                    Menu("Move Group to Space") {
                        ForEach(browser.spaces.filter { $0.id != browser.spaceID }) { space in
                            Button {
                                browser.move(group: group.id, toSpace: space.id)
                            } label: {
                                Label(space.name, systemImage: space.symbol)
                            }
                        }
                    }
                }
                Divider()
                Button("Ungroup Tabs") { browser.removeTabGroup(group.id) }
                Button("Save and Close Group") { browser.saveAndCloseTabGroup(group.id) }
                Button("Close Group") { browser.closeTabGroup(group.id) }
            }
            .popover(isPresented: $choosingColour,
                     hangingFrom: horizontal ? .bottom : (browser.prefs.sidePosition == .right ? .leading : .trailing)) {
                let index = group.colour ?? 0
                ColourSwatches(selected: Spaces.colours.indices.contains(index) ? index : 0) {
                    browser.setTabGroupColour(group.id, to: $0)
                }
                .padding(16)
            }
    }
}

/// An open group across the top, shown as one quiet band from its name to
/// its last tab, as the column shows a coloured group (#921). Each piece is
/// drawn behind its own heading or tab, under the place it is laid out at:
/// nothing extra in the row, nothing that moves as it scrolls, and a tab
/// carried by hand leaves its piece where its place is. Every piece but the
/// last reaches over the gap after it, so the band has no seams; only its
/// ends are round. The group's colour at the column's strength, or without
/// one the faint grey a pinned tab wears.
struct GroupBand: View {
    @Environment(\.greys) private var greys
    @Environment(\.colorScheme) private var scheme
    @Environment(\.recordsBands) private var records
    let group: TabGroup
    /// The heading or tab it is drawn behind, for the bench.
    let piece: UUID
    var first = false
    var last = false

    static let radius: CGFloat = 9
    /// A tab's height and a heading's: a pair in Split View is laid out as
    /// tall as the strip, and its piece would stand out above and below.
    static let height: CGFloat = 28

    private var fill: Color {
        if let colour = group.colour, let opacity = Spaces.wash(colour, dark: scheme == .dark) {
            return Spaces.colours[colour].opacity(opacity)
        }
        return greys.tile
    }

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: first ? Self.radius : 0,
                                           bottomLeadingRadius: first ? Self.radius : 0,
                                           bottomTrailingRadius: last ? Self.radius : 0,
                                           topTrailingRadius: last ? Self.radius : 0,
                                           style: .continuous)
        if records {
            shape.fill(fill)
                .frame(height: Self.height)
                // Inside the padding the piece itself, reaching over the
                // gap; outside it, what it is drawn behind.
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("strip")) }) { rect in
                    TabBar.drawnBands[piece, default: .init(group: group.id)].band = rect
                }
                .padding(.trailing, last ? 0 : -Metrics.tabGap)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("strip")) }) { rect in
                    TabBar.drawnBands[piece, default: .init(group: group.id)].item = rect
                }
                .allowsHitTesting(false)
        } else {
            shape.fill(fill)
                .frame(height: Self.height)
                .padding(.trailing, last ? 0 : -Metrics.tabGap)
                .allowsHitTesting(false)
        }
    }

    /// The open groups in `groups` that something follows in the row:
    /// another group, or with `looseAfter` the tabs in none. Their bands end
    /// with more air than a tab's gap (Air), so a tab after one, ⌘T's
    /// (#1151), plainly isn't in it. A folded group, or one last in the row,
    /// is spaced as before.
    static func spaced(_ groups: [TabGroup], looseAfter: Bool) -> Set<UUID> {
        Set(groups.enumerated().filter { index, group in
            !group.collapsed && (looseAfter || index < groups.count - 1)
        }.map(\.element.id))
    }

    /// The air after a band: with the row's gap on either side, `space`
    /// more than between two tabs, 10 points in all.
    struct Air: View {
        static let space: CGFloat = 8
        var body: some View {
            Color.clear
                .frame(width: Self.space - Metrics.tabGap, height: 1)
                .allowsHitTesting(false)
        }
    }

    /// What one piece was drawn over, and the piece itself, in the row's space.
    struct Drawn {
        var group: UUID
        var item: CGRect = .zero
        var band: CGRect = .zero
    }
}

/// Set on a row drawn off screen for the bench: its band pieces say where
/// they were drawn (TabBar.drawnBands). Never on the window's own row.
private struct RecordsBandsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var recordsBands: Bool {
        get { self[RecordsBandsKey.self] }
        set { self[RecordsBandsKey.self] = newValue }
    }
}
