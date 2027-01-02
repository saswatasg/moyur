import AppKit
import SwiftUI

// A glance at a pin (idea 1205): rest the pointer on a pinned Gmail, Calendar
// or any other pin in the column and, after a moment, a small card beside it
// shows a picture of its page, its title and, for a mailbox, how many are
// unread — the way Chrome's tab hover cards and Arc's previews do, without
// going to it. Moving along the pins while one is up shows the next at once.
//
// Only what is already there is shown: a page that is loaded is pictured as
// it is, one asleep by the picture kept for its waking, and one never opened
// since launch by its name alone. Nothing is loaded or woken to be shown.
//
// Every other tab has the same card, in both layouts: beside its row in the
// sidebar, under it across the top (TabGlance). The tab in front has none:
// its page is right there.
//
// The card is drawn only: clicks go through it, and it goes as the pointer
// leaves the tab, at a click, or as Moyur goes to the back. Settings › Tabs
// and startup › Preview tabs on hover; on unless turned off.

/// What a page's title says is waiting, beyond the "(3) …" at its front
/// that Unread reads: a mailbox's own way of saying it, "Inbox (3) – … –
/// Gmail".
enum Glance {
    /// Webmail that says its unread count inside its title.
    static let mailHosts: Set<String> = ["mail.google.com", "outlook.live.com", "outlook.office.com",
                                         "outlook.office365.com", "mail.proton.me", "app.fastmail.com",
                                         "mail.yahoo.com", "mail.zoho.com", "app.hey.com"]

    /// The unread count, as the pin's badge shows one: "3", "99+"; nil for none.
    static func unread(title: String, host: String?) -> String? {
        if let front = Unread.count(in: title) { return front }
        guard let host = host?.lowercased(), mailHosts.contains(host) else { return nil }
        // The mailbox's own part, before the account and the site's name.
        let first = title.components(separatedBy: " - ").first ?? title
        let part = first.components(separatedBy: " – ").first ?? first
        guard let open = part.firstIndex(of: "("), let close = part[open...].firstIndex(of: ")") else { return nil }
        let inside = part[part.index(after: open)..<close].replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: ".", with: "").replacingOccurrences(of: "\u{202F}", with: "")
            .replacingOccurrences(of: " ", with: "")
        return Unread.count(in: "(\(inside))")
    }
}

@MainActor
enum PinPreview {
    /// How long the pointer rests before the first card; the next pin's
    /// while one is up.
    static let firstDelay: TimeInterval = 0.6
    static let nextDelay: TimeInterval = 0.08

    private static var panel: NSPanel?
    private static weak var shownTab: Tab?
    private static var waiting: DispatchWorkItem?
    private static var leaving: DispatchWorkItem?
    private static var monitor: Any?
    private static var resign: Any?
    /// For the bench: the last card asked for, shown or not, and why not.
    private(set) static var last: [String: Any] = [:]

    static var isShown: Bool { panel != nil }

    /// Where the tab under the pointer is drawn, in its window's terms from
    /// the top; nil for a pin's square, which says so itself (SiteCardPanel).
    private static var place: (id: Tab.ID, frame: CGRect)?
    /// For the bench: as though the window were in front. Test runs only.
    static var forced = false
    /// Where the card up now is, in its window's terms from the top.
    static var frame: CGRect? {
        guard let panel, let window = panel.parent else { return nil }
        let content = window.contentRect(forFrameRect: window.frame)
        return CGRect(x: panel.frame.minX - content.minX, y: content.maxY - panel.frame.maxY,
                      width: panel.frame.width, height: panel.frame.height)
    }

    /// The pointer onto a tab (`on`) or off it.
    static func hover(_ on: Bool, tab: Tab, in browser: Browser, at frame: CGRect? = nil) {
        waiting?.cancel()
        waiting = nil
        guard on else {
            // A moment's grace, for the pointer going from one pin to the
            // next: the card is taken by the next one, not put away first.
            let away = DispatchWorkItem { MainActor.assumeIsolated { hide() } }
            leaving = away
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: away)
            return
        }
        guard browser.prefs.pinPreviews else { return }
        leaving?.cancel()
        leaving = nil
        place = frame.map { (tab.id, $0) }
        let delay = panel == nil ? firstDelay : nextDelay
        let work = DispatchWorkItem { [weak tab, weak browser] in
            MainActor.assumeIsolated {
                guard let tab, let browser else { return }
                show(tab, in: browser)
            }
        }
        waiting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Why a card for `tab` would not be shown now, nil when it would.
    static func refusal(_ tab: Tab, in browser: Browser) -> String? {
        if !browser.prefs.pinPreviews { return "off" }
        if browser.active === tab { return "the tab in front" }
        if browser.editingPin == tab.id { return "being renamed" }
        if forced { return onScreen(tab, in: browser) == nil ? "no square" : nil }
        if NSEvent.pressedMouseButtons != 0 { return "a button is down" }
        guard let window = browser.window, window.isVisible, window.isKeyWindow, NSApp.isActive else {
            return "window not in front"
        }
        if onScreen(tab, in: browser) == nil { return "no square" }
        return nil
    }

    /// The tab's place on the screen.
    private static func onScreen(_ tab: Tab, in browser: Browser) -> NSRect? {
        guard let window = browser.window else { return nil }
        if let place, place.id == tab.id, place.frame.width > 0 {
            let content = window.contentRect(forFrameRect: window.frame)
            return NSRect(x: content.minX + place.frame.minX, y: content.maxY - place.frame.maxY,
                          width: place.frame.width, height: place.frame.height)
        }
        guard let square = SiteCardPanel.square(for: tab.id, in: window), square.window != nil else { return nil }
        return window.convertToScreen(square.convert(square.bounds, to: nil))
    }

    private static func show(_ tab: Tab, in browser: Browser) {
        let why = refusal(tab, in: browser)
        last = ["tab": tab.id.uuidString, "shown": why == nil, "why": why ?? "",
                "unread": glance(tab) ?? "", "picture": tab.keptPicture != nil || !tab.asleep]
        guard why == nil else { return }
        if shownTab === tab, panel != nil { return }
        // The picture first, so the card comes in at its size: the one
        // kept for a sleeping page, or the page as it is. A private tab's
        // page is never pictured outside it.
        asked = tab.id
        guard !tab.shy else { return present(tab, picture: nil, in: browser) }
        tab.preview(width: PinPreviewCard.width) { [weak tab, weak browser] image in
            MainActor.assumeIsolated {
                guard let tab, let browser, asked == tab.id else { return }
                present(tab, picture: image, in: browser)
            }
        }
    }

    /// The pin a picture is on its way for.
    private static var asked: UUID?

    private static func present(_ tab: Tab, picture: NSImage?, in browser: Browser) {
        // Still on it, and still nothing in the way.
        guard refusal(tab, in: browser) == nil, let window = browser.window,
              let onScreen = onScreen(tab, in: browser) else { return }
        hide()
        shownTab = tab
        last["pictured"] = picture != nil

        let card = PinPreviewCard(tab: tab, unread: glance(tab), picture: picture)
        let host = NSHostingView(rootView: card)
        host.sizingOptions = [.intrinsicContentSize]
        let size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = true
        panel.appearance = window.appearance

        // Beside the tab, on the page's side of it, its top in line with the
        // tab's; across the top, under it. Kept on the screen.
        let pageOnRight = onScreen.midX < window.frame.midX
        var origin = NSPoint(x: pageOnRight ? onScreen.maxX + 10 : onScreen.minX - 10 - size.width,
                             y: onScreen.maxY - size.height + 4)
        if !browser.prefs.sidebar { origin = NSPoint(x: onScreen.minX, y: onScreen.minY - 6 - size.height) }
        if let visible = window.screen?.visibleFrame {
            origin.y = max(visible.minY + 4, min(origin.y, visible.maxY - size.height - 4))
            origin.x = max(visible.minX + 4, min(origin.x, visible.maxX - size.width - 4))
        }
        panel.setFrameOrigin(origin)
        panel.alphaValue = 0
        window.addChildWindow(panel, ordered: .above)
        if Motion.reduced {
            panel.alphaValue = 1
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        self.panel = panel

        // Away at any click or key, and as Moyur goes to the back.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]) { event in
            MainActor.assumeIsolated { hide() }
            return event
        }
        resign = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil,
                                                        queue: .main) { _ in MainActor.assumeIsolated { hide() } }
    }

    static func hide() {
        waiting?.cancel()
        waiting = nil
        asked = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let resign { NotificationCenter.default.removeObserver(resign) }
        resign = nil
        shownTab = nil
        guard let panel else { return }
        self.panel = nil
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    /// What the pin's page says is waiting, awake: asleep, the title it last
    /// had may be long out of date (as Tab.unread).
    static func glance(_ tab: Tab) -> String? {
        tab.asleep ? nil : Glance.unread(title: tab.title, host: tab.pageAddress?.host())
    }
}

/// On a tab of either layout: the pointer resting on it brings its card.
struct TabGlance: ViewModifier {
    let browser: Browser
    let tab: Tab
    /// Off for a tab only drawn: another space's, one being moved, one being
    /// typed in.
    var on = true

    /// Kept beside the view rather than in it: a row says where it is on
    /// every step of a scroll, and nothing need be drawn again for that.
    private final class Place { var frame = CGRect.zero; var over = false }
    @State private var place = Place()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { place.frame = $0 }
            .onHover { over in
                guard on || !over else { return }
                place.over = over
                PinPreview.hover(over, tab: tab, in: browser, at: place.frame)
            }
            // Closed or scrolled away from under the pointer.
            .onDisappear { if place.over { PinPreview.hide() } }
    }
}

/// The card: the page's picture when there is one, then its title, and
/// what is waiting.
struct PinPreviewCard: View {
    let tab: Tab
    let unread: String?
    let picture: NSImage?

    static let width: CGFloat = 260

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let picture {
                Image(nsImage: picture)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: Self.width, height: Self.width * 0.62, alignment: .top)
                    .clipped()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(tab.title.isEmpty ? tab.label : tab.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if let host = tab.pageAddress.map(SiteCard.site) {
                        Text(host).lineLimit(1)
                    }
                    if let unread {
                        Text("·")
                        Text("\(unread) unread").foregroundStyle(Palette.ink)
                    } else if tab.asleep {
                        Text("·")
                        Text("Asleep")
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(width: Self.width, alignment: .leading)
        }
        .background(Palette.ground)
        .clipShape(RoundedRectangle(cornerRadius: Round.button, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Round.button, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .padding(1)
    }
}
