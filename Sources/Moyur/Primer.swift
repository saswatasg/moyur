import AppKit
import SwiftUI

/// "Get to know Moyur": five things worth trying, on a new tab after the
/// welcome (Moyur 1.9). Each has a button that does it there and then, and is
/// ticked once it has been done, by the button or any other way. The × puts
/// the list away; Settings › About Moyur has it back. It is there for someone
/// who has just been through the welcome, never brought up by an update.
@MainActor
final class Primer: ObservableObject {
    static let shared = Primer()

    enum Step: String, CaseIterable, Identifiable {
        case bring, standard, split, ask, fold
        var id: String { rawValue }
        var title: String {
            switch self {
            case .bring: "Bring your bookmarks and passwords"
            case .standard: "Make Moyur your default browser"
            case .split: "See two pages side by side"
            case .ask: "Ask Moyur\u{2019}s AI about a page"
            case .fold: "Give the page the whole window"
            }
        }
        var icon: String {
            switch self {
            case .bring: "square.and.arrow.down"
            case .standard: "checkmark.seal"
            case .split: "rectangle.split.2x1"
            case .ask: "sparkles"
            case .fold: "macwindow"
            }
        }
        /// The button: what it does, for the two that aren't something to see.
        var button: String {
            switch self {
            case .bring: "Choose"
            case .standard: "Make default"
            default: "Show me"
            }
        }
        /// The key that does it anywhere, said beside it.
        @MainActor var key: String? {
            switch self {
            case .split: ShortcutStore.shared.key(for: "tabs.split")?.display
            case .fold: ShortcutStore.shared.key(for: "view.fold")?.display
            default: nil
            }
        }
    }

    private static let onKey = "primer.on"
    private static let doneKey = "primer.done"

    /// Whether the list is on new tabs.
    @Published var on: Bool {
        didSet {
            guard on != oldValue else { return }
            Store.settings.set(on, forKey: Self.onKey)
            if on { again() }
        }
    }
    @Published private(set) var done: Set<Step>

    init(store: UserDefaults = Store.settings) {
        on = store.bool(forKey: Self.onKey)
        done = Set((store.stringArray(forKey: Self.doneKey) ?? []).compactMap(Step.init))
    }

    /// The welcome was left: the list goes up, unless it is all done.
    func welcomeLeft() {
        look()
        if done.count < Step.allCases.count { on = true }
    }

    /// Asked for again with everything ticked: from the start, but for what
    /// is true of this Mac anyway.
    private func again() {
        if done.count == Step.allCases.count { done = [] }
        keep()
        look()
    }

    /// The two that can be done elsewhere: looked at as a new tab opens.
    func look() {
        if Links.isDefault { tick(.standard) }
        if ImportRecords.any { tick(.bring) }
    }

    func tick(_ step: Step) {
        guard !done.contains(step) else { return }
        done.insert(step)
        keep()
        guard on, done.count == Step.allCases.count else { return }
        on = false
        Browsers.front?.announce("That\u{2019}s all five. You know your way around Moyur")
    }

    private func keep() { Store.settings.set(done.map(\.rawValue).sorted(), forKey: Self.doneKey) }

    /// What the step's button does: the thing itself, on a page that is
    /// open, with a line on how to do it again.
    func show(_ step: Step, in browser: Browser) {
        switch step {
        case .bring:
            browser.show(InternalPage(.importing))
        case .standard:
            Links.becomeDefault { [weak self] _ in self?.look() }
        case .split:
            toPage(browser)
            guard browser.activeSplit == nil else { return tick(.split) }
            browser.startSplit()
            browser.announce("Pick a page for this side." + again(step, "splits any page, and joins it again"))
        case .ask:
            toPage(browser)
            browser.showChat()
        case .fold:
            toPage(browser)
            if !browser.folded { browser.toggleFold() }
            browser.announce("Your tabs are tucked away." + again(step, "brings them back"))
        }
    }

    private func again(_ step: Step, _ does: String) -> String { step.key.map { " \($0) \(does)" } ?? "" }

    /// From the new tab to a page, if any is open: an empty tab
    /// has nothing to split or ask about.
    private func toPage(_ browser: Browser) {
        guard browser.active?.isBlank == true,
              let page = browser.tabs.last(where: { $0.address != nil && !$0.shy })
        else { return }
        browser.select(page)
    }
}

/// Settings › About Moyur's switch for the list.
struct PrimerSwitch: View {
    @ObservedObject private var primer = Primer.shared
    var body: some View { Switch(on: $primer.on) }
}

/// The list, on a new tab: how far along, the five, and a × to put it away.
struct PrimerCard: View {
    let browser: Browser
    /// How many rows there is room for: all of them, or the next one.
    let rows: Int
    @ObservedObject private var primer = Primer.shared
    @State private var hovered: Primer.Step?

    static let line: CGFloat = 32
    static func height(rows: Int) -> CGFloat { rows > 0 ? 44 + CGFloat(rows) * line + 8 : 0 }

    var body: some View {
        let all = Primer.Step.allCases
        let left = all.filter { !primer.done.contains($0) }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Get to know Moyur")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.ink)
                Text("\(all.count - left.count) of \(all.count)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Palette.muted)
                Spacer(minLength: 8)
                Button { withAnimation(Motion.settle) { primer.on = false } } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Hide this list. Settings \u{203A} About Moyur brings it back")
                .accessibilityLabel("Hide this list")
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .frame(height: 44)
            ForEach(rows < all.count ? Array(left.prefix(rows)) : all) { step in line(step) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: Self.height(rows: rows), alignment: .top)
        .background(RoundedRectangle(cornerRadius: Round.card, style: .continuous).fill(Palette.ink.opacity(0.03)))
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: Round.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Round.card, style: .continuous).strokeBorder(Palette.hairline))
        .onAppear { primer.look() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in primer.look() }
    }

    private func line(_ step: Primer.Step) -> some View {
        let done = primer.done.contains(step)
        return HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : step.icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(done ? Palette.accent : Palette.muted)
                .frame(width: 18)
            Text(step.title)
                .font(.system(size: 13))
                .foregroundStyle(done ? Palette.muted : Palette.ink)
                .lineLimit(1)
            if !done, let key = step.key {
                Text(key)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 5)
                    .frame(height: 17)
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: Round.mark, style: .continuous))
            }
            Spacer(minLength: 8)
            if !done {
                Button { primer.show(step, in: browser) } label: {
                    Text(step.button)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(hovered == step ? Palette.hover : Palette.wash, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? step : (hovered == step ? nil : hovered) }
                .accessibilityLabel("\(step.button): \(step.title)")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: Self.line)
        .accessibilityElement(children: .contain)
        .accessibilityValue(done ? "done" : "")
    }
}
