import SwiftUI

/// The welcome's first word, said in every language Moyur speaks, one after
/// another. A word's letters close into the eyes of a peacock's feather; the
/// eyes fly over, another way each time, and open as the next word's letters.
///
/// The letters are the fonts' own outlines, shaped as whole words first
/// (GreetingWord), so a conjunct or a joined script is right at rest and only
/// comes apart on its way.
struct Greeting: View {
    struct Hello: Equatable {
        /// Which of Moyur's languages (L.languages) it is in.
        let id: String
        let word: String
    }

    /// Hello, then namaste, then all the others: those of India and the rest
    /// of the world by turns.
    static let hellos: [Hello] = [
        .init(id: "en", word: "Hello"), .init(id: "hi", word: "नमस्ते"),
        .init(id: "es", word: "Hola"), .init(id: "bn", word: "নমস্কার"), .init(id: "fr", word: "Bonjour"),
        .init(id: "ja", word: "こんにちは"), .init(id: "ta", word: "வணக்கம்"), .init(id: "it", word: "Ciao"),
        .init(id: "ar", word: "مرحبًا"), .init(id: "te", word: "నమస్కారం"), .init(id: "ko", word: "안녕하세요"),
        .init(id: "pt", word: "Olá"), .init(id: "gu", word: "નમસ્તે"), .init(id: "uk", word: "Привіт"),
        .init(id: "sw", word: "Jambo"), .init(id: "mr", word: "नमस्कार"), .init(id: "zh-Hans", word: "你好"),
        .init(id: "de", word: "Hallo"), .init(id: "ml", word: "നമസ്കാരം"), .init(id: "th", word: "สวัสดี"),
        .init(id: "ur", word: "آداب"), .init(id: "tr", word: "Merhaba"), .init(id: "kn", word: "ನಮಸ್ಕಾರ"),
        .init(id: "vi", word: "Xin chào"), .init(id: "pa", word: "ਸਤ ਸ੍ਰੀ ਅਕਾਲ"), .init(id: "pl", word: "Cześć"),
        .init(id: "zh-Hant", word: "您好"), .init(id: "or", word: "ନମସ୍କାର"), .init(id: "ru", word: "Привет"),
        .init(id: "id", word: "Halo"), .init(id: "as", word: "নমস্কাৰ"), .init(id: "nl", word: "Goedendag"),
        .init(id: "fa", word: "سلام"),
    ]

    /// How long a word has, its coming and going with it, and how much of
    /// that the change takes. The first stays a little longer.
    static let turn: TimeInterval = 1.9
    static let first: TimeInterval = 2.6
    static let change: TimeInterval = 0.95

    /// The room it keeps in the step, and how far past it the eyes may fly.
    static let height: CGFloat = 232
    static let air: CGFloat = 120
    /// The step's width it is drawn for; in less, all of it is smaller.
    static let wide: CGFloat = 740
    /// How much larger than the sizes the flight was first drawn at.
    private static let large: CGFloat = 1.5

    /// Where its words stand and the language's name is, down the room.
    static let baseline: CGFloat = 142
    static let foot: CGFloat = 216

    /// A test run's clock: the greeting as it stands at this second.
    @MainActor static var testClock: TimeInterval? {
        didSet { Held.shared.at = testClock }
    }

    /// The test's clock told to a greeting nobody can see, which has none.
    @MainActor private final class Held: ObservableObject {
        static let shared = Held()
        @Published var at: TimeInterval?
    }

    @ObservedObject private var held = Held.shared
    /// Its window can be seen: behind others, put away in the Dock or with
    /// Moyur hidden, nothing is drawn at all.
    @State private var seen = true
    @State private var order = Greeting.hellos
    @State private var began = Date()

    var body: some View {
        // Sixty a second at most: twice that, on a screen that can, costs
        // twice as much and looks the same.
        TimelineView(.animation(minimumInterval: Motion.reduced ? 0.1 : 1.0 / 60, paused: !seen)) { time in
            let now = held.at ?? time.date.timeIntervalSince(began)
            Canvas { context, size in
                let fit = min(1, (size.width - Self.air) / Self.wide)
                context.translateBy(x: size.width / 2 * (1 - fit), y: size.height / 2 * (1 - fit))
                context.scaleBy(x: fit, y: fit)
                Self.draw(order, at: now, still: Motion.reduced, in: &context, size: size)
            }
        }
        .padding(.horizontal, -Self.air / 2)
        .padding(.vertical, -Self.air)
        .frame(height: Self.height)
        .allowsHitTesting(false)
        .background { WindowSeen(seen: $seen) }
        .accessibilityElement()
        .accessibilityLabel("Hello")
        .accessibilityAddTraits(.isHeader)
        // A language picked in the corner is the next one said.
        .onChange(of: DockStore.shared.language) { _, picked in
            let at = Self.place(at: Date().timeIntervalSince(began), of: order.count).index
            let here = order[at]
            var rest = Array(order[(at + 1)...]) + Array(order[..<at])
            guard let next = rest.firstIndex(where: { $0.id == picked }) else { return }
            rest.insert(rest.remove(at: next), at: 0)
            order = [here] + rest
            began = Date().addingTimeInterval(-Self.first)
        }
    }

    /// Which word it is `time` seconds in, the one before it, and how long
    /// it has been there.
    static func place(at time: TimeInterval, of count: Int) -> (index: Int, before: Int?, since: TimeInterval) {
        guard time >= first else { return (0, nil, max(0, time)) }
        let round = first + turn * Double(count - 1)
        let lap = time.truncatingRemainder(dividingBy: round)
        if lap < first { return (0, count - 1, lap) }
        let index = min(count - 1, 1 + Int((lap - first) / turn))
        return (index, index - 1, lap - first - Double(index - 1) * turn)
    }

    // MARK: - the drawing

    @MainActor static func draw(_ order: [Hello], at time: TimeInterval, still: Bool, in context: inout GraphicsContext, size: CGSize) {
        let (index, before, since) = place(at: time, of: order.count)
        let word = GreetingWord.of(order[index].word), last = before.map { GreetingWord.of(order[$0].word) }
        let middle = CGPoint(x: size.width / 2, y: air + baseline)
        let said = L.languages.first { $0.id == order[index].id }?.native ?? ""
        let was = before.flatMap { at in L.languages.first { $0.id == order[at].id }?.native } ?? ""

        // The language's name under it, one gone before the next is there.
        let foot = CGPoint(x: size.width / 2, y: air + foot)
        let same = said == was, shown = same ? 1 : ease((since - 0.22) / 0.3)
        func name(_ words: String, _ opacity: Double) {
            guard opacity > 0.01 else { return }
            var under = context
            under.opacity = opacity
            under.draw(Text(words).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.muted), at: foot)
        }
        name(said, shown)
        if !same { name(was, 1 - ease(since / 0.2)) }

        // Reduce Motion: the words change places without moving.
        if still {
            let here = ease(since / 0.5)
            for (each, opacity) in [(last, 1 - here), (word, before == nil ? 1 : here)] {
                guard let each, opacity > 0.01 else { continue }
                var plain = context
                plain.opacity = opacity
                for letter in each.letters { plain.fill(letter.path.offsetBy(dx: middle.x, dy: middle.y), with: .color(Palette.ink)) }
            }
            return
        }

        // The word before, each letter closing into an eye.
        if let last, since < change {
            for (n, letter) in last.letters.enumerated() {
                let gone = clamp((since - stagger(n, of: last.letters.count)) / 0.2)
                guard gone < 1 else { continue }
                let grow = 1 - gone * gone
                put(letter, at: middle, scale: CGSize(width: grow, height: grow), turn: gone * (n.isMultiple(of: 2) ? 0.5 : -0.5),
                    tint: gone, in: context)
            }
        }

        let way = (index + order[index].word.unicodeScalars.count) % 5
        let count = word.letters.count
        for (n, letter) in word.letters.enumerated() {
            let late = stagger(n, of: count)
            let flown = clamp((since - 0.1 - late) / 0.5)
            let open = clamp((since - 0.1 - late - 0.4) / 0.36)
            let end = CGPoint(x: middle.x + letter.middle.x, y: middle.y + letter.middle.y)
            if flown > 0, open < 1 {
                let start: CGPoint
                if let last, !last.letters.isEmpty {
                    let from = last.letters[min(last.letters.count - 1, n * last.letters.count / max(1, count))].middle
                    start = CGPoint(x: middle.x + from.x, y: middle.y + from.y)
                } else {
                    // The first of all come up from under it, out of one place.
                    start = CGPoint(x: middle.x, y: middle.y + 60 * large)
                }
                let share = count > 1 ? CGFloat(n) / CGFloat(count - 1) * 2 - 1 : 0
                // Where it has been a moment ago, behind it, smaller.
                for step in stride(from: 4, through: 0, by: -1) {
                    let at = clamp(flown - Double(step) * 0.055)
                    guard step == 0 || at > 0, step == 0 || flown < 1 else { continue }
                    let size = (step == 0 ? 1 : 0.62 - CGFloat(step) * 0.11) * CGFloat(1 - clamp(open * 2.4)) * CGFloat(min(1, flown * 6)) * large
                    eye(at: path(way, from: start, to: end, share: share, middle: middle, at: ease(at)), size: size,
                        turn: Double(share) * 0.5 + (1 - flown) * 3, opacity: step == 0 ? 1 : 0.5 - Double(step) * 0.1, in: context)
                }
            }
            if open > 0 {
                burst(at: end, open, reach: max(letter.size.width, letter.size.height) / 2, seed: n, in: context)
                let settled = spring(open)
                var scale = CGSize(width: settled, height: settled), turned = 0.0
                switch way {
                case 1: turned = (1 - settled) * -1.2
                case 2: turned = (1 - settled) * (Double(n) / Double(max(1, count - 1)) - 0.5) * 2.4
                case 3: scale.width = spring(clamp(open * 1.25 - 0.25))
                case 4: scale = CGSize(width: 1 + (1 - settled) * 0.7, height: settled)
                default: break
                }
                put(letter, at: middle, lift: hop(since, n, of: count, joined: word.joined), scale: scale, turn: turned,
                    tint: max(1 - ease(open), sweep(since, letter.middle.x, width: word.width)), in: context)
            }
        }
    }

    /// The five ways over: an arc, a loop, a tail opened from one point, a
    /// wave, and up and down as rain.
    private static func path(_ way: Int, from: CGPoint, to: CGPoint, share: CGFloat, middle: CGPoint, at t: Double) -> CGPoint {
        let t = CGFloat(t), over = sin(t * .pi)
        let line = CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
        switch way {
        case 0:
            return CGPoint(x: line.x, y: line.y - over * (58 + 24 * (1 - abs(share))) * large)
        case 1:
            let round = t * 2 * .pi
            return CGPoint(x: line.x + sin(round) * 46 * large, y: line.y - (1 - cos(round)) * 34 * large)
        case 2:
            // Drawn together under the word, then out along the feathers.
            let root = CGPoint(x: middle.x, y: middle.y + 26 * large)
            if t < 0.42 {
                let s = t / 0.42, k = s * s
                return CGPoint(x: from.x + (root.x - from.x) * k, y: from.y + (root.y - from.y) * k)
            }
            let s = (t - 0.42) / 0.58, k = 1 - (1 - s) * (1 - s)
            return CGPoint(x: root.x + (to.x - root.x) * k, y: root.y + (to.y - root.y) * k - sin(s * .pi) * 78 * large * (1 - share * share * 0.7))
        case 3:
            return CGPoint(x: line.x, y: line.y + sin(t * 2 * .pi + share * 1.6) * 40 * large * over)
        default:
            return CGPoint(x: from.x + (to.x - from.x) * min(1, t * 1.6), y: line.y - sin(min(1, t * 1.1) * .pi) * 92 * large)
        }
    }

    /// The eye of a feather, standing on its point.
    @MainActor private static func eye(at point: CGPoint, size: CGFloat, turn: Double, opacity: Double, in context: GraphicsContext) {
        guard size > 0.02, opacity > 0.02 else { return }
        var here = context
        here.opacity = opacity
        here.translateBy(x: point.x, y: point.y)
        here.rotate(by: .radians(turn))
        here.scaleBy(x: size, y: size)
        func drop(_ r: CGFloat, _ down: CGFloat) -> Path {
            Path { p in
                p.move(to: CGPoint(x: 0, y: -r * 1.45 + down))
                p.addCurve(to: CGPoint(x: 0, y: r + down), control1: CGPoint(x: r * 1.5, y: -r * 0.35 + down), control2: CGPoint(x: r * 1.05, y: r + down))
                p.addCurve(to: CGPoint(x: 0, y: -r * 1.45 + down), control1: CGPoint(x: -r * 1.05, y: r + down), control2: CGPoint(x: -r * 1.5, y: -r * 0.35 + down))
            }
        }
        here.fill(drop(9.5, 0), with: .color(Palette.highlight))
        here.fill(drop(7, 0.8), with: .color(Palette.accent))
        here.fill(drop(3.2, 1.8), with: .color(.black.opacity(0.72)))
    }

    /// A few barbs thrown off as an eye opens.
    @MainActor private static func burst(at point: CGPoint, _ open: Double, reach: CGFloat, seed: Int, in context: GraphicsContext) {
        let out = CGFloat(ease(open)), fade = 1 - open
        guard fade > 0.02 else { return }
        var barbs = Path(), dots = Path()
        for n in 0..<6 {
            let angle = (Double(n) + Double(seed % 3) / 3) / 6 * 2 * .pi
            let way = CGPoint(x: cos(angle), y: sin(angle))
            let near = reach * 0.7 + 22 * large * out, far = near + 9 * large * CGFloat(fade)
            barbs.move(to: CGPoint(x: point.x + way.x * near, y: point.y + way.y * near))
            barbs.addLine(to: CGPoint(x: point.x + way.x * far, y: point.y + way.y * far))
            let dot = far + 7
            dots.addEllipse(in: CGRect(x: point.x + way.x * dot - 2.2, y: point.y + way.y * dot - 2.2, width: 4.4, height: 4.4))
        }
        var here = context
        here.opacity = fade * 0.8
        here.stroke(barbs, with: .color(Palette.accent), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        here.fill(dots, with: .color(Palette.highlight))
    }

    /// One letter, about its own middle, `tint` of the accent over its ink.
    @MainActor private static func put(_ letter: GreetingWord.Letter, at middle: CGPoint, lift: CGFloat = 0, scale: CGSize, turn: Double,
                                       tint: Double, in context: GraphicsContext) {
        guard scale.width > 0.01, scale.height > 0.01 else { return }
        var here = context
        here.translateBy(x: middle.x + letter.middle.x, y: middle.y + letter.middle.y - lift)
        here.rotate(by: .radians(turn))
        here.scaleBy(x: scale.width, y: scale.height)
        here.translateBy(x: -letter.middle.x, y: -letter.middle.y)
        here.fill(letter.path, with: .color(Palette.ink))
        if tint > 0.01 {
            here.opacity = tint
            here.fill(letter.path, with: .color(Palette.accent))
        }
    }

    /// The small wave that runs along a word at rest. Not along a script
    /// whose letters hold on to each other: it would pull them apart.
    private static func hop(_ since: TimeInterval, _ n: Int, of count: Int, joined: Bool) -> CGFloat {
        guard !joined else { return 0 }
        let t = clamp((since - 1.05 - stagger(n, of: count)) / 0.34)
        return CGFloat(sin(t * .pi)) * 14
    }

    /// The colour that runs along it with the wave.
    private static func sweep(_ since: TimeInterval, _ x: CGFloat, width: CGFloat) -> Double {
        let at = (since - 1.0) / 0.6 * 1.6 - 0.3
        let off = (Double(x / max(1, width)) + 0.5 - at) / 0.16
        return exp(-off * off)
    }

    private static func stagger(_ n: Int, of count: Int) -> TimeInterval { count > 1 ? 0.2 * Double(n) / Double(count - 1) : 0 }
    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    private static func ease(_ x: Double) -> Double { let x = clamp(x); return x * x * (3 - 2 * x) }
    /// Past its size and back.
    private static func spring(_ x: Double) -> CGFloat {
        let x = clamp(x) - 1
        return CGFloat(max(0, 1 + 2.7 * x * x * x + 1.7 * x * x))
    }
}

/// A word as its letters' outlines: shaped whole by Core Text, then cut where
/// the eye sees one letter end, marks with the letter they stand on. In the
/// order they are read, measured from the middle of its baseline.
struct GreetingWord {
    struct Letter {
        let path: Path
        let middle: CGPoint
        let size: CGSize
    }

    let letters: [Letter]
    let width: CGFloat
    /// Its letters are joined: Arabic's, and those hung from a line.
    let joined: Bool

    static let size: CGFloat = 136
    static let widest: CGFloat = 700

    @MainActor private static var made: [String: GreetingWord] = [:]
    @MainActor static func of(_ word: String) -> GreetingWord {
        if let known = made[word] { return known }
        let new = GreetingWord(word)
        made[word] = new
        return new
    }

    init(_ word: String) {
        let font = NSFont.systemFont(ofSize: Self.size, weight: .semibold)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: word, attributes: [.font: font, .kern: -2.4]))
        let text = word as NSString
        var parts: [Int: CGMutablePath] = [:]
        var rightToLeft = false
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run), all = CFRange(location: 0, length: 0)
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count), at = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetPositions(run, all, &places)
            CTRunGetStringIndices(run, all, &at)
            if CTRunGetStatus(run).contains(.rightToLeft) { rightToLeft = true }
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let used = attributes[kCTFontAttributeName as String] else { continue }
            let face = used as! CTFont
            for n in 0..<count {
                guard let outline = CTFontCreatePathForGlyph(face, glyphs[n], nil) else { continue }
                let letter = text.rangeOfComposedCharacterSequence(at: min(at[n], text.length - 1)).location
                let into = parts[letter] ?? CGMutablePath()
                into.addPath(outline, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: places[n].x, ty: -places[n].y))
                parts[letter] = into
            }
        }
        let whole = parts.values.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }
        let fit = whole.isNull ? 1 : min(1, Self.widest / whole.width)
        let set = CGAffineTransform(scaleX: fit, y: fit).translatedBy(x: whole.isNull ? 0 : -whole.midX, y: 0)
        letters = parts.values.map { part in
            let path = Path(part).applying(set), box = path.boundingRect
            return Letter(path: path, middle: CGPoint(x: box.midX, y: box.midY), size: box.size)
        }
        .sorted { rightToLeft ? $0.middle.x > $1.middle.x : $0.middle.x < $1.middle.x }
        width = whole.isNull ? 0 : whole.width * fit
        // Devanagari, Bengali and Assamese, Gurmukhi; Arabic, Urdu, Persian.
        joined = rightToLeft || word.unicodeScalars.contains { (0x0900...0x0A7F).contains($0.value) }
    }
}

/// Whether the window this is in can be seen, any part of it.
private struct WindowSeen: NSViewRepresentable {
    @Binding var seen: Bool

    func makeNSView(context: Context) -> Watcher {
        let view = Watcher()
        view.tell = { now in if seen != now { seen = now } }
        return view
    }

    func updateNSView(_ view: Watcher, context: Context) {}

    final class Watcher: NSView {
        var tell: ((Bool) -> Void)?
        private var watching: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let watching { NotificationCenter.default.removeObserver(watching) }
            watching = nil
            guard let window else { return }
            watching = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
            // A turn later: the view is still being put in place.
            DispatchQueue.main.async { [weak self] in self?.look() }
        }

        private func look() {
            guard let window else { return }
            tell?(window.occlusionState.contains(.visible))
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
