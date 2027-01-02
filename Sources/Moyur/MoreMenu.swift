import AppKit
import SwiftUI

// The ⋮ menu: everything the window can do that hasn't a button of its own,
// in one place and in the same place in either layout. Made when it is
// opened, as an AppKit menu, so each line can show its key without the key
// being given to it a second time.

@MainActor
enum MoreMenu {
    /// `ask`: Ask Moyur first, its button having no room (SideFoot.tight).
    /// `downloads`: Downloads too, where even that leaves no room; always
    /// with its button turned off in Settings.
    static func make(for browser: Browser, ask: Bool = false, downloads: Bool = false) -> NSMenu {
        let store = DockStore.shared
        let menu = Builder()

        if ask, AskDoor.shows(browser.prefs), !browser.isPrivate {
            menu.add("Ask Moyur", key: "view.chat") { [weak browser] in browser?.toggleChat() }
            menu.line()
        }
        menu.add("New Tab", key: "file.newTab") { [weak browser] in browser?.launch() }
        menu.add("New Window", key: "file.newWindow") { Browsers.newWindow() }
        menu.add(PrivateDoor.title, key: "file.newPrivateWindow") { Browsers.newPrivateWindow() }
        menu.line()

        if !browser.isPrivate {
            menu.add(L.t("tool.history"), key: "history.show") { [weak browser] in browser?.recalling = true }
        }
        if downloads || !FetchDoor.shows(browser.fetches, browser.prefs, hanging: browser.downloadsHanging) {
            menu.add(L.t("dock.downloads"), key: "history.downloads") { [weak browser] in browser?.showDownloads() }
        }
        menu.sub(L.t("dock.bookmarks")) { sub in
            let web = browser.active?.isWeb ?? false
            sub.add(browser.pageKept ? "Edit Bookmark…" : "Bookmark This Page…", key: "bookmarks.add", enabled: web) { [weak browser] in
                browser?.bookmarkCurrent()
            }
            sub.add("Show Bookmarks Bar", key: "bookmarks.bar", ticked: browser.prefs.bookmarksBar) { [weak browser] in
                guard let browser else { return }
                withAnimation(Motion.glide) { browser.prefs.bookmarksBar.toggle() }
            }
            sub.add("All Bookmarks…", key: "bookmarks.show") { [weak browser] in browser?.bookmarking = true }
            let roots = browser.bookmarks.roots
            if !roots.isEmpty {
                sub.line()
                BookmarkMenu.shared.add(Array(roots.prefix(40)), to: sub.menu)
            }
        }
        menu.add("Passwords", key: "app.passwords") { [weak browser] in browser?.managing = true }
        if #available(macOS 15.4, *) {
            menu.add("Extensions") { [weak browser] in browser?.showSettings(.init(.extensions)) }
        }

        menu.line()
        if !browser.isPopup {
            let left = TodoStore.shared.access == .granted ? TodoStore.shared.left : 0
            menu.add(left > 0 ? "\(L.t("tool.todo")) (\(L.t("todo.left", "\(left)")))" : L.t("tool.todo"),
                     key: "view.todo", ticked: browser.deskShown(.todo)) { [weak browser] in browser?.toggleDesk(.todo) }
            menu.add(L.t("tool.notes"), key: "view.notes", ticked: browser.deskShown(.notes)) { [weak browser] in browser?.toggleDesk(.notes) }
        }
        menu.add(store.focusEnds == nil ? "\(L.t("tool.focus")) (\(L.t("focus.length", "\(store.focusLength)")))" : "Stop Focus") { store.toggleFocus() }
        menu.sub(L.t("tool.theme")) { sub in
            let themes = ThemeStore.shared
            for group in themes.groups {
                sub.heading(group)
                for theme in themes.themes where theme.group == group {
                    sub.add(theme.name, ticked: themes.chosenID == theme.id) { themes.select(theme.id) }
                }
            }
            sub.line()
            sub.add("See Them All…") { ThemeGallery.open() }
        }
        if VPN.shared.profile != nil {
            menu.add(L.t(VPN.shared.on ? "vpn.turnOffVPN" : "vpn.turnOnVPN")) { VPN.shared.toggle() }
        }

        if let tab = browser.active, tab.isWeb, !browser.isSmall {
            menu.line()
            menu.add("Find on Page…", key: "edit.find") { [weak browser] in browser?.openFind() }
            menu.add(L.t("tool.reader"), key: "view.reader") { [weak browser] in browser?.toggleReader() }
            menu.add("Print…", key: "file.print") { [weak browser] in browser?.printPage() }
            menu.sub("This Page") { sub in
                // The address in its line has a button for these.
                if !browser.addressInSight {
                    sub.add("Site Settings…") { [weak browser, weak tab] in if let browser, let tab { browser.showSiteInformation(tab) } }
                }
                sub.add("Save Page As…", key: "file.savePage") { [weak browser] in browser?.savePage() }
                sub.add("Share…", key: "file.share") { [weak browser] in browser?.share() }
                sub.add(L.t(MoyurSpeech.shared.reading != nil ? "readAloud.stop" : "tool.readAloud")) { [weak browser] in
                    if let browser { MoyurSpeech.shared.toggle(browser) }
                }
                if tab.showsPDF { sub.add("Mark Up PDF…", key: "file.markUpPDF") { [weak browser] in if let browser { PDFMarkup.open(tab, in: browser) } } }
                sub.line()
                if browser.prefs.capturesPages {
                    sub.add("Capture…", key: "view.capture") { [weak browser] in browser?.toggleSnap() }
                    sub.add("Capture Whole Page", key: "view.captureWhole") { [weak browser] in browser?.captureWholePage() }
                }
                sub.add(PageRecorder.shared.recording ? "Stop Recording" : "Record Page", key: "view.record") { [weak browser] in if let browser { PageRecorder.shared.toggle(in: browser) } }
                sub.line()
                sub.add("Page Check", key: "dev.check") { [weak browser] in browser?.togglePageCheck() }
                sub.add("Device Preview", key: "view.devices") { [weak browser] in if let browser { DevicePreview.shared.show(from: browser) } }
                if !tab.shy { sub.add("Add to Dock…", key: "file.addToDock") { [weak browser] in if let browser { WebApps.add(tab, in: browser) } } }
            }
        }

        menu.line()
        menu.add(L.t("tool.shortcuts"), key: "view.shortcuts") { [weak browser] in if let browser { MoyurShortcuts.toggle(browser) } }
        menu.add("\(L.t("tool.settings"))…", key: "app.settings") { [weak browser] in browser?.tuning = true }
        return menu.menu
    }

    /// Puts lines in a menu.
    @MainActor
    final class Builder {
        let menu = NSMenu()
        init() { menu.autoenablesItems = false }

        func add(_ title: String, key id: String? = nil, ticked: Bool = false, enabled: Bool = true, _ run: @escaping () -> Void) {
            let item = NSMenuItem(title: title, action: #selector(Do.go), keyEquivalent: "")
            let does = Do(run)
            item.target = does
            // The target is weak: the item keeps it.
            item.representedObject = does
            item.state = ticked ? .on : .off
            item.isEnabled = enabled
            // One letter or sign: what an AppKit menu can write as it is.
            if let id, let combo = ShortcutStore.shared.key(for: id), combo.key.count == 1 {
                item.keyEquivalent = combo.key
                item.keyEquivalentModifierMask = combo.flags
            }
            menu.addItem(item)
        }

        func line() {
            guard let last = menu.items.last, !last.isSeparatorItem else { return }
            menu.addItem(.separator())
        }

        func heading(_ title: String) { menu.addItem(.sectionHeader(title: title)) }

        func sub(_ title: String, _ fill: (Builder) -> Void) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let inner = Builder()
            fill(inner)
            item.submenu = inner.menu
            menu.addItem(item)
        }
    }

    private final class Do: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func go() { run() }
    }
}

/// The ⋮ button.
struct MoreDoor: View {
    @ObservedObject var browser: Browser
    var ask = false
    var downloads = false
    /// It comes up over the button, at the sidebar's foot.
    var up = false
    @State private var spot = ViewAnchor.Box()
    @State private var open = false

    static let title = "More"

    var body: some View {
        Door(icon: "ellipsis", on: open, help: Self.title, held: { MoreMenu.make(for: browser, ask: ask, downloads: downloads) }, turned: true) {
            guard let view = spot.view else { return }
            open = true
            let menu = MoreMenu.make(for: browser, ask: ask, downloads: downloads)
            // From its top left corner: under the button in a row at the
            // top, standing on it at the sidebar's foot.
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: up ? view.bounds.height + 4 + menu.size.height : -4), in: view)
            open = false
        }
        .background(ViewAnchor(box: spot))
    }
}
