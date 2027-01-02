import AppKit
import SwiftUI

// The address of the page in front, always in sight (Settings › Search ›
// Address bar › Always show the address, on unless turned off): in a row of
// its own under the tabs across the top (AddressRow), or over the tabs down
// the side. Its start is the site's own button, for its settings, and its
// end the star that keeps the page.
//
// A click there is ⌘L's editing, in place: the same field, the address in
// it to type over, and the same suggestions hanging under the line rather
// than in the middle of the page (Browser.inlineEdit). A click anywhere else
// puts it away, as Escape does. At rest it says the site first, dark, and
// the rest of the address after it, quiet: "https://" and "www." say
// nothing, and in a sidebar they were all there was room for. A page anyone
// on the way can read says "Not secure" instead.

struct AddressLine: View {
    @ObservedObject var browser: Browser
    /// A tab's height in the column; the row's across the top.
    var height: CGFloat = 28
    /// Which side of the star its card hangs from.
    var arrowEdge: Edge = .bottom

    var body: some View {
        // The tab says when its address changes; the browser only which tab.
        if let tab = browser.active {
            // The line of the tab just left goes at once: one still leaving
            // made a second field for ⌘L, which took the keys and was gone.
            Shown(browser: browser, tab: tab, height: height, arrowEdge: arrowEdge).id(tab.id).transition(.identity)
        }
    }

    /// What comes after the site: its path and what was asked of it, as
    /// words rather than %E0%A4… unless they hold something that can't be
    /// seen, which stays as it is sent.
    static func after(_ url: URL) -> String {
        let sent = url.path(percentEncoded: true) + (url.query(percentEncoded: true).map { "?" + $0 } ?? "")
            + (url.fragment(percentEncoded: true).map { "#" + $0 } ?? "")
        if sent == "/" { return "" }
        guard let read = sent.removingPercentEncoding,
              read.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !CharacterSet.whitespacesAndNewlines.contains($0) })
        else { return sent }
        return read
    }

    private struct Shown: View {
        @ObservedObject var browser: Browser
        @ObservedObject var tab: Tab
        let height: CGFloat
        let arrowEdge: Edge
        @Environment(\.greys) private var greys
        @State private var frame: CGRect = .zero
        /// The suggestions under the line, as they stand.
        @State private var list: CGRect = .zero
        @State private var clicks: Any?
        @State private var hovering = false
        /// The line and its site button, for the site card to hang under.
        @State private var line = ViewAnchor.Box()
        @State private var options = ViewAnchor.Box()

        /// Typed in, and still the line of the tab in front.
        private var editing: Bool { browser.editingInline && browser.activeID == tab.id }

        var body: some View {
            HStack(spacing: 4) {
                if editing {
                    AddressField(browser: browser, tab: tab.id, size: 13)
                        .padding(.leading, 6)
                } else {
                    // The site card (#1240), for a page on the web.
                    if tab.isWeb {
                        button("slider.horizontal.3", help: "Site Settings") {
                            guard let under = line.view, let from = options.view else { return }
                            SiteCardPanel.toggle(for: tab, in: browser, under: under, button: from)
                        }
                        .background(ViewAnchor(box: options))
                    } else {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(greys.muted)
                            .frame(width: 22, height: 22)
                    }
                    said
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                // Not for a page with no address to keep.
                if !editing, tab.isWeb || browser.bookmarksOpen { BookmarkDoor(browser: browser, arrowEdge: arrowEdge, small: true) }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .background(hovering && !editing ? greys.pinLive : greys.wash, in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
            .overlay {
                if editing {
                    RoundedRectangle(cornerRadius: Round.button, style: .continuous).strokeBorder(Palette.accent, lineWidth: 1.5)
                }
            }
            .background(ViewAnchor(box: line))
            .onAppear { SiteCardPanel.rows[ObjectIdentifier(browser)] = (tab.id, line, options) }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture { if !browser.editing { browser.edit(); browser.inlineEdit = true } }
            .shortcutHelp("Type an address or a search", "file.openAddress")
            .overlay { if !editing { RightClick(menu: { ColumnMenu.address(for: browser) }) } }
            // ⌘L's suggestions, hanging under the line at its width.
            .overlay(alignment: browser.prefs.sidebar && browser.prefs.sidePosition == .right ? .topTrailing : .topLeading) {
                if editing {
                    Omnibox(browser: browser, over: false, listOnly: listWidth)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { list = $0 }
                        .offset(y: height + 4)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .onChange(of: editing, initial: true) { _, on in watch(on) }
            .onDisappear { watch(false) }
        }

        /// The address at rest: the site, then the rest of it.
        @ViewBuilder
        private var said: some View {
            if let page = tab.page {
                Text(page.url.absoluteString).foregroundStyle(Palette.muted)
            } else if let url = tab.lineAddress, !tab.isBlank {
                if let rest = AtRest.of(url), rest.kind == .secure || rest.kind == .notSecure {
                    AddressWords(rest: rest, after: AddressLine.after(url))
                } else {
                    Text(url.isFileURL ? url.path(percentEncoded: false) : url.absoluteString).foregroundStyle(Palette.muted)
                }
            } else {
                Text("Search or enter an address").foregroundStyle(Palette.muted)
            }
        }

        /// The suggestions' width: the line's own, or past a sidebar's edge
        /// over the page, where an address and a title have the room.
        private var listWidth: CGFloat { max(frame.width, browser.prefs.sidebar ? 460 : 0) }

        /// While it is being typed in, a click anywhere but the line and its
        /// suggestions puts it away, as Escape does; the click goes on to
        /// whatever it was for.
        private func watch(_ on: Bool) {
            if let clicks { NSEvent.removeMonitor(clicks) }
            clicks = nil
            guard on else { return }
            clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                MainActor.assumeIsolated {
                    guard browser.editingInline, let view = event.window?.contentView else { return }
                    let at = event.locationInWindow
                    let point = CGPoint(x: at.x, y: view.bounds.height - at.y)
                    // The line, and the list under it while it is there: a
                    // click on one of its rows is that row's, whichever it is.
                    let listed = !browser.offers.isEmpty || browser.siteOffer != nil || browser.switcherNote != nil
                    guard !frame.contains(point), !(listed && list.insetBy(dx: 0, dy: -4).contains(point)) else { return }
                    browser.dismiss()
                }
                return event
            }
        }

        private func button(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(help)
            .accessibilityLabel(help)
        }
    }
}

/// A site and what comes after it, in the room there is. The part nobody else
/// can register (AtRest.name) is the last to be cut, as on a tab (AtRestLine):
/// first what comes after it gives way, then the subdomain before it, from its
/// start. Cut at the end, as one line, "login.microsoft.com.example.org" in a
/// narrow sidebar read "login.microsoft.com…".
struct AddressWords: View {
    let rest: AtRest
    let after: String

    var body: some View {
        HStack(spacing: 0) {
            if rest.kind == .notSecure {
                // In words where they fit beside the site.
                ViewThatFits(in: .horizontal) {
                    Text("Not secure  ").fixedSize()
                    Image(systemName: "lock.open").font(.system(size: 11, weight: .medium)).padding(.trailing, 5).help("Not secure")
                }
                .foregroundStyle(Palette.unsafe)
                .layoutPriority(2)
            }
            if !rest.lead.isEmpty {
                Text(rest.lead).foregroundStyle(Palette.ink).truncationMode(.head).layoutPriority(1)
            }
            Text(rest.name + rest.tail).foregroundStyle(Palette.ink).truncationMode(.head).layoutPriority(3)
            if !after.isEmpty {
                Text(after).foregroundStyle(Palette.muted).truncationMode(.tail)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rest.text + after)
    }
}

/// The AppKit view under a SwiftUI one, for a window to hang beside it.
struct ViewAnchor: NSViewRepresentable {
    final class Box { weak var view: NSView? }
    let box: Box

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        box.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { box.view = view }
}
