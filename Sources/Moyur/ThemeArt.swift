import SwiftUI

// The pictures behind a new tab, drawn in code. Here: a peacock at rest on
// its branch for Moyur Classic, a village dancing on a red-earth wall for
// Warli, kites, marigolds and a laughing sun for Hasya. The other arts are in
// ThemeArtFolk.swift, the cities in ThemeArtCities.swift. Light, Dark and
// Black have none, by design: they are plain colour and nothing else.
//
// Vector, and the same picture on every render, at any size, with nothing to
// download. Each keeps to the edges and the foot of the tab, with the middle
// left quiet for the greeting and the address field. Measured in the points
// of an ordinary window (1184 by 706); a small window or a preview draws the
// same picture smaller, a very large one larger.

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

    static let white = ArtTone(1, 1, 1)
}

/// A theme's tones for one look: what a picture is painted in.
struct ArtTones: Hashable {
    var ground, window, ink, accent, highlight: ArtTone
    var dark: Bool

    /// A theme's tones for the given look.
    init(_ tones: MoyurTheme.Tones, dark: Bool) {
        ground = ArtTone(tones.page); window = ArtTone(tones.window); ink = ArtTone(tones.ink)
        accent = ArtTone(tones.accent); highlight = ArtTone(tones.highlight)
        self.dark = dark
    }
}

enum ThemeArt {
    /// Where the picture goes: each place leaves room for what is on it.
    enum Place: String, Hashable {
        /// A new tab.
        case tab
        /// The welcome: nothing along the top, where the
        /// window's buttons and the music's are.
        case welcome
        /// A theme's small picture, in Settings and the welcome.
        case tile
    }

    /// The themes with a picture. One someone made wears the peacock in its
    /// own colours; the three plain ones have none.
    static let plain: Set<String> = ["paper", "ink", "pitchblack"]

    /// The ones that stand high behind what is written on them: the cities,
    /// and the chessboard.
    static let tall: Set<String> = ["shatranj", "kolkata", "delhi", "mumbai", "bengaluru", "chennai", "hyderabad", "ahmedabad", "pune"]

    static func has(_ id: String) -> Bool { !plain.contains(id) }

    static func paint(_ id: String, _ g: GraphicsContext, size: CGSize, tones: ArtTones, place: Place = .tab) {
        guard size.width > 1, size.height > 1, has(id) else { return }
        // The same picture in a small window, a preview or a very large one:
        // drawn for the ordinary size, then scaled.
        let small = min(1, size.width / 1000, size.height / 600)
        let large = max(1, min(size.width / 1500, size.height / 900))
        // In the welcome a city keeps lower, under what is being asked.
        let fit = place == .tile ? min(size.width / 1184, size.height / 676) : small < 1 ? small : large
        let k = place == .welcome && tall.contains(id) ? fit * 0.8 : fit
        var c = g
        c.scaleBy(x: k, y: k)
        let art = Art(c, CGSize(width: size.width / k, height: size.height / k))
        switch id {
        case "warli": art.warli(tones.ink, border: place != .welcome)
        case "hasya": art.hasya(garland: place != .welcome)
        case "pattachitra": art.pattachitra(frame: place != .welcome)
        case "madhubani": art.madhubani(border: place != .welcome)
        case "kalamkari": art.kalamkari(top: place != .welcome)
        case "shatranj": art.shatranj(tones)
        case "maya": art.maya(dark: tones.dark)
        case "kolkata": art.kolkata()
        case "delhi": art.delhi()
        case "mumbai": art.mumbai()
        case "bengaluru": art.bengaluru()
        case "chennai": art.chennai()
        case "hyderabad": art.hyderabad()
        case "ahmedabad": art.ahmedabad()
        case "pune": art.pune()
        default:
            let p: Art.Plumage = id == "moyur" ? (tones.dark ? .night : .day) : .worn(tones)
            switch place {
            case .tab: art.rest(p, k: 0.66, down: 0.705)
            case .welcome: art.rest(p, k: 0.66, down: 0.705)
            case .tile: art.rest(p, k: 1.5, down: 0.45)
            }
        }
    }
}

// MARK: - The canvas

private func hex(_ s: String, _ alpha: Double = 1) -> Color { ArtTone(hex: s).colour(alpha) }

extension Path {
    /// A path written as SVG writes one: M L H V C Q Z and their relative
    /// kin. Only what the drawings here use; no arcs.
    init(svg text: String) {
        self.init()
        var at = CGPoint.zero, start = CGPoint.zero
        var command: Character = "M"
        var numbers: [CGFloat] = []
        var digits = ""
        func flushed() { if !digits.isEmpty { numbers.append(CGFloat(Double(digits) ?? 0)); digits = "" } }
        func run(_ path: inout Path) {
            let relative = command.isLowercase
            func point(_ i: Int) -> CGPoint {
                CGPoint(x: numbers[i] + (relative ? at.x : 0), y: numbers[i + 1] + (relative ? at.y : 0))
            }
            switch command.uppercased() {
            case "M", "L":
                var first = command.uppercased() == "M"
                while numbers.count >= 2 {
                    let to = point(0)
                    if first { path.move(to: to); start = to; first = false } else { path.addLine(to: to) }
                    at = to
                    numbers.removeFirst(2)
                }
            case "H": while !numbers.isEmpty { at.x = numbers.removeFirst() + (relative ? at.x : 0); path.addLine(to: at) }
            case "V": while !numbers.isEmpty { at.y = numbers.removeFirst() + (relative ? at.y : 0); path.addLine(to: at) }
            case "C":
                while numbers.count >= 6 {
                    let a = point(0), b = point(2), to = point(4)
                    path.addCurve(to: to, control1: a, control2: b)
                    at = to
                    numbers.removeFirst(6)
                }
            case "Q":
                while numbers.count >= 4 {
                    let a = point(0), to = point(2)
                    path.addQuadCurve(to: to, control: a)
                    at = to
                    numbers.removeFirst(4)
                }
            case "Z": path.closeSubpath(); at = start
            default: break
            }
            numbers.removeAll()
        }
        var begun = false
        for ch in text {
            if ch.isLetter {
                flushed()
                if begun { run(&self) }
                command = ch
                begun = true
            } else if ch == "-" {
                flushed()
                digits = "-"
            } else if ch == "." || ch.isNumber {
                if ch == ".", digits.contains(".") { flushed() }
                digits.append(ch)
            } else {
                flushed()
            }
        }
        flushed()
        if begun { run(&self) }
    }

    mutating func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    mutating func line(_ points: CGPoint...) {
        guard let first = points.first else { return }
        move(to: first)
        points.dropFirst().forEach { addLine(to: $0) }
    }

    mutating func shape(_ points: CGPoint...) {
        guard let first = points.first else { return }
        move(to: first)
        points.dropFirst().forEach { addLine(to: $0) }
        closeSubpath()
    }

    mutating func bend(_ from: CGPoint, _ by: CGPoint, _ to: CGPoint) {
        move(to: from)
        addQuadCurve(to: to, control: by)
    }
}

private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

/// The drawing itself. The folk arts are in ThemeArtFolk.swift, the cities
/// in ThemeArtCities.swift.
final class Art {
    let g: GraphicsContext
    let w: CGFloat, h: CGFloat

    init(_ g: GraphicsContext, _ size: CGSize) {
        self.g = g
        w = size.width
        h = size.height
    }

    static func round(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }

    func dot(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ colour: Color) {
        c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(colour))
    }

    /// A context moved to a point, turned by degrees, then scaled.
    func placed(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, turn: CGFloat = 0, scale: CGFloat = 1) -> GraphicsContext {
        var c = c
        c.translateBy(x: x, y: y)
        if turn != 0 { c.rotate(by: .degrees(turn)) }
        if scale != 1 { c.scaleBy(x: scale, y: scale) }
        return c
    }

    // MARK: Moyur Classic: a peacock at rest

    struct Plumage {
        let fringe, vane, r1, r2, r3, r4, r5, stem, body, wing, wingLine, gold, cheek, ink, crest, branch, leaf, leaf2: Color

        static let day = Plumage(fringe: hex("#8fbfb1"), vane: hex("#d3e6de"), r1: hex("#a9cfc2"), r2: hex("#d9bd84"), r3: hex("#3f9a87"),
                                 r4: hex("#66bdb4"), r5: hex("#24406b"), stem: hex("#c4a262"), body: hex("#2f7f8c"), wing: hex("#c9ddd4"),
                                 wingLine: hex("#8fb5a8"), gold: hex("#c4a262"), cheek: .white, ink: hex("#0e2a27"), crest: hex("#3f9a87"),
                                 branch: hex("#b9ccc3"), leaf: hex("#a9cdbf"), leaf2: hex("#c3dcd1"))
        static let night = Plumage(fringe: hex("#2b6256"), vane: hex("#17352e"), r1: hex("#24564b"), r2: hex("#a5874c"), r3: hex("#2b8673"),
                                   r4: hex("#4aa79d"), r5: hex("#0c1a33"), stem: hex("#8f7747"), body: hex("#2c7280"), wing: hex("#1f463d"),
                                   wingLine: hex("#3d7768"), gold: hex("#b99a5a"), cheek: hex("#dcebe5"), ink: hex("#0a1a18"), crest: hex("#4aa79d"),
                                   branch: hex("#2f5449"), leaf: hex("#28594c"), leaf2: hex("#1f463c"))

        /// The bird in the colours of a theme someone made.
        static func worn(_ t: ArtTones) -> Plumage {
            func a(_ k: Double) -> Color { t.accent.mixed(t.ground, k).colour() }
            func i(_ k: Double) -> Color { t.ink.mixed(t.ground, k).colour() }
            return Plumage(fringe: a(0.55), vane: a(0.84), r1: a(0.66), r2: i(0.55), r3: a(0.2), r4: a(0.42), r5: i(0.15),
                           stem: i(0.6), body: a(0.12), wing: a(0.74), wingLine: a(0.45), gold: i(0.5), cheek: t.ground.colour(),
                           ink: i(0), crest: a(0.2), branch: i(0.78), leaf: a(0.66), leaf2: a(0.78))
        }
    }

    /// An egg: round at the tip, drawn in to a point at the stem.
    private func drop(_ w: CGFloat, _ h: CGFloat) -> Path {
        Path { p in
            p.move(to: pt(0, -h))
            p.addCurve(to: pt(w * 0.94, h * 0.06), control1: pt(w * 0.72, -h), control2: pt(w, -h * 0.38))
            p.addCurve(to: pt(0, h), control1: pt(w * 0.86, h * 0.52), control2: pt(w * 0.34, h * 0.78))
            p.addCurve(to: pt(-w * 0.94, h * 0.06), control1: pt(-w * 0.34, h * 0.78), control2: pt(-w * 0.86, h * 0.52))
            p.addCurve(to: pt(0, -h), control1: pt(-w, -h * 0.38), control2: pt(-w * 0.72, -h))
            p.closeSubpath()
        }
    }

    private func heart(_ w: CGFloat, _ h: CGFloat) -> Path {
        Path { p in
            p.move(to: pt(0, -h))
            p.addCurve(to: pt(w * 0.92, h * 0.35), control1: pt(w * 0.8, -h), control2: pt(w * 1.05, -h * 0.2))
            p.addCurve(to: pt(0, h * 0.38), control1: pt(w * 0.8, h * 0.95), control2: pt(w * 0.2, h * 0.95))
            p.addCurve(to: pt(-w * 0.92, h * 0.35), control1: pt(-w * 0.2, h * 0.95), control2: pt(-w * 0.8, h * 0.95))
            p.addCurve(to: pt(0, -h), control1: pt(-w * 1.05, -h * 0.2), control2: pt(-w * 0.8, -h))
            p.closeSubpath()
        }
    }

    /// The bird on its branch in the bottom right corner, its train folded
    /// and hanging. `k` is its size, `down` where it stands.
    func rest(_ p: Plumage, k: CGFloat, down: CGFloat) {
        let z = k / 0.8, W = w / z, y = h * down / z
        let c = placed(g, 0, 0, scale: z)
        var branch = Path()
        branch.move(to: pt(W + 10, y - 26))
        branch.addCurve(to: pt(W - 250, y - 8), control1: pt(W - 60, y + 2), control2: pt(W - 130, y + 6))
        branch.addCurve(to: pt(W + 10, y - 6), control1: pt(W - 225, y + 2), control2: pt(W - 120, y + 18))
        branch.closeSubpath()
        c.fill(branch, with: .color(p.branch))
        var twig = Path()
        twig.move(to: pt(W - 196, y - 1))
        twig.addCurve(to: pt(W - 262, y + 30), control1: pt(W - 222, y + 12), control2: pt(W - 240, y + 26))
        c.stroke(twig, with: .color(p.branch), style: Self.round(2.4))
        let leaves: [(CGFloat, CGFloat, CGFloat, CGFloat, Bool)] = [
            (-250, -8, 26, 62, true), (-244, -7, 24, 112, false), (-228, -5, 22, 20, true), (-262, 30, 26, 70, false),
            (-252, 28, 22, 20, true), (-236, 20, 20, -30, false), (-40, -10, 24, 150, false), (-22, -16, 26, 200, true)]
        for (dx, dy, l, turn, near) in leaves {
            var leaf = Path()
            leaf.move(to: .zero)
            leaf.addCurve(to: pt(0, l), control1: pt(l * 0.3, l * 0.25), control2: pt(l * 0.22, l * 0.7))
            leaf.addCurve(to: .zero, control1: pt(-l * 0.22, l * 0.7), control2: pt(-l * 0.3, l * 0.25))
            placed(c, W + dx, y + dy, turn: turn).fill(leaf, with: .color(near ? p.leaf : p.leaf2))
        }
        perched(p, x: w - 118 - k * 42, y: h * down, k: k)
    }

    private func perched(_ p: Plumage, x: CGFloat, y: CGFloat, k: CGFloat) {
        let c = placed(g, x, y, scale: k)
        // Legs.
        c.stroke(Path(svg: "M-10 -26V-2M4 -23V-2M-16 -1q6 -5 11 0M-2 -1q6 -5 11 0"), with: .color(p.gold), style: Self.round(2))

        // The train: a ground of its own along a curve, and rows of eyes
        // laid over each other from the tip up.
        let b = [pt(40, -46), pt(104, -8), pt(112, 120), pt(56, 262)]
        func on(_ t: CGFloat) -> CGPoint {
            let u = 1 - t, f = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t]
            return pt(zip(f, b).reduce(0) { $0 + $1.0 * $1.1.x }, zip(f, b).reduce(0) { $0 + $1.0 * $1.1.y })
        }
        func way(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            func d(_ a: KeyPath<CGPoint, CGFloat>) -> CGFloat {
                3 * u * u * (b[1][keyPath: a] - b[0][keyPath: a]) + 6 * u * t * (b[2][keyPath: a] - b[1][keyPath: a]) + 3 * t * t * (b[3][keyPath: a] - b[2][keyPath: a])
            }
            let x = d(\.x), y = d(\.y), l = hypot(x, y)
            return pt(x / l, y / l)
        }
        func wide(_ t: CGFloat) -> CGFloat {
            (13 + 34 * pow(min(1, t / 0.62), 0.9)) * (t < 0.8 ? 1 : 1 - pow((t - 0.8) / 0.24, 2) * 0.55)
        }
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in 0...40 {
            let t = CGFloat(i) / 40, a = on(t), d = way(t), half = wide(t) * 0.82
            left.append(pt(a.x - d.y * half, a.y + d.x * half))
            right.append(pt(a.x + d.y * half, a.y - d.x * half))
        }
        var ground = Path()
        ground.addLines(left + right.reversed())
        ground.closeSubpath()
        c.fill(ground, with: .color(p.vane))
        let rows = 11, eyes = [1, 2, 2, 3, 2, 3, 2, 3, 2, 3, 2, 1]
        for r in stride(from: rows, through: 0, by: -1) {
            let t = 0.17 + 0.83 * CGFloat(r) / CGFloat(rows), a = on(t), d = way(t)
            let turn = atan2(d.y, d.x) * 180 / .pi - 90
            let m = eyes[r], s = 5.2 + 6.2 * min(1, t / 0.7)
            for j in 0..<m {
                let mid = CGFloat(m - 1) / 2
                let off = m > 1 ? (CGFloat(j) - mid) / max(1, mid) * wide(t) * 0.62 : 0
                let e = placed(c, a.x - d.y * off, a.y + d.x * off, turn: turn - off / wide(t) * 22)
                var stem = Path()
                stem.line(pt(0, -s * 3.2), .zero)
                e.stroke(stem, with: .color(p.stem.opacity(0.7)), lineWidth: 0.7)
                var fringe = Path()
                for q in -11..<12 {
                    let v = CGFloat(q) * 0.13
                    fringe.bend(pt(0, -s * 0.4), pt(sin(v) * s * 1.1, cos(v) * s * 0.8), pt(sin(v) * s * 1.72, cos(v) * s * 1.9))
                }
                e.stroke(fringe, with: .color(p.fringe), style: Self.round(0.6))
                let up = placed(e, 0, 0, turn: 180)
                up.fill(drop(s * 0.92, s * 1.16), with: .color(p.r1))
                up.fill(drop(s * 0.72, s * 0.94), with: .color(p.r2))
                up.fill(drop(s * 0.60, s * 0.80), with: .color(p.r3))
                up.fill(drop(s * 0.42, s * 0.55), with: .color(p.r4))
                up.fill(heart(s * 0.27, s * 0.33), with: .color(p.r5))
            }
        }

        // The body, the head and its crest.
        c.fill(Path(svg: "M-60 -147C-63 -126 -64 -110 -60 -92C-54 -60 -38 -36 -8 -25C14 -18 36 -24 54 -38C42 -66 18 -80 -6 -92C-27 -103 -37 -120 -39 -149C-40 -160 -48 -166 -56 -163C-62 -160 -62 -153 -60 -147Z"), with: .color(p.body))
        c.fill(Path(svg: "M-60 -157L-78 -150L-59 -148Z"), with: .color(p.gold))
        c.fill(Path(svg: "M-59 -157C-54 -161 -47 -160 -44 -155C-49 -151 -55 -151 -59 -157Z"), with: .color(p.cheek))
        dot(c, -52, -156, 1.8, p.ink)
        for (i, degrees) in [CGFloat(-30), -12, 6, 24, 42].enumerated() {
            let r = degrees * .pi / 180, x0 = -51 + CGFloat(i) * 1.4, y0: CGFloat = -163
            let tip = pt(x0 + sin(r) * 20, y0 - cos(r) * 20)
            var quill = Path()
            quill.line(pt(x0, y0 + 2), tip)
            c.stroke(quill, with: .color(p.gold), lineWidth: 1)
            dot(c, tip.x, tip.y, 2.4, p.crest)
        }
        // The folded wing.
        c.fill(Path(svg: "M-26 -76C-6 -86 34 -68 66 -30C38 -26 4 -32 -14 -50C-22 -58 -26 -66 -26 -76Z"), with: .color(p.wing))
        var quills = Path()
        for n in 0..<5 {
            let i = CGFloat(n)
            quills.move(to: pt(-16 + i * 9, -72 + i * 4.6))
            quills.addCurve(to: pt(30 + i * 6, -34 + i * 0.6), control1: pt(-4 + i * 9, -62 + i * 4), control2: pt(12 + i * 8, -46 + i * 2.4))
        }
        c.stroke(quills, with: .color(p.wingLine), style: Self.round(1))
    }

    // MARK: Warli: a village on a red-earth wall

    /// What is filled, what is drawn as a line, and the round heads.
    private struct Chalk {
        var fill = Path(), line = Path(), round = Path()
        mutating func add(_ o: Chalk) { fill.addPath(o.fill); line.addPath(o.line); round.addPath(o.round) }
    }

    /// One dancer: two triangles meeting at the waist, a head, bent legs.
    private func dancer(_ p: CGPoint, _ n: CGPoint, _ t: CGPoint, _ h: CGFloat, flip: CGFloat = 1, woman: Bool = false) -> Chalk {
        func q(_ u: CGFloat, _ v: CGFloat) -> CGPoint { pt(p.x + t.x * u * h + n.x * v * h, p.y + t.y * u * h + n.y * v * h) }
        var c = Chalk()
        c.fill.shape(q(-0.15, 0.24), q(0.15, 0.24), q(0, 0))
        c.fill.shape(q(0, 0.02), q(-0.12, -0.18), q(0.12, -0.18))
        let head = q(0, 0.40)
        c.line.line(q(0, 0.24), head)
        for sg in [CGFloat(-1), 1] {
            c.line.line(q(sg * 0.07, -0.17), q(sg * 0.07 + flip * 0.12, -0.33), q(sg * 0.10, -0.50), q(sg * 0.10 + flip * 0.08, -0.50))
        }
        c.round.circle(head.x, head.y, h * 0.085)
        if woman { let bun = q(-flip * 0.10, 0.46); c.round.circle(bun.x, bun.y, h * 0.045) }
        return c
    }

    /// The tarpa dance: hand in hand along a spiral, evenly spaced.
    private func spiral(_ cx: CGFloat, _ cy: CGFloat, _ r0: CGFloat, _ r1: CGFloat, _ turns: CGFloat, _ h: CGFloat) -> Chalk {
        var c = Chalk(), th: CGFloat = 0, i = 0
        let total = turns * 2 * .pi, step = h * 0.40
        var before: (hand: CGPoint, n: CGPoint, h: CGFloat)?
        while th < total {
            let r = r0 + (r1 - r0) * th / total, a = th - .pi / 2
            let n = pt(cos(a), sin(a)), t = pt(-sin(a), cos(a)), p = pt(cx + n.x * r, cy + n.y * r)
            let tall = h * (0.82 + 0.18 * th / total)
            c.add(dancer(p, n, t, tall, woman: i % 2 == 0))
            func shoulder(_ s: CGFloat) -> CGPoint {
                pt(p.x + t.x * s * 0.15 * tall + n.x * 0.24 * tall, p.y + t.y * s * 0.15 * tall + n.y * 0.24 * tall)
            }
            if let before {
                let to = shoulder(-1)
                let joined = pt((before.hand.x + to.x) / 2 - before.n.x * 0.13 * before.h, (before.hand.y + to.y) / 2 - before.n.y * 0.13 * before.h)
                c.line.line(before.hand, joined, to)
            }
            before = (shoulder(1), n, tall)
            th += step / r
            i += 1
        }
        return c
    }

    private func person(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ arms: [(CGFloat, CGFloat, CGFloat, CGFloat)],
                        flip: CGFloat = 1, woman: Bool = false, pot: Bool = false) -> Chalk {
        var c = dancer(pt(x, y - h * 0.5), pt(0, -1), pt(1, 0), h, flip: flip, woman: woman)
        for (sg, a) in zip([CGFloat(-1), 1], arms) {
            c.line.line(pt(x + sg * 0.15 * h, y - 0.74 * h), pt(x + a.0 * h, y - a.1 * h), pt(x + a.2 * h, y - a.3 * h))
        }
        if pot {
            let l = x - 0.11 * h, top = y - 1.08 * h
            c.fill.move(to: pt(l, top))
            c.fill.addQuadCurve(to: pt(l + 0.22 * h, top), control: pt(l + 0.11 * h, top + 0.14 * h))
            c.fill.addQuadCurve(to: pt(l + 0.17 * h, top - 0.14 * h), control: pt(l + 0.24 * h, top - 0.13 * h))
            c.fill.addLine(to: pt(l + 0.05 * h, top - 0.14 * h))
            c.fill.addQuadCurve(to: pt(l, top), control: pt(l - 0.02 * h, top - 0.12 * h))
            c.fill.closeSubpath()
        }
        return c
    }

    private func tree(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat) -> Chalk {
        var c = Chalk()
        c.line.line(pt(x - h * 0.012, y), pt(x, y - h))
        c.line.line(pt(x + h * 0.012, y), pt(x, y - h))
        for i in 0..<9 {
            let v = 0.30 + 0.66 * CGFloat(i) / 9, reach = h * 0.36 * pow(1 - (v - 0.3) / 0.78, 0.8)
            for sg in [CGFloat(-1), 1] {
                c.line.line(pt(x, y - h * v), pt(x + sg * reach, y - h * v - reach * 0.55))
                let m = max(3, Int(reach / 5.2)), s = h * 0.022
                for j in 1...m {
                    let q = CGFloat(j) / CGFloat(m), px = x + sg * reach * q, py = y - h * v - reach * 0.55 * q
                    for up in [CGFloat(-1), 1] {
                        let tip = pt(px + sg * s * 1.6, py - up * s * 1.7)
                        c.fill.move(to: pt(px, py))
                        c.fill.addQuadCurve(to: tip, control: pt(px + sg * s * 0.2 - up * s * 0.5, py - up * s * 1.5))
                        c.fill.addQuadCurve(to: pt(px, py), control: pt(tip.x - sg * s * 0.3, tip.y + up * s * 1.1))
                        c.fill.closeSubpath()
                    }
                }
            }
        }
        return c
    }

    private func hut(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) -> Chalk {
        let h = w * 0.62
        var c = Chalk()
        c.fill.shape(pt(x - w * 0.62, y - h * 0.62), pt(x + w * 0.62, y - h * 0.62), pt(x, y - h * 1.28))
        c.line.line(pt(x - w * 0.48, y), pt(x - w * 0.48, y - h * 0.62))
        c.line.line(pt(x + w * 0.48, y), pt(x + w * 0.48, y - h * 0.62))
        c.line.line(pt(x - w * 0.12, y), pt(x - w * 0.12, y - h * 0.42), pt(x + w * 0.12, y - h * 0.42), pt(x + w * 0.12, y))
        for sg in [CGFloat(-1), 1] {
            let a = sg * 0.14 * w, b = sg * 0.46 * w, d = (b - a) / 8
            for i in 0..<4 {
                let u = a + (b - a) * (CGFloat(i) + 0.5) / 4
                c.line.line(pt(x + u - d, y - 2), pt(x + u + d, y - h * 0.56))
                c.line.line(pt(x + u + d, y - 2), pt(x + u - d, y - h * 0.56))
            }
        }
        return c
    }

    private func bull(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) -> Chalk {
        func q(_ u: CGFloat, _ v: CGFloat) -> CGPoint { pt(x + u * s, y - v * s) }
        var c = Chalk()
        c.fill.shape(q(0, 0.52), q(0, 0.86), q(0.42, 0.66))
        c.fill.shape(q(0.42, 0.66), q(0.86, 0.96), q(0.86, 0.5))
        c.fill.shape(q(0.86, 0.96), q(1.16, 1.0), q(1.0, 0.74))
        c.line.line(q(0.04, 0.54), q(0, 0)); c.line.line(q(0.14, 0.6), q(0.18, 0))
        c.line.line(q(0.72, 0.56), q(0.68, 0)); c.line.line(q(0.84, 0.54), q(0.88, 0))
        c.line.bend(q(0, 0.84), q(-0.16, 0.7), q(-0.12, 0.36))
        c.line.bend(q(1.02, 1.0), q(1.0, 1.26), q(1.2, 1.3))
        c.line.bend(q(0.94, 1.0), q(0.84, 1.22), q(0.98, 1.36))
        return c
    }

    private func bird(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ d: CGFloat) -> Chalk {
        func q(_ u: CGFloat, _ v: CGFloat) -> CGPoint { pt(x + d * u * s, y - v * s) }
        var c = Chalk()
        c.fill.shape(q(0, 0.3), q(0.1, 0.72), q(0.42, 0.42))
        c.line.bend(q(0.36, 0.5), q(0.52, 0.7), q(0.46, 1.0))
        c.line.line(q(0.14, 0.36), q(0.1, 0)); c.line.line(q(0.24, 0.38), q(0.24, 0))
        for i in 0..<7 {
            let a = -0.5 + CGFloat(i) * 0.17, ex = -1.25 + 0.1 * CGFloat(abs(i - 3)), ey = 0.45 + a * 0.62
            c.line.bend(q(0.04, 0.5), q(-0.6, 0.6 + a * 0.2), q(ex, ey))
            let e = q(ex, ey)
            c.round.circle(e.x, e.y, s * 0.05)
        }
        c.round.circle(x + d * 0.46 * s, y - 1.05 * s, s * 0.075)
        c.line.line(q(0.52, 1.05), q(0.66, 1.0)); c.line.line(q(0.44, 1.12), q(0.38, 1.26))
        c.line.line(q(0.46, 1.12), q(0.46, 1.28)); c.line.line(q(0.48, 1.12), q(0.54, 1.26))
        return c
    }

    private func band(_ y: CGFloat) -> Chalk {
        var c = Chalk()
        let n = max(1, Int(w / 22)), each = w / CGFloat(n)
        for i in 0..<n {
            let x = CGFloat(i) * each
            c.fill.shape(pt(x + 2, y), pt(x + each - 2, y), pt(x + each / 2, y + 13))
            c.round.circle(x + each / 2, y + 25, 1.7)
        }
        c.line.line(pt(0, y - 4.2), pt(w, y - 4.2))
        c.line.line(pt(0, y + 19), pt(w, y + 19))
        return c
    }

    func warli(_ tone: ArtTone, border: Bool) {
        let ink = tone.colour(), gy = h - 46
        // The wall's own grain.
        var rng = Seeded(7)
        for _ in 0..<520 {
            let x = CGFloat.random(in: 0...1, using: &rng) * w, y = CGFloat.random(in: 0...1, using: &rng) * h
            let light = Double.random(in: 0...1, using: &rng) < 0.45, alpha = Double.random(in: 0.05...0.16, using: &rng)
            dot(g, x, y, [0.6, 0.8, 1.1][Int.random(in: 0...2, using: &rng)], light ? tone.colour(alpha) : hex("#2a0f06", alpha))
        }
        // Hills, behind.
        var hills = Path()
        for (x, across, up) in [(CGFloat(-60), CGFloat(330), CGFloat(150)), (150, 300, 110), (330, 240, 80), (w - 300, 340, 120)] {
            for n in 0..<3 {
                let k = CGFloat(n) * 13
                hills.line(pt(x + k, gy), pt(x + across / 2, gy - up + k), pt(x + across - k, gy))
            }
        }
        g.stroke(hills, with: .color(tone.colour(0.22)), lineWidth: 1.1)
        // The two trees, a step back.
        var far = Chalk()
        far.add(tree(62, gy, 208)); far.add(tree(376, gy, 150))
        var faded = g
        faded.opacity = 0.62
        faded.drawLayer { l in
            l.fill(far.fill, with: .color(ink))
            l.stroke(far.line, with: .color(ink), style: Self.round(1.6))
        }
        // The sun and birds.
        let sx: CGFloat = 132, sy: CGFloat = 112
        dot(g, sx, sy, 30, ink)
        var ring = Path(); ring.circle(sx, sy, 38)
        g.stroke(ring, with: .color(ink), lineWidth: 1.8)
        var rays = Path()
        for i in 0..<24 {
            let a = 2 * CGFloat.pi * CGFloat(i) / 24, out: CGFloat = i % 2 == 1 ? 62 : 54
            rays.shape(pt(sx + cos(a - 0.075) * 44, sy + sin(a - 0.075) * 44), pt(sx + cos(a + 0.075) * 44, sy + sin(a + 0.075) * 44),
                       pt(sx + cos(a) * out, sy + sin(a) * out))
        }
        g.fill(rays, with: .color(ink))
        var birds = Path()
        for (x, y) in [(CGFloat(250), CGFloat(96)), (282, 80), (312, 98), (346, 74), (w - 330, 88), (w - 300, 104), (w - 268, 84), (w - 232, 102)] {
            birds.bend(pt(x - 9, y - 4), pt(x - 4, y - 6), pt(x, y))
            birds.addQuadCurve(to: pt(x + 9, y - 4), control: pt(x + 4, y - 6))
        }
        g.stroke(birds, with: .color(tone.colour(0.8)), style: Self.round(1.7))
        // The ground, and rows of planted rice.
        var ground = Path(); ground.line(pt(0, gy), pt(w, gy))
        g.stroke(ground, with: .color(ink), lineWidth: 1.8)
        var rice = Path()
        for r in 0..<3 {
            for i in 0...Int(w / 15) {
                let x = CGFloat(i * 15 + (r % 2) * 7), y = gy + 13 + CGFloat(r) * 12
                rice.line(pt(x, y), pt(x - 3, y - 6)); rice.line(pt(x, y), pt(x, y - 7)); rice.line(pt(x, y), pt(x + 3, y - 6))
            }
        }
        g.stroke(rice, with: .color(tone.colour(0.5)), style: Self.round(1.2))

        // Daily life: carrying water, pounding rice, taking the bull out.
        var c = Chalk()
        if border { c.add(band(9)) }
        c.add(hut(168, gy, 92)); c.add(hut(290, gy, 74))
        c.add(person(234, gy, 50, [(-0.3, 0.62, -0.12, 0.9), (0.3, 0.62, 0.12, 0.9)], woman: true, pot: true))
        c.add(person(428, gy, 56, [(-0.25, 0.55, -0.02, 0.62), (0.3, 0.5, 0.34, 0.62)], woman: true))
        c.add(person(470, gy, 56, [(-0.3, 0.5, -0.34, 0.62), (0.25, 0.55, 0.02, 0.62)], flip: -1, woman: true))
        c.line.line(pt(449, gy - 44), pt(449, gy - 6)); c.line.line(pt(435, gy - 26), pt(463, gy - 26))
        c.fill.shape(pt(436, gy), pt(462, gy), pt(456, gy - 14), pt(442, gy - 14))
        c.add(bull(516, gy, 40))
        c.add(person(596, gy, 54, [(-0.3, 0.62, -0.42, 0.5), (0.3, 0.8, 0.36, 1.0)], flip: -1))
        if w > 1080 { c.add(bird(716, gy, 42, -1)) }
        // The dance, round the tarpa player.
        let cx = w - 168, cy = h - 196
        c.add(spiral(cx, cy, 66, 142, 1.72, 46))
        c.add(person(cx - 6, cy + 34, 62, [(0.02, 0.6, 0.16, 0.62), (0.3, 0.62, 0.26, 0.56)]))
        c.fill.move(to: pt(cx + 4, cy - 7))
        c.fill.addQuadCurve(to: pt(cx + 26, cy + 24), control: pt(cx + 20, cy + 2))
        c.fill.addLine(to: pt(cx + 42, cy + 20))
        c.fill.addQuadCurve(to: pt(cx + 4, cy - 11), control: pt(cx + 30, cy - 8))
        c.fill.closeSubpath()
        g.fill(c.fill, with: .color(ink))
        g.stroke(c.fill, with: .color(ink), style: Self.round(0.6))
        g.stroke(c.line, with: .color(ink), style: Self.round(1.7))
        g.fill(c.round, with: .color(ink))
    }

    // MARK: Hasya: joy

    private func marigold(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ a: String, _ b: String, _ c: String) {
        var outer = Path(), inner = Path()
        for i in 0..<11 { let t = 2 * CGFloat.pi * CGFloat(i) / 11; outer.circle(x + cos(t) * r * 0.74, y + sin(t) * r * 0.74, r * 0.34) }
        outer.circle(x, y, r * 0.78)
        for i in 0..<8 { let t = 2 * CGFloat.pi * CGFloat(i) / 8 + 0.3; inner.circle(x + cos(t) * r * 0.42, y + sin(t) * r * 0.42, r * 0.27) }
        g.fill(outer, with: .color(hex(a)))
        g.fill(inner, with: .color(hex(b)))
        dot(g, x, y, r * 0.3, hex(c))
    }

    private func mango(_ x: CGFloat, _ y: CGFloat, _ l: CGFloat, _ turn: CGFloat, _ colour: String = "#2f8f5b") {
        let c = placed(g, x, y, turn: turn)
        var leaf = Path()
        leaf.move(to: .zero)
        leaf.addCurve(to: pt(0, l), control1: pt(l * 0.26, l * 0.2), control2: pt(l * 0.24, l * 0.66))
        leaf.addCurve(to: .zero, control1: pt(-l * 0.24, l * 0.66), control2: pt(-l * 0.26, l * 0.2))
        c.fill(leaf, with: .color(hex(colour)))
        var vein = Path(); vein.line(pt(0, l * 0.08), pt(0, l * 0.84))
        c.stroke(vein, with: .color(hex("#1f6d43", 0.7)), lineWidth: 1)
    }

    /// The marigold garland over the door.
    private func toran() {
        let n = 8, each = w / CGFloat(n), sag: CGFloat = 34
        for i in 0..<n {
            for k in [CGFloat(0.18), 0.34, 0.5, 0.66, 0.82] {
                mango(CGFloat(i) * each + each * k, 6 + sag * 4 * k * (1 - k), 30, (k - 0.5) * -16, Int(k * 50) % 2 == 1 ? "#3a9a62" : "#2f8557")
            }
        }
        for i in 0..<n {
            for j in 0...11 {
                let k = CGFloat(j) / 11, x = CGFloat(i) * each + each * k, y = 2 + sag * 4 * k * (1 - k)
                if j % 2 == 1 { marigold(x, y, 7.6, "#f59a13", "#ffc23a", "#d97706") } else { marigold(x, y, 7.6, "#ec5a2a", "#ff8a4c", "#c43d12") }
            }
        }
        for i in 0...n {
            let x = CGFloat(i) * each, long: CGFloat = i % 2 == 0 ? 64 : 44
            for j in 0..<Int(long / 13) {
                let y = 10 + CGFloat(j) * 13
                if j % 2 == 1 { marigold(x, y, 6.6, "#ffc23a", "#ffe08a", "#f59a13") } else { marigold(x, y, 6.6, "#f59a13", "#ffc23a", "#d97706") }
            }
            mango(x - 1, 2 + long, 20, 14); mango(x + 1, 2 + long, 20, -14); mango(x, 2 + long, 25, 0, "#3a9a62")
        }
    }

    private func kite(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ turn: CGFloat, _ a: String, _ b: String, _ c: String, to end: CGPoint, striped: Bool) {
        let e = turn * .pi / 180, m = pt(x - 0.2 * sin(e) * s, y + 0.2 * cos(e) * s)
        var string = Path()
        string.bend(m, pt((m.x + end.x) / 2 + 14, (m.y + end.y) / 2 + 60), end)
        g.stroke(string, with: .color(hex("#6b4a1e", 0.45)), lineWidth: 0.9)
        let k = placed(g, x, y, turn: turn, scale: s)
        k.fill(Path(svg: "M0 -1L.86 0L0 1.02L-.86 0Z"), with: .color(hex(a)))
        if striped {
            k.fill(Path(svg: "M0 -1L.86 0L0 1.02Z"), with: .color(hex(b)))
            k.fill(Path(svg: "M0 -.42L.3 0L0 .42L-.3 0Z"), with: .color(hex(c)))
        } else {
            k.fill(Path(svg: "M0 -1L.86 0H-.86Z"), with: .color(hex(b)))
            dot(k, 0, -0.32, 0.2, hex(c))
        }
        k.stroke(Path(svg: "M0 -1V1.02M-.86 0Q0 -.62 .86 0"), with: .color(hex("#5a3510", 0.6)), lineWidth: 0.028)
        k.fill(Path(svg: "M0 .92L.24 1.34H-.24Z"), with: .color(hex(c)))
    }

    private func smilingSun(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        for i in 0..<28 {
            let a = 2 * CGFloat.pi * CGFloat(i) / 28, u = pt(cos(a), sin(a)), t = pt(-sin(a), cos(a))
            var ray = Path()
            if i % 2 == 1 {
                ray.shape(pt(x + cos(a - 0.1) * r * 1.09, y + sin(a - 0.1) * r * 1.09), pt(x + cos(a + 0.1) * r * 1.09, y + sin(a + 0.1) * r * 1.09),
                          pt(x + u.x * r * 1.62, y + u.y * r * 1.62))
                g.fill(ray, with: .color(hex("#f59a13")))
            } else {
                func z(_ k: CGFloat, _ s: CGFloat) -> CGPoint { pt(x + u.x * r * k + t.x * r * s, y + u.y * r * k + t.y * r * s) }
                ray.move(to: z(1.09, -0.08))
                ray.addCurve(to: z(1.46, -0.02), control1: z(1.24, -0.2), control2: z(1.3, 0.1))
                ray.addCurve(to: z(1.09, 0.08), control1: z(1.34, 0.2), control2: z(1.24, 0.02))
                ray.closeSubpath()
                g.fill(ray, with: .color(hex("#ec5a2a")))
            }
        }
        dot(g, x, y, r * 1.1, hex("#ffd978")); dot(g, x, y, r, hex("#ffc23a"))
        var beads = Path()
        for i in 0..<40 { let a = 2 * CGFloat.pi * CGFloat(i) / 40; beads.circle(x + cos(a) * r * 1.05, y + sin(a) * r * 1.05, r * 0.018) }
        g.fill(beads, with: .color(hex("#c2570c")))
        let f = placed(g, x, y, scale: r / 100), brown = hex("#6b2d0b")
        for sg in [CGFloat(-1), 1] {
            var eye = Path(), brow = Path()
            eye.bend(pt(sg * 52, -14), pt(sg * 34, -38), pt(sg * 14, -14))
            brow.bend(pt(sg * 58, -38), pt(sg * 36, -60), pt(sg * 12, -42))
            f.stroke(eye, with: .color(brown), style: Self.round(5))
            f.stroke(brow, with: .color(brown), style: Self.round(3.4))
            dot(f, sg * 54, 16, 13, hex("#ff8a4c", 0.75))
        }
        f.stroke(Path(svg: "M0 -22Q-9 8 -4 12Q0 15 5 11"), with: .color(hex("#a34a10")), style: Self.round(3))
        f.fill(Path(svg: "M-40 26Q0 76 40 26Q0 44 -40 26Z"), with: .color(hex("#b3261e")))
        f.fill(Path(svg: "M-31 31Q0 48 31 31Q0 42 -31 31Z"), with: .color(hex("#fff6e0")))
        f.fill(Path(svg: "M0 -74C7 -62 6 -52 0 -48C-6 -52 -7 -62 0 -74Z"), with: .color(hex("#d42a5b")))
    }

    private func house(_ x: CGFloat, _ wide: CGFloat, _ tall: CGFloat, _ wall: String, _ window: String, dome: Bool = false) {
        let top = h - tall, colour = hex(wall)
        var p = Path(CGRect(x: x, y: top, width: wide, height: tall))
        p.addRect(CGRect(x: x - 3, y: top - 5, width: wide + 6, height: 5))
        for i in 0...Int(wide / 9) { p.addRect(CGRect(x: x + CGFloat(i) * 9, y: top - 12, width: 5, height: 7)) }
        g.fill(p, with: .color(colour))
        var lit = Path()
        for i in 0..<max(0, Int((wide - 14) / 24)) {
            for j in 0..<max(0, Int((tall - 16) / 36)) {
                let a = x + 13 + CGFloat(i) * 24, b = top + 18 + CGFloat(j) * 36
                lit.move(to: pt(a, b + 18)); lit.addLine(to: pt(a, b + 6))
                lit.addQuadCurve(to: pt(a + 12, b + 6), control: pt(a + 6, b - 5))
                lit.addLine(to: pt(a + 12, b + 18)); lit.closeSubpath()
            }
        }
        g.fill(lit, with: .color(hex(window)))
        guard dome else { return }
        let c = x + wide / 2
        var d = Path()
        d.move(to: pt(c - 24, top - 10))
        d.addCurve(to: pt(c, top - 60), control1: pt(c - 32, top - 36), control2: pt(c - 10, top - 46))
        d.addCurve(to: pt(c + 24, top - 10), control1: pt(c + 10, top - 46), control2: pt(c + 32, top - 36))
        d.closeSubpath()
        g.fill(d, with: .color(colour))
        var spire = Path(); spire.line(pt(c, top - 58), pt(c, top - 70))
        g.stroke(spire, with: .color(colour), lineWidth: 2.4)
        dot(g, c, top - 72, 3, colour)
    }

    private func child(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ shirt: String, _ legs: String, _ arms: [(CGFloat, CGFloat)]) {
        dot(g, x, y - s * 0.98, s * 0.13, hex("#5a2f16"))
        var body = Path(), leg = Path()
        body.shape(pt(x - s * 0.16, y - s * 0.32), pt(x - s * 0.1, y - s * 0.84), pt(x + s * 0.1, y - s * 0.84), pt(x + s * 0.18, y - s * 0.32))
        g.fill(body, with: .color(hex(shirt)))
        leg.line(pt(x - s * 0.07, y - s * 0.34), pt(x - s * 0.1, y)); leg.line(pt(x + s * 0.08, y - s * 0.34), pt(x + s * 0.12, y))
        g.stroke(leg, with: .color(hex(legs)), style: Self.round(s * 0.1))
        for (ex, ey) in arms {
            var arm = Path(); arm.line(pt(x, y - s * 0.78), pt(x + ex * s, y - ey * s))
            g.stroke(arm, with: .color(hex("#5a2f16")), style: Self.round(s * 0.075))
        }
    }

    func hasya(garland: Bool) {
        smilingSun(w - 150, h - 128, 104)
        kite(150, 250, 58, -14, "#d42a5b", "#f27a9c", "#ffc23a", to: pt(103, h - 118), striped: false)
        kite(300, 168, 36, 12, "#1f8a86", "#7fd0c4", "#f59a13", to: pt(270, h - 138), striped: true)
        kite(92, 392, 28, 10, "#f59a13", "#ffd978", "#d42a5b", to: pt(103, h - 122), striped: true)
        kite(w - 250, 190, 50, 16, "#2b6fb3", "#9cc9f0", "#ffc23a", to: pt(w + 60, h - 250), striped: false)
        kite(w - 84, 330, 30, -12, "#ec5a2a", "#ffc23a", "#1f8a86", to: pt(w + 60, h - 200), striped: true)
        var birds = Path()
        for (x, y) in [(w - 452, CGFloat(118)), (w - 426, 106), (w - 398, 120)] {
            birds.bend(pt(x - 9, y - 3), pt(x - 4, y - 7), pt(x, y))
            birds.addQuadCurve(to: pt(x + 9, y - 3), control: pt(x + 4, y - 7))
        }
        g.stroke(birds, with: .color(hex("#a8743a", 0.6)), style: Self.round(1.8))
        // Rooftops, three deep, and children on them with the strings.
        for (x, wide, tall, dome) in [(CGFloat(0), CGFloat(96), CGFloat(150), false), (92, 70, 186, true), (236, 80, 132, false),
                                      (300, 88, 166, true), (430, 90, 104, false), (560, 76, 86, false)] {
            house(x, wide, tall, "#f6d9a8", "#fbe9c9", dome: dome)
        }
        for (x, wide, tall) in [(CGFloat(-20), CGFloat(110), CGFloat(96)), (118, 104, 122), (338, 84, 84), (470, 110, 66), (640, 90, 50)] {
            house(x, wide, tall, "#f0b98a", "#fbdcb8")
        }
        for (x, wide, tall) in [(CGFloat(40), CGFloat(120), CGFloat(62)), (206, 150, 78), (388, 96, 44)] { house(x, wide, tall, "#e8875f", "#ffd7a8") }
        let y1 = h - 74, y2 = h - 90
        child(84, y1, 44, "#d42a5b", "#1f6f8b", [(0.34, 1.12), (0.44, 0.96)]); child(120, y1, 36, "#1f8a86", "#6b2d0b", [(-0.3, 1.2), (0.3, 1.2)])
        child(262, y2, 46, "#1f6f8b", "#6b2d0b", [(0.2, 1.2), (0.42, 1.0)]); child(302, y2, 38, "#f59a13", "#d42a5b", [(-0.32, 1.16), (0.34, 1.1)])
        if garland { toran() }
    }
}
