import SwiftUI
import WebKit

// The open tab and its page as one sheet, with the tabs across the top.
//
// The tab in front has no pill of its own. It rises out of the page: the same
// colour as the top of the page, round at its two upper corners, and curving
// out into the page at its foot. Every curve is Apple's own, the one its
// windows and icons have, whose bend starts and ends gradually, rather than a
// quarter of a circle.
//
// One shape is drawn for the whole row, under it, where the tab in front says
// it is (JoinedKey). Not each tab its own: the row scrolls inside a view that
// is only as tall as the tabs, which would cut the curves off, and one shape
// can glide from the tab you left to the one you picked.

/// Apple's corner, once, for every outline drawn by hand.
enum AppleCorner {
    /// How far from the corner the bend starts, as a share of the radius.
    static let reach: CGFloat = 1.52866498

    /// A whole rectangle with it, for what is drawn outside SwiftUI.
    static func rounded(_ rect: CGRect, radius: CGFloat) -> CGPath {
        RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath
    }

    /// Goes from where the path is to `next` round the corner at `at`, coming
    /// along `from` and leaving along `to` (unit directions). In or out, the
    /// curve is the same one.
    static func turn(_ path: inout Path, at: CGPoint, from: CGVector, to: CGVector, radius r: CGFloat) {
        // `a` back along the way in, `b` on along the way out.
        func point(_ a: CGFloat, _ b: CGFloat) -> CGPoint {
            CGPoint(x: at.x - from.dx * a * r + to.dx * b * r, y: at.y - from.dy * a * r + to.dy * b * r)
        }
        path.addLine(to: point(reach, 0))
        path.addCurve(to: point(0.63149379, 0.07491139), control1: point(1.08849296, 0), control2: point(0.86840694, 0))
        path.addCurve(to: point(0.07491139, 0.63149379), control1: point(0.37282383, 0.16905956), control2: point(0.16905956, 0.37282383))
        path.addCurve(to: point(0, reach), control1: point(0, 0.86840694), control2: point(0, 1.08849296))
    }
}

/// The outline of a tab grown out of the page under it.
struct JoinedShape: Shape {
    /// Where the page is: under the tab, or beside it, with the tabs down the
    /// side. Everything is worked out as if it were under, and turned.
    enum Page: Equatable { case below, right, left }
    var page = Page.below
    /// Its two corners away from the page: smaller for a tab inside a group.
    var corner: CGFloat = JoinedTab.corner
    /// The tab's sides and its top, in the row.
    var left: CGFloat
    var right: CGFloat
    var top: CGFloat
    /// How much room each foot has to curve out in.
    var leftFoot: CGFloat = JoinedTab.foot
    var rightFoot: CGFloat = JoinedTab.foot
    /// Down past the row, over the page's own edge line.
    var under: CGFloat = 0
    /// The line round it, which stays open along the page.
    var open = false

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(.init(left, right), .init(.init(top, corner), .init(leftFoot, rightFoot))) }
        set {
            left = newValue.first.first
            right = newValue.first.second
            top = newValue.second.first.first
            corner = newValue.second.first.second
            leftFoot = newValue.second.second.first
            rightFoot = newValue.second.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        switch page {
        case .below: return outline(floor: rect.maxY)
        // Turned over its corner: along the row becomes down the column.
        case .right: return outline(floor: rect.width).applying(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0))
        case .left: return outline(floor: rect.width).applying(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: rect.width, ty: 0))
        }
    }

    private func outline(floor: CGFloat) -> Path {
        let height = floor - top
        guard height > 0.5, right - left > 1 else { return Path() }
        // Each side has a corner at either end: together no longer than it.
        let bend = AppleCorner.reach
        let corner = max(0, min(self.corner, (right - left) / 2 / bend, height * 0.55 / bend))
        let most = max(0, (height - corner * bend) / bend)
        let near = max(0, min(leftFoot, most)), far = max(0, min(rightFoot, most))
        let up = CGVector(dx: 0, dy: -1), down = CGVector(dx: 0, dy: 1), on = CGVector(dx: 1, dy: 0)
        var path = Path()
        path.move(to: CGPoint(x: left - near * bend, y: floor))
        AppleCorner.turn(&path, at: CGPoint(x: left, y: floor), from: on, to: up, radius: near)
        AppleCorner.turn(&path, at: CGPoint(x: left, y: top), from: up, to: on, radius: corner)
        AppleCorner.turn(&path, at: CGPoint(x: right, y: top), from: on, to: down, radius: corner)
        AppleCorner.turn(&path, at: CGPoint(x: right, y: floor), from: down, to: on, radius: far)
        guard !open else { return path }
        path.addLine(to: CGPoint(x: right + far * bend, y: floor + under))
        path.addLine(to: CGPoint(x: left - near * bend, y: floor + under))
        path.closeSubpath()
        return path
    }
}

enum JoinedTab {
    static let corner: CGFloat = 11
    static let foot: CGFloat = 9
    /// A tab inside a group or a folder, down the side: a smaller one of both.
    static let nestCorner: CGFloat = 9
    static let nestFoot: CGFloat = 7
    /// The column's air either side of its rows.
    static let sideAir: CGFloat = 10
    /// The row's own air above the tab.
    @MainActor static var top: CGFloat { Metrics.strip <= 36 ? 4 : 8 }
}

extension Browser {
    /// The tab in front is part of its page: with the tabs across the top,
    /// unless it is a pane of Liquid Glass (Settings › the glass tab).
    var joinsTabs: Bool { !prefs.sidebar && !(prefs.liquidTabs && LiquidTab.available) }

    /// And with them down the side, where it opens sideways into it: with
    /// titles, the column in its place beside the page.
    var joinsSide: Bool {
        prefs.sidebar && !prefs.iconColumn && !folded && !websitePopup && !(prefs.liquidTabs && LiquidTab.available)
    }

    /// The row of tabs lies on the window's frame rather than on the page's
    /// ground, so a tab the page's colour stands out from it.
    var stripOnFrame: Bool { asCards || joinsTabs }
}

/// Where the tab in front is, and the run of tabs it may be seen in.
struct JoinedPlaces {
    var tabs: [(tab: UUID, anchor: Anchor<CGRect>, nested: Bool)] = []
    var run: Anchor<CGRect>?
}

struct JoinedKey: PreferenceKey {
    static let defaultValue = JoinedPlaces()
    static func reduce(value: inout JoinedPlaces, nextValue: () -> JoinedPlaces) {
        let next = nextValue()
        value.tabs.append(contentsOf: next.tabs)
        value.run = value.run ?? next.run
    }
}

extension EnvironmentValues {
    /// The tab in front leaves its ground to the shape it shares with its page.
    @Entry var joinsPage = false
    /// And wears its page's colour there.
    @Entry var joinsTone = false
}

extension View {
    /// Says where this tab is, for the shape drawn under the row.
    /// `nested`: inside a group or a folder, down the side.
    func joined(_ tab: UUID, nested: Bool = false) -> some View {
        anchorPreference(key: JoinedKey.self, value: .bounds) { JoinedPlaces(tabs: [(tab, $0, nested)]) }
    }

    /// The run the tabs scroll in: a tab half out of it is joined by the
    /// half that shows.
    func joinedRun() -> some View {
        transformAnchorPreference(key: JoinedKey.self, value: .bounds) { $0.run = $1 }
    }
}

/// The shape itself, laid under the row.
struct JoinedGround: View {
    @ObservedObject var browser: Browser
    let places: JoinedPlaces
    /// The page takes the tab's colour (not with a bar between them).
    let toned: Bool
    var page = JoinedShape.Page.below
    /// How wide the column's rows are laid out, its edge gliding over them
    /// (see SideBar's ColumnEdge); nil, as wide as this is.
    var laid: CGFloat?

    var body: some View {
        GeometryReader { geo in
            if let id = browser.activeID, let tab = browser.active,
               let place = places.tabs.last(where: { $0.tab == id }) {
                let edge = browser.asCards ? Metrics.cardGap + Metrics.cardRadius : 0
                let shown = page == .below
                    ? Self.shape(geo[place.anchor], run: places.run.map { geo[$0] }, in: geo.size, edge: edge)
                    : Self.side(geo[place.anchor], run: places.run.map { geo[$0] }, in: geo.size, laid: laid ?? geo.size.width, edge: edge, page: page, nested: place.nested)
                let _ = Self.note(shown)
                if let shown {
                    Fill(tab: under(shown, of: tab, in: geo), ink: browser.joinedInk, shape: shown, toned: toned, line: browser.asCards)
                        .animation(Motion.glide, value: id)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The page the tab stands on: of a split's, the one under its middle.
    private func under(_ shape: JoinedShape, of tab: Tab, in geo: GeometryProxy) -> Tab {
        guard browser.prefs.splitView, let pair = browser.split(for: tab), let window = browser.window,
              let stage = PaneStage.stages.object(forKey: window) else { return tab }
        let box = geo.frame(in: .global)
        let x = switch page {
        case .below: box.minX + (shape.left + shape.right) / 2
        case .right: box.maxX + 1
        case .left: box.minX - 1
        }
        return stage.page(at: x) ?? pair.tabs.first.flatMap { id in browser.tabs.first { $0.id == id } } ?? tab
    }

    private static func note(_ shape: JoinedShape?) {
        guard Store.testing else { return }
        lastShape = shape.map { [$0.left, $0.right, $0.top, $0.leftFoot, $0.rightFoot].map(Double.init) } ?? []
    }

    /// What was last drawn, for the bench: its sides, its top and its feet.
    static var lastShape: [Double] = []

    /// The same, down the side: `left` and `right` are its top and bottom,
    /// `top` how far in from the window's edge it starts.
    static func side(_ tab: CGRect, run: CGRect?, in size: CGSize, laid: CGFloat? = nil, edge: CGFloat, page: JoinedShape.Page, nested: Bool) -> JoinedShape? {
        var from = tab.minY, to = tab.maxY
        if let run {
            from = max(from, run.minY)
            to = min(to, run.maxY)
        }
        guard to - from > 6 else { return nil }
        // Moved sideways with its rows (another space swiped in, or carried),
        // it sinks into the page it belongs to.
        let near = page == .right ? tab.minX : size.width - tab.maxX
        // The column's own edge moving over the rows is not that.
        let laid = laid ?? size.width
        let away = abs((page == .right ? laid - tab.maxX : tab.minX - (size.width - laid)) - JoinedTab.sideAir)
        let start = max(2, near + (away < 1 ? 0 : away))
        guard start < size.width - 1 else { return nil }
        let bend = AppleCorner.reach, foot = nested ? JoinedTab.nestFoot : JoinedTab.foot
        return JoinedShape(page: page, corner: nested ? JoinedTab.nestCorner : JoinedTab.corner,
                           left: from, right: to, top: start,
                           leftFoot: max(0, min(foot, (from - edge) / bend)),
                           rightFoot: max(0, min(foot, (size.height - edge - to) / bend)))
    }

    /// Nil once the tab is out of sight, scrolled away.
    static func shape(_ tab: CGRect, run: CGRect?, in size: CGSize, edge: CGFloat) -> JoinedShape? {
        var left = tab.minX, right = tab.maxX
        if let run {
            left = max(left, run.minX)
            right = min(right, run.maxX)
        }
        guard right - left > 6 else { return nil }
        // Moved up or down with its row (another space swiped in), it sinks
        // into the page it belongs to.
        let away = abs(tab.midY - (size.height + JoinedTab.top) / 2)
        let top = JoinedTab.top + (away < 1 ? 0 : away)
        guard top < size.height - 1 else { return nil }
        // No foot past where the page's own round corner starts.
        let bend = AppleCorner.reach
        return JoinedShape(left: left, right: right, top: top,
                           leftFoot: max(0, min(JoinedTab.foot, (left - edge) / bend)),
                           rightFoot: max(0, min(JoinedTab.foot, (size.width - edge - right) / bend)))
    }

    fileprivate struct Fill: View {
        @ObservedObject var tab: Tab
        let ink: JoinedInk
        let shape: JoinedShape
        let toned: Bool
        let line: Bool
        @Environment(\.displayScale) private var scale

        fileprivate struct Said: Equatable {
            let tab: UUID
            let left: CGFloat, right: CGFloat
            let dark: Bool?
            let colour: NSColor

            @MainActor
            init(tab: Tab, shape: JoinedShape, toned: Bool) {
                self.tab = tab.id
                left = shape.left - shape.leftFoot * AppleCorner.reach
                right = shape.right + shape.rightFoot * AppleCorner.reach
                dark = toned ? tab.topIsDark : nil
                colour = toned ? tab.topTone ?? tab.emptyTone : tab.emptyTone
            }
        }

        private struct Span: Equatable {
            let tab: UUID
            let left: CGFloat, right: CGFloat
            let toned: Bool
        }

        private func sheet(under: CGFloat) -> JoinedShape {
            var sheet = shape
            sheet.under = under
            return sheet
        }

        private var outline: JoinedShape {
            var outline = shape
            outline.open = true
            return outline
        }

        var body: some View {
            let hair = 1 / max(1, scale)
            ZStack {
                sheet(under: line ? hair : 0).fill(toned ? tab.topColour : Color(nsColor: tab.emptyTone))
                    .animation(Motion.quick, value: tab.topTone)
                    // Which stretch of the page's top it stands on: the
                    // colour is read there (ToneReader).
                    .onChange(of: Span(tab: tab.id, left: shape.left, right: shape.right, toned: toned), initial: true) { _, now in
                        tab.stands(on: now.toned && now.right > now.left ? now.left...now.right : nil, page: shape.page)
                    }
                    .onChange(of: Said(tab: tab, shape: shape, toned: toned), initial: true) { _, now in ink.say(now) }
                    .onDisappear { tab.stands(on: nil); ink.dark = nil; ink.foot = nil }
                outline.stroke(Color.primary.opacity(CardEdge.edge), lineWidth: hair)
            }
        }
    }
}

extension JoinedInk {
    fileprivate func say(_ said: JoinedGround.Fill.Said) {
        if dark != said.dark { dark = said.dark }
        let now = Foot(left: said.left, right: said.right, colour: said.colour)
        if foot != now { foot = now }
    }
}

// MARK: - the page's own colour

/// Watches what a page looks like along its top: the colour WebKit samples
/// there as the page comes up, the colour of a header that stays put while
/// the page scrolls, and the colour of the page itself.
@MainActor
final class ToneWatch: NSObject {
    static let paths = ["_sampledPageTopColor", "_sampledTopFixedPositionContentColor", "underPageBackgroundColor"]
    private weak var web: WKWebView?
    private var watched: [String] = []
    private let changed: () -> Void

    init(_ web: WKWebView, changed: @escaping () -> Void) {
        self.web = web
        self.changed = changed
        super.init()
        for path in Self.paths where web.responds(to: NSSelectorFromString(path)) {
            web.addObserver(self, forKeyPath: path, options: [], context: nil)
            watched.append(path)
        }
    }

    func stop() {
        if let web { for path in watched { web.removeObserver(self, forKeyPath: path) } }
        watched = []
    }

    nonisolated override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                           change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.changed() } }
    }

    /// WebKit samples a page's top only when told how much that row of
    /// pixels may differ: Safari's own numbers.
    nonisolated static func ask(_ config: WKWebViewConfiguration) {
        for (name, value) in [("sampledPageTopColorMaxDifference", 5.0), ("sampledPageTopColorMinHeight", 1.0)] {
            let setter = "_set" + name.prefix(1).uppercased() + name.dropFirst() + ":"
            guard config.responds(to: NSSelectorFromString(setter)) else { continue }
            config.setValue(value, forKey: name)
        }
    }

    /// The colour along the page's top now. Scrolled, only a header that
    /// stays put still says; without one it is the page's own.
    static func tone(_ web: WKWebView, scrolled: Bool) -> NSColor? {
        func read(_ path: String) -> NSColor? {
            guard web.responds(to: NSSelectorFromString(path)) else { return nil }
            return solid(web.value(forKey: path) as? NSColor)
        }
        return read(paths[1]) ?? (scrolled ? nil : read(paths[0])) ?? solid(web.underPageBackgroundColor)
    }

    /// The page's own colour, for its side.
    static func ground(_ web: WKWebView) -> NSColor? { solid(web.underPageBackgroundColor) }

    private static func solid(_ colour: NSColor?) -> NSColor? {
        guard let plain = colour?.usingColorSpace(.sRGB), plain.alphaComponent > 0.99 else { return nil }
        return plain
    }
}

/// Reads the colour a page really has along its top edge, under the tab that
/// stands on it: a couple of rows of its own pixels, pictured by WebKit. What
/// a page says of itself (ToneWatch) stands in until then, and misses what is
/// painted over it: a header with a picture behind it, or one see-through.
///
/// Asked as the page comes up, scrolls or changes, for the open tab only, and
/// answered at most a few times a second. Nothing of it is kept.
@MainActor
final class ToneReader {
    /// Where the tab stands, across the window.
    var span: ClosedRange<CGFloat>?
    /// The edge of the page it stands on: its top, or the one by the column.
    var page = JoinedShape.Page.below
    private var busy = false
    private var again = false
    private var last: TimeInterval = 0
    static let pause: TimeInterval = 0.12
    /// How long each answer took, in ms, for the bench.
    static var took: [Double] = []

    func ask(_ web: WKWebView, then: @escaping (NSColor) -> Void) {
        guard span != nil else { return }
        guard !busy else { again = true; return }
        busy = true
        let wait = max(0, last + Self.pause - ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self, weak web] in
            guard let self else { return }
            guard let web else { busy = false; return }
            take(web, then: then)
        }
    }

    private func take(_ web: WKWebView, then: @escaping (NSColor) -> Void) {
        let began = ProcessInfo.processInfo.systemUptime
        last = began
        again = false
        let box = web.convert(web.bounds, to: nil)
        let start = page == .below ? box.minX : (web.window?.contentView?.bounds.height ?? 0) - box.maxY
        guard web.window != nil, let span,
              case let from = max(0, span.lowerBound - start),
              case let to = min(page == .below ? web.bounds.width : web.bounds.height, span.upperBound - start), to - from >= 8
        else { busy = false; return }
        let shot = WKSnapshotConfiguration()
        shot.rect = switch page {
        case .below: CGRect(x: from, y: 0, width: to - from, height: 2)
        case .right: CGRect(x: 0, y: from, width: 2, height: to - from)
        case .left: CGRect(x: web.bounds.width - 2, y: from, width: 2, height: to - from)
        }
        shot.afterScreenUpdates = false
        web.takeSnapshot(with: shot) { [weak self, weak web] image, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.busy = false
                if Store.testing { Self.took.append((ProcessInfo.processInfo.systemUptime - began) * 1000) }
                if let image, let colour = Self.colour(of: image) { then(colour) }
                if self.again, let web { self.ask(web, then: then) }
            }
        }
    }

    /// The colour most of the strip is, or, where none is (a photo), what it
    /// comes to altogether. Letters cut by the edge don't tint a white page.
    static func colour(of image: NSImage) -> NSColor? {
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let wide = min(picture.width, 512), high = min(picture.height, 512)
        guard wide > 0, high > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: wide * high * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(picture, in: CGRect(x: 0, y: 0, width: wide, height: high))
            return true
        }
        guard drawn else { return nil }
        var kinds: [Int: (count: Int, r: Int, g: Int, b: Int)] = [:]
        var all = (count: 0, r: 0, g: 0, b: 0)
        for at in stride(from: 0, to: bytes.count, by: 4) where bytes[at + 3] > 250 {
            let r = Int(bytes[at]), g = Int(bytes[at + 1]), b = Int(bytes[at + 2])
            let kind = (r >> 4) << 8 | (g >> 4) << 4 | (b >> 4)
            let had = kinds[kind] ?? (0, 0, 0, 0)
            kinds[kind] = (had.count + 1, had.r + r, had.g + g, had.b + b)
            all = (all.count + 1, all.r + r, all.g + g, all.b + b)
        }
        // Nothing painted yet: no answer.
        guard all.count > wide * high / 2, let most = kinds.values.max(by: { $0.count < $1.count }) else { return nil }
        let sum = Double(most.count) >= Double(all.count) * 0.4 ? most : all
        func part(_ v: Int) -> CGFloat { CGFloat(v) / CGFloat(sum.count) / 255 }
        return NSColor(srgbRed: part(sum.r), green: part(sum.g), blue: part(sum.b), alpha: 1)
    }
}

extension Bench {
    @MainActor static func hex(_ colour: NSColor) -> String {
        guard let c = colour.usingColorSpace(.sRGB) else { return "" }
        return String(format: "%02x%02x%02x", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
}

extension Tab {
    /// The colour the open tab wears: its page's, or Moyur's own page ground.
    var topColour: Color { topTone.map { Color(nsColor: $0) } ?? Color(nsColor: emptyTone) }

    /// Whether what is written on that colour has to be light; nil on
    /// Moyur's own ground, where the ink is the theme's.
    var topIsDark: Bool? {
        guard let tone = topTone else { return nil }
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let light = 0.2126 * linear(tone.redComponent) + 0.7152 * linear(tone.greenComponent) + 0.0722 * linear(tone.blueComponent)
        // Where black and white are as far from it as each other.
        return light < 0.179
    }

    /// The open tab, joined to its page, stands on this stretch of it; nil
    /// once it doesn't.
    func stands(on span: ClosedRange<CGFloat>?, page: JoinedShape.Page = .below) {
        guard span != toneReader.span || page != toneReader.page else { return }
        toneReader.span = span
        toneReader.page = page
        if span != nil { readTone() }
    }

    func readTone() {
        // A page that didn't open is Moyur's own, on Moyur's ground.
        // A dangerous site's page has a red of its own, set as it goes up.
        guard isWeb, !asleep, failure == nil, let web = built else {
            if topTone != nil, failure != DangerousSites.failure { topTone = nil }
            return
        }
        // On its way to its first page: the ground still shows, and so the tab.
        guard !web.isLoading || web.backForwardList.currentItem != nil else {
            if topTone != nil { topTone = nil }
            return
        }
        // Told by the page until its own pixels are read, and wherever they
        // aren't (a tab that isn't the open one).
        if topTone == nil || toneReader.span == nil, let said = toneReader.page == .below ? ToneWatch.tone(web, scrolled: reading > 0.001) : ToneWatch.ground(web), said != topTone { topTone = said }
        toneReader.ask(web) { [weak self] seen in
            guard let self, self.isWeb, !self.asleep, self.failure == nil,
                  self.built?.backForwardList.currentItem != nil || self.built?.isLoading == false, self.topTone.map({ Bench.hex($0) != Bench.hex(seen) }) ?? true else { return }
            self.topTone = seen
        }
    }
}
