import AppKit
import SwiftUI

// Small hints, now and then (2026-12-14): one line at the foot of the
// window when what you are doing has a quicker way in Moyur. Only when it
// fits what is on screen, never the same one twice, at most one a day,
// never in the first day after the welcome, never in full screen or while
// a panel is up, and gone by itself after a few seconds. One switch turns
// them off: Settings › Basics › Show hints now and then.

@MainActor
final class Hints: ObservableObject {
    static let shared = Hints()

    static let onKey = "hints.on"
    static let shownKey = "hints.shown"
    static let lastKey = "hints.last"
    static let sinceKey = "hints.since"

    /// How long a hint stays, and how long between two of them.
    static let stays: TimeInterval = 9
    static let between: TimeInterval = 20 * 60 * 60
    /// Quiet for the first day after the welcome.
    static let settling: TimeInterval = 24 * 60 * 60

    @Published var on: Bool {
        didSet { Store.settings.set(on, forKey: Self.onKey) }
    }

    private var timer: Timer?

    private init() {
        on = Store.settings.object(forKey: Self.onKey) as? Bool ?? true
    }

    /// One hint: what it says, and when it fits.
    struct Hint {
        let id: String
        let text: @MainActor (Browser) -> String
        let fits: @MainActor (Browser) -> Bool
    }

    /// The key a command has, as it is drawn in a menu, or nothing.
    static func key(_ id: String) -> String {
        ShortcutStore.shared.key(for: id).map { " (\($0.display))" } ?? ""
    }

    static let all: [Hint] = [
        Hint(id: "duplicates",
             text: { _ in "Two tabs show the same page. Tabs \u{203A} Close Duplicate Tabs closes the extra one." },
             fits: { Hints.duplicates(in: $0) }),
        Hint(id: "tidy",
             text: { _ in "Tabs \u{203A} Tidy Tabs into Groups puts tabs from the same site together." },
             fits: { Hints.untidy($0) }),
        Hint(id: "manyTabs",
             text: { _ in "Search Tabs\(Hints.key("tabs.search")) finds any open tab by its name." },
             fits: { $0.tabs.count >= 25 }),
        Hint(id: "pdf",
             text: { _ in "Mark Up PDF, in the File menu, lets you highlight this PDF and add notes." },
             fits: { $0.active?.showsPDF == true }),
        Hint(id: "localhost",
             text: { _ in "Device Preview\(Hints.key("view.devices")), in the Develop menu, shows this page on phones and tablets at once." },
             fits: { Hints.isLocal($0.active?.pageAddress) }),
        Hint(id: "sound",
             text: { _ in "Float Video\(Hints.key("view.float")) keeps a video playing over your other windows." },
             fits: { browser in browser.active.map { browser.sounding.contains($0.id) } ?? false }),
        Hint(id: "pinnedApp",
             text: { _ in "File \u{203A} Add to Dock makes this site an app of its own, in its own window." },
             fits: { browser in browser.active.map { $0.pin != nil && $0.isWeb } ?? false }),
        Hint(id: "siteMenu",
             text: { _ in "Click the site\u{2019}s icon in the address field for what was blocked, and to hide parts of the page." },
             fits: { browser in (browser.active?.isWeb ?? false) && browser.prefs.shielded && browser.tabs.count >= 6 }),
    ]

    // MARK: - when

    /// Starts looking, once, at launch. Never in a test run unless the
    /// bench asks (see `check(_:force:)`).
    func start() {
        guard timer == nil, !Store.testing else { return }
        if Store.settings.object(forKey: Self.sinceKey) == nil {
            Store.settings.set(Date(), forKey: Self.sinceKey)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
            MainActor.assumeIsolated { Hints.shared.look() }
        }
    }

    private func look() {
        guard NSApp.isActive, let browser = Browsers.front else { return }
        check(browser)
    }

    /// The hint due in this window now, shown; or nothing. `force` skips
    /// the waiting (the day's limit, the first day), for the bench; the
    /// switch is kept.
    @discardableResult
    func check(_ browser: Browser, force: Bool = false) -> String? {
        guard force ? on : ready(Date()), quiet(browser) else { return nil }
        let shown = Set(Store.settings.stringArray(forKey: Self.shownKey) ?? [])
        guard let hint = Self.all.first(where: { !shown.contains($0.id) && $0.fits(browser) }) else { return nil }
        Store.settings.set(Array(shown) + [hint.id], forKey: Self.shownKey)
        Store.settings.set(Date(), forKey: Self.lastKey)
        browser.showTip(hint.text(browser))
        return hint.id
    }

    /// Whether one may show at `now`: on, the first day past, and none in
    /// the last `between`.
    func ready(_ now: Date) -> Bool {
        Self.ready(on: on, welcomed: Shared.prefs.welcomed,
                   since: Store.settings.object(forKey: Self.sinceKey) as? Date,
                   last: Store.settings.object(forKey: Self.lastKey) as? Date, now: now)
    }

    nonisolated static func ready(on: Bool, welcomed: Bool, since: Date?, last: Date?, now: Date) -> Bool {
        guard on, welcomed else { return false }
        if let since, now.timeIntervalSince(since) < settling { return false }
        if let last, now.timeIntervalSince(last) < between { return false }
        return true
    }

    /// Nothing else on screen asks for attention: no panel, no line already
    /// at the foot, no full screen.
    private func quiet(_ browser: Browser) -> Bool {
        !browser.fullScreen && !browser.welcoming && !browser.tuning && browser.announcement == nil
            && browser.tip == nil && browser.asking == nil && !browser.isPopup
    }

    // MARK: - what fits

    static func duplicates(in browser: Browser) -> Bool {
        let addresses = browser.tabs.filter { $0.isWeb && $0.pin == nil }.compactMap { $0.pageAddress?.absoluteString }
        return Set(addresses).count < addresses.count
    }

    /// Eight or more loose tabs, three of them from one site.
    static func untidy(_ browser: Browser) -> Bool {
        let loose = browser.tabs.filter { $0.isWeb && $0.pin == nil && $0.groupID == nil }
        guard loose.count >= 8 else { return false }
        let hosts = loose.compactMap { $0.pageAddress?.host() }
        return Dictionary(grouping: hosts, by: { $0 }).values.contains { $0.count >= 3 }
    }

    nonisolated static func isLocal(_ url: URL?) -> Bool {
        guard let host = url?.host()?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "[::1]" || host == "::1"
            || host.hasSuffix(".localhost") || host.hasSuffix(".test")
    }
}

/// A hint at the foot of the window: a small bulb, the one line, and a
/// button to put it away.
struct TipLine: View {
    let text: String
    let close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lightbulb")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Put this hint away. Settings \u{203A} About Moyur turns hints off")
            .accessibilityLabel("Put this hint away")
        }
        .frame(maxWidth: 460)
        .padding(.leading, 13)
        .padding(.trailing, 7)
        .padding(.vertical, 7)
        .background(Palette.ground, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.10), radius: 18, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Hint")
    }
}
