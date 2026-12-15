import AppKit
import Combine
import SwiftUI
import WebKit

// Device Preview (Moyur 1.4, in the window from 1.5): the page in a tab,
// shown on up to four devices at once — phones, tablets, displays, or
// devices of your own — side by side in a pane beside the page, in the
// same window. Nothing opens a window of its own, so a window in full
// screen stays where it is. A device can still be popped out to a window
// of its own, which stays with the browser's window (in its full screen
// too), and put back.
//
// Develop › Device Preview (⌥⌘P) shows and hides the pane; the devices it
// had come back with it. The pane follows the tab in front of its window.
//
// Three ways to follow the tab (the pane's Mode):
//   - Mirror everything: pages, scrolling, clicks and typing in the tab
//     happen on every device. Password fields are never copied.
//   - Follow the page: pages, reloads and scrolling; clicks and typing stay
//     on the device they were made on.
//   - Independent: each device is browsed on its own once it opens.
//
// Each device is a page of its own sharing the tab's cookies, so a site
// signed in in the tab is signed in on the devices. It tells the site what
// the device would (its user agent, pixel ratio and touch), but it is
// WebKit drawing it: a Pixel or Galaxy shows Chrome's sizes, not Chrome's
// rendering. Every device has the Web Inspector: its own button, ⌥⌘I, ⌥⌘J
// and ⌥⌘C while it has the keyboard, and Inspect Element in its
// right-click menu. It docks along the bottom of the pane (see DeviceDock),
// unless you pull it out into a window of its own.

@MainActor
final class DevicePreview: ObservableObject {
    static let shared = DevicePreview()
    nonisolated static let limit = 4
    static let modeKey = "devices.mode"
    /// The devices the pane had when it was last put away, to bring back.
    static let lastKey = "devices.last"
    /// The pane's width, as it was last left.
    static let widthKey = "devices.width"
    /// What the pane opens with the first time.
    static let firstDevice = "iphone-16"
    static let widths: ClosedRange<CGFloat> = 300...1600
    /// As wide as the pane must be for WebKit to dock an inspector in it.
    static let dockable: CGFloat = 520

    enum Mode: String, CaseIterable, Identifiable {
        case mirror, follow, own
        var id: String { rawValue }

        var title: String {
            switch self {
            case .mirror: return "Mirror"
            case .follow: return "Follow"
            case .own: return "Independent"
            }
        }

        var detail: String {
            switch self {
            case .mirror: return "Pages, scrolling, clicks and typing in the tab happen on every device."
            case .follow: return "Pages and scrolling follow the tab. Clicks and typing stay on each device."
            case .own: return "Each device is browsed on its own."
            }
        }
    }

    @Published var mode: Mode {
        didSet {
            Store.settings.set(mode.rawValue, forKey: Self.modeKey)
            lastScroll = nil
            run()
        }
    }

    @Published private(set) var stages: [DeviceStage] = []
    @Published private(set) var sourceTitle = ""
    /// The window whose pane is up; nil while it is put away.
    @Published private(set) var hostID: ObjectIdentifier?
    private(set) weak var host: Browser?
    /// The list of devices to add, over the pane.
    @Published var picking = false
    @Published var width: CGFloat {
        didSet {
            Store.settings.set(Double(width), forKey: Self.widthKey)
            // The window lays the page out beside the pane at this width.
            host?.objectWillChange.send()
        }
    }
    private weak var source: Tab?
    private var timer: Timer?
    private var lastURL: URL?
    private var lastScroll: CGPoint?
    private var polling = false

    init() {
        mode = Store.settings.string(forKey: Self.modeKey).flatMap(Mode.init(rawValue:)) ?? .follow
        let kept = Store.settings.double(forKey: Self.widthKey)
        width = kept > 0 ? CGFloat(kept) : 520
    }

    var sourceTab: Tab? { source }
    /// Whether the pane is up in this window.
    func shown(in browser: Browser) -> Bool { hostID == ObjectIdentifier(browser) && host != nil }
    /// Whether the list of devices to add is up, and how often the pane was
    /// asked for (for the bench).
    var listShown: Bool { picking }
    private(set) var listAsked = 0
    /// A test run's stand-in for the device that has the keyboard: a
    /// hidden run has no key window to go by.
    weak var benchKey: DeviceStage?

    /// Pages of devices closed, held weakly, for the bench to see they
    /// went quiet (and went).
    static let closedPages = NSHashTable<WKWebView>.weakObjects()

    /// The devices in the pane, not out in windows of their own.
    var inPane: [DeviceStage] { stages.filter { !$0.poppedOut } }

    // MARK: - the pane

    /// Develop › Device Preview (⌥⌘P): the pane, or put away if it is up
    /// here. Shown in another window, it moves to this one.
    func show(from browser: Browser) {
        UsageReports.note("devicePreview")
        listAsked += 1
        if shown(in: browser) { hide(); return }
        if let old = host, old !== browser { hide() }
        host = browser
        hostID = ObjectIdentifier(browser)
        withAnimation(Motion.reduced ? nil : Motion.glide) { browser.devicesShown = true }
        if let tab = browser.active, tab.isWeb { follow(tab) }
        if stages.isEmpty {
            let ids = Store.settings.stringArray(forKey: Self.lastKey) ?? [Self.firstDevice]
            let all = DeviceSpec.presets + CustomDevices.shared.all
            for id in ids.prefix(Self.limit) {
                if let spec = all.first(where: { $0.id == id }) { open(spec) }
            }
            if stages.isEmpty, let spec = all.first(where: { $0.id == Self.firstDevice }) { open(spec) }
        }
    }

    /// The pane put away: its devices close, every sound with them, and
    /// come back next time.
    func hide() {
        if !stages.isEmpty { Store.settings.set(stages.map(\.spec.id), forKey: Self.lastKey) }
        picking = false
        for stage in stages { stage.end() }
        stages.removeAll()
        if let host { withAnimation(Motion.reduced ? nil : Motion.glide) { host.devicesShown = false } }
        host = nil
        hostID = nil
        run()
    }

    /// The tab the devices show.
    func follow(_ tab: Tab) {
        source = tab
        sourceTitle = Self.title(of: tab)
        lastURL = nil
        lastScroll = nil
        if let url = tab.web.url ?? tab.address {
            for stage in stages { stage.load(url) }
            lastURL = url
        }
        run()
    }

    /// Another tab in front of the pane's window: the devices show it,
    /// unless each is browsed on its own.
    func frontChanged(in browser: Browser) {
        guard shown(in: browser), mode != .own, let tab = browser.active, tab.isWeb, tab !== source else { return }
        follow(tab)
    }

    /// The pane's window closing: its devices with it.
    func windowClosing(_ browser: Browser) {
        if host === browser { hide() }
    }

    /// The tab's name, its page's title, or its site.
    private static func title(of tab: Tab) -> String {
        if !tab.title.isEmpty { return tab.title }
        if let title = tab.built?.title, !title.isEmpty { return title }
        return tab.address?.host ?? "This tab"
    }

    func useTabInFront() {
        if let tab = (host ?? Browsers.front)?.active, tab.isWeb { follow(tab) }
    }

    // MARK: - devices

    func isOpen(_ spec: DeviceSpec) -> Bool { stages.contains { $0.spec.id == spec.id } }

    var full: Bool { stages.count >= Self.limit }

    /// A click in the list: the device joins the pane, or goes if it is in.
    func toggle(_ spec: DeviceSpec) {
        if let stage = stages.first(where: { $0.spec.id == spec.id }) {
            stage.close()
            return
        }
        guard !full else { NSSound.beep(); return }
        if host == nil, let browser = Browsers.front {
            host = browser
            hostID = ObjectIdentifier(browser)
            browser.devicesShown = true
            if source == nil, let tab = browser.active, tab.isWeb { follow(tab) }
        }
        open(spec)
    }

    private func open(_ spec: DeviceSpec) {
        let url = source?.web.url ?? source?.address
        let stage = DeviceStage(spec: spec, store: source?.web.configuration.websiteDataStore, preview: self)
        stages.append(stage)
        if let url { stage.load(url) }
        remember()
        run()
    }

    private func remember() {
        if !stages.isEmpty { Store.settings.set(stages.map(\.spec.id), forKey: Self.lastKey) }
    }

    /// A device gone (its ✕, or its window closed).
    func closed(_ stage: DeviceStage) {
        stages.removeAll { $0 === stage }
        remember()
        run()
    }

    /// Develop › Close All Devices (⇧⌥⌘P): every device, and the pane.
    func closeAll() {
        if stages.isEmpty, host == nil { NSSound.beep() }
        hide()
    }

    func reloadAll() {
        for stage in stages { stage.web.reload() }
    }

    /// The device that has the keyboard: a popped-out one whose window is
    /// in front, or one in the pane whose page (or inspector) was clicked
    /// last in the window in front.
    var keyStage: DeviceStage? {
        if Store.testing, let stand = benchKey, stages.contains(where: { $0 === stand }) { return stand }
        if let out = stages.first(where: { $0.window?.isKeyWindow == true }) { return out }
        guard let window = NSApp.keyWindow, window === host?.window,
              let responder = window.firstResponder as? NSView else { return nil }
        return inPane.first { $0.owns(responder) }
    }

    /// ⌘W on a popped-out device's window closes the device. In the pane,
    /// ⌘W stays the tab's.
    func closeKeyDevice() -> Bool {
        guard let stage = stages.first(where: { $0.window?.isKeyWindow == true }) else { return false }
        stage.close()
        return true
    }

    /// ⌘+, ⌘− and ⌘0 with a device holding the keyboard scale the device,
    /// not the tab's page: 0 is actual size.
    func scaleKeyDevice(_ how: Int) -> Bool {
        guard let stage = keyStage else { return false }
        if how == 0 { stage.scale(to: 1) } else { stage.step(bigger: how > 0) }
        return true
    }

    /// ⌘R and ⌥⌘R with a device holding the keyboard reload the device.
    func reloadKeyDevice(fromOrigin: Bool) -> Bool {
        guard let stage = keyStage else { return false }
        if fromOrigin { stage.web.reloadFromOrigin() } else { stage.web.reload() }
        return true
    }

    /// ⌥⌘I, ⌥⌘J and ⌥⌘C with a device holding the keyboard are that device's.
    func inspectKeyDevice(_ what: DeviceStage.Inspect) -> Bool {
        guard let stage = keyStage else { return false }
        stage.inspect(what)
        return true
    }

    /// One inspector docked in the pane at a time: another device's goes.
    func inspectorOpening(for stage: DeviceStage) {
        for other in inPane where other !== stage { other.closeInspector() }
    }

    // MARK: - following the tab

    private func run() {
        let wanted = !stages.isEmpty && source != nil && mode != .own
        if wanted, timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                MainActor.assumeIsolated { DevicePreview.shared.tick() }
            }
        } else if !wanted {
            timer?.invalidate()
            timer = nil
            // Nothing recorded while no one is listening.
            source?.built?.callInSearch("if (window.__moyurMirror) window.__moyurMirror.on = false;", arguments: [:])
        }
    }

    private func tick() {
        guard let tab = source, let web = tab.built, !polling else { return }
        let title = Self.title(of: tab)
        if title != sourceTitle { sourceTitle = title }
        if let url = web.url, url != lastURL {
            lastURL = url
            lastScroll = nil
            for stage in stages where stage.web.url != url { stage.load(url) }
        }
        polling = true
        web.callInSearch(Self.pollScript, arguments: ["mirror": mode == .mirror]) { [weak self] value in
            guard let self else { return }
            polling = false
            guard mode != .own, let found = value as? [String: Any] else { return }
            if let events = found["q"] as? [[String: Any]], !events.isEmpty, mode == .mirror {
                for stage in stages { stage.replay(events) }
            }
            let point = CGPoint(x: (found["x"] as? NSNumber)?.doubleValue ?? 0, y: (found["y"] as? NSNumber)?.doubleValue ?? 0)
            if let last = lastScroll, abs(last.x - point.x) < 0.0005, abs(last.y - point.y) < 0.0005 { return }
            lastScroll = point
            for stage in stages { stage.scroll(to: point) }
        }
    }

    /// Run in the tab, in Moyur's own world, ten times a second while a
    /// device follows it: where it is scrolled to, as a share of how far it
    /// can go, and — mirroring — what was clicked and typed since, by
    /// where each element is in the page. A password is never taken.
    nonisolated static let pollScript = """
    var m = window.__moyurMirror;
    if (!m) {
      m = window.__moyurMirror = { q: [], on: false };
      var path = function (el) {
        if (!(el instanceof Element)) return null;
        var parts = [];
        while (el && el.nodeType === 1 && el !== document.documentElement) {
          if (el.id) {
            try {
              if (document.querySelectorAll('#' + CSS.escape(el.id)).length === 1) { parts.unshift('#' + CSS.escape(el.id)); break; }
            } catch (e) {}
          }
          var i = 1, s = el;
          while ((s = s.previousElementSibling)) i++;
          parts.unshift(el.localName + ':nth-child(' + i + ')');
          el = el.parentElement;
        }
        if (!parts.length) return 'html';
        return (parts[0].charAt(0) === '#' ? '' : 'html > ') + parts.join(' > ');
      };
      document.addEventListener('click', function (e) {
        if (!m.on || !e.isTrusted) return;
        var p = path(e.target); if (p) m.q.push({ t: 'click', p: p });
      }, true);
      document.addEventListener('input', function (e) {
        if (!m.on || !e.isTrusted) return;
        var t = e.target;
        if (!t || !('value' in t) || t.type === 'password' || t.type === 'checkbox' || t.type === 'radio') return;
        var p = path(t); if (p) m.q.push({ t: 'input', p: p, v: String(t.value) });
      }, true);
      document.addEventListener('keydown', function (e) {
        if (!m.on || !e.isTrusted || e.key !== 'Enter') return;
        var p = path(e.target); if (p) m.q.push({ t: 'enter', p: p });
      }, true);
    }
    m.on = mirror;
    var q = m.q; m.q = [];
    var se = document.scrollingElement || document.documentElement;
    var my = Math.max(0, se.scrollHeight - window.innerHeight), mx = Math.max(0, se.scrollWidth - window.innerWidth);
    return { x: mx ? window.scrollX / mx : 0, y: my ? window.scrollY / my : 0, q: q.slice(0, 50) };
    """
}

// MARK: - one device

/// A popped-out device's window: borderless, the device its whole shape.
/// It can't take the keyboard unless it says it can.
final class DeviceWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performClose(_ sender: Any?) { close() }
}

@MainActor
final class DeviceStage: NSObject, ObservableObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    enum Inspect { case show, console, pick, source }

    let spec: DeviceSpec
    let web: WKWebView
    @Published var landscape = false { didSet { refit() } }
    @Published var dark: Bool { didSet { web.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) } }
    /// The size asked for, 1 for actual size; nil to fit the room it has.
    @Published var zoom: Double? { didSet { refit() } }
    @Published private(set) var scale: Double = 1
    @Published private(set) var canGoBack = false
    /// Out of the pane, in a window of its own.
    @Published private(set) var poppedOut = false
    /// The room the device has to fit in: its share of the pane, or the
    /// screen for a popped-out one.
    var room: CGSize = .zero { didSet { if room != oldValue { refit() } } }
    private(set) var window: DeviceWindow?
    private weak var preview: DevicePreview?
    private var watching: Set<AnyCancellable> = []
    private var inspectorTimer: Timer?
    /// The window going because the device went back into the pane.
    private var puttingBack = false
    private var ended = false

    /// Room round the device for its shadow, and the bar above it.
    static let margin: CGFloat = 22
    static let bar: CGFloat = 40
    /// What a device needs beside its body: the margins, the bar, the size
    /// switch under it, the gaps.
    static let extra = CGSize(width: margin * 2 + 12, height: margin * 2 + bar + 10 + 18 + DeviceSizes.height)

    init(spec: DeviceSpec, store: WKWebsiteDataStore?, preview: DevicePreview) {
        self.spec = spec
        self.preview = preview
        dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let config = WKWebViewConfiguration()
        if let store { config.websiteDataStore = store }
        config.processPool = Web.pool
        config.applicationNameForUserAgent = Web.userAgentName
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.userContentController.addUserScript(
            WKUserScript(source: DeviceStage.shim(for: spec), injectionTime: .atDocumentStart, forMainFrameOnly: false))
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        web.customUserAgent = spec.agent.string
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        Web.inspectable(web)
        web.publisher(for: \.title).sink { [weak self] _ in self?.retitle() }.store(in: &watching)
        web.publisher(for: \.canGoBack).sink { [weak self] back in self?.canGoBack = back }.store(in: &watching)
    }

    func load(_ url: URL) {
        guard !ended, ["http", "https", "file"].contains(url.scheme?.lowercased() ?? "") else { return }
        if url.isFileURL {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            web.load(URLRequest(url: url))
        }
    }

    /// Whether a view the keyboard is in is this device's page or its
    /// inspector.
    func owns(_ view: NSView) -> Bool {
        if view === web || view.isDescendant(of: web) { return true }
        if let page = inspectorPage, view === page || view.isDescendant(of: page) { return true }
        return false
    }

    // MARK: size

    /// The scale it is drawn at: as asked, or to fit its room.
    private func refit() {
        let body = spec.body(landscape: landscape)
        // Fitting never goes below the least that draws the page truly: the
        // pane scrolls to the rest of a device that needs more room.
        let fitted = room.width > 0
            ? max(DeviceFit.scale(body: body, extra: Self.extra, in: room, zoom: zoom), zoom == nil ? least : 0)
            : (zoom ?? 1)
        if abs(fitted - scale) > 0.0001 { scale = fitted }
        resizeWindow()
    }

    /// The window a device at `scale` needs.
    private func size(for scale: Double) -> NSSize {
        let body = spec.body(landscape: landscape)
        let width = max(body.width * scale + 12, DeviceToolbar.minWidth)
        return NSSize(width: width + Self.margin * 2, height: body.height * scale + Self.extra.height)
    }

    // MARK: popped out

    /// Out of the pane, into a window of its own beside the browser's.
    /// The window stays with the browser's: in its full screen too, and
    /// moving with it.
    func popOut() {
        guard !poppedOut, !ended else { return }
        closeInspector()
        let parent = preview?.host?.window
        let screen = (parent?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // The pane draws only the devices in it: told this one is leaving.
        preview?.objectWillChange.send()
        poppedOut = true
        // The size it had in the pane, kept.
        if zoom == nil { zoom = (scale * 100).rounded() / 100 }
        room = screen.size
        let size = size(for: scale)
        let window = DeviceWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.title = spec.name
        window.delegate = self
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        // Said outright: a clear window otherwise lets a press on its clear
        // parts (the margin, beside the bar) through to the window behind.
        window.ignoresMouseEvents = false
        window.contentView = NSHostingView(rootView: DeviceStageView(stage: self))
        let top = NSPoint(x: min(screen.maxX - size.width - 20, (parent?.frame.maxX ?? screen.maxX) - size.width - 40),
                          y: (parent?.frame.maxY ?? screen.maxY) - 60)
        window.setFrameTopLeftPoint(top)
        self.window = window
        // A child of the browser's window: on its Space, in its full screen.
        parent?.addChildWindow(window, ordered: .above)
        window.makeKeyAndOrderFront(nil)
        // Its inspector still docks in the pane (DevicesDockView). Should
        // WebKit dock it inside the device all the same, the page is given
        // its whole screen back.
        inspectorTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepPageWhole() }
        }
    }

    /// Back into the pane from its window.
    func putBack() {
        guard poppedOut, let window else { return }
        closeInspector()
        puttingBack = true
        window.parent?.removeChildWindow(window)
        window.close()
        puttingBack = false
        dropWindow()
        preview?.objectWillChange.send()
        poppedOut = false
        zoom = nil
    }

    /// The popped-out window, at the size the device now needs, its top
    /// left kept.
    private func resizeWindow() {
        guard let window else { return }
        let size = size(for: scale)
        let top = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        window.setFrame(NSRect(x: top.x, y: top.y - size.height, width: size.width, height: size.height),
                        display: true, animate: false)
    }

    private func dropWindow() {
        inspectorTimer?.invalidate()
        inspectorTimer = nil
        window?.delegate = nil
        window?.contentView = nil
        window = nil
    }

    private func retitle() {
        let page = web.title ?? ""
        window?.title = page.isEmpty ? spec.name : "\(spec.name) \u{2014} \(page)"
    }

    // MARK: closing

    /// The device's ✕, or Close All: gone, its sound with it.
    func close() {
        guard !ended else { return }
        end()
        preview?.closed(self)
    }

    /// Everything the device holds let go now: the page silenced, the
    /// inspector closed, the window gone. Without this a closed device's
    /// window and page kept each other alive and its song played on.
    func end() {
        guard !ended else { return }
        ended = true
        closeInspector()
        Web.silence(web)
        if Store.testing { DevicePreview.closedPages.add(web) }
        web.navigationDelegate = nil
        web.uiDelegate = nil
        if let window {
            window.parent?.removeChildWindow(window)
            puttingBack = true
            window.close()
            puttingBack = false
        }
        dropWindow()
        web.removeFromSuperview()
        watching.removeAll()
    }

    func windowWillClose(_ notification: Notification) {
        // Its window closed some other way than the ✕ (⌘W): the device goes.
        guard !puttingBack, !ended else { return }
        end()
        preview?.closed(self)
    }

    /// The devices travel together: the one you go to comes in front.
    func windowDidBecomeKey(_ notification: Notification) {
        guard let window, let preview else { return }
        for other in preview.stages where other !== self {
            guard let behind = other.window, behind.isVisible else { continue }
            behind.order(.below, relativeTo: window.windowNumber)
        }
    }

    // MARK: inspector

    /// The inspector's own page, once WebKit has made it.
    var inspectorPage: WKWebView? {
        guard let inspector = DeviceInspector.of(web) else { return nil }
        let get = NSSelectorFromString("inspectorWebView")
        guard inspector.responds(to: get) else { return nil }
        return inspector.perform(get)?.takeUnretainedValue() as? WKWebView
    }

    var inspectorShown: Bool {
        DeviceInspector.of(web).map { DeviceInspector.asks($0, "isVisible") } ?? false
    }

    func closeInspector() {
        guard let inspector = DeviceInspector.of(web), DeviceInspector.asks(inspector, "isVisible") else { return }
        DeviceInspector.send(inspector, "close")
    }

    /// Where the inspector docks: along the bottom of the pane, a
    /// popped-out device's too, rather than inside the device's screen.
    func attach(to dock: DeviceDock) {
        DeviceInspector.attachment(of: web, to: dock.content)
    }

    /// The inspector's own window a child of the browser's, so it stays on
    /// its desktop — in its full screen too — and moves with it.
    private func keepInspectorWithBrowser(tries: Int) {
        guard let parent = preview?.host?.window else { return }
        if let window = inspectorPage?.window, window !== self.window, window !== parent {
            window.collectionBehavior.insert(.fullScreenAuxiliary)
            if window.parent !== parent { parent.addChildWindow(window, ordered: .above) }
            return
        }
        guard tries > 1 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.keepInspectorWithBrowser(tries: tries - 1)
        }
    }

    /// A popped-out device's page back to its whole screen, if WebKit
    /// docked the inspector inside the device after all.
    private func keepPageWhole() {
        guard let holder = web.superview as? DeviceHolder, !holder.pageWhole else { return }
        holder.restore()
    }

    // MARK: following

    func scroll(to share: CGPoint) {
        web.callAsyncJavaScript("""
        var se = document.scrollingElement || document.documentElement;
        window.scrollTo(x * Math.max(0, se.scrollWidth - window.innerWidth), y * Math.max(0, se.scrollHeight - window.innerHeight));
        """, arguments: ["x": share.x, "y": share.y], in: nil, in: DeviceStage.world, completionHandler: nil)
    }

    /// What was clicked and typed in the tab, done here to the element in
    /// the same place in the page.
    func replay(_ events: [[String: Any]]) {
        web.callAsyncJavaScript("""
        for (var i = 0; i < q.length; i++) {
          var e = q[i], el = null;
          try { el = document.querySelector(e.p); } catch (x) {}
          if (!el) continue;
          if (e.t === 'click') { el.click(); }
          else if (e.t === 'input') {
            if (el.type === 'password') continue;
            var proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype
              : el instanceof HTMLSelectElement ? HTMLSelectElement.prototype : HTMLInputElement.prototype;
            var d = Object.getOwnPropertyDescriptor(proto, 'value');
            if (d && d.set) d.set.call(el, e.v); else el.value = e.v;
            el.dispatchEvent(new Event('input', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
          } else if (e.t === 'enter') {
            var f = el.form;
            if (f) { if (f.requestSubmit) f.requestSubmit(); else f.submit(); }
          }
        }
        """, arguments: ["q": events], in: nil, in: DeviceStage.world, completionHandler: nil)
    }

    static let world = WKContentWorld.world(name: "Moyur Devices")

    // MARK: tools

    func rotate() {
        guard !spec.isDisplay else { return }
        landscape.toggle()
    }

    // MARK: size, as a photo is scaled

    /// The sizes ⌘+ and ⌘− step through, from the least the device takes.
    static let sizes: [Double] = [0.25, 0.33, 0.5, 0.67, 0.75, 0.9, 1, 1.25, 1.5, 1.75, 2]
    static let largest = 2.0

    /// The least this device is drawn at, its page still true to it
    /// (DeviceSpec.leastScale), rounded as sizes are.
    var least: Double { (spec.leastScale(landscape: landscape) * 100).rounded(.up) / 100 }

    /// What the size switch under the device shows as chosen.
    enum Sizing { case smallest, fit, actual, other }
    var sizing: Sizing {
        guard let zoom else { return .fit }
        if abs(zoom - 1) < 0.001 { return .actual }
        if abs(zoom - least) < 0.001 { return .smallest }
        return .other
    }

    /// The device drawn at `value` of its size, its shape kept: the page in
    /// it stays the device's size in CSS pixels, only drawn larger or
    /// smaller. Never below its least.
    func scale(to value: Double) {
        let clamped = min(max(value, least), Self.largest)
        zoom = (clamped * 100).rounded() / 100
        flashBadge()
    }

    /// The size, shown over the device while it changes, then gone.
    @Published private(set) var badge = false
    private var badgeHide: DispatchWorkItem?

    private func flashBadge() {
        badge = true
        badgeHide?.cancel()
        let hide = DispatchWorkItem { [weak self] in self?.badge = false }
        badgeHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: hide)
    }

    /// One size up or down the list from where it is now.
    func step(bigger: Bool) {
        let now = scale
        let next = bigger ? Self.sizes.first { $0 > now + 0.004 } ?? Self.largest
                          : Self.sizes.last { $0 < now - 0.004 && $0 >= least } ?? least
        scale(to: next)
    }

    /// Back to the size that fits the room it has.
    func fit() {
        zoom = nil
        flashBadge()
    }

    /// The Web Inspector for this device, docked along the bottom of the
    /// pane (or of its own window) — or in a window of its own, if it was
    /// pulled out of the dock last time, as WebKit remembers.
    func inspect(_ what: Inspect) {
        guard let inspector = DeviceInspector.of(web) else { return }
        if what == .show, DeviceInspector.asks(inspector, "isVisible") {
            DeviceInspector.send(inspector, "close")
            return
        }
        if !DeviceInspector.asks(inspector, "isVisible") {
            preview?.inspectorOpening(for: self)
            // WebKit docks an inspector only beside something 500 points
            // wide or more: the pane made that wide first, if it can be,
            // and the inspector opened once the wider pane is laid out.
            if !poppedOut, let preview, preview.width < DevicePreview.dockable {
                preview.width = DevicePreview.dockable
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, !self.poppedOut, self.web.window != nil else { return }
                    self.web.window?.contentView?.layoutSubtreeIfNeeded()
                    DeviceInspector.send(inspector, "show")
                    self.then(what, inspector)
                }
                return
            }
            DeviceInspector.send(inspector, "show")
            // A popped-out device is too narrow to dock beside: its
            // inspector has a window of its own, kept with the browser's.
            if poppedOut { keepInspectorWithBrowser(tries: 10) }
        }
        then(what, inspector)
    }

    /// What's asked of the inspector once it shows.
    private func then(_ what: Inspect, _ inspector: NSObject) {
        switch what {
        case .show: break
        case .console: DeviceInspector.send(inspector, "showConsole")
        case .source: DeviceInspector.send(inspector, "showResources")
        case .pick:
            DeviceInspector.send(inspector, "toggleElementSelection")
            // The device given the keyboard again, for the click that picks.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self else { return }
                if let window = self.window { window.makeKeyAndOrderFront(nil) }
                self.web.window?.makeFirstResponder(self.web)
            }
        }
        Browsers.front?.dressInspector(of: web)
    }

    var picking: Bool {
        guard let inspector = DeviceInspector.of(web) else { return false }
        return DeviceInspector.asks(inspector, "isElementSelectionActive")
    }

    /// The page at its full size in the device (for the bench).
    var pageWhole: Bool { (web.superview as? DeviceHolder)?.pageWhole ?? false }

    /// The page as a picture, with the device round it or on its own, in
    /// Downloads.
    func screenshot(framed: Bool) {
        web.takeSnapshot(with: nil) { [weak self] image, _ in
            MainActor.assumeIsolated {
                guard let self, let image, let browser = Browsers.front else { return }
                var picture = image
                if framed {
                    let renderer = ImageRenderer(content: DeviceShell(spec: self.spec, landscape: self.landscape, scale: 1,
                                                                      dark: self.dark, screen: { Image(nsImage: image).resizable() })
                        .padding(24))
                    renderer.scale = 2
                    if let drawn = renderer.nsImage { picture = drawn }
                }
                guard let tiff = picture.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else { return }
                let name = "\(WebApps.fileName(self.spec.name)) " + PageRecorder.fileName(Date())
                    .replacingOccurrences(of: "Recording ", with: "").replacingOccurrences(of: ".mov", with: ".png")
                let file = Browser.free(name, in: browser.downloadsFolder)
                if (try? png.write(to: file)) != nil {
                    browser.announce("Saved \(self.spec.name) to Downloads", file: file)
                }
            }
        }
    }

    // MARK: WebKit

    /// A link that asks for a new window opens here: a device has one page.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    /// Nothing is downloaded from a device.
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }

    /// What the page is told about the device: its pixel ratio, and for a
    /// phone or tablet a touch screen, in the page's own world. CSS media
    /// queries for hover and pointer still answer for the Mac.
    nonisolated static func shim(for spec: DeviceSpec) -> String {
        let platform: String
        switch spec.agent {
        case .iPhone: platform = "iPhone"
        case .iPad: platform = "MacIntel"
        case .android: platform = "Linux armv81"
        case .desktop: platform = ""
        }
        return """
        (function () {
          var dpr = \(spec.scale), touch = \(spec.agent.touch), platform = '\(platform)';
          try { Object.defineProperty(window, 'devicePixelRatio', { get: function () { return dpr; }, configurable: true }); } catch (e) {}
          if (platform) { try { Object.defineProperty(Navigator.prototype, 'platform', { get: function () { return platform; }, configurable: true }); } catch (e) {} }
          if (!touch) return;
          try { Object.defineProperty(Navigator.prototype, 'maxTouchPoints', { get: function () { return 5; }, configurable: true }); } catch (e) {}
          if (!('ontouchstart' in window)) { try { window.ontouchstart = null; } catch (e) {} }
          var real = window.matchMedia.bind(window);
          var fake = { '(hover:none)': true, '(hover:hover)': false, '(pointer:coarse)': true, '(pointer:fine)': false,
                       '(any-hover:none)': true, '(any-hover:hover)': false, '(any-pointer:coarse)': true, '(any-pointer:fine)': false };
          window.matchMedia = function (query) {
            var key = String(query).replace(/\\s+/g, '').toLowerCase();
            if (!(key in fake)) return real(query);
            var none = function () {};
            return { matches: fake[key], media: String(query), onchange: null, addListener: none, removeListener: none,
                     addEventListener: none, removeEventListener: none, dispatchEvent: function () { return false; } };
          };
        })();
        """
    }
}

/// WebKit's inspector, through names outside the public framework, asked
/// for before each use (as Inspector.swift does for tabs).
enum DeviceInspector {
    @MainActor static func of(_ web: WKWebView) -> NSObject? {
        let get = NSSelectorFromString("_inspector")
        guard web.responds(to: get) else { return nil }
        return web.perform(get)?.takeUnretainedValue() as? NSObject
    }

    /// Where WebKit docks the page's inspector: beside `view` in its
    /// superview, rather than beside the page itself.
    @MainActor static func attachment(of web: WKWebView, to view: NSView?) {
        let set = NSSelectorFromString("_setInspectorAttachmentView:")
        guard web.responds(to: set) else { return }
        web.perform(set, with: view)
    }

    static func send(_ inspector: NSObject, _ name: String) {
        let selector = NSSelectorFromString(name)
        guard inspector.responds(to: selector) else { return }
        inspector.perform(selector)
    }

    static func asks(_ inspector: NSObject, _ name: String) -> Bool {
        let selector = NSSelectorFromString(name)
        guard inspector.responds(to: selector) else { return false }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(inspector.method(for: selector), to: Getter.self)(inspector, selector)
    }
}
