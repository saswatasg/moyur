import SwiftUI

// The art behind a new tab: one picture for each of Moyur's themes, drawn in
// code in the theme's own tones, so a theme is a place and not only a set of
// colours. Warli's village dances in a ring, Kolam's rice-flour line loops
// round its dots, Ajrakh is printed edge to edge, the peacock's feathers
// rise from the corners of Mor pankh.
//
// Vector and seeded: the same picture on every render, at any size, and
// nothing to download. Each keeps to the edges and the foot of the tab,
// with the middle left quiet for the greeting and the address field. The
// plain themes (Plain, Paper, Ink, Pitch black) have none, by design: they
// are the ones for whoever wants nothing extra.

/// One colour of a theme, as plain numbers, so a picture can be kept by its
/// colours as well as its theme.
struct ArtTone: Hashable {
    var r, g, b: Double

    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }

    init(_ colour: NSColor) {
        let c = colour.usingColorSpace(.sRGB) ?? NSColor(white: 0.5, alpha: 1)
        r = Double(c.redComponent); g = Double(c.greenComponent); b = Double(c.blueComponent)
    }

    /// "#RRGGBB".
    init(hex: String) {
        let c = HomeBackground.channels(hex)
        self.init(c.0, c.1, c.2)
    }

    func mixed(_ other: ArtTone, _ t: Double) -> ArtTone {
        ArtTone(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t)
    }

    func colour(_ alpha: Double = 1) -> Color { Color(red: r, green: g, blue: b).opacity(alpha) }

    static let black = ArtTone(0, 0, 0)
    static let white = ArtTone(1, 1, 1)
}

/// A theme's tones for one look: what a picture is painted in.
struct ArtTones: Hashable {
    var ground, window, ink, accent, highlight: ArtTone
    var dark: Bool

    init(ground: ArtTone, window: ArtTone, ink: ArtTone, accent: ArtTone, highlight: ArtTone, dark: Bool) {
        self.ground = ground; self.window = window; self.ink = ink
        self.accent = accent; self.highlight = highlight; self.dark = dark
    }

    /// A theme's tones for the given look.
    init(_ tones: MoyurTheme.Tones, dark: Bool) {
        self.init(ground: ArtTone(tones.page), window: ArtTone(tones.window), ink: ArtTone(tones.ink),
                  accent: ArtTone(tones.accent), highlight: ArtTone(tones.highlight), dark: dark)
    }
}

enum ThemeArt {
    /// The themes drawn for, by id. A theme someone made wears the peacock's
    /// feathers in its own colours.
    static let drawn: Set<String> = ["moyur", "shanta", "shringara", "hasya", "karuna", "veera", "adbhuta",
                                     "kolam", "warli", "ajrakh", "monsoon", "chai", "neem", "holi",
                                     "midnight", "neon"]
    /// The plain ones, left plain.
    static let plain: Set<String> = ["plain", "paper", "ink", "pitchblack"]

    static func has(_ id: String) -> Bool { !plain.contains(id) }

    static func paint(_ id: String, _ g: GraphicsContext, size: CGSize, tones: ArtTones) {
        guard size.width > 1, size.height > 1, has(id) else { return }
        let art = Art(g, size, tones, seed: HomeBackground.seed("art." + id))
        switch id {
        case "shanta": art.shanta()
        case "shringara": art.shringara()
        case "hasya": art.hasya()
        case "karuna": art.karuna()
        case "veera": art.veera()
        case "adbhuta": art.adbhuta()
        case "kolam": art.kolam()
        case "warli": art.warli()
        case "ajrakh": art.ajrakh()
        case "monsoon": art.monsoon()
        case "chai": art.chai()
        case "neem": art.neem()
        case "holi": art.holi()
        case "midnight": art.midnight()
        case "neon": art.neon()
        default: art.morPankh()
        }
    }
}

// MARK: - The canvas

private func plus(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
private func minus(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
private func times(_ a: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
private func length(_ a: CGPoint) -> CGFloat { hypot(a.x, a.y) }
private func unit(_ a: CGPoint) -> CGPoint { let l = max(length(a), 0.0001); return CGPoint(x: a.x / l, y: a.y / l) }
private func turned(_ a: CGPoint, _ angle: CGFloat) -> CGPoint {
    CGPoint(x: a.x * cos(angle) - a.y * sin(angle), y: a.x * sin(angle) + a.y * cos(angle))
}

/// A smooth closed (or open) line through every point, as Catmull-Rom.
private func smooth(_ points: [CGPoint], closed: Bool) -> Path {
    var path = Path()
    let n = points.count
    guard n > 2 else { return path }
    func at(_ i: Int) -> CGPoint { closed ? points[(i % n + n) % n] : points[min(max(i, 0), n - 1)] }
    path.move(to: points[0])
    let last = closed ? n : n - 1
    for i in 0..<last {
        let p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2)
        let c1 = plus(p1, times(minus(p2, p0), 1 / 6))
        let c2 = minus(p2, times(minus(p3, p1), 1 / 6))
        path.addCurve(to: p2, control1: c1, control2: c2)
    }
    if closed { path.closeSubpath() }
    return path
}

private final class Art {
    let g: GraphicsContext
    let w: CGFloat, h: CGFloat
    /// The shorter side: what sizes are measured in.
    let u: CGFloat
    let t: ArtTones
    var rng: Seeded

    init(_ g: GraphicsContext, _ size: CGSize, _ tones: ArtTones, seed: UInt64) {
        self.g = g
        w = size.width
        h = size.height
        u = min(size.width, size.height)
        t = tones
        rng = Seeded(seed)
    }

    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * h) }
    func r(_ range: ClosedRange<CGFloat>) -> CGFloat { CGFloat.random(in: range, using: &rng) }
    func chance(_ odds: Double) -> Bool { Double.random(in: 0...1, using: &rng) < odds }

    /// A context moved to `at`, turned by `angle`, for drawing a shape about
    /// its own origin.
    func placed(_ at: CGPoint, _ angle: CGFloat = 0, _ scale: CGFloat = 1) -> GraphicsContext {
        var c = g
        c.translateBy(x: at.x, y: at.y)
        if angle != 0 { c.rotate(by: .radians(angle)) }
        if scale != 1 { c.scaleBy(x: scale, y: scale) }
        return c
    }

    /// Whether a point is in the quiet middle, where the greeting and the
    /// address field are.
    func quiet(_ q: CGPoint, margin: CGFloat = 0) -> Bool {
        q.x > w * 0.24 - margin && q.x < w * 0.76 + margin && q.y > h * 0.2 - margin && q.y < h * 0.64 + margin
    }

    func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2))
    }

    /// A petal or a leaf about the origin, pointing up: base at the origin,
    /// tip at (0, -length).
    func petal(_ length: CGFloat, _ width: CGFloat, lean: CGFloat = 0) -> Path {
        var p = Path()
        p.move(to: .zero)
        p.addQuadCurve(to: CGPoint(x: lean, y: -length), control: CGPoint(x: width, y: -length * 0.45))
        p.addQuadCurve(to: .zero, control: CGPoint(x: -width + lean * 0.3, y: -length * 0.55))
        p.closeSubpath()
        return p
    }

    /// The middle let fade back to the ground, for a picture that covers
    /// the whole tab.
    func hushMiddle(_ strength: Double = 0.92) {
        let centre = p(0.5, 0.42)
        var c = g
        // Wider than tall, as the greeting and the field are.
        c.translateBy(x: centre.x, y: centre.y)
        c.scaleBy(x: 1, y: 0.62)
        c.fill(Path(CGRect(x: -w, y: -h * 2, width: w * 2, height: h * 4)), with: .radialGradient(
            Gradient(stops: [.init(color: t.ground.colour(strength), location: 0),
                             .init(color: t.ground.colour(strength * 0.92), location: 0.55),
                             .init(color: t.ground.colour(0), location: 1)]),
            center: .zero, startRadius: 0, endRadius: w * 0.5))
    }

    // MARK: Mor pankh: peacock feathers from the corners

    func morPankh() {
        let s = u * 0.085
        feather(base: p(1.04, 1.06), tip: p(0.8, 0.66), bend: 0.08, size: s * 1.08)
        feather(base: p(1.06, 1.02), tip: p(0.92, 0.5), bend: -0.06, size: s)
        feather(base: p(1.08, 0.98), tip: p(1.0, 0.3), bend: -0.1, size: s * 0.9)
        feather(base: p(-0.04, 1.06), tip: p(0.13, 0.7), bend: -0.1, size: s * 0.95)
        feather(base: p(-0.06, 1.0), tip: p(0.03, 0.5), bend: 0.08, size: s * 0.82)
        // One drifting down at the top, small.
        feather(base: p(0.04, -0.02), tip: p(0.16, 0.2), bend: 0.12, size: s * 0.62)
    }

    func feather(base: CGPoint, tip: CGPoint, bend: CGFloat, size s: CGFloat) {
        let along = minus(tip, base)
        let normal = unit(CGPoint(x: -along.y, y: along.x))
        let control = plus(plus(base, times(along, 0.5)), times(normal, bend * length(along)))
        func at(_ k: CGFloat) -> CGPoint {
            let a = times(base, (1 - k) * (1 - k)), b = times(control, 2 * (1 - k) * k), c = times(tip, k * k)
            return plus(plus(a, b), c)
        }
        func direction(_ k: CGFloat) -> CGPoint {
            unit(plus(times(minus(control, base), 2 * (1 - k)), times(minus(tip, control), 2 * k)))
        }
        // The barbs: fine and many, longer toward the eye, sweeping forward.
        var barbs = Path()
        var k: CGFloat = 0.06
        while k < 0.93 {
            let q = at(k), d = direction(k)
            let n = CGPoint(x: -d.y, y: d.x)
            let reach = s * (0.12 + 0.95 * pow(k, 1.4))
            for side: CGFloat in [-1, 1] {
                let end = plus(plus(q, times(n, reach * side)), times(d, reach * 0.9))
                let mid = plus(plus(q, times(n, reach * 0.7 * side)), times(d, reach * 0.15))
                barbs.move(to: q)
                barbs.addQuadCurve(to: end, control: mid)
            }
            k += 0.012
        }
        g.stroke(barbs, with: .color(t.accent.colour(t.dark ? 0.26 : 0.22)), lineWidth: max(0.5, s * 0.011))
        var shaft = Path()
        shaft.move(to: base)
        shaft.addQuadCurve(to: tip, control: control)
        g.stroke(shaft, with: .color(t.highlight.colour(0.5)), lineWidth: max(1, s * 0.03))
        // The eye, along the shaft's last direction.
        let d = direction(1)
        let eye = placed(plus(tip, times(d, s * 0.05)), atan2(d.y, d.x))
        let core = t.dark ? t.window.mixed(.black, 0.35) : t.ink.mixed(t.accent, 0.25)
        eye.fill(ellipse(CGPoint(x: s * 0.1, y: 0), s * 1.02, s * 0.78), with: .color(t.accent.colour(0.16)))
        eye.fill(ellipse(CGPoint(x: s * 0.05, y: 0), s * 0.66, s * 0.5), with: .color(t.highlight.colour(0.62)))
        eye.fill(ellipse(CGPoint(x: s * 0.08, y: 0), s * 0.5, s * 0.38), with: .color(t.accent.colour(0.9)))
        eye.fill(ellipse(CGPoint(x: s * 0.14, y: 0), s * 0.3, s * 0.24), with: .color(core.colour(0.92)))
        eye.fill(ellipse(CGPoint(x: s * 0.2, y: -s * 0.04), s * 0.08, s * 0.07), with: .color(t.highlight.colour(0.7)))
    }

    // MARK: Shanta: a still pond, lotuses and their pads

    func shanta() {
        // The far bank of the pond: a band at the foot with a soft edge.
        var bank = Path()
        bank.move(to: p(0, 0.78))
        var x: CGFloat = 0
        while x <= 1.0001 {
            bank.addLine(to: p(x, 0.78 + sin(x * 9) * 0.006 + sin(x * 23) * 0.003))
            x += 0.02
        }
        bank.addLine(to: p(1, 1)); bank.addLine(to: p(0, 1)); bank.closeSubpath()
        g.fill(bank, with: .linearGradient(Gradient(colors: [t.accent.colour(t.dark ? 0.1 : 0.07), t.accent.colour(t.dark ? 0.16 : 0.12)]),
                                           startPoint: p(0, 0.78), endPoint: p(0, 1)))
        // Ripples.
        for _ in 0..<16 {
            let c = p(r(0.02...0.98), r(0.82...0.98))
            let rx = u * r(0.04...0.14)
            for ring in 0..<3 {
                let k = 1 + CGFloat(ring) * 0.35
                g.stroke(ellipse(c, rx * k, rx * k * 0.16), with: .color(t.accent.colour(0.16 - Double(ring) * 0.04)), lineWidth: 1)
            }
        }
        // Lily pads.
        for _ in 0..<9 {
            let c = p(r(0.03...0.97), r(0.83...0.97))
            let rx = u * r(0.022...0.045)
            let pad = placed(c, r(-0.4...0.4))
            var leaf = ellipse(.zero, rx, rx * 0.36)
            leaf.move(to: .zero); leaf.addLine(to: CGPoint(x: rx, y: -rx * 0.08)); leaf.addLine(to: CGPoint(x: rx, y: rx * 0.08))
            pad.fill(leaf, with: .color(t.accent.colour(0.3)), style: FillStyle(eoFill: true))
        }
        lotus(p(0.17, 0.86), size: u * 0.085)
        lotus(p(0.86, 0.9), size: u * 0.06)
        lotus(p(0.66, 0.95), size: u * 0.04)
        // A bud on its stem.
        var stem = Path()
        stem.move(to: p(0.08, 0.95)); stem.addQuadCurve(to: p(0.07, 0.8), control: p(0.1, 0.87))
        g.stroke(stem, with: .color(t.accent.colour(0.4)), lineWidth: max(1, u * 0.003))
        placed(p(0.07, 0.8), -0.1).fill(petal(u * 0.045, u * 0.016), with: .color(t.accent.colour(0.5)))
    }

    func lotus(_ c: CGPoint, size s: CGFloat) {
        let pink = t.accent.mixed(ArtTone(0.86, 0.46, 0.56), 0.55)
        // Back petals, then front ones, fanned upward.
        for (i, a) in stride(from: -1.25, through: 1.25, by: 0.42).enumerated() {
            let leaf = placed(c, CGFloat(a))
            leaf.fill(petal(s * (i % 2 == 0 ? 0.95 : 1.05), s * 0.32), with: .color(pink.colour(0.34)))
            leaf.stroke(petal(s * (i % 2 == 0 ? 0.95 : 1.05), s * 0.32), with: .color(pink.colour(0.55)), lineWidth: 1)
        }
        for a in stride(from: -0.7, through: 0.7, by: 0.35) {
            let leaf = placed(CGPoint(x: c.x, y: c.y + s * 0.05), CGFloat(a))
            leaf.fill(petal(s * 0.78, s * 0.26), with: .color(pink.colour(0.55)))
            leaf.stroke(petal(s * 0.78, s * 0.26), with: .color(t.ground.colour(0.5)), lineWidth: 1)
        }
        g.fill(ellipse(CGPoint(x: c.x, y: c.y + s * 0.02), s * 0.55, s * 0.12), with: .color(t.accent.colour(0.4)))
    }

    // MARK: Shringara: paisleys and a flowering vine

    func shringara() {
        let s = u * 0.11
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (p(0.06, 0.12), 0.5, 1.15), (p(0.16, 0.05), 2.2, 0.7), (p(0.03, 0.3), -0.4, 0.6), (p(0.2, 0.2), 1.3, 0.45),
            (p(0.93, 0.82), -2.6, 1.15), (p(0.83, 0.92), -1.0, 0.75), (p(0.97, 0.62), 2.8, 0.6), (p(0.78, 0.78), -1.9, 0.45),
        ]
        for (c, angle, k) in corners { paisley(c, angle: angle, size: s * k) }
        // A vine along the foot, with five-petalled flowers.
        var vine = Path()
        vine.move(to: p(0, 0.95))
        var x: CGFloat = 0
        while x <= 0.72 {
            vine.addLine(to: p(x, 0.95 + sin(x * 26) * 0.012))
            x += 0.01
        }
        g.stroke(vine, with: .color(t.accent.colour(0.35)), lineWidth: max(1, u * 0.0025))
        var i: CGFloat = 0.04
        while i < 0.72 {
            let y: CGFloat = 0.95 + sin(i * 26) * 0.012
            flower(p(i, y - 0.02), size: u * 0.018)
            placed(p(i + 0.03, y), 2.2 + sin(i * 9)).fill(petal(u * 0.022, u * 0.008), with: .color(t.accent.colour(0.3)))
            i += 0.06
        }
    }

    func paisley(_ c: CGPoint, angle: CGFloat, size s: CGFloat) {
        func shape(_ k: CGFloat) -> Path {
            var p = Path()
            func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s * k, y: y * s * k) }
            p.move(to: q(0, 0.5))
            p.addCurve(to: q(-0.42, 0.02), control1: q(-0.3, 0.5), control2: q(-0.44, 0.28))
            p.addCurve(to: q(0.12, -0.62), control1: q(-0.4, -0.3), control2: q(-0.12, -0.5))
            p.addCurve(to: q(0.3, -0.86), control1: q(0.25, -0.68), control2: q(0.34, -0.76))
            p.addCurve(to: q(0.38, -0.2), control1: q(0.5, -0.66), control2: q(0.46, -0.4))
            p.addCurve(to: q(0, 0.5), control1: q(0.44, 0.18), control2: q(0.28, 0.5))
            p.closeSubpath()
            return p
        }
        let here = placed(c, angle)
        here.fill(shape(1), with: .color(t.accent.colour(0.16)))
        here.stroke(shape(1), with: .color(t.accent.colour(0.5)), lineWidth: max(1, s * 0.02))
        here.stroke(shape(0.72), with: .color(t.accent.colour(0.4)), style: StrokeStyle(lineWidth: max(1, s * 0.014), dash: [s * 0.04, s * 0.03]))
        here.fill(shape(0.42), with: .color(t.accent.colour(0.3)))
        // Dots round the outside.
        for k in 0..<14 {
            let a = CGFloat(k) / 14 * .pi * 2
            let d = CGPoint(x: cos(a) * s * 0.54, y: sin(a) * s * 0.66 - s * 0.1)
            here.fill(ellipse(d, s * 0.022, s * 0.022), with: .color(t.accent.colour(0.45)))
        }
    }

    func flower(_ c: CGPoint, size s: CGFloat) {
        for k in 0..<5 {
            placed(c, CGFloat(k) / 5 * .pi * 2).fill(petal(s, s * 0.5), with: .color(t.accent.colour(0.42)))
        }
        g.fill(ellipse(c, s * 0.22, s * 0.22), with: .color(t.highlight.mixed(ArtTone(0.95, 0.75, 0.3), 0.6).colour(0.8)))
    }

    // MARK: Hasya: kites on a bright day

    func hasya() {
        // The sun, from the top right.
        let sun = p(0.98, 0.04)
        var rays = Path()
        for k in 0..<28 {
            let a = CGFloat(k) / 28 * .pi * 2
            let inner = u * 0.17, outer = u * (k % 2 == 0 ? 0.27 : 0.23)
            rays.move(to: plus(sun, CGPoint(x: cos(a - 0.05) * inner, y: sin(a - 0.05) * inner)))
            rays.addLine(to: plus(sun, CGPoint(x: cos(a) * outer, y: sin(a) * outer)))
            rays.addLine(to: plus(sun, CGPoint(x: cos(a + 0.05) * inner, y: sin(a + 0.05) * inner)))
        }
        g.fill(rays, with: .color(t.accent.colour(0.22)))
        g.fill(ellipse(sun, u * 0.15, u * 0.15), with: .color(t.accent.colour(0.3)))
        let red = ArtTone(0.86, 0.3, 0.24), teal = ArtTone(0.15, 0.55, 0.56), pink = ArtTone(0.88, 0.35, 0.55)
        let kites: [(CGPoint, CGFloat, CGFloat, ArtTone, CGPoint)] = [
            (p(0.1, 0.18), -0.25, 1.0, red, p(-0.05, 1.05)),
            (p(0.24, 0.08), 0.15, 0.6, teal, p(-0.05, 1.05)),
            (p(0.07, 0.42), 0.3, 0.5, t.accent, p(-0.05, 1.05)),
            (p(0.82, 0.34), 0.2, 0.8, pink, p(1.05, 1.05)),
            (p(0.92, 0.56), -0.15, 0.5, teal, p(1.05, 1.05)),
        ]
        for (c, angle, k, tone, hand) in kites { kite(c, angle: angle, size: u * 0.07 * k, tone: tone, string: hand) }
        // Birds, a few strokes each.
        for _ in 0..<7 {
            let c = p(r(0.3...0.7), r(0.04...0.14))
            let s = u * r(0.008...0.014)
            var bird = Path()
            bird.move(to: CGPoint(x: c.x - s, y: c.y)); bird.addQuadCurve(to: c, control: CGPoint(x: c.x - s * 0.5, y: c.y - s * 0.6))
            bird.addQuadCurve(to: CGPoint(x: c.x + s, y: c.y), control: CGPoint(x: c.x + s * 0.5, y: c.y - s * 0.6))
            g.stroke(bird, with: .color(t.ink.colour(0.35)), lineWidth: 1.2)
        }
    }

    func kite(_ c: CGPoint, angle: CGFloat, size s: CGFloat, tone: ArtTone, string end: CGPoint) {
        // The string first, sagging toward whoever flies it.
        var line = Path()
        let tail = plus(c, turned(CGPoint(x: 0, y: s * 1.1), angle))
        line.move(to: tail)
        line.addQuadCurve(to: end, control: CGPoint(x: (tail.x + end.x) / 2 + (end.x > tail.x ? -1 : 1) * w * 0.05, y: max(tail.y, end.y) - h * 0.05))
        g.stroke(line, with: .color(t.ink.colour(0.22)), lineWidth: 0.8)
        let here = placed(c, angle)
        var body = Path()
        body.move(to: CGPoint(x: 0, y: -s)); body.addLine(to: CGPoint(x: s * 0.9, y: 0))
        body.addLine(to: CGPoint(x: 0, y: s)); body.addLine(to: CGPoint(x: -s * 0.9, y: 0)); body.closeSubpath()
        here.fill(body, with: .color(tone.colour(0.62)))
        var half = Path()
        half.move(to: CGPoint(x: 0, y: -s)); half.addLine(to: CGPoint(x: s * 0.9, y: 0)); half.addLine(to: CGPoint(x: 0, y: s)); half.closeSubpath()
        here.fill(half, with: .color(t.ground.colour(0.22)))
        var spars = Path()
        spars.move(to: CGPoint(x: 0, y: -s)); spars.addLine(to: CGPoint(x: 0, y: s))
        spars.move(to: CGPoint(x: -s * 0.9, y: 0)); spars.addQuadCurve(to: CGPoint(x: s * 0.9, y: 0), control: CGPoint(x: 0, y: -s * 0.5))
        here.stroke(spars, with: .color(t.ink.colour(0.35)), lineWidth: 1)
        var tassel = Path()
        tassel.move(to: CGPoint(x: 0, y: s)); tassel.addLine(to: CGPoint(x: -s * 0.22, y: s * 1.32)); tassel.addLine(to: CGPoint(x: s * 0.22, y: s * 1.32)); tassel.closeSubpath()
        here.fill(tassel, with: .color(tone.colour(0.7)))
    }

    // MARK: Karuna: lamps floating on dark water

    func karuna() {
        let water = t.dark ? t.window.mixed(.black, 0.2) : t.accent.mixed(t.ground, 0.82)
        g.fill(Path(CGRect(x: 0, y: h * 0.8, width: w, height: h * 0.2)), with: .linearGradient(
            Gradient(colors: [water.colour(0), water.colour(0.9)]), startPoint: p(0, 0.76), endPoint: p(0, 0.9)))
        for _ in 0..<26 {
            let y = r(0.84...0.99)
            let x = r(0...1)
            var wave = Path()
            wave.move(to: p(x, y)); wave.addLine(to: p(x + r(0.02...0.08), y))
            g.stroke(wave, with: .color(t.accent.colour(0.18)), lineWidth: 1)
        }
        let flame = ArtTone(1, 0.74, 0.3)
        let lamps: [(CGFloat, CGFloat, CGFloat)] = [(0.08, 0.9, 1), (0.2, 0.86, 0.75), (0.3, 0.94, 1.1), (0.7, 0.92, 0.95),
                                                     (0.8, 0.86, 0.7), (0.92, 0.95, 1.15), (0.5, 0.97, 0.8)]
        for (x, y, k) in lamps { diya(p(x, y), size: u * 0.03 * k, flame: flame) }
        // Petals drifting down.
        let marigold = ArtTone(0.95, 0.6, 0.2), rose = t.accent.mixed(ArtTone(0.85, 0.4, 0.55), 0.5)
        for i in 0..<22 {
            let c = p(r(0...1), r(0...0.5))
            if quiet(c, margin: u * 0.04) { continue }
            placed(c, r(0...6.28)).fill(petal(u * r(0.012...0.02), u * 0.006), with: .color((i % 2 == 0 ? marigold : rose).colour(0.5)))
        }
        // A crescent moon, top left.
        crescent(p(0.12, 0.14), size: u * 0.05, bite: CGPoint(x: 0.4, y: -0.24), tone: flame, alpha: t.dark ? 0.55 : 0.6)
    }

    /// A moon with a bite taken out of it, `bite` in moon widths.
    func crescent(_ c: CGPoint, size s: CGFloat, bite: CGPoint, tone: ArtTone, alpha: Double) {
        g.drawLayer { layer in
            layer.clip(to: ellipse(CGPoint(x: c.x + bite.x * s, y: c.y + bite.y * s), s * 0.92, s * 0.92), options: .inverse)
            layer.fill(ellipse(c, s, s), with: .color(tone.colour(alpha)))
        }
    }

    func diya(_ c: CGPoint, size s: CGFloat, flame: ArtTone) {
        g.fill(ellipse(CGPoint(x: c.x, y: c.y - s), s * 4, s * 3), with: .radialGradient(
            Gradient(colors: [flame.colour(0.32), flame.colour(0)]), center: CGPoint(x: c.x, y: c.y - s), startRadius: 0, endRadius: s * 4))
        // Its light on the water.
        g.fill(ellipse(CGPoint(x: c.x, y: c.y + s * 1.4), s * 0.5, s * 1.6), with: .color(flame.colour(0.2)))
        var bowl = Path()
        bowl.move(to: CGPoint(x: c.x - s, y: c.y)); bowl.addQuadCurve(to: CGPoint(x: c.x + s * 1.25, y: c.y - s * 0.2), control: CGPoint(x: c.x, y: c.y + s * 1.3))
        bowl.addQuadCurve(to: CGPoint(x: c.x - s, y: c.y), control: CGPoint(x: c.x + s * 0.1, y: c.y - s * 0.1))
        let clay = ArtTone(0.62, 0.32, 0.18)
        g.fill(bowl, with: .color(clay.colour(0.85)))
        placed(CGPoint(x: c.x + s * 0.1, y: c.y - s * 0.05)).fill(petal(s * 1.2, s * 0.32), with: .color(flame.colour(0.95)))
        placed(CGPoint(x: c.x + s * 0.1, y: c.y - s * 0.05)).fill(petal(s * 0.6, s * 0.14), with: .color(ArtTone.white.colour(0.8)))
    }

    // MARK: Veera: a sun rising behind the ridges

    func veera() {
        let sun = p(0.84, 0.86)
        var rays = Path()
        for k in 0..<22 {
            let a = -.pi + CGFloat(k) / 21 * .pi
            let spread: CGFloat = 0.035
            rays.move(to: sun)
            rays.addLine(to: plus(sun, CGPoint(x: cos(a - spread) * u * 0.95, y: sin(a - spread) * u * 0.95)))
            rays.addLine(to: plus(sun, CGPoint(x: cos(a + spread) * u * 0.95, y: sin(a + spread) * u * 0.95)))
            rays.closeSubpath()
        }
        g.drawLayer { layer in
            layer.fill(rays, with: .radialGradient(Gradient(colors: [t.accent.colour(0.2), t.accent.colour(0)]),
                                                   center: sun, startRadius: u * 0.1, endRadius: u * 0.95))
        }
        g.fill(ellipse(sun, u * 0.13, u * 0.13), with: .color(t.accent.colour(0.75)))
        g.fill(ellipse(sun, u * 0.2, u * 0.2), with: .color(t.accent.colour(0.12)))
        // Three ridges, the nearest darkest.
        let shades: [Double] = [0.14, 0.3, 0.55]
        for (i, shade) in shades.enumerated() {
            let base = 0.8 + CGFloat(i) * 0.06
            var ridge = Path()
            ridge.move(to: p(0, 1))
            var x: CGFloat = 0
            while x <= 1.02 {
                let peak = abs(sin(x * (5 + CGFloat(i) * 2.3) + CGFloat(i))) * (0.09 - CGFloat(i) * 0.02)
                ridge.addLine(to: p(x, base - peak))
                x += 0.025
            }
            ridge.addLine(to: p(1, 1)); ridge.closeSubpath()
            let tone = t.window.mixed(.black, 0.3).mixed(t.accent, 0.12 - Double(i) * 0.04)
            g.fill(ridge, with: .color(tone.colour(shade + 0.35)))
        }
        // A pair of hawks, high on the left.
        for (c, s) in [(p(0.14, 0.2), u * 0.03), (p(0.22, 0.26), u * 0.02)] {
            var bird = Path()
            bird.move(to: CGPoint(x: c.x - s, y: c.y + s * 0.1)); bird.addQuadCurve(to: c, control: CGPoint(x: c.x - s * 0.5, y: c.y - s * 0.5))
            bird.addQuadCurve(to: CGPoint(x: c.x + s, y: c.y + s * 0.1), control: CGPoint(x: c.x + s * 0.5, y: c.y - s * 0.5))
            g.stroke(bird, with: .color(t.ink.colour(0.45)), lineWidth: 1.6)
        }
    }

    // MARK: Adbhuta: a sky full of stars, a comet and a ringed world

    func adbhuta() {
        for _ in 0..<5 {
            let c = p(r(0...1), r(0...1))
            if quiet(c) { continue }
            g.fill(ellipse(c, u * 0.3, u * 0.22), with: .radialGradient(Gradient(colors: [t.accent.colour(0.08), t.accent.colour(0)]),
                                                                       center: c, startRadius: 0, endRadius: u * 0.3))
        }
        for _ in 0..<240 {
            let c = p(r(0...1), r(0...1))
            let inMiddle = quiet(c)
            if inMiddle && chance(0.7) { continue }
            let s = r(0.4...1.5) * (chance(0.06) ? 1.8 : 1)
            g.fill(ellipse(c, s, s), with: .color(t.ink.colour(Double(r(0.25...0.8)) * (inMiddle ? 0.5 : 1))))
        }
        constellation([p(0.05, 0.12), p(0.1, 0.2), p(0.17, 0.17), p(0.22, 0.26), p(0.15, 0.32), p(0.1, 0.2)])
        constellation([p(0.82, 0.08), p(0.88, 0.14), p(0.95, 0.11), p(0.9, 0.22), p(0.84, 0.28)])
        constellation([p(0.06, 0.72), p(0.12, 0.66), p(0.2, 0.7), p(0.24, 0.8), p(0.16, 0.86)])
        // The comet, coming in from the top right.
        let head = p(0.7, 0.13)
        var tail = Path()
        tail.move(to: head)
        tail.addLine(to: plus(head, CGPoint(x: u * 0.32, y: -u * 0.16)))
        g.stroke(tail, with: .linearGradient(Gradient(colors: [t.ink.colour(0.55), t.ink.colour(0)]),
                                             startPoint: head, endPoint: plus(head, CGPoint(x: u * 0.32, y: -u * 0.16))),
                 style: StrokeStyle(lineWidth: u * 0.008, lineCap: .round))
        g.fill(ellipse(head, u * 0.03, u * 0.03), with: .radialGradient(Gradient(colors: [t.ink.colour(0.9), t.accent.colour(0.3), t.accent.colour(0)]),
                                                                       center: head, startRadius: 0, endRadius: u * 0.03))
        // A ringed world, low on the right.
        let world = p(0.86, 0.84)
        let rr = u * 0.1
        var ring = placed(world, -0.3)
        var back = Path()
        back.addArc(center: .zero, radius: 1, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        ring.scaleBy(x: rr * 1.9, y: rr * 0.5)
        ring.stroke(back, with: .color(t.accent.colour(0.35)), lineWidth: 2 / (rr * 0.5))
        g.fill(ellipse(world, rr, rr), with: .linearGradient(Gradient(colors: [t.accent.colour(0.7), t.window.colour(0.95)]),
                                                             startPoint: CGPoint(x: world.x - rr, y: world.y - rr), endPoint: CGPoint(x: world.x + rr, y: world.y + rr)))
        var front = placed(world, -0.3)
        var near = Path()
        near.addArc(center: .zero, radius: 1, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        front.scaleBy(x: rr * 1.9, y: rr * 0.5)
        front.stroke(near, with: .color(t.accent.colour(0.6)), lineWidth: 2 / (rr * 0.5))
    }

    func constellation(_ stars: [CGPoint]) {
        var line = Path()
        line.addLines(stars)
        g.stroke(line, with: .color(t.accent.colour(0.3)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
        for s in stars { g.fill(ellipse(s, 2.4, 2.4), with: .color(t.ink.colour(0.85))) }
    }

    // MARK: Kolam: one rice-flour line looping round its dots

    func kolam() {
        let d = u * 0.06
        drawKolam(m: 7, n: 6, at: p(0.06, 0.94), spacing: d, ink: t.ink, alpha: 0.55)
        drawKolam(m: 5, n: 4, at: p(0.9, 0.18), spacing: d * 0.85, ink: t.ink, alpha: 0.42)
        drawKolam(m: 3, n: 2, at: p(0.88, 0.84), spacing: d * 0.8, ink: t.accent, alpha: 0.7)
        drawKolam(m: 3, n: 4, at: p(0.1, 0.12), spacing: d * 0.6, ink: t.accent, alpha: 0.55)
        // A border of dots along the foot.
        var x: CGFloat = 0.32
        while x < 0.74 {
            g.fill(ellipse(p(x, 0.965), 1.8, 1.8), with: .color(t.ink.colour(0.4)))
            x += 0.012
        }
    }

    /// A sikku kolam: dots on an m × n grid, turned on its point, and one
    /// line weaving between them, crossing itself in the gaps and turning
    /// back round the outer dots. With
    /// m and n sharing no factor it is a single unbroken line, as a kolam
    /// should be.
    func drawKolam(m: Int, n: Int, at centre: CGPoint, spacing d: CGFloat, ink: ArtTone, alpha: Double) {
        // Grid space doubled, so every point is whole: dots at odd pairs,
        // the gaps between them where one is odd and the other even.
        func screen(_ q: CGPoint) -> CGPoint {
            let gx = (q.x - CGFloat(m)) * d / 2, gy = (q.y - CGFloat(n)) * d / 2
            let a = CGFloat.pi / 4
            return CGPoint(x: centre.x + gx * cos(a) - gy * sin(a), y: centre.y + gx * sin(a) + gy * cos(a))
        }
        var route: [CGPoint] = []
        var x = 2, y = 1, dx = 1, dy = 1
        let start = (x, y, dx, dy)
        repeat {
            route.append(CGPoint(x: CGFloat(x), y: CGFloat(y)))
            x += dx; y += dy
            if x == 0 || x == 2 * m { dx = -dx }
            if y == 0 || y == 2 * n { dy = -dy }
        } while (x, y, dx, dy) != start && route.count < 4000
        // Each step bows away from the dot it passes, so the strands cross
        // between the dots and each dot sits in a rounded diamond; at an
        // edge the line runs along it, round the outer dot.
        let bow: CGFloat = 0.24
        func onEdge(_ q: CGPoint) -> (Bool, Bool) {
            (q.y == 0 || q.y == CGFloat(2 * n), q.x == 0 || q.x == CGFloat(2 * m))
        }
        func tangent(_ q: CGPoint, _ v: CGPoint, _ turn: CGFloat) -> CGPoint {
            let (flat, upright) = onEdge(q)
            if flat { return CGPoint(x: v.x > 0 ? 1 : -1, y: 0) }
            if upright { return CGPoint(x: 0, y: v.y > 0 ? 1 : -1) }
            return turned(v, turn)
        }
        var line = Path()
        line.move(to: screen(route[0]))
        for (i, from) in route.enumerated() {
            let to = route[(i + 1) % route.count]
            // The dot both are beside: of the two corners, the odd one.
            let a = CGPoint(x: from.x, y: to.y), b = CGPoint(x: to.x, y: from.y)
            let dot = Int(a.x) % 2 != 0 && Int(a.y) % 2 != 0 ? a : b
            let v = unit(minus(to, from))
            let side: CGFloat = v.x * (dot.y - from.y) - v.y * (dot.x - from.x) > 0 ? 1 : -1
            let reach = length(minus(to, from)) * 0.42
            let c1 = plus(from, times(tangent(from, v, -side * bow), reach))
            let c2 = minus(to, times(tangent(to, v, side * bow), reach))
            line.addCurve(to: screen(to), control1: screen(c1), control2: screen(c2))
        }
        line.closeSubpath()
        g.stroke(line, with: .color(ink.colour(alpha)), style: StrokeStyle(lineWidth: max(1.2, d * 0.06), lineCap: .round, lineJoin: .round))
        for i in 0..<m {
            for j in 0..<n {
                let c = screen(CGPoint(x: CGFloat(2 * i + 1), y: CGFloat(2 * j + 1)))
                g.fill(ellipse(c, d * 0.07, d * 0.07), with: .color(ink.colour(alpha)))
            }
        }
    }

    // MARK: Warli: the village, its dance and its work, in white on earth

    func warli() {
        let white = t.ink
        let a = 0.7
        // The ground line, and a second one of dots under it.
        var ground = Path()
        ground.move(to: p(0, 0.94)); ground.addLine(to: p(1, 0.94))
        g.stroke(ground, with: .color(white.colour(a * 0.5)), lineWidth: 1.2)
        var x: CGFloat = 0.005
        while x < 1 {
            g.fill(ellipse(p(x, 0.965), 1.4, 1.4), with: .color(white.colour(a * 0.5)))
            x += 0.01
        }
        // The tarpa dance: a ring of dancers, hand in hand, round the
        // player, low on the left.
        let ring = p(0.13, 0.86)
        let radius = u * 0.2
        let dancers = 18
        for k in 0..<dancers {
            let angle = CGFloat(k) / CGFloat(dancers) * .pi * 2
            let foot = CGPoint(x: ring.x + cos(angle) * radius * 0.62, y: ring.y + sin(angle) * radius * 0.62)
            figure(at: foot, height: radius * 0.42, angle: angle + .pi / 2, arms: .linked, alpha: a)
        }
        figure(at: CGPoint(x: ring.x, y: ring.y + radius * 0.12), height: radius * 0.5, angle: 0, arms: .playing, alpha: a)
        // Huts, trees, and people at their work along the foot.
        hut(p(0.36, 0.94), size: u * 0.07, alpha: a)
        tree(p(0.44, 0.94), size: u * 0.13, alpha: a)
        figure(at: p(0.5, 0.94), height: u * 0.06, angle: 0, arms: .carrying, alpha: a)
        figure(at: p(0.54, 0.94), height: u * 0.055, angle: 0, arms: .carrying, alpha: a)
        hut(p(0.6, 0.94), size: u * 0.06, alpha: a)
        figure(at: p(0.67, 0.94), height: u * 0.058, angle: 0, arms: .waving, alpha: a)
        tree(p(0.74, 0.94), size: u * 0.16, alpha: a)
        hut(p(0.83, 0.94), size: u * 0.08, alpha: a)
        figure(at: p(0.9, 0.94), height: u * 0.06, angle: 0, arms: .carrying, alpha: a)
        tree(p(0.96, 0.94), size: u * 0.12, alpha: a)
        // The sun, with its short rays, and birds across the top.
        let sun = p(0.9, 0.14)
        g.fill(ellipse(sun, u * 0.035, u * 0.035), with: .color(white.colour(a * 0.8)))
        var rays = Path()
        for k in 0..<16 {
            let angle = CGFloat(k) / 16 * .pi * 2
            rays.move(to: plus(sun, CGPoint(x: cos(angle) * u * 0.05, y: sin(angle) * u * 0.05)))
            rays.addLine(to: plus(sun, CGPoint(x: cos(angle) * u * 0.07, y: sin(angle) * u * 0.07)))
        }
        g.stroke(rays, with: .color(white.colour(a * 0.8)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        for k in 0..<9 {
            let c = p(0.06 + CGFloat(k) * 0.025 + r(-0.008...0.008), 0.12 + sin(CGFloat(k)) * 0.03)
            let s = u * 0.01
            var bird = Path()
            bird.move(to: CGPoint(x: c.x - s, y: c.y - s * 0.4)); bird.addLine(to: c); bird.addLine(to: CGPoint(x: c.x + s, y: c.y - s * 0.4))
            g.stroke(bird, with: .color(white.colour(a * 0.7)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        }
        // A painted border of triangles at the very top.
        var border = Path()
        var bx: CGFloat = 0
        while bx < 1 {
            border.move(to: p(bx, 0.02)); border.addLine(to: p(bx + 0.008, 0.035)); border.addLine(to: p(bx + 0.016, 0.02))
            bx += 0.016
        }
        g.stroke(border, with: .color(white.colour(a * 0.45)), lineWidth: 1.1)
    }

    enum Arms { case linked, playing, carrying, waving }

    /// A Warli figure: a circle for the head, two triangles meeting at the
    /// waist, sticks for the limbs. Feet at `foot`, standing up along
    /// `angle` (0 is upright).
    func figure(at foot: CGPoint, height s: CGFloat, angle: CGFloat, arms: Arms, alpha: Double) {
        let c = placed(foot, angle)
        let white = t.ink.colour(alpha)
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: -y * s) }
        var body = Path()
        body.move(to: q(-0.17, 0.76)); body.addLine(to: q(0.17, 0.76)); body.addLine(to: q(0, 0.5)); body.closeSubpath()
        body.move(to: q(0, 0.5)); body.addLine(to: q(0.15, 0.26)); body.addLine(to: q(-0.15, 0.26)); body.closeSubpath()
        c.fill(body, with: .color(white))
        c.fill(Path(ellipseIn: CGRect(origin: q(-0.085, 0.97), size: CGSize(width: 0.17 * s, height: 0.17 * s))), with: .color(white))
        var limbs = Path()
        limbs.move(to: q(-0.1, 0.26)); limbs.addLine(to: q(-0.16, 0.12)); limbs.addLine(to: q(-0.12, 0))
        limbs.move(to: q(0.1, 0.26)); limbs.addLine(to: q(0.18, 0.13)); limbs.addLine(to: q(0.16, 0))
        switch arms {
        case .linked:
            limbs.move(to: q(-0.16, 0.74)); limbs.addLine(to: q(-0.32, 0.6)); limbs.addLine(to: q(-0.42, 0.66))
            limbs.move(to: q(0.16, 0.74)); limbs.addLine(to: q(0.32, 0.6)); limbs.addLine(to: q(0.42, 0.66))
        case .playing:
            limbs.move(to: q(-0.16, 0.74)); limbs.addLine(to: q(-0.1, 0.6)); limbs.addLine(to: q(0.12, 0.66))
            limbs.move(to: q(0.16, 0.74)); limbs.addLine(to: q(0.26, 0.62)); limbs.addLine(to: q(0.18, 0.66))
            // The tarpa, a long horn held up and out.
            var horn = Path()
            horn.move(to: q(0.05, 0.8)); horn.addQuadCurve(to: q(0.5, 1.05), control: q(0.3, 0.8))
            c.stroke(horn, with: .color(white), style: StrokeStyle(lineWidth: max(1.2, s * 0.05), lineCap: .round))
            c.fill(Path(ellipseIn: CGRect(origin: q(0.42, 1.14), size: CGSize(width: 0.18 * s, height: 0.18 * s))), with: .color(white))
        case .carrying:
            limbs.move(to: q(-0.16, 0.74)); limbs.addLine(to: q(-0.2, 0.92)); limbs.addLine(to: q(-0.08, 1.06))
            limbs.move(to: q(0.16, 0.74)); limbs.addLine(to: q(0.24, 0.55)); limbs.addLine(to: q(0.22, 0.42))
            // A pot on the head.
            c.fill(Path(ellipseIn: CGRect(origin: q(-0.1, 1.2), size: CGSize(width: 0.2 * s, height: 0.16 * s))), with: .color(white))
        case .waving:
            limbs.move(to: q(-0.16, 0.74)); limbs.addLine(to: q(-0.3, 0.9)); limbs.addLine(to: q(-0.28, 1.08))
            limbs.move(to: q(0.16, 0.74)); limbs.addLine(to: q(0.3, 0.6)); limbs.addLine(to: q(0.36, 0.44))
        }
        c.stroke(limbs, with: .color(white), style: StrokeStyle(lineWidth: max(1.1, s * 0.045), lineCap: .round, lineJoin: .round))
    }

    func hut(_ foot: CGPoint, size s: CGFloat, alpha: Double) {
        let white = t.ink.colour(alpha)
        var walls = Path()
        walls.addRect(CGRect(x: foot.x - s * 0.5, y: foot.y - s * 0.6, width: s, height: s * 0.6))
        var roof = Path()
        roof.move(to: CGPoint(x: foot.x - s * 0.72, y: foot.y - s * 0.6)); roof.addLine(to: CGPoint(x: foot.x, y: foot.y - s * 1.12))
        roof.addLine(to: CGPoint(x: foot.x + s * 0.72, y: foot.y - s * 0.6)); roof.closeSubpath()
        g.stroke(walls, with: .color(white), lineWidth: 1.4)
        g.fill(roof, with: .color(white))
        g.fill(Path(CGRect(x: foot.x - s * 0.12, y: foot.y - s * 0.34, width: s * 0.24, height: s * 0.34)), with: .color(white))
        // Dots round the walls, as painted.
        var k: CGFloat = 0
        while k <= 1 {
            g.fill(ellipse(CGPoint(x: foot.x - s * 0.5 + k * s, y: foot.y - s * 0.66), 1.2, 1.2), with: .color(white))
            k += 0.1
        }
    }

    func tree(_ foot: CGPoint, size s: CGFloat, alpha: Double) {
        let white = t.ink.colour(alpha)
        var trunk = Path()
        trunk.move(to: foot); trunk.addLine(to: CGPoint(x: foot.x, y: foot.y - s))
        for k in 0..<6 {
            let y = foot.y - s * (0.35 + CGFloat(k) * 0.11)
            let reach = s * (0.42 - CGFloat(k) * 0.05)
            trunk.move(to: CGPoint(x: foot.x, y: y)); trunk.addLine(to: CGPoint(x: foot.x - reach, y: y - reach * 0.55))
            trunk.move(to: CGPoint(x: foot.x, y: y)); trunk.addLine(to: CGPoint(x: foot.x + reach, y: y - reach * 0.55))
            for side: CGFloat in [-1, 1] {
                var j: CGFloat = 0.3
                while j <= 1 {
                    let leaf = CGPoint(x: foot.x + side * reach * j, y: y - reach * 0.55 * j - s * 0.03)
                    g.fill(ellipse(leaf, s * 0.018, s * 0.03), with: .color(white))
                    j += 0.23
                }
            }
        }
        g.stroke(trunk, with: .color(white), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    // MARK: Ajrakh: block print, edge to edge, with its borders

    func ajrakh() {
        let s = u * 0.12
        let madder = t.accent, white = t.ink
        var row = 0
        var y: CGFloat = -s * 0.5
        while y < h + s {
            var x: CGFloat = row % 2 == 0 ? 0 : s / 2
            while x < w + s {
                rosette(CGPoint(x: x, y: y), size: s * 0.42, red: madder, white: white)
                // A small four-petalled flower between.
                let between = CGPoint(x: x + s / 2, y: y)
                for k in 0..<4 {
                    placed(between, CGFloat(k) * .pi / 2).fill(petal(s * 0.12, s * 0.05), with: .color(white.colour(0.14)))
                }
                x += s
            }
            y += s / 2
            row += 1
        }
        hushMiddle(1)
        // The borders, top and foot: bands of red with a white zigzag.
        for top in [true, false] {
            let band = CGRect(x: 0, y: top ? 0 : h - s * 0.55, width: w, height: s * 0.55)
            g.fill(Path(band), with: .color(madder.colour(0.32)))
            var zig = Path()
            var bx: CGFloat = 0
            zig.move(to: CGPoint(x: 0, y: band.midY))
            while bx < w {
                zig.addLine(to: CGPoint(x: bx + s * 0.1, y: band.midY - s * 0.1))
                zig.addLine(to: CGPoint(x: bx + s * 0.2, y: band.midY + s * 0.1))
                bx += s * 0.2
            }
            g.stroke(zig, with: .color(white.colour(0.45)), lineWidth: 1.4)
            var rule = Path()
            rule.move(to: CGPoint(x: 0, y: top ? band.maxY : band.minY)); rule.addLine(to: CGPoint(x: w, y: top ? band.maxY : band.minY))
            g.stroke(rule, with: .color(white.colour(0.4)), lineWidth: 1)
        }
    }

    func rosette(_ c: CGPoint, size s: CGFloat, red: ArtTone, white: ArtTone) {
        let here = placed(c)
        var star = Path()
        for k in 0..<16 {
            let a = CGFloat(k) / 16 * .pi * 2
            let reach = k % 2 == 0 ? s : s * 0.62
            let q = CGPoint(x: cos(a) * reach, y: sin(a) * reach)
            k == 0 ? star.move(to: q) : star.addLine(to: q)
        }
        star.closeSubpath()
        here.fill(star, with: .color(red.colour(0.2)))
        here.stroke(star, with: .color(white.colour(0.16)), lineWidth: 1)
        here.fill(ellipse(.zero, s * 0.34, s * 0.34), with: .color(white.colour(0.13)))
        here.fill(ellipse(.zero, s * 0.14, s * 0.14), with: .color(red.colour(0.4)))
    }

    // MARK: Monsoon: rain on the glass

    func monsoon() {
        // Clouds along the top.
        for i in 0..<12 {
            let c = p(CGFloat(i) / 11 + r(-0.03...0.03), r(-0.02...0.06))
            g.fill(ellipse(c, u * r(0.08...0.15), u * r(0.05...0.08)), with: .color(t.accent.colour(t.dark ? 0.12 : 0.1)))
        }
        // Streaks of rain, slanting.
        var rain = Path()
        for _ in 0..<160 {
            let c = p(r(0...1), r(0...1))
            if quiet(c) && chance(0.85) { continue }
            let l = u * r(0.02...0.06)
            rain.move(to: c); rain.addLine(to: CGPoint(x: c.x - l * 0.25, y: c.y + l))
        }
        g.stroke(rain, with: .color(t.accent.colour(0.24)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        // Drops on the glass, with a trail and a glint.
        for _ in 0..<70 {
            let c = p(r(0...1), r(0...1))
            if quiet(c, margin: u * 0.02) { continue }
            let s = u * r(0.004...0.014)
            if chance(0.4) {
                var trail = Path()
                trail.move(to: CGPoint(x: c.x, y: c.y - s)); trail.addLine(to: CGPoint(x: c.x + r(-2...2), y: c.y - s * r(4...10)))
                g.stroke(trail, with: .linearGradient(Gradient(colors: [t.accent.colour(0.16), t.accent.colour(0)]),
                                                      startPoint: CGPoint(x: c.x, y: c.y - s), endPoint: CGPoint(x: c.x, y: c.y - s * 10)),
                         style: StrokeStyle(lineWidth: s * 0.5, lineCap: .round))
            }
            g.fill(ellipse(c, s, s * 1.15), with: .color(t.accent.colour(0.2)))
            g.stroke(ellipse(c, s, s * 1.15), with: .color(t.accent.colour(0.35)), lineWidth: 0.8)
            g.fill(ellipse(CGPoint(x: c.x - s * 0.35, y: c.y - s * 0.4), s * 0.25, s * 0.25), with: .color(ArtTone.white.colour(t.dark ? 0.35 : 0.8)))
        }
        // Puddles at the foot, ringing.
        for _ in 0..<7 {
            let c = p(r(0.02...0.98), r(0.9...0.98))
            for ring in 0..<3 {
                let k = 1 + CGFloat(ring) * 0.5
                g.stroke(ellipse(c, u * 0.03 * k, u * 0.007 * k), with: .color(t.accent.colour(0.3 - Double(ring) * 0.08)), lineWidth: 1)
            }
        }
    }

    // MARK: Chai: an evening cup, its steam, the kettle

    func chai() {
        let tea = t.accent, clay = t.accent.mixed(ArtTone(0.55, 0.3, 0.18), 0.4)
        // The evening sun behind, low.
        g.fill(ellipse(p(0.82, 0.78), u * 0.26, u * 0.26), with: .radialGradient(
            Gradient(colors: [tea.colour(0.18), tea.colour(0)]), center: p(0.82, 0.78), startRadius: 0, endRadius: u * 0.26))
        // A table's edge.
        g.fill(Path(CGRect(x: 0, y: h * 0.93, width: w, height: h * 0.07)), with: .color(tea.colour(0.12)))
        var edge = Path()
        edge.move(to: p(0, 0.93)); edge.addLine(to: p(1, 0.93))
        g.stroke(edge, with: .color(tea.colour(0.3)), lineWidth: 1)
        // Two cutting-chai glasses, and their steam.
        for (x, k) in [(CGFloat(0.8), CGFloat(1)), (0.88, 0.85)] {
            let foot = p(x, 0.93)
            let s = u * 0.07 * k
            var glass = Path()
            glass.move(to: CGPoint(x: foot.x - s * 0.36, y: foot.y)); glass.addLine(to: CGPoint(x: foot.x - s * 0.5, y: foot.y - s * 1.2))
            glass.addLine(to: CGPoint(x: foot.x + s * 0.5, y: foot.y - s * 1.2)); glass.addLine(to: CGPoint(x: foot.x + s * 0.36, y: foot.y)); glass.closeSubpath()
            var full = Path()
            full.move(to: CGPoint(x: foot.x - s * 0.36, y: foot.y)); full.addLine(to: CGPoint(x: foot.x - s * 0.46, y: foot.y - s * 0.9))
            full.addLine(to: CGPoint(x: foot.x + s * 0.46, y: foot.y - s * 0.9)); full.addLine(to: CGPoint(x: foot.x + s * 0.36, y: foot.y)); full.closeSubpath()
            g.fill(full, with: .color(tea.colour(0.55)))
            g.stroke(glass, with: .color(t.ink.colour(0.4)), lineWidth: 1.2)
            var ribs = Path()
            for j in 1..<6 {
                let fx = CGFloat(j) / 6
                ribs.move(to: CGPoint(x: foot.x - s * 0.36 + fx * s * 0.72, y: foot.y))
                ribs.addLine(to: CGPoint(x: foot.x - s * 0.5 + fx * s, y: foot.y - s * 1.2))
            }
            g.stroke(ribs, with: .color(t.ink.colour(0.14)), lineWidth: 1)
            steam(from: CGPoint(x: foot.x, y: foot.y - s * 1.3), height: s * 2.6)
        }
        // The kettle, on the left.
        let k = p(0.12, 0.93)
        let s = u * 0.12
        var pot = Path()
        pot.move(to: CGPoint(x: k.x - s * 0.5, y: k.y))
        pot.addCurve(to: CGPoint(x: k.x - s * 0.36, y: k.y - s * 0.72), control1: CGPoint(x: k.x - s * 0.62, y: k.y - s * 0.3), control2: CGPoint(x: k.x - s * 0.6, y: k.y - s * 0.6))
        pot.addLine(to: CGPoint(x: k.x + s * 0.36, y: k.y - s * 0.72))
        pot.addCurve(to: CGPoint(x: k.x + s * 0.5, y: k.y), control1: CGPoint(x: k.x + s * 0.6, y: k.y - s * 0.6), control2: CGPoint(x: k.x + s * 0.62, y: k.y - s * 0.3))
        pot.closeSubpath()
        g.fill(pot, with: .color(clay.colour(0.5)))
        var spout = Path()
        spout.move(to: CGPoint(x: k.x + s * 0.45, y: k.y - s * 0.3)); spout.addQuadCurve(to: CGPoint(x: k.x + s * 0.85, y: k.y - s * 0.75), control: CGPoint(x: k.x + s * 0.8, y: k.y - s * 0.3))
        g.stroke(spout, with: .color(clay.colour(0.5)), style: StrokeStyle(lineWidth: s * 0.08, lineCap: .round))
        var handle = Path()
        handle.addArc(center: CGPoint(x: k.x, y: k.y - s * 0.78), radius: s * 0.32, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
        g.stroke(handle, with: .color(clay.colour(0.5)), lineWidth: s * 0.04)
        steam(from: CGPoint(x: k.x + s * 0.88, y: k.y - s * 0.8), height: s * 1.6)
        // Cardamom and a few leaves scattered on the table.
        for _ in 0..<9 {
            let c = p(r(0.25...0.7), r(0.95...0.99))
            placed(c, r(0...3.14)).fill(ellipse(.zero, u * 0.008, u * 0.004), with: .color(ArtTone(0.45, 0.55, 0.3).colour(0.55)))
        }
    }

    func steam(from base: CGPoint, height s: CGFloat) {
        for k in 0..<3 {
            var curl = Path()
            let off = CGFloat(k - 1) * s * 0.12
            curl.move(to: CGPoint(x: base.x + off, y: base.y))
            curl.addCurve(to: CGPoint(x: base.x + off + s * 0.05, y: base.y - s),
                          control1: CGPoint(x: base.x + off + s * 0.2, y: base.y - s * 0.3),
                          control2: CGPoint(x: base.x + off - s * 0.2, y: base.y - s * 0.65))
            g.stroke(curl, with: .linearGradient(Gradient(colors: [t.ink.colour(0.32), t.ink.colour(0)]),
                                                 startPoint: base, endPoint: CGPoint(x: base.x, y: base.y - s)),
                     style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }

    // MARK: Neem: branches of leaflets from two corners

    func neem() {
        branch(from: p(-0.02, -0.02), toward: p(0.3, 0.16), size: u * 0.4, flip: false)
        branch(from: p(-0.03, 0.12), toward: p(0.18, 0.4), size: u * 0.3, flip: true)
        branch(from: p(1.02, 1.02), toward: p(0.7, 0.82), size: u * 0.42, flip: true)
        branch(from: p(1.03, 0.86), toward: p(0.84, 0.6), size: u * 0.28, flip: false)
        // A few fallen leaflets.
        for _ in 0..<10 {
            let c = p(r(0...1), r(0.9...0.99))
            placed(c, r(-1.5...1.5)).fill(petal(u * 0.03, u * 0.007, lean: u * 0.004), with: .color(t.accent.colour(0.25)))
        }
    }

    func branch(from base: CGPoint, toward end: CGPoint, size s: CGFloat, flip: Bool) {
        let along = minus(end, base)
        let normal = unit(CGPoint(x: -along.y, y: along.x))
        let control = plus(plus(base, times(along, 0.5)), times(normal, (flip ? -1 : 1) * length(along) * 0.15))
        var stem = Path()
        stem.move(to: base); stem.addQuadCurve(to: end, control: control)
        g.stroke(stem, with: .color(t.accent.mixed(ArtTone(0.4, 0.3, 0.2), 0.4).colour(0.45)), style: StrokeStyle(lineWidth: max(1.5, s * 0.012), lineCap: .round))
        func at(_ k: CGFloat) -> CGPoint {
            plus(plus(times(base, (1 - k) * (1 - k)), times(control, 2 * (1 - k) * k)), times(end, k * k))
        }
        // Compound leaves along it, each a rachis with paired leaflets.
        var k: CGFloat = 0.2
        var side: CGFloat = 1
        while k <= 1.0001 {
            let q = at(k)
            let d = unit(minus(at(min(k + 0.02, 1)), at(max(k - 0.02, 0))))
            let out = turned(d, side * 0.8)
            leaf(from: q, direction: out, size: s * 0.42 * (1.1 - k * 0.4))
            side = -side
            k += 0.16
        }
        leaf(from: end, direction: unit(along), size: s * 0.4)
    }

    func leaf(from base: CGPoint, direction d: CGPoint, size s: CGFloat) {
        let tip = plus(base, times(d, s))
        var rachis = Path()
        rachis.move(to: base); rachis.addLine(to: tip)
        g.stroke(rachis, with: .color(t.accent.colour(0.4)), lineWidth: 1)
        let angle = atan2(d.y, d.x) + .pi / 2
        var k: CGFloat = 0.18
        var i = 0
        while k <= 0.95 {
            let q = plus(base, times(d, s * k))
            let shade = i % 3 == 0 ? t.accent.mixed(t.ground, 0.25) : t.accent
            for side: CGFloat in [-1, 1] {
                let leaflet = placed(q, angle + side * 1.05)
                leaflet.fill(petal(s * 0.24, s * 0.05, lean: side * s * 0.03), with: .color(shade.colour(t.dark ? 0.42 : 0.38)))
            }
            k += 0.11
            i += 1
        }
        placed(tip, angle).fill(petal(s * 0.22, s * 0.05), with: .color(t.accent.colour(0.4)))
    }

    // MARK: Holi: clouds of colour and its splashes

    func holi() {
        let colours = [t.accent, ArtTone(0.98, 0.78, 0.2), ArtTone(0.2, 0.7, 0.85), ArtTone(0.45, 0.78, 0.35),
                       ArtTone(0.98, 0.5, 0.2), ArtTone(0.55, 0.35, 0.85)]
        let clouds: [(CGPoint, CGFloat, Int)] = [
            (p(0.02, 0.06), 0.3, 0), (p(0.2, -0.02), 0.2, 1), (p(-0.02, 0.36), 0.18, 2),
            (p(0.98, 0.94), 0.32, 3), (p(0.78, 1.02), 0.2, 5), (p(1.02, 0.62), 0.18, 4),
            (p(0.04, 0.98), 0.2, 2), (p(0.96, 0.04), 0.18, 1),
        ]
        for (c, size, i) in clouds {
            let tone = colours[i % colours.count]
            for _ in 0..<5 {
                let q = plus(c, CGPoint(x: u * r(-0.08...0.08), y: u * r(-0.08...0.08)))
                let rr = u * size * r(0.6...1)
                g.fill(ellipse(q, rr, rr * 0.85), with: .radialGradient(Gradient(colors: [tone.colour(0.3), tone.colour(0)]),
                                                                        center: q, startRadius: 0, endRadius: rr))
            }
            // The splash: dots thrown outward.
            for _ in 0..<26 {
                let a = r(0...6.28)
                let reach = u * size * r(0.6...1.5)
                let q = plus(c, CGPoint(x: cos(a) * reach, y: sin(a) * reach))
                if quiet(q, margin: u * 0.03) { continue }
                let s = u * r(0.002...0.008)
                g.fill(ellipse(q, s, s), with: .color(tone.colour(0.55)))
            }
        }
    }

    // MARK: Midnight: a moon, the stars, hills asleep

    func midnight() {
        for _ in 0..<170 {
            let c = p(r(0...1), r(0...0.8))
            if quiet(c) && chance(0.75) { continue }
            let s = r(0.4...1.3)
            g.fill(ellipse(c, s, s), with: .color(t.ink.colour(Double(r(0.2...0.7)))))
        }
        for _ in 0..<6 {
            let c = p(r(0...1), r(0...0.5))
            if quiet(c, margin: u * 0.05) { continue }
            var twinkle = Path()
            let s = u * r(0.008...0.014)
            twinkle.move(to: CGPoint(x: c.x - s, y: c.y)); twinkle.addLine(to: CGPoint(x: c.x + s, y: c.y))
            twinkle.move(to: CGPoint(x: c.x, y: c.y - s)); twinkle.addLine(to: CGPoint(x: c.x, y: c.y + s))
            g.stroke(twinkle, with: .color(t.ink.colour(0.6)), lineWidth: 1)
        }
        let moon = p(0.84, 0.16)
        g.fill(ellipse(moon, u * 0.16, u * 0.16), with: .radialGradient(Gradient(colors: [t.accent.colour(0.16), t.accent.colour(0)]),
                                                                       center: moon, startRadius: 0, endRadius: u * 0.16))
        crescent(moon, size: u * 0.055, bite: CGPoint(x: -0.44, y: -0.26), tone: t.ink, alpha: 0.85)
        // Hills, two layers, darker than the night.
        for i in 0..<2 {
            var hill = Path()
            hill.move(to: p(0, 1))
            var x: CGFloat = 0
            while x <= 1.02 {
                let y = 0.86 + CGFloat(i) * 0.05 - (sin(x * (3.2 + CGFloat(i)) + CGFloat(i) * 2) * 0.04 + 0.02)
                hill.addLine(to: p(x, y))
                x += 0.02
            }
            hill.addLine(to: p(1, 1)); hill.closeSubpath()
            g.fill(hill, with: .color(t.window.mixed(.black, 0.25 + Double(i) * 0.2).colour(0.8)))
        }
        // A few windows lit in the hills.
        for _ in 0..<6 {
            let c = p(r(0.05...0.95), r(0.93...0.97))
            g.fill(Path(CGRect(x: c.x, y: c.y, width: 3, height: 3)), with: .color(ArtTone(1, 0.8, 0.45).colour(0.7)))
        }
    }

    // MARK: Neon: a grid to the horizon, a sun cut in bands

    func neon() {
        let pink = t.accent, cyan = ArtTone(0.2, 0.9, 1)
        let horizon = h * 0.74
        // The sun on the horizon, banded.
        let sun = CGPoint(x: w * 0.5, y: horizon)
        let rr = u * 0.17
        g.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: horizon)))
            layer.fill(ellipse(sun, rr, rr), with: .linearGradient(Gradient(colors: [ArtTone(1, 0.8, 0.3).colour(0.7), pink.colour(0.7)]),
                                                                   startPoint: CGPoint(x: sun.x, y: sun.y - rr), endPoint: sun))
            var k: CGFloat = 0.25
            while k < 1 {
                let y = sun.y - rr * (1 - k)
                layer.fill(Path(CGRect(x: sun.x - rr, y: y, width: rr * 2, height: rr * 0.035 * (1 + k * 2))), with: .color(t.ground.colour(1)))
                k += 0.12
            }
        }
        // The grid, glowing.
        var grid = Path()
        for i in -16...16 {
            grid.move(to: CGPoint(x: w * 0.5 + CGFloat(i) * w * 0.012, y: horizon))
            grid.addLine(to: CGPoint(x: w * 0.5 + CGFloat(i) * w * 0.12, y: h))
        }
        var k: CGFloat = 0
        while k < 1 {
            let y = horizon + (h - horizon) * k * k
            grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: w, y: y))
            k += 0.09
        }
        g.drawLayer { layer in
            layer.addFilter(.blur(radius: 6))
            layer.stroke(grid, with: .color(pink.colour(0.5)), lineWidth: 3)
        }
        g.stroke(grid, with: .color(pink.colour(0.7)), lineWidth: 1)
        var line = Path()
        line.move(to: CGPoint(x: 0, y: horizon)); line.addLine(to: CGPoint(x: w, y: horizon))
        g.drawLayer { layer in
            layer.addFilter(.blur(radius: 8))
            layer.stroke(line, with: .color(cyan.colour(0.8)), lineWidth: 4)
        }
        g.stroke(line, with: .color(cyan.colour(0.9)), lineWidth: 1.2)
        // Stars above, and two outlines of hills either side.
        for _ in 0..<60 {
            let c = CGPoint(x: r(0...w), y: r(0...(horizon * 0.95)))
            if quiet(c) { continue }
            g.fill(ellipse(c, 1, 1), with: .color(t.ink.colour(Double(r(0.3...0.8)))))
        }
        for left in [true, false] {
            var ridge = Path()
            let points: [CGFloat] = [0, 0.06, 0.1, 0.16, 0.22, 0.3]
            let heights: [CGFloat] = [0.1, 0.16, 0.08, 0.13, 0.05, 0]
            for (i, x) in points.enumerated() {
                let q = CGPoint(x: left ? x * w : w - x * w, y: horizon - heights[i] * h)
                i == 0 ? ridge.move(to: q) : ridge.addLine(to: q)
            }
            g.drawLayer { layer in
                layer.addFilter(.blur(radius: 5))
                layer.stroke(ridge, with: .color(cyan.colour(0.6)), lineWidth: 3)
            }
            g.stroke(ridge, with: .color(cyan.colour(0.8)), lineWidth: 1)
        }
    }
}
