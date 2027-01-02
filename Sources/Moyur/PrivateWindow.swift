import AppKit
import LocalAuthentication
import SwiftUI
import WebKit

// The private window: File › New Private Window, ⇧⌘N, and the button beside
// the tabs. Everything in it is one store that lives in memory and goes with
// the window, and what could leave a trace or tell a site who you are is off
// from the start:
//
// - No history, session, Recently Closed, downloads list, saved form
//   details or iCloud: its tabs are private ones (Tab.shy), and the window
//   itself is written down nowhere (Browser.isPopup).
// - No extensions, not even one let into private tabs: its pages are made
//   without WebKit's extension controller (Web.configuration), and the
//   extensions are never told of the window (Browsers.register).
// - No cookies at all, until you allow them for a site. WebKit's own cookie
//   policy, which stops the Cookie and Set-Cookie headers and
//   document.cookie alike. With a site allowed, the policy has to open for
//   the whole store: then a content rule keeps cookies off every other
//   site's pages, and what a script there still sets is taken out at once.
//   Cookies from another site than the page's are WebKit's to stop, on in
//   every store.
// - Ads and trackers blocked whatever is set for the site, click tags off
//   links, and Global Privacy Control (Privacy.swift).
// - WebKit's fingerprinting protection, as Safari's Private Browsing has it:
//   a canvas reads back with noise, a new one for each window, and the
//   screen is the size of the page.
// - Calls (WebRTC) off, as they can give away the Mac's network address.
// - A page with no HTTPS is asked about first.
// - Searches go to DuckDuckGo, and nothing is looked up as you type.
// - No Moyur AI, agents, spaces, pins or side panel.
// - After five minutes out of the window, or once the Mac sleeps or locks,
//   it is covered until Touch ID or the Mac's password.
//
// Each was seen to work in the window's own pages by
// `python3 Tests/private_window.py`; nothing is promised on the start page
// that isn't tested there.

@MainActor
final class PrivateWindow: ObservableObject {
    /// In memory, and only as long as the window's pages are.
    let store: WKWebsiteDataStore = .nonPersistent()
    /// The sites (registrable names) allowed cookies.
    @Published private(set) var allowed: Set<String> = []
    /// Hosts you said may load without HTTPS.
    private(set) var plain: Set<String> = []
    @Published private(set) var locked = false
    @Published var explaining = false

    static var engine: Engine { Advanced.shared.privateEngine }
    static let symbol = "eyeglasses"

    private weak var window: NSWindow?
    private let controllers = NSHashTable<WKUserContentController>.weakObjects()
    private var rule: WKContentRuleList?
    private var turn = 0
    private var jar: Jar?
    private var watching: [(NotificationCenter, NSObjectProtocol)] = []
    private var away: Timer?
    private var asking = false

    init() {
        PrivateWindow.open.add(self)
        store.httpCookieStore.setCookiePolicy(.disallow) {}
        BrowserProxy.shared.attach(store)
        let jar = Jar { [weak self] in self?.sweep() }
        store.httpCookieStore.add(jar)
        self.jar = jar
    }

    // MARK: - whose store

    private static let open = NSHashTable<PrivateWindow>.weakObjects()

    /// The private window whose pages use `store`: how a page made anywhere
    /// (a link's tab, half of a split, a page's own pop-up) is known to be
    /// one of its own.
    static func holding(_ store: WKWebsiteDataStore) -> PrivateWindow? {
        guard !store.isPersistent else { return nil }
        return open.allObjects.first { $0.store === store }
    }

    // MARK: - each page

    /// As a page's view is made.
    func protect(_ controller: WKUserContentController) {
        controllers.add(controller)
        if let rule { controller.add(rule) }
    }

    /// Before each page, from Browser's policy decision.
    func prepare(_ preferences: WKWebpagePreferences, for url: URL, in tab: Tab?) {
        Self.scramble(preferences)
        guard #available(macOS 15.2, *) else { return }
        switch url.scheme?.lowercased() {
        case "http" where asks(url):
            preferences.preferredHTTPSNavigationPolicy = .errorOnFailure
            tab?.plainAsked = url
        case "https":
            // The address WebKit made of one without: a site that answers it
            // by sending you back to http is still asked about. Settings'
            // own way of trying HTTPS first would have gone there unasked.
            let host = url.host()?.lowercased() ?? ""
            preferences.preferredHTTPSNavigationPolicy = plain.contains(host) || HTTPSFirst.local(url) ? .keepAsRequested : .errorOnFailure
            if tab?.plainAsked?.host()?.lowercased() != host { tab?.plainAsked = nil }
        default:
            preferences.preferredHTTPSNavigationPolicy = .keepAsRequested
        }
    }

    /// Whether `url` is one to ask about: without HTTPS, not on this Mac or
    /// its own network, and not said yes to.
    private func asks(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "http" else { return false }
        return !plain.contains(url.host()?.lowercased() ?? "") && (Self.asksLocal || !HTTPSFirst.local(url))
    }

    /// The last word, as a page answers: one without HTTPS that wasn't said
    /// yes to is never shown, however it was come by.
    func lets(_ url: URL?, in tab: Tab?) -> Bool {
        guard let url, asks(url) else { return true }
        tab?.plainAsked = url
        tab?.failed(at: url)
        tab?.failure = Self.notSecure
        return false
    }

    /// At a port of its own, HTTPS would knock at the same door: WebKit
    /// shows an empty page there, with no word of why.
    func asksAtOnce(_ url: URL) -> Bool { asks(url) && ![nil, 80].contains(url.port) }

    /// A test's local pages asked about too, as a site is.
    static var asksLocal = false

    /// WebKit's protection from being told apart by a canvas, the screen and
    /// the like. A page's own preference, under a name outside the public
    /// framework, so it is asked first.
    private static let scrambles: UInt = 1 << 6
    static let scrambler = NSSelectorFromString("_setNetworkConnectionIntegrityPolicy:")
    static var canScramble: Bool { WKWebpagePreferences.instancesRespond(to: scrambler) }

    private static func scramble(_ preferences: WKWebpagePreferences) {
        guard preferences.responds(to: scrambler) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, UInt) -> Void
        unsafeBitCast(preferences.method(for: scrambler), to: Setter.self)(preferences, scrambler, scrambles)
    }

    /// Calls off in every frame, the VPN's way.
    static let scripts = [WKUserScript(
        source: VPN.calls.replacingOccurrences(of: "Calls are off while the VPN is on", with: "Calls are off in a private window"),
        injectionTime: .atDocumentStart, forMainFrameOnly: false
    )]

    // MARK: - a page without HTTPS

    /// What a tab's `failure` says for one (see Trouble).
    static let notSecure = "This site doesn’t have a secure connection\nAnyone on the same network could see what you do there, or change it."

    /// A load that failed: whether it was one asked over HTTPS that the site
    /// doesn't have.
    static func refused(_ error: NSError, in tab: Tab) -> Bool {
        let failing = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        if error.domain == "WebKitErrorDomain", error.code == 304 {
            // Sent from a page with HTTPS to one without: that one is asked about.
            if tab.plainAsked == nil, var parts = failing.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
                parts.scheme = "http"
                tab.plainAsked = parts.url
            }
            return tab.plainAsked != nil
        }
        guard let asked = tab.plainAsked, let host = asked.host()?.lowercased() else { return false }
        guard error.domain == NSURLErrorDomain, failing?.host()?.lowercased() == host else { return false }
        return [NSURLErrorCannotConnectToHost, NSURLErrorSecureConnectionFailed, NSURLErrorTimedOut,
                NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
                NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid,
                NSURLErrorNetworkConnectionLost, NSURLErrorAppTransportSecurityRequiresSecureConnection].contains(error.code)
    }

    func openAnyway(_ tab: Tab) {
        guard let url = tab.plainAsked, let host = url.host()?.lowercased() else { return }
        plain.insert(host)
        tab.plainAsked = nil
        tab.failure = nil
        tab.go(to: url)
    }

    // MARK: - cookies

    static func site(of url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        return Shield.site(of: host)
    }

    /// Cookies let through for `site`, or stopped again. `then` once every
    /// page has the new rule: the page is loaded again after it.
    func allow(_ site: String, _ on: Bool, then: @escaping () -> Void = {}) {
        if on { allowed.insert(site) } else { allowed.remove(site) }
        turn += 1
        let now = turn, sites = allowed.sorted()
        let cookies = store.httpCookieStore
        guard !sites.isEmpty else {
            cookies.setCookiePolicy(.disallow) { [weak self] in
                guard let self else { return }
                self.put(nil)
                self.sweep()
                then()
            }
            return
        }
        // The rule first, the policy after: never a moment with every site let in.
        let tops = sites.map { "^https?://([^/:]*\\.)?" + $0.replacingOccurrences(of: ".", with: "\\.") + "[:/]" }
        let rules: [[String: Any]] = [["trigger": ["url-filter": ".*", "unless-top-url": tops], "action": ["type": "block-cookies"]]]
        guard let data = try? JSONSerialization.data(withJSONObject: rules), let text = String(data: data, encoding: .utf8),
              let lists = PrivateWindow.lists else { return }
        // Its name says nothing about the sites, and it is taken off the
        // disk as soon as WebKit has it.
        let name = "private-\(UUID().uuidString)"
        lists.compileContentRuleList(forIdentifier: name, encodedContentRuleList: text) { [weak self] list, _ in
            lists.removeContentRuleList(forIdentifier: name) { _ in }
            guard let self, now == self.turn, let list else { return }
            self.put(list)
            cookies.setCookiePolicy(.allow) { [weak self] in
                self?.sweep()
                then()
            }
        }
    }

    /// Kept in a folder of the Mac's temporary ones, never among Moyur's own.
    private static let lists = WKContentRuleListStore(
        url: FileManager.default.temporaryDirectory.appendingPathComponent("rules-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
    )

    private func put(_ list: WKContentRuleList?) {
        for controller in controllers.allObjects {
            if let rule { controller.remove(rule) }
            if let list { controller.add(list) }
        }
        rule = list
    }

    /// Any cookie of a site that isn't allowed, out.
    private func sweep() {
        let cookies = store.httpCookieStore
        cookies.getAllCookies { [weak self] kept in
            guard let self else { return }
            for cookie in kept {
                let host = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
                if !self.allowed.contains(Shield.site(of: host)) { cookies.delete(cookie) }
            }
        }
    }

    private final class Jar: NSObject, WKHTTPCookieStoreObserver {
        let changed: @MainActor () -> Void
        init(_ changed: @escaping @MainActor () -> Void) { self.changed = changed }
        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) { changed() }
    }

    // MARK: - the lock

    /// How long out of the window before it covers itself.
    static var patience: TimeInterval {
        let set = Store.testing ? Store.settings.double(forKey: "private.lock.after") : 0
        // Settings › Advanced; 0 there is only with the Mac.
        let minutes = Advanced.shared.lockMinutes
        return set > 0 ? set : minutes > 0 ? TimeInterval(minutes) * 60 : .infinity
    }

    /// A Mac with no password can't ask for one: covering the window there
    /// would close it for good.
    static var locks: Bool { Store.driven || AppLock.possible }

    func watch(_ window: NSWindow) {
        guard self.window !== window else { return }
        self.window = window
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ object: Any?, _ run: @escaping @MainActor () -> Void) {
            watching.append((center, center.addObserver(forName: name, object: object, queue: .main) { _ in MainActor.assumeIsolated { run() } }))
        }
        on(.default, NSWindow.didResignKeyNotification, window) { [weak self] in self?.left() }
        on(.default, NSWindow.didBecomeKeyNotification, window) { [weak self] in self?.cameBack() }
        let desk = NSWorkspace.shared.notificationCenter
        on(desk, NSWorkspace.screensDidSleepNotification, nil) { [weak self] in self?.lock() }
        on(desk, NSWorkspace.sessionDidResignActiveNotification, nil) { [weak self] in self?.lock() }
        on(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked"), nil) { [weak self] in self?.lock() }
    }

    func left() {
        guard !locked, !asking else { return }
        away?.invalidate()
        guard Self.patience < .infinity else { return }
        let timer = Timer(timeInterval: Self.patience, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.lock() }
        }
        RunLoop.main.add(timer, forMode: .common)
        away = timer
    }

    private func cameBack() {
        away?.invalidate()
        away = nil
        if locked { unlock() }
    }

    func lock() {
        away?.invalidate()
        away = nil
        guard !locked, Self.locks else { return }
        explaining = false
        // The keys go to nothing: not to the page under the cover.
        window?.makeFirstResponder(nil)
        locked = true
    }

    func unlock() {
        guard locked, !asking, !Store.driven else { return }
        asking = true
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "show your private window") { ok, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    self?.asking = false
                    if ok { self?.locked = false }
                }
            }
        }
    }

    /// A test's yes, where Touch ID would be asked.
    func unlockForTest() { if Store.testing { locked = false } }

    // MARK: - the end

    /// The window is closing. The store goes with its last page; emptied
    /// here too, in case something holds a page a moment longer.
    func forget() {
        away?.invalidate()
        away = nil
        for (center, token) in watching { center.removeObserver(token) }
        watching = []
        if let jar { store.httpCookieStore.remove(jar) }
        jar = nil
        allowed = []
        plain = []
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
    }
}

extension Browser {
    var isPrivate: Bool { secret != nil }

    /// A new tab's page: the private window's own store, or the space's.
    func freshTab(space: UUID? = nil) -> Tab {
        if let secret { return Tab(shy: true, configuration: Web.configuration(shy: true, store: secret.store)) }
        return Tab(configuration: Web.configuration(space: space ?? spaceID))
    }

    func freshShyTab() -> Tab {
        secret == nil ? Tab(shy: true) : freshTab()
    }

    /// Cookies for the site in front, on or off, and the page loaded again.
    func allowPrivateCookies(_ on: Bool) {
        guard let secret, let tab = active, let site = PrivateWindow.site(of: tab.pageAddress) else { return }
        secret.allow(site, on) { [weak tab] in tab?.reload() }
    }
}

extension Browsers {
    /// ⇧⌘N. A private window of its own, whatever is in front.
    @discardableResult
    static func newPrivateWindow(opening url: URL? = nil) -> Browser {
        let near = front
        var record = WindowRecord(space: near?.spaceID ?? Space.firstID)
        if near?.isSmall == false, near?.folded == true { record.folded = true }
        let browser = Browser(record: record, secret: PrivateWindow())
        open(browser, frame: nil)
        if let url, let tab = browser.active { tab.go(to: url) }
        return browser
    }
}

// MARK: - what the window looks like

/// The private window's own shades: a violet dark, whatever the theme, so it
/// is never mistaken for another window.
enum PrivateLook {
    static let lilac = Color(red: 0xc9 / 255, green: 0xc2 / 255, blue: 1)
    static let deep = Color(red: 0x1b / 255, green: 0x16 / 255, blue: 0x38 / 255)
    static let tile = lilac.opacity(0.12)
    /// Its page and the ground round it: the same in every theme, so the
    /// window is told from the others at a glance.
    static let page = NSColor(srgbRed: 0x1c / 255, green: 0x1c / 255, blue: 0x24 / 255, alpha: 1)
    static let frame = NSColor(srgbRed: 0x10 / 255, green: 0x10 / 255, blue: 0x16 / 255, alpha: 1)
}

extension Browser {
    /// The empty page's colour, and the window's round it.
    var pageTone: NSColor { isPrivate ? PrivateLook.page : ThemeStore.shared.current.ground }
    var frameTone: NSColor { isPrivate ? PrivateLook.frame : Palette.NS.frame }
    var pageGround: Color { isPrivate ? Color(nsColor: PrivateLook.page) : Palette.ground }
    var frameGround: Color { isPrivate ? Color(nsColor: PrivateLook.frame) : Palette.frame }
}

extension Tab {
    /// What its empty page is, in the window it is in. The theme's own colour
    /// rather than the shared one: SwiftUI keeps what a colour once drew, and
    /// the shared one is the same colour to it whatever the theme.
    var emptyTone: NSColor { shy && PrivateWindow.holding(store) != nil ? PrivateLook.page : ThemeStore.shared.current.ground }
}

/// Its line, as the File menu, the ⋮ menu and the sidebar's menu name it.
enum PrivateDoor {
    static let title = "New Private Window"
}

/// "Private", always in sight in the window's own row: what is off, and
/// cookies for the site in front, one press away.
struct PrivatePill: View {
    @ObservedObject var browser: Browser
    @ObservedObject var secret: PrivateWindow
    var edge: Edge = .bottom
    /// The column's own width, or the icon alone.
    var wide = false
    var icon = false
    @State private var hovering = false

    var body: some View {
        Button { secret.explaining.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: PrivateWindow.symbol).font(.system(size: 11, weight: .semibold))
                if !icon { Text("Private").font(.system(size: 12, weight: .semibold)).fixedSize() }
                if wide { Spacer(minLength: 0) }
                if cookies {
                    Circle().fill(PrivateLook.deep).frame(width: 5, height: 5)
                }
            }
            .foregroundStyle(PrivateLook.deep)
            .padding(.horizontal, icon ? 0 : 10)
            .frame(width: icon ? Metrics.door : nil, height: wide ? 36 : Metrics.door)
            .frame(maxWidth: wide ? .infinity : nil)
            .background(PrivateLook.lilac.opacity(hovering ? 1 : 0.92),
                        in: RoundedRectangle(cornerRadius: wide ? 10 : 13, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Private window: what is off, and cookies for this site")
        .accessibilityLabel("Private")
        .accessibilityValue(cookies ? "Cookies allowed on this site" : "Cookies blocked")
        .popover(isPresented: $secret.explaining, arrowEdge: edge) {
            PrivateCard(browser: browser, secret: secret)
        }
    }

    private var cookies: Bool {
        PrivateWindow.site(of: browser.active?.pageAddress).map(secret.allowed.contains) ?? false
    }
}

/// The pill's card.
struct PrivateCard: View {
    @ObservedObject var browser: Browser
    @ObservedObject var secret: PrivateWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("This window keeps nothing").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                Text("Extensions, history, AI, agents, iCloud and calls are off here. Everything goes when you close it.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let site = PrivateWindow.site(of: browser.active?.pageAddress) {
                let on = secret.allowed.contains(site)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cookies on \(site)").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                            .lineLimit(1).truncationMode(.middle)
                        Text(on ? "Allowed until you close this window" : "Blocked. Allow them to sign in.")
                            .font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                    Toggle("Cookies on \(site)", isOn: Binding(get: { on }, set: { browser.allowPrivateCookies($0) }))
                        .toggleStyle(.switch).controlSize(.small).labelsHidden()
                        .tint(PrivateLook.lilac)
                }
            }
            HStack(spacing: 8) {
                if PrivateWindow.locks { Pill("Lock Now") { secret.lock() } }
                Pill("Close and Forget") {
                    secret.explaining = false
                    browser.window?.performClose(nil)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(width: 320)
        .background(Palette.ground)
        .environment(\.colorScheme, .dark)
    }
}

/// A new tab in the private window: the field, and what is off.
struct PrivateHome: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var typing: FieldState

    init(browser: Browser) {
        self.browser = browser
        typing = browser.typing
    }

    static let title = "This window keeps nothing"
    static let points: [(String, String)] = [
        ("Extensions off", "Every one, even those you let into private tabs before."),
        ("No history", "No pages, searches, downloads list or closed tabs."),
        ("Cookies blocked", "Allow one site when you need to sign in. Whatever it keeps goes when the window closes."),
        ("Trackers blocked", "Ads, hidden pixels and the tags added to links."),
        ("Harder to recognise", "Sites see less of your Mac, and calls can’t reveal your network address."),
        ("Secure pages only", "Moyur asks before opening a page without HTTPS."),
        ("No AI, agents or iCloud", "None of them can see this window."),
        ("Locks itself", "Touch ID once you’ve left it a while, or the Mac has slept."),
    ]
    static let limits = "Your internet provider, your workplace and the sites you sign in to can still see what you do there."

    /// Where the field stands, in a page this tall (Omnibox).
    static func top(in height: CGFloat) -> CGFloat { max(76, min(170, height * 0.17)) }

    var body: some View {
        GeometryReader { page in
            let top = Self.top(in: page.size.height)
            ZStack(alignment: .top) {
                Color(nsColor: PrivateLook.page)
                if browser.active?.isBlank == true {
                    Text(Self.title)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 20)
                        .frame(height: 34)
                        .padding(.top, top - 22 - 34)
                        .accessibilityAddTraits(.isHeader)
                    if typing.typed.isEmpty {
                        let columns = page.size.width >= 760 ? 2 : 1
                        let room = page.size.height - top - Omnibox.fieldHeight - 32 - 16
                        ViewThatFits(in: .vertical) {
                            list(columns, told: true)
                            list(2, told: false)
                            Color.clear.frame(height: 0)
                        }
                        .frame(width: min(880, page.size.width - 48))
                        .frame(maxHeight: max(0, room), alignment: .top)
                        .padding(.top, top + Omnibox.fieldHeight + 32)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .allowsHitTesting(false)
    }

    private func list(_ columns: Int, told: Bool) -> some View {
        VStack(spacing: told ? 28 : 18) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 48, alignment: .topLeading), count: columns),
                      alignment: .leading, spacing: told ? 20 : 10) {
                ForEach(Self.points, id: \.0) { point in
                    HStack(alignment: told ? .top : .center, spacing: 12) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(PrivateLook.lilac)
                            .frame(width: 28, height: 28)
                            .background(PrivateLook.tile, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(point.0).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                            if told {
                                Text(point.1).font(.system(size: 13)).foregroundStyle(Palette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Text(Self.limits)
                .font(.system(size: 12)).foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Over the whole window while it is locked: nothing of it in sight, its
/// tabs' names included.
struct PrivateCover: View {
    @ObservedObject var secret: PrivateWindow

    var body: some View {
        if secret.locked {
            VStack(spacing: 14) {
                Image(systemName: "lock.fill").font(.system(size: 28, weight: .light)).foregroundStyle(PrivateLook.lilac)
                Text("This private window is locked").font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.ink)
                Pill("Unlock", filled: true, ground: Color(nsColor: PrivateLook.page)) { secret.unlock() }
                    .keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: PrivateLook.page))
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .accessibilityElement(children: .contain)
            .accessibilityLabel("This private window is locked")
        }
    }
}
