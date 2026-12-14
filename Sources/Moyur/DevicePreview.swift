import AppKit
import Combine
import SwiftUI
import WebKit

// Device Preview (Moyur 1.4): the page in a tab, shown on up to four
// devices at once — phones, tablets, displays, or devices of your own —
// each in a window of its own shaped like the device, to drag to any
// screen. Develop › Device Preview… opens the list to pick them from.
//
// Three ways to follow the tab they show (the list's Mode):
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
// and ⌥⌘C while its window is in front, and Inspect Element in its
// right-click menu. The inspector opens in a window of its own beside the
// device rather than inside it.

@MainActor
final class DevicePreview: ObservableObject {
    static let shared = DevicePreview()
    nonisolated static let limit = 4
    static let modeKey = "devices.mode"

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
    private weak var source: Tab?
    private var panel: NSPanel?
    private var timer: Timer?
    private var lastURL: URL?
    private var lastScroll: CGPoint?
    private var polling = false

    init() {
        mode = Store.settings.string(forKey: Self.modeKey).flatMap(Mode.init(rawValue:)) ?? .follow
    }

    var sourceTab: Tab? { source }
    /// Whether the list of devices is up, and how often it was asked for
    /// (a hidden test run's windows are never visible).
    var listShown: Bool { panel?.isVisible ?? false }
    private(set) var listAsked = 0
    /// A test run's stand-in for the device window in front: a hidden run
    /// has no key window to go by.
    weak var benchKey: DeviceStage?

    // MARK: - the list

    /// Develop › Device Preview…: the list, showing the tab in front.
    func show(from browser: Browser) {
        if let tab = browser.active, tab.isWeb { follow(tab) }
        if panel == nil { panel = makePanel() }
        panel?.makeKeyAndOrderFront(nil)
        listAsked += 1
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

    /// The tab's name, its page's title, or its site.
    private static func title(of tab: Tab) -> String {
        if !tab.title.isEmpty { return tab.title }
        if let title = tab.built?.title, !title.isEmpty { return title }
        return tab.address?.host ?? "This tab"
    }

    func useTabInFront() {
        if let tab = Browsers.front?.active, tab.isWeb { follow(tab) }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 640),
                            styleMask: [.titled, .closable, .resizable, .utilityWindow],
                            backing: .buffered, defer: false)
        panel.title = "Device Preview"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = false
        panel.minSize = NSSize(width: 300, height: 360)
        panel.contentView = NSHostingView(rootView: DeviceListView(preview: self, customs: .shared))
        if let screen = (Browsers.front?.window?.screen ?? NSScreen.main)?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - 360, y: screen.maxY - 20))
        }
        return panel
    }

    // MARK: - devices

    func isOpen(_ spec: DeviceSpec) -> Bool { stages.contains { $0.spec.id == spec.id } }

    var full: Bool { stages.count >= Self.limit }

    /// A click in the list: the device pops out, or goes if it is out.
    func toggle(_ spec: DeviceSpec) {
        if let stage = stages.first(where: { $0.spec.id == spec.id }) {
            stage.close()
            return
        }
        guard !full else { NSSound.beep(); return }
        let url = source?.web.url ?? source?.address
        let stage = DeviceStage(spec: spec, store: source?.web.configuration.websiteDataStore, preview: self)
        stages.append(stage)
        stage.present(at: place(for: stage))
        if let url { stage.load(url) }
        run()
    }

    /// Where a new device goes: beside the last one, on the screen the
    /// browser is on, or stepped down when there is no room.
    private func place(for stage: DeviceStage) -> NSPoint {
        let screen = (Browsers.front?.window?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = stage.windowSize(on: screen)
        if let last = stages.dropLast().last?.window?.frame, last.maxX + size.width + 12 <= screen.maxX {
            return NSPoint(x: last.maxX + 12, y: last.maxY)
        }
        let step = CGFloat(stages.count - 1) * 28
        return NSPoint(x: screen.minX + 40 + step, y: screen.maxY - 20 - step)
    }

    func closed(_ stage: DeviceStage) {
        stages.removeAll { $0 === stage }
        run()
    }

    func closeAll() {
        if stages.isEmpty { NSSound.beep() }
        for stage in stages { stage.close() }
    }

    func reloadAll() {
        for stage in stages { stage.web.reload() }
    }

    /// The device whose window is in front, if one is.
    var keyStage: DeviceStage? {
        if Store.testing, let stand = benchKey, stages.contains(where: { $0 === stand }) { return stand }
        return stages.first { $0.window?.isKeyWindow == true }
    }

    /// ⌘W on a device's window closes the device, not a tab under it.
    func closeKeyDevice() -> Bool {
        guard let stage = keyStage else { return false }
        stage.close()
        return true
    }

    /// ⌘+, ⌘− and ⌘0 on a device's window scale the device, not the tab's
    /// page: 0 is actual size.
    func scaleKeyDevice(_ how: Int) -> Bool {
        guard let stage = keyStage else { return false }
        if how == 0 { stage.scale(to: 1) } else { stage.step(bigger: how > 0) }
        return true
    }

    /// ⌘R and ⌥⌘R on a device's window reload the device.
    func reloadKeyDevice(fromOrigin: Bool) -> Bool {
        guard let stage = keyStage else { return false }
        if fromOrigin { stage.web.reloadFromOrigin() } else { stage.web.reload() }
        return true
    }

    /// ⌥⌘I, ⌥⌘J and ⌥⌘C on a device's window are that device's.
    func inspectKeyDevice(_ what: DeviceStage.Inspect) -> Bool {
        guard let stage = keyStage else { return false }
        stage.inspect(what)
        return true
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

/// A borderless window can't take the keyboard unless it says it can.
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
    @Published var landscape = false { didSet { resize() } }
    @Published var dark: Bool { didSet { web.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) } }
    /// 1 for actual size; nil to fit the screen.
    @Published var zoom: Double? { didSet { resize() } }
    @Published private(set) var scale: Double = 1
    @Published private(set) var canGoBack = false
    private(set) var window: DeviceWindow?
    private weak var preview: DevicePreview?
    private var watching: Set<AnyCancellable> = []
    private var inspectorTimer: Timer?

    /// Room round the device for its shadow, and the bar above it.
    static let margin: CGFloat = 22
    static let bar: CGFloat = 40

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
        guard ["http", "https", "file"].contains(url.scheme?.lowercased() ?? "") else { return }
        if url.isFileURL {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            web.load(URLRequest(url: url))
        }
    }

    // MARK: window

    func windowSize(on screen: NSRect) -> NSSize {
        let body = spec.body(landscape: landscape)
        let extra = CGSize(width: Self.margin * 2 + 12, height: Self.margin * 2 + Self.bar + 10)
        let scale = DeviceFit.scale(body: body, extra: extra, in: screen.size, zoom: zoom)
        return size(for: scale)
    }

    private func size(for scale: Double) -> NSSize {
        let body = spec.body(landscape: landscape)
        let width = max(body.width * scale + 12, DeviceToolbar.minWidth)
        return NSSize(width: width + Self.margin * 2, height: body.height * scale + Self.bar + 10 + Self.margin * 2)
    }

    func present(at topLeft: NSPoint) {
        let screen = NSScreen.screens.first { $0.visibleFrame.contains(topLeft) || $0.frame.contains(topLeft) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = windowSize(on: visible)
        scale = DeviceFit.scale(body: spec.body(landscape: landscape),
                                extra: CGSize(width: Self.margin * 2 + 12, height: Self.margin * 2 + Self.bar + 10),
                                in: visible.size, zoom: zoom)
        let window = DeviceWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.title = spec.name
        window.delegate = self
        window.collectionBehavior = [.fullScreenAuxiliary]
        // Said outright: a clear window otherwise lets a press on its clear
        // parts (the margin, beside the bar) through to the window behind,
        // which came forward over every device as you went to drag one.
        window.ignoresMouseEvents = false
        window.contentView = NSHostingView(rootView: DeviceStageView(stage: self))
        window.setFrameTopLeftPoint(topLeft)
        self.window = window
        window.makeKeyAndOrderFront(nil)
        // Inspect Element from the device's own menu docks into the window
        // it is in; here that is the device, so it is sent to a window of
        // its own (see keepInspectorOut).
        inspectorTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepInspectorOut() }
        }
    }

    /// Rotated or zoomed: the window takes the new size, its top left kept.
    private func resize() {
        guard let window else { return }
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        scale = DeviceFit.scale(body: spec.body(landscape: landscape),
                                extra: CGSize(width: Self.margin * 2 + 12, height: Self.margin * 2 + Self.bar + 10),
                                in: visible.size, zoom: zoom)
        let size = size(for: scale)
        let top = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        window.setFrame(NSRect(x: top.x, y: top.y - size.height, width: size.width, height: size.height),
                        display: true, animate: false)
    }

    private func retitle() {
        let page = web.title ?? ""
        window?.title = page.isEmpty ? spec.name : "\(spec.name) \u{2014} \(page)"
    }

    func close() {
        window?.close()
    }

    /// The devices travel together: the one you go to comes in front, and
    /// the others just under it, not left behind the browser.
    func windowDidBecomeKey(_ notification: Notification) {
        guard let window, let preview else { return }
        for other in preview.stages where other !== self {
            guard let behind = other.window, behind.isVisible else { continue }
            behind.order(.below, relativeTo: window.windowNumber)
        }
    }

    func windowWillClose(_ notification: Notification) {
        inspectorTimer?.invalidate()
        inspectorTimer = nil
        if let inspector = DeviceInspector.of(web), DeviceInspector.asks(inspector, "isVisible") {
            DeviceInspector.send(inspector, "close")
        }
        web.stopLoading()
        preview?.closed(self)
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

    func toggleZoom() { zoom = zoom == nil ? 1 : nil }

    // MARK: size, as a photo is scaled

    /// The sizes ⌘+ and ⌘− step through, and the size menu offers.
    static let sizes: [Double] = [0.25, 0.33, 0.5, 0.67, 0.75, 0.9, 1, 1.25, 1.5, 1.75, 2]
    static let smallest = 0.2, largest = 2.0

    /// The device drawn at `value` of its size, its shape kept: the page in
    /// it stays the device's size in CSS pixels, only drawn larger or
    /// smaller.
    func scale(to value: Double) {
        let clamped = min(max(value, Self.smallest), Self.largest)
        zoom = (clamped * 100).rounded() / 100
    }

    /// One size up or down the list from where it is now.
    func step(bigger: Bool) {
        let now = scale
        let next = bigger ? Self.sizes.first { $0 > now + 0.004 } ?? Self.largest
                          : Self.sizes.last { $0 < now - 0.004 } ?? Self.smallest
        scale(to: next)
    }

    /// Back to the size that fits the screen it is on.
    func fit() { zoom = nil }

    /// The Web Inspector for this device, in a window of its own.
    func inspect(_ what: Inspect) {
        guard let inspector = DeviceInspector.of(web) else { return }
        if what == .show, DeviceInspector.asks(inspector, "isVisible") {
            DeviceInspector.send(inspector, "close")
            return
        }
        if !DeviceInspector.asks(inspector, "isVisible") { DeviceInspector.send(inspector, "show") }
        DeviceInspector.send(inspector, "detach")
        switch what {
        case .show: break
        case .console: DeviceInspector.send(inspector, "showConsole")
        case .source: DeviceInspector.send(inspector, "showResources")
        case .pick:
            DeviceInspector.send(inspector, "toggleElementSelection")
            // The device in front again, for the click that picks.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.window?.makeKeyAndOrderFront(nil)
            }
        }
        Browsers.front?.dressInspector(of: web)
    }

    var picking: Bool {
        guard let inspector = DeviceInspector.of(web) else { return false }
        return DeviceInspector.asks(inspector, "isElementSelectionActive")
    }

    /// WebKit docks an inspector opened from the page's menu into the
    /// page's window, which would squeeze it into the phone: sent out to a
    /// window of its own, and the page given back its whole screen.
    private func keepInspectorOut() {
        guard let inspector = DeviceInspector.of(web), DeviceInspector.asks(inspector, "isVisible"),
              let holder = web.superview as? DeviceHolder else { return }
        if !holder.pageWhole {
            DeviceInspector.send(inspector, "detach")
            holder.restore()
        }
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
