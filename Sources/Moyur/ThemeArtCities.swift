import SwiftUI

// Eight cities, each at an hour of its own and with what belongs to it:
// Kolkata in the gold of an autumn afternoon, Delhi at dusk, Mumbai by
// night, Bengaluru when the trees flower, Chennai at sunrise, Hyderabad
// under a new moon, Ahmedabad on the day of kites, Pune in the rains.
//
// The buildings are drawn from how they stand: how many arches, how many
// storeys, how high against how wide. The sky over the middle is kept
// empty for the words, and nothing there is brighter or darker than they
// can be read on.

private func hex(_ s: String, _ alpha: Double = 1) -> Color { ArtTone(hex: s).colour(alpha) }
private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

private extension Path {
    mutating func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { addRect(CGRect(x: x, y: y, width: w, height: h)) }

    /// An arched opening standing on `y`, its middle at `x`.
    mutating func arch(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, point: CGFloat = 0) {
        let r = w / 2, spring = y - h + r * (1 + point * 0.3)
        move(to: CGPoint(x: x - r, y: y)); addLine(to: CGPoint(x: x - r, y: spring))
        if point > 0 {
            addQuadCurve(to: CGPoint(x: x, y: y - h), control: CGPoint(x: x - r * 0.92, y: y - h + r * 0.34 * point))
            addQuadCurve(to: CGPoint(x: x + r, y: spring), control: CGPoint(x: x + r * 0.92, y: y - h + r * 0.34 * point))
        } else {
            addCurve(to: CGPoint(x: x, y: y - h), control1: CGPoint(x: x - r, y: spring - r * 0.56), control2: CGPoint(x: x - r * 0.56, y: y - h))
            addCurve(to: CGPoint(x: x + r, y: spring), control1: CGPoint(x: x + r * 0.56, y: y - h), control2: CGPoint(x: x + r, y: spring - r * 0.56))
        }
        addLine(to: CGPoint(x: x + r, y: y)); closeSubpath()
    }

    /// A dome standing on `y`: `bulge` past its own foot, `peak` for the
    /// drawn-up point of an onion.
    mutating func dome(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, bulge: CGFloat = 0, peak: CGFloat = 0) {
        let r = w / 2
        move(to: CGPoint(x: x - r, y: y))
        addCurve(to: CGPoint(x: x, y: y - h), control1: CGPoint(x: x - r * (1 + bulge * 1.5), y: y - h * (0.55 + bulge * 0.2)), control2: CGPoint(x: x - r * (0.56 - peak * 0.44), y: y - h * (1 - peak * 0.2)))
        addCurve(to: CGPoint(x: x + r, y: y), control1: CGPoint(x: x + r * (0.56 - peak * 0.44), y: y - h * (1 - peak * 0.2)), control2: CGPoint(x: x + r * (1 + bulge * 1.5), y: y - h * (0.55 + bulge * 0.2)))
        closeSubpath()
    }

    /// Battlements along a wall's top.
    mutating func teeth(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ each: CGFloat, _ h: CGFloat) {
        let n = max(1, Int(w / each)), step = w / CGFloat(n)
        for i in 0..<n { let a = x + CGFloat(i) * step + step * 0.18; move(to: CGPoint(x: a, y: y)); addLine(to: CGPoint(x: a, y: y - h * 0.6)); addQuadCurve(to: CGPoint(x: a + step * 0.32, y: y - h), control: CGPoint(x: a, y: y - h * 0.9)); addQuadCurve(to: CGPoint(x: a + step * 0.64, y: y - h * 0.6), control: CGPoint(x: a + step * 0.64, y: y - h * 0.9)); addLine(to: CGPoint(x: a + step * 0.64, y: y)); closeSubpath() }
    }
}

extension Art {
    // MARK: - What cities share

    private func fill(_ c: GraphicsContext, _ colour: Color, _ draw: (inout Path) -> Void) { var p = Path(); draw(&p); c.fill(p, with: .color(colour)) }
    private func line(_ c: GraphicsContext, _ colour: Color, _ width: CGFloat, _ draw: (inout Path) -> Void) { var p = Path(); draw(&p); c.stroke(p, with: .color(colour), style: Art.round(width)) }

    /// The side away from the light: a shape's right part, a tone deeper.
    private func shaded(_ c: GraphicsContext, _ p: Path, from x: CGFloat, _ colour: Color = .black.opacity(0.09)) {
        clipped(c, p) { $0.fill(Path(CGRect(x: x, y: -900, width: 1400, height: 1900)), with: .color(colour)) }
    }

    private func heavens(_ stops: [(String, CGFloat)]) {
        g.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .linearGradient(Gradient(stops: stops.map { .init(color: hex($0.0), location: $0.1) }), startPoint: .zero, endPoint: pt(0, h)))
    }

    private func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ colour: String, _ alpha: Double) {
        g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .radialGradient(Gradient(colors: [hex(colour, alpha), hex(colour, 0)]), center: pt(x, y), startRadius: 0, endRadius: r))
    }

    /// A new moon: a round with another taken out of it, and nothing drawn
    /// where it was taken.
    private func crescent(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ k: CGFloat, _ colour: Color) {
        let whole = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), bite = Path(ellipseIn: CGRect(x: x + dx - r * k, y: y + dy - r * k, width: r * k * 2, height: r * k * 2))
        g.fill(whole.subtracting(bite), with: .color(colour))
    }

    /// Whether a place in the sky is clear of the greeting and the address
    /// field, whichever way up the window is: things in the sky go nowhere
    /// else.
    private func clear(_ x: CGFloat, _ y: CGFloat) -> Bool {
        let across = abs(x - w / 2)
        return y < 84 || y > 460 || across > (y > 185 ? 330 : 176)
    }

    /// A long flat cloud, rounded at its ends, in two or three layers.
    private func cloud(_ x: CGFloat, _ y: CGFloat, _ k: CGFloat, _ colour: Color) {
        guard clear(x - 26 * k, y), clear(x + 60 * k, y), clear(x + 120 * k, y) else { return }
        var p = Path()
        for (dx, dy, l) in [(CGFloat(0), CGFloat(0), CGFloat(120)), (22, -13, 66), (-26, 11, 88), (48, 11, 60)] { p.addRoundedRect(in: CGRect(x: x + dx * k, y: y + dy * k, width: l * k, height: 14 * k), cornerSize: CGSize(width: 7 * k, height: 7 * k)) }
        g.fill(p, with: .color(colour))
    }

    private func flock(_ at: [(CGFloat, CGFloat, CGFloat)], _ colour: Color) {
        guard at.allSatisfy({ clear($0.0, $0.1) }) else { return }
        line(g, colour, 1.7) { p in
            for (x, y, s) in at { p.move(to: pt(x - 9 * s, y - 3 * s)); p.addQuadCurve(to: pt(x, y), control: pt(x - 4 * s, y - 7 * s)); p.addQuadCurve(to: pt(x + 9 * s, y - 3 * s), control: pt(x + 4 * s, y - 7 * s)) }
        }
    }

    /// Towers far off, in one tone: `floors` for lit windows on them.
    private func skyline(_ x0: CGFloat, _ x1: CGFloat, _ foot: CGFloat, _ low: CGFloat, _ high: CGFloat, _ colour: Color, seed: UInt64, lit: Color? = nil, wide: ClosedRange<CGFloat> = 16...38) {
        var rng = Seeded(seed &* 7919), x = x0, body = Path(), windows = Path()
        while x < x1 {
            let a = min(CGFloat.random(in: wide, using: &rng), x1 - x), t = CGFloat.random(in: low...high, using: &rng), top = foot - t, kind = Int.random(in: 0...6, using: &rng)
            body.box(x, top, a + 0.6, t)
            switch kind {
            case 0: body.shape(pt(x, top + 0.5), pt(x + a, top + 0.5), pt(x + a, top - a * 0.4))
            case 1: body.box(x + a * 0.25, top - 7, a * 0.5, 8); body.box(x + a * 0.48, top - 20, 1.6, 14)
            case 2: body.box(x + a * 0.15, top - 5, a * 0.3, 6); body.box(x + a * 0.6, top - 4, a * 0.2, 5)
            case 3: body.dome(x + a / 2, top + 0.5, a * 0.8, a * 0.32)
            default: break
            }
            if lit != nil {
                for r in stride(from: top + 6, to: foot - 6, by: 7) { for q in stride(from: x + 4, to: x + a - 4, by: 5.5) where Int.random(in: 0...9, using: &rng) < 4 { windows.box(q, r, 2.4, 3) } }
            }
            x += a + (Int.random(in: 0...4, using: &rng) == 0 ? 6 : 0)
        }
        g.fill(body, with: .color(colour))
        if let lit { g.fill(windows, with: .color(lit)) }
    }

    /// A row of openings between two places.
    private func row(_ c: GraphicsContext, _ colour: Color, _ x0: CGFloat, _ x1: CGFloat, _ n: Int, _ y: CGFloat, _ wide: CGFloat, _ tall: CGFloat, point: CGFloat = 0) {
        let each = (x1 - x0) / CGFloat(n)
        fill(c, colour) { p in for i in 0..<n { p.arch(x0 + (CGFloat(i) + 0.5) * each, y, wide, tall, point: point) } }
    }

    private func palm(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ tall: CGFloat, _ lean: CGFloat, _ trunk: Color, _ leaf: Color, _ under: Color) {
        let top = pt(x + lean, y - tall)
        var t = Path(); t.move(to: pt(x - 3.4, y)); t.addQuadCurve(to: pt(top.x - 1.5, top.y), control: pt(x - 3 + lean * 0.1, y - tall * 0.55)); t.addLine(to: pt(top.x + 1.5, top.y)); t.addQuadCurve(to: pt(x + 3.4, y), control: pt(x + 3 + lean * 0.1, y - tall * 0.55)); t.closeSubpath()
        c.fill(t, with: .color(trunk))
        for (n, a) in [CGFloat(-2.9), -0.2, -2.45, -0.7, -1.95, -1.2, -1.57, 2.8, 0.34].enumerated() {
            let long = tall * 0.32 + 12, tip = pt(top.x + cos(a) * long, top.y + sin(a) * long * 0.62 + long * 0.34)
            var f = Path(); f.move(to: top)
            f.addQuadCurve(to: tip, control: pt(top.x + cos(a) * long * 0.62, top.y + sin(a) * long * 0.95 - long * 0.14))
            f.addQuadCurve(to: top, control: pt(top.x + cos(a) * long * 0.5, top.y + sin(a) * long * 0.62 + long * 0.1)); f.closeSubpath()
            c.fill(f, with: .color(n % 2 == 0 ? leaf : under))
        }
        dot(c, top.x - 2, top.y + 3, 2.6, trunk); dot(c, top.x + 3, top.y + 3.4, 2.4, trunk)
    }

    /// A round tree of a few overlapping crowns.
    private func tree(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ leaf: Color, _ light: Color, _ trunk: Color) {
        fill(c, trunk) { $0.shape(pt(x - r * 0.1, y), pt(x + r * 0.1, y), pt(x + r * 0.05, y - r * 1.2), pt(x - r * 0.05, y - r * 1.2)) }
        fill(c, leaf) { p in for (dx, dy, k) in [(CGFloat(-0.55), CGFloat(-1.15), CGFloat(0.58)), (0.55, -1.2, 0.56), (0, -1.62, 0.66), (0, -1.05, 0.6)] { p.circle(x + dx * r, y + dy * r, k * r) } }
        fill(c, light) { p in for (dx, dy, k) in [(CGFloat(-0.62), CGFloat(-1.3), CGFloat(0.3)), (-0.12, -1.86, 0.34), (0.44, -1.4, 0.26)] { p.circle(x + dx * r, y + dy * r, k * r) } }
    }

    /// Water, with the light lying on it in broken lines.
    private func water(_ top: CGFloat, _ deep: [String], _ shine: Color, seed: UInt64, from x0: CGFloat = 0) {
        g.fill(Path(CGRect(x: x0, y: top, width: w - x0, height: h - top)), with: .linearGradient(Gradient(colors: deep.map { hex($0) }), startPoint: pt(0, top), endPoint: pt(0, h)))
        var rng = Seeded(seed)
        fill(g, shine) { p in
            for y in stride(from: top + 6, to: h, by: 8.5) {
                var x = x0 + CGFloat.random(in: 0...50, using: &rng)
                while x < w { let l = CGFloat.random(in: 10...46, using: &rng); p.addRoundedRect(in: CGRect(x: x, y: y, width: l, height: 1.7), cornerSize: CGSize(width: 0.85, height: 0.85)); x += l + CGFloat.random(in: 24...110, using: &rng) }
            }
        }
    }

    private func chhatri(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ k: CGFloat, _ wall: Color, _ dome: Color, _ dark: Color) {
        fill(c, wall) { $0.box(x - 8 * k, y - 3 * k, 16 * k, 3 * k); $0.box(x - 9.5 * k, y - 17 * k, 19 * k, 2.6 * k) }
        fill(c, dark) { $0.box(x - 6.4 * k, y - 15 * k, 12.8 * k, 12 * k) }
        fill(c, wall) { p in for q in [CGFloat(-6.8), -1, 4.8] { p.box(x + q * k, y - 15 * k, 2 * k, 12 * k) } }
        fill(c, dome) { $0.dome(x, y - 17 * k, 15 * k, 11 * k, bulge: 0.12, peak: 0.6); $0.box(x - 0.6 * k, y - 34 * k, 1.2 * k, 7 * k) }
    }

    private func taxi(_ c: GraphicsContext, _ body: Color, _ roof: Color, _ glass: Color, _ dark: Color) {
        // An Ambassador, or a Padmini: round at both ends, on 0, facing right.
        c.fill(Path(svg: "M-31 -5C-33 -13 -30 -17 -20 -18C-16 -26 -12 -29 -2 -29C9 -29 13 -26 17 -18C27 -17 32 -15 32 -5Z"), with: .color(body))
        c.fill(Path(svg: "M-20 -18C-16 -26 -12 -29 -2 -29C9 -29 13 -26 17 -18Z"), with: .color(roof))
        c.fill(Path(svg: "M-15 -18C-12 -24 -10 -26 -3 -26L-3 -18ZM0 -18L0 -26C7 -26 10 -24 13 -18Z"), with: .color(glass))
        for x in [CGFloat(-19), 19] { dot(c, x, -5, 6, dark); dot(c, x, -5, 2.6, glass) }
        dot(c, 30, -11, 1.8, .white)
    }

    private func auto(_ c: GraphicsContext, _ low: Color, _ top: Color, _ dark: Color) {
        c.fill(Path(svg: "M-20 -5L-20 -28C-20 -33 -16 -35 -10 -35L6 -35C13 -34 17 -25 19 -16C24 -14 25 -10 24 -5Z"), with: .color(low))
        c.fill(Path(svg: "M-22 -26C-22 -34 -17 -37 -10 -37L7 -37C13 -36 16 -29 18 -23L-22 -23Z"), with: .color(top))
        c.fill(Path(svg: "M-6 -23L-6 -8L6 -8L8 -23Z"), with: .color(dark.opacity(0.75)))
        c.fill(Path(svg: "M10 -23L15 -23L17 -15L10 -15Z"), with: .color(.white.opacity(0.75)))
        for x in [CGFloat(-13), 19] { dot(c, x, -4, 5, dark); dot(c, x, -4, 2, .white.opacity(0.7)) }
    }

    // MARK: - Kolkata

    func kolkata() {
        heavens([("#fff3d6", 0), ("#ffe9bd", 0.45), ("#ffcf8a", 0.78), ("#ffb866", 1)])
        glow(w - 330, h - 150, 340, "#fff6dc", 0.95); dot(g, w - 330, h - 196, 58, hex("#fffaea", 0.95))
        cloud(150, 118, 1.1, .white.opacity(0.6)); cloud(w - 250, 96, 1.2, .white.opacity(0.62)); cloud(w - 420, 150, 0.7, .white.opacity(0.5))
        let river = h - 96
        skyline(330, w, river + 4, 26, 74, hex("#f2b46c", 0.55), seed: 3)
        // The 42, standing over all the rest, and the other bridge behind.
        fill(g, hex("#eda964", 0.6)) { $0.box(w - 520, river - 122, 24, 126); $0.box(w - 516, river - 132, 16, 12); $0.box(w - 509, river - 144, 2, 14) }
        skyline(330, w, river + 4, 12, 40, hex("#e39a55", 0.55), seed: 8)
        water(river, ["#e7a45f", "#c9784a", "#a85c44"], hex("#fff0cd", 0.5), seed: 5)

        // Howrah Bridge: two towers, the arms leaning out from them, and the
        // span hung between; every panel braced.
        let deck = river - 34, steel = hex("#47515c"), pale = hex("#6d7984"), a = max(w - 690, 482), b = w - 178, up: CGFloat = 110
        func top(_ x: CGFloat) -> CGFloat {
            if x < a { let t = (a - x) / 150; return deck - up + (up - 12) * pow(min(1, t), 0.82) }
            if x > b { let t = (x - b) / 150; return deck - up + (up - 12) * pow(min(1, t), 0.82) }
            let t = (x - a) / (b - a), d = min(t, 1 - t) * 2
            return deck - up + (up - 40) * pow(min(1, d / 0.62), 0.72) - (d > 0.62 ? sin((d - 0.62) / 0.38 * .pi / 2) * 7 : 0)
        }
        func truss(_ dx: CGFloat, _ dy: CGFloat, _ colour: Color, _ wide: CGFloat) {
            line(g, colour, wide) { p in
                var x = a - 150, n = 0; let step: CGFloat = 22
                p.move(to: pt(x + dx, top(x) + dy)); while x < b + 150 { x += 4; p.addLine(to: pt(x + dx, top(x) + dy)) }
                p.move(to: pt(a - 150 + dx, deck - 11 + dy)); p.addLine(to: pt(b + 150 + dx, deck - 11 + dy))
                x = a - 150 + 18
                while x < b + 146 {
                    p.line(pt(x + dx, top(x) + dy), pt(x + dx, deck - 11 + dy))
                    let next = min(b + 150, x + step); if n % 2 == 0 { p.line(pt(x + dx, top(x) + dy), pt(next + dx, deck - 11 + dy)) } else { p.line(pt(x + dx, deck - 11 + dy), pt(next + dx, top(next) + dy)) }
                    x += step; n += 1
                }
            }
        }
        truss(9, -4, pale.opacity(0.75), 1.3); truss(0, 0, steel, 2)
        fill(g, steel) { p in
            p.box(a - 270, deck - 6, b - a + 560, 8)
            for x in [a, b] { p.shape(pt(x - 9, river + 6), pt(x + 9, river + 6), pt(x + 5, deck - up - 7), pt(x - 5, deck - up - 7)); p.box(x - 17, river - 6, 34, 16); p.box(x - 1, deck - up - 17, 2, 12) }
        }
        fill(g, hex("#ffe9b8")) { p in for i in 0..<34 { p.circle(a - 250 + CGFloat(i) * 25, deck - 9, 1.5) } }
        // A tram and a bus going over.
        for (x, colour) in [(a + 96, "#2f6f8f"), (a + 330, "#c0392b"), (a + 178, "#f2b21b")] { fill(g, hex(colour)) { $0.addRoundedRect(in: CGRect(x: x, y: deck - 16, width: colour == "#f2b21b" ? 14 : 30, height: 10), cornerSize: CGSize(width: 2, height: 2)) }; fill(g, hex("#fff2d0")) { p in for k in 0..<(colour == "#f2b21b" ? 2 : 5) { p.box(x + 2.5 + CGFloat(k) * 5.4, deck - 14, 3.4, 3.6) } } }

        // The bank, and the Memorial on its lawn.
        fill(g, hex("#8a9a4b")) { p in p.move(to: pt(0, river - 26)); p.addCurve(to: pt(470, river + 22), control1: pt(200, river - 34), control2: pt(400, river - 18)); p.addCurve(to: pt(330, h), control1: pt(500, river + 44), control2: pt(420, h - 24)); p.addLine(to: pt(0, h)); p.closeSubpath() }
        victoria(placed(g, 206, river - 22, scale: 1.02))
        for (x, r) in [(CGFloat(14), CGFloat(30)), (52, 20), (356, 20), (392, 27)] { tree(g, x, river - 14, r, hex("#5f7a3a"), hex("#86994a"), hex("#6a4a2c")) }
        palm(g, 420, river - 6, 104, 10, hex("#7a5531"), hex("#5f7a3a"), hex("#7f9447")); palm(g, 446, river, 78, 14, hex("#7a5531"), hex("#6b8440"), hex("#86994a"))
        // Red Road, a tram on its rails, and the yellow taxi.
        fill(g, hex("#a9653f")) { $0.move(to: pt(0, h - 34)); $0.addCurve(to: pt(372, h - 26), control1: pt(150, h - 40), control2: pt(290, h - 36)); $0.addLine(to: pt(330, h)); $0.addLine(to: pt(0, h)); $0.closeSubpath() }
        line(g, hex("#e9c28c", 0.9), 1.2) { p in p.bend(pt(0, h - 20), pt(180, h - 27), pt(350, h - 15)); p.bend(pt(0, h - 14), pt(180, h - 20), pt(344, h - 9)) }
        tram(placed(g, 96, h - 17)); taxi(placed(g, 232, h - 12, scale: 1.08), hex("#f7bd1c"), hex("#f7bd1c"), hex("#4b4038"), hex("#3a2a20")); taxi(placed(g, 310, h - 9, scale: 0.98), hex("#f7bd1c"), hex("#f7bd1c"), hex("#4b4038"), hex("#3a2a20"))
        // Two country boats, and the white plumes of autumn's grass.
        nouka(placed(g, w * 0.55, h - 26, scale: 1.12)); nouka(mirrored(placed(g, w - 118, h - 40, scale: 0.8), about: 0))
        kash(w - 300, h + 4, 16, seed: 9); kash(418, h + 6, 11, seed: 4)
        flock([(w - 210, 214, 1), (w - 180, 200, 0.9), (w - 148, 216, 0.9)], hex("#8a5a33", 0.7))
    }

    private func victoria(_ c: GraphicsContext) {
        // White marble, 340 wide, standing on 0 about its middle.
        let wall = hex("#fff8ea"), shade = hex("#ecd5b0"), dark = hex("#b88a5c"), green = hex("#dfe3cf")
        fill(c, shade) { $0.box(-176, -8, 352, 10); $0.box(-168, -14, 336, 7) }
        // Corner towers.
        for s in [CGFloat(-1), 1] {
            let x = s * 146
            fill(c, wall) { $0.box(x - 20, -92, 40, 79); $0.box(x - 23, -95, 46, 4); $0.box(x - 15, -121, 30, 27); $0.box(x - 18, -124, 36, 4) }
            row(c, dark, x - 13, x + 13, 3, -96, 6, 20); row(c, dark, x - 14, x + 14, 2, -58, 8, 18); row(c, dark, x - 14, x + 14, 2, -24, 8, 20)
            var d = Path(); d.dome(x, -124, 30, 23); c.fill(d, with: .color(wall)); shaded(c, d, from: x + 3, hex("#c99b62", 0.35)); fill(c, wall) { $0.box(x - 3, -152, 6, 7); $0.box(x - 0.9, -160, 1.8, 10) }
        }
        // The long wings, two storeys of windows and a balustrade.
        fill(c, wall) { $0.box(-128, -70, 256, 57); $0.box(-131, -74, 262, 5) }
        fill(c, shade) { p in p.box(-128, -43, 256, 2.4); for i in 0..<43 { p.box(-128 + CGFloat(i) * 6, -79, 2.6, 5) }; p.box(-130, -81, 260, 2.2) }
        for (x0, x1) in [(CGFloat(-126), CGFloat(-50)), (50, 126)] { row(c, dark, x0, x1, 6, -49, 6.4, 15); row(c, dark, x0, x1, 6, -17, 7.4, 20) }
        // The middle: a great arch between piers, small domes by the drum.
        for x in [CGFloat(-40), 40] {
            fill(c, wall) { $0.box(x - 11, -104, 22, 26) }; row(c, dark, x - 9, x + 9, 2, -84, 5, 14)
            var d = Path(); d.dome(x, -104, 21, 15); c.fill(d, with: .color(wall)); shaded(c, d, from: x + 2, hex("#c99b62", 0.35)); fill(c, wall) { $0.box(x - 0.8, -126, 1.6, 9) }
        }
        fill(c, wall) { $0.box(-47, -88, 94, 75); $0.box(-51, -92, 102, 5) }
        fill(c, shade) { $0.arch(0, -13, 50, 66) }; fill(c, dark) { $0.arch(0, -13, 38, 56) }; fill(c, hex("#8e6240")) { $0.arch(0, -13, 20, 34) }
        for x in [CGFloat(-36), 36] { fill(c, dark) { $0.arch(x, -52, 8, 20); $0.arch(x, -17, 9, 24) } }
        // The drum, its columns, and the dome with the Angel on it.
        fill(c, wall) { $0.box(-36, -124, 72, 33); $0.box(-39, -127, 78, 4) }; row(c, dark, -34, 34, 9, -95, 4.6, 24)
        var d = Path(); d.move(to: pt(-34, -127)); d.addCurve(to: pt(0, -178), control1: pt(-36, -154), control2: pt(-20, -176)); d.addCurve(to: pt(34, -127), control1: pt(20, -176), control2: pt(36, -154)); d.closeSubpath()
        c.fill(d, with: .color(wall)); shaded(c, d, from: 5, hex("#c99b62", 0.32))
        line(c, shade, 1) { p in for k in [CGFloat(-0.62), -0.3, 0, 0.3, 0.62] { p.bend(pt(k * 34, -128), pt(k * 35, -158), pt(k * 7, -177)) } }
        fill(c, wall) { $0.box(-7, -188, 14, 11); $0.dome(0, -188, 13, 8) }; fill(c, dark) { $0.box(-1, -205, 2, 11); $0.circle(0, -207, 2); $0.leaf(pt(0, -202), pt(-9, -209), 2); $0.leaf(pt(0, -202), pt(9, -209), 2) }
        fill(c, green) { $0.box(-176, 1, 352, 2) }
    }

    private func tram(_ c: GraphicsContext) {
        for (x, colour) in [(CGFloat(-78), "#fff2d6"), (4, "#fff2d6")] {
            fill(c, hex(colour)) { $0.addRoundedRect(in: CGRect(x: x, y: -40, width: 76, height: 34), cornerSize: CGSize(width: 5, height: 5)) }
            fill(c, hex("#2f6f8f")) { $0.box(x, -21, 76, 14) }; fill(c, hex("#f7bd1c")) { $0.box(x, -23, 76, 2.4) }
            fill(c, hex("#5b4636")) { p in for k in 0..<6 { p.addRoundedRect(in: CGRect(x: x + 5 + CGFloat(k) * 11.6, y: -35, width: 8.4, height: 9.6), cornerSize: CGSize(width: 1.5, height: 1.5)) } }
            fill(c, hex("#3f3228")) { $0.box(x + 4, -43, 68, 3.4); $0.circle(x + 18, -4, 4.4); $0.circle(x + 58, -4, 4.4) }
        }
        line(c, hex("#3f3228"), 1.4) { $0.line(pt(30, -43), pt(46, -66)); $0.line(pt(41, -67), pt(51, -65)) }
        line(c, hex("#3f3228", 0.55), 0.9) { $0.line(pt(-100, -68), pt(300, -62)) }
    }

    private func nouka(_ c: GraphicsContext) {
        fill(c, hex("#5b2c1e", 0.25)) { $0.ring(0, 6, 62, 4) }
        c.fill(Path(svg: "M-66 -17C-46 -4 40 -4 62 -21C58 -4 44 5 20 6L-28 6C-50 5 -62 -4 -66 -17Z"), with: .color(hex("#4a2a20")))
        c.fill(Path(svg: "M-34 -5C-34 -24 -20 -28 -4 -28C12 -28 24 -23 24 -6Z"), with: .color(hex("#c58b4b")))
        line(c, hex("#8a5528"), 1.1) { p in for k in 0..<6 { let x = -28 + CGFloat(k) * 9.6; p.bend(pt(x, -6), pt(x - 1, -20), pt(x + 3, -26)) } }
        dot(c, 45, -38, 3.6, hex("#3a2018")); c.fill(Path(svg: "M40 -13L41 -34L49 -34L50 -14Z"), with: .color(hex("#fff2d6")))
        line(c, hex("#3a2018"), 1.8) { $0.line(pt(47, -30), pt(56, -25)); $0.line(pt(60, -46), pt(50, 10)) }
    }

    private func kash(_ x: CGFloat, _ y: CGFloat, _ n: Int, seed: UInt64) {
        var rng = Seeded(seed)
        for i in 0..<n {
            let a = x + CGFloat(i) * 7 - CGFloat(n) * 3.5, tall = CGFloat.random(in: 40...84, using: &rng), lean = CGFloat.random(in: 6...22, using: &rng)
            line(g, hex("#a9a253"), 1.3) { $0.bend(pt(a, y), pt(a, y - tall * 0.6), pt(a + lean, y - tall)) }
            var plume = Path(); plume.leaf(pt(a + lean * 0.5, y - tall * 0.72), pt(a + lean * 1.7, y - tall - 20), 4.6, bend: -2); g.fill(plume, with: .color(hex("#fffaf0", 0.95)))
            line(g, hex("#e6cfa6"), 0.7) { $0.line(pt(a + lean * 0.6, y - tall * 0.78), pt(a + lean * 1.5, y - tall - 14)) }
        }
    }

    // MARK: - Delhi

    func delhi() {
        heavens([("#2b1a3d", 0), ("#432449", 0.42), ("#7f3a55", 0.72), ("#cf6a55", 0.9), ("#f0a064", 1)])
        glow(w * 0.5, h - 40, 460, "#ffb070", 0.42)
        crescent(w - 250, 118, 25, 10, -6, 0.88, hex("#ffe9cf"))
        stars(34, seed: 5, below: 0.42, hex("#ffe9cf"))
        cloud(120, 150, 1.0, hex("#a35468", 0.35)); cloud(w - 330, 222, 0.9, hex("#a35468", 0.32))
        let foot = h - 62
        skyline(0, w, foot + 2, 30, 84, hex("#8a3f56", 0.6), seed: 12); skyline(0, w, foot + 2, 14, 46, hex("#6e3150", 0.75), seed: 17, lit: hex("#ffd08a", 0.5))
        // The Signature Bridge, its pylon bent like hands in greeting.
        let px = w - 92, gold = hex("#f3b562")
        line(g, hex("#ffd9a0", 0.55), 1) { p in for i in 0..<15 { let t = CGFloat(i) / 14; p.line(pt(px - 7 - t * 20, foot - 214 + t * 76), pt(px - 262 + t * 176, foot - 24)) }; for i in 0..<6 { let t = CGFloat(i) / 5; p.line(pt(px + 4, foot - 216 + t * 60), pt(px + 92 - t * 34, foot - 24)) } }
        g.fill(Path(svg: "M0 0L26 0C14 -60 -4 -110 -6 -150C-6 -180 6 -204 14 -222L4 -224C-10 -204 -22 -180 -22 -150C-22 -110 -6 -60 0 0Z").applying(CGAffineTransform(translationX: px - 6, y: foot)), with: .color(gold))
        g.fill(Path(svg: "M16 0L26 0C14 -60 -4 -110 -6 -150C-6 -180 6 -204 14 -222L10 -223C-2 -204 -13 -180 -13 -150C-13 -110 4 -60 16 0Z").applying(CGAffineTransform(translationX: px - 6, y: foot)), with: .color(hex("#b9653f")))
        fill(g, hex("#5a2a48")) { $0.box(px - 280, foot - 25, 400, 6); for i in 0..<9 { $0.box(px - 262 + CGFloat(i) * 40, foot - 20, 5, 22) } }
        fill(g, hex("#ffe2a6")) { p in for i in 0..<17 { p.circle(px - 274 + CGFloat(i) * 23, foot - 28, 1.5) } }
        // Lawns, and the lit stone on them.
        fill(g, hex("#3b2440")) { $0.move(to: pt(0, foot - 8)); $0.addCurve(to: pt(w, foot - 6), control1: pt(w * 0.3, foot + 8), control2: pt(w * 0.7, foot + 8)); $0.addLine(to: pt(w, h)); $0.addLine(to: pt(0, h)); $0.closeSubpath() }
        humayun(placed(g, 268, foot + 3, scale: 0.98)); qutub(placed(g, 92, foot + 6)); lotusTemple(placed(g, w - 262, foot + 6, scale: 1.02))
        for (x, r) in [(CGFloat(24), CGFloat(24)), (146, 18), (410, 23), (448, 16), (w - 412, 22), (w - 448, 15), (w - 22, 25)] { tree(g, x, foot + 10, r, hex("#4a2b4c"), hex("#6a3a58"), hex("#301b34")) }
        // Kartavya Path running up to India Gate.
        fill(g, hex("#7d4358", 0.8)) { $0.shape(pt(w / 2 - 15, foot + 6), pt(w / 2 + 15, foot + 6), pt(w / 2 + 150, h), pt(w / 2 - 150, h)) }
        line(g, hex("#ffd9a0", 0.65), 1.3) { $0.line(pt(w / 2 - 15, foot + 6), pt(w / 2 - 150, h)); $0.line(pt(w / 2 + 15, foot + 6), pt(w / 2 + 150, h)) }
        glow(w / 2, foot - 40, 120, "#ffcf8a", 0.4)
        indiaGate(placed(g, w / 2, foot + 8, scale: 0.98))
        for s in [CGFloat(-1), 1] { for i in 0..<4 { let t = CGFloat(i), x = w / 2 + s * (92 + t * t * 13 + t * 26), y = foot + 12 + t * 8, k = 1 + t * 0.2; line(g, hex("#2a1730"), 1.6) { $0.line(pt(x, y), pt(x, y - 27 * k)) }; dot(g, x, y - 29 * k, 5.5 * k, hex("#ffd890", 0.28)); dot(g, x, y - 29 * k, 2.4 * k, hex("#ffeec4")) } }
        auto(placed(g, w / 2 - 238, h - 9, scale: 1.05), hex("#2f8a57"), hex("#f4c22e"), hex("#1f1226")); auto(mirrored(placed(g, w / 2 + 262, h - 12, scale: 0.95), about: 0), hex("#2f8a57"), hex("#f4c22e"), hex("#1f1226"))
        flock([(300, 300, 1), (326, 288, 0.9), (350, 302, 0.9), (280, 318, 0.7), (w - 190, 286, 0.9), (w - 164, 298, 0.8)], hex("#ffd9b0", 0.6))
    }

    private func stars(_ n: Int, seed: UInt64, below: CGFloat, _ colour: Color) {
        var rng = Seeded(seed &* 104729)
        for _ in 0..<n {
            let x = CGFloat.random(in: 4...(w - 4), using: &rng), y = CGFloat.random(in: 20...(h * below), using: &rng), r = CGFloat.random(in: 0.7...1.7, using: &rng), a = 0.25 + 0.5 * strewn(x, y)
            guard clear(x, y) else { continue }
            var c = g; c.opacity = a; dot(c, x, y, r, colour)
        }
    }

    private func qutub(_ c: GraphicsContext) {
        // Five storeys, each narrower, each ending in a balcony; the lower
        // three fluted red sandstone, the upper two banded with marble.
        let red = hex("#d9794f"), deep = hex("#a94c3a"), marble = hex("#f6d8ae"), heights: [CGFloat] = [104, 62, 49, 34, 29]
        var y: CGFloat = 0, half: CGFloat = 25
        fill(c, deep) { $0.box(-34, -6, 68, 8) }
        for (n, tall) in heights.enumerated() {
            let next = half - tall * 0.052 - (n == 0 ? 0 : 1)
            var s = Path(); s.shape(pt(-half, y), pt(half, y), pt(next, y - tall), pt(-next, y - tall)); c.fill(s, with: .color(n > 2 ? marble : red))
            if n < 3 {
                line(c, deep.opacity(0.7), 1.3) { p in for k in stride(from: CGFloat(-0.8), through: 0.8, by: 0.267) { p.line(pt(k * half, y), pt(k * next, y - tall)) } }
                fill(c, marble.opacity(0.85)) { p in for k in 1...(n == 0 ? 3 : 1) { let q = y - tall * CGFloat(k) / CGFloat(n == 0 ? 4 : 2), z = half - (half - next) * CGFloat(k) / CGFloat(n == 0 ? 4 : 2); p.box(-z, q - 3, z * 2, 5) } }
            } else { fill(c, red) { p in for k in 1...2 { p.box(-half, y - tall * CGFloat(k) / 3 - 2, half * 2 - 1, 4) } } }
            shaded(c, s, from: next * 0.25, hex("#4a1a35", 0.24))
            y -= tall
            if n < 4 {
                fill(c, deep) { $0.shape(pt(-next, y + 6), pt(next, y + 6), pt(next + 7, y - 1), pt(-next - 7, y - 1)) }
                fill(c, marble) { $0.box(-next - 7.5, y - 4, next * 2 + 15, 3.4) }; y -= 3
            }
            half = next - 1.5
        }
        fill(c, marble) { $0.box(-half - 3, y - 3, half * 2 + 6, 3.4); $0.dome(0, y - 3, half * 1.7, 7) }
    }

    private func humayun(_ c: GraphicsContext) {
        let red = hex("#cf6c4a"), deep = hex("#8f3d3a"), marble = hex("#fbe3c3"), dark = hex("#5d2438")
        // The plinth: a long arcade.
        fill(c, red) { $0.box(-138, -30, 276, 31); $0.box(-141, -33, 282, 4) }; row(c, dark, -134, 134, 17, 0, 10, 23, point: 1)
        // Two wings and the tall middle, each with its niche.
        fill(c, red) { $0.box(-92, -87, 184, 55); $0.box(-34, -100, 68, 68) }
        line(c, marble, 1.8) { p in p.addRect(CGRect(x: -30, y: -96, width: 60, height: 62)); p.addRect(CGRect(x: -88, y: -83, width: 52, height: 49)); p.addRect(CGRect(x: 36, y: -83, width: 52, height: 49)) }
        fill(c, deep) { $0.arch(0, -33, 42, 56, point: 1); $0.arch(-62, -33, 30, 42, point: 1); $0.arch(62, -33, 30, 42, point: 1) }
        fill(c, dark) { $0.arch(0, -33, 20, 32, point: 1); $0.arch(-62, -33, 14, 24, point: 1); $0.arch(62, -33, 14, 24, point: 1) }
        fill(c, hex("#ffd28a")) { $0.arch(0, -33, 9, 17, point: 1) }
        for x in [CGFloat(-80), -48, 48, 80] { chhatri(c, x, -87, 0.86, red, marble, dark) }
        fill(c, red) { $0.box(-29, -113, 58, 14) }; fill(c, marble) { $0.box(-31, -116, 62, 4) }
        var d = Path(); d.dome(0, -116, 58, 50, bulge: 0.16, peak: 0.34); c.fill(d, with: .color(marble)); shaded(c, d, from: 5, hex("#c06a54", 0.34))
        fill(c, hex("#f3b562")) { $0.box(-1, -183, 2, 18); $0.circle(0, -170, 2.6); $0.circle(0, -177, 1.8) }
    }

    private func lotusTemple(_ c: GraphicsContext) {
        // Three rows of marble petals; the outer ones lie open.
        let lit = hex("#fff1de"), mid = hex("#f3cdb4"), shade = hex("#d79a90")
        fill(c, hex("#7fb7c4", 0.75)) { $0.ring(0, 1, 128, 8) }
        func petal(_ x: CGFloat, _ lean: CGFloat, _ wide: CGFloat, _ tall: CGFloat, _ one: Color, _ two: Color) {
            let tip = pt(x + lean, -tall)
            fill(c, one) { p in p.move(to: pt(x - wide / 2, 0)); p.addCurve(to: tip, control1: pt(x - wide * 0.66 + lean * 0.2, -tall * 0.5), control2: pt(tip.x - wide * 0.2, -tall * 0.84)); p.addCurve(to: pt(x + wide / 2, 0), control1: pt(tip.x + wide * 0.2, -tall * 0.84), control2: pt(x + wide * 0.66 + lean * 0.2, -tall * 0.5)); p.closeSubpath() }
            fill(c, two) { p in p.move(to: pt(x, 0)); p.addQuadCurve(to: tip, control: pt(x + wide * 0.06 + lean * 0.3, -tall * 0.6)); p.addCurve(to: pt(x + wide / 2, 0), control1: pt(tip.x + wide * 0.2, -tall * 0.84), control2: pt(x + wide * 0.66 + lean * 0.2, -tall * 0.5)); p.closeSubpath() }
        }
        petal(-30, 8, 52, 112, mid, shade); petal(30, -8, 52, 112, mid, shade); petal(0, 0, 56, 122, lit, mid)
        petal(-56, -2, 50, 84, lit, mid); petal(56, 2, 50, 84, mid, shade); petal(-24, -2, 48, 78, lit, mid); petal(24, 2, 48, 78, lit, mid)
        petal(-88, -26, 46, 48, lit, mid); petal(88, 26, 46, 48, mid, shade); petal(-52, -13, 46, 42, lit, mid); petal(52, 13, 46, 42, lit, mid); petal(0, 0, 58, 40, lit, mid)
        fill(c, mid) { $0.box(-116, -3, 232, 5) }
    }

    private func indiaGate(_ c: GraphicsContext) {
        let stone = hex("#f0b27e"), light = hex("#ffd9aa"), deep = hex("#b9684f"), dark = hex("#6a2f43")
        fill(c, deep) { $0.box(-62, -6, 124, 7) }
        var body = Path(); body.box(-52, -112, 104, 107); c.fill(body, with: .color(stone)); shaded(c, body, from: 22, hex("#8f3d4a", 0.24))
        fill(c, light) { $0.box(-56, -116, 112, 5); $0.box(-54, -88, 108, 2.4); $0.box(-46, -127, 92, 11); $0.box(-34, -136, 68, 9); $0.box(-20, -141, 40, 5) }
        fill(c, deep) { $0.ring(0, -142, 15, 3) }
        fill(c, light) { $0.arch(0, -6, 52, 78) }; fill(c, dark) { $0.arch(0, -6, 43, 72) }
        fill(c, hex("#e0805c")) { p in p.addRect(CGRect(x: -21.5, y: -14, width: 43, height: 8)) }
        for x in [CGFloat(-39), 39] { fill(c, deep) { $0.box(x - 6, -60, 12, 40); $0.circle(x, -73, 5) }; fill(c, dark) { $0.box(x - 3.6, -56, 7.2, 33) } }
        fill(c, hex("#7a3b46", 0.8)) { p in for i in 0..<5 { p.box(-13 + CGFloat(i) * 5.6, -103, 3.4, 8) } }
        fill(c, hex("#ffbe55")) { $0.leaf(pt(0, -10), pt(0, -24), 3.4) }
    }

    // MARK: - Mumbai

    func mumbai() {
        heavens([("#12132f", 0), ("#1d1b48", 0.42), ("#3a2867", 0.68), ("#7c3f7c", 0.85), ("#c65f78", 1)])
        stars(46, seed: 3, below: 0.5, .white)
        glow(170, 132, 130, "#cfd3ff", 0.22); dot(g, 170, 132, 29, hex("#f4efe0")); for (x, y, r) in [(CGFloat(160), CGFloat(124), CGFloat(5)), (178, 140, 7), (182, 120, 3.4)] { dot(g, x, y, r, hex("#ddd5c4")) }
        cloud(w - 300, 128, 1.1, hex("#5a4488", 0.4)); cloud(260, 196, 0.8, hex("#5a4488", 0.36))
        let sea = h - 108
        skyline(0, w, sea + 3, 50, 138, hex("#3d2d6c"), seed: 21, lit: hex("#ffcf8a", 0.4)); skyline(0, w, sea + 3, 24, 88, hex("#2a2156"), seed: 33, lit: hex("#ffd99a", 0.75))
        // Antilia's stacked floors, and the twin Imperials with their spires.
        fill(g, hex("#30265f")) { p in for x in [w * 0.41, w * 0.41 + 33] { p.box(x, sea - 116, 23, 118); p.shape(pt(x + 3, sea - 115), pt(x + 20, sea - 115), pt(x + 11.5, sea - 138)); p.box(x + 10.7, sea - 152, 1.6, 16) } }
        fill(g, hex("#ffd99a", 0.6)) { p in for x in [w * 0.41, w * 0.41 + 33] { for r in 0..<15 { for q in 0..<3 where (r * 7 + q * 5 + Int(x)) % 3 != 0 { p.box(x + 4 + CGFloat(q) * 6, sea - 109 + CGFloat(r) * 7.4, 3, 3.2) } } } }
        g.fill(Path(CGRect(x: 0, y: sea, width: w, height: h - sea)), with: .linearGradient(Gradient(colors: [hex("#7a4482"), hex("#33276a"), hex("#1a1a46")]), startPoint: pt(0, sea), endPoint: pt(0, h)))
        // The Queen's Necklace: the lamps of Marine Drive round the bay, and each one's light on the water.
        for i in 0..<58 {
            let t = CGFloat(i) / 57, x = 300 + t * (w - 520), y = sea + 5 + sin(t * .pi) * 13
            var c = g; c.blendMode = .plusLighter
            c.fill(Path(CGRect(x: x - 0.9, y: y + 3, width: 1.8, height: 16 + CGFloat((i * 37) % 30))), with: .linearGradient(Gradient(colors: [hex("#ffc873", 0.55), hex("#ffc873", 0)]), startPoint: pt(0, y), endPoint: pt(0, y + 42)))
            dot(c, x, y, 5.5, hex("#ffb74f", 0.3)); dot(g, x, y, 2, hex("#fff0c4"))
        }
        var rng = Seeded(77)
        fill(g, hex("#e9a5b8", 0.25)) { p in for _ in 0..<110 { let y = CGFloat.random(in: (sea + 26)...h, using: &rng), l = CGFloat.random(in: 8...40, using: &rng); p.addRoundedRect(in: CGRect(x: CGFloat.random(in: 0...w, using: &rng), y: y, width: l, height: 1.5), cornerSize: CGSize(width: 0.7, height: 0.7)) } }
        // The Sea Link: two bent towers like folded hands, their stays, and the road going out.
        let deck = sea + 8
        func deckAt(_ x: CGFloat) -> CGFloat { deck + 30 * pow(max(0, (300 - x) / 330), 1.6) }
        for (x, k) in [(CGFloat(118), CGFloat(1)), (252, 0.7)] {
            let y = deckAt(x), t = 246 * k
            line(g, hex("#dfe2ff", 0.6), 0.9) { p in for i in 0..<15 { let q = CGFloat(i) / 14, up = y - t * (0.94 - q * 0.42), out = (18 + (1 - q) * 118) * k; p.line(pt(x - 2, up), pt(x - out, deckAt(x - out))); p.line(pt(x + 2, up), pt(x + out, deckAt(x + out))) } }
            fill(g, hex("#eef0ff")) { p in for s in [CGFloat(-1), 1] { p.move(to: pt(x + s * 17 * k, y + 34 * k)); p.addLine(to: pt(x + s * 24 * k, y - 8 * k)); p.addLine(to: pt(x + s * 2.4 * k, y - t)); p.addLine(to: pt(x, y - t)); p.addLine(to: pt(x + s * 15 * k, y - 8 * k)); p.addLine(to: pt(x + s * 10 * k, y + 34 * k)); p.closeSubpath() } }
            dot(g, x, y - t - 3, 2.2, hex("#ff6b5a")); glow(x, y - 20, 70 * k, "#cfd3ff", 0.2)
        }
        var road = Path(); road.move(to: pt(-10, deckAt(-10))); for x in stride(from: CGFloat(0), through: 420, by: 10) { road.addLine(to: pt(x, deckAt(x))) }
        var under = road; under.addLine(to: pt(420, deckAt(420) + 3)); for x in stride(from: CGFloat(420), through: -10, by: -10) { under.addLine(to: pt(x, deckAt(x) + 4 + 5 * max(0, (300 - x) / 310))) }; under.closeSubpath()
        g.fill(under, with: .color(hex("#17173c")))
        fill(g, hex("#17173c")) { p in for x in stride(from: CGFloat(18), to: 420, by: 44) { let k = max(0.35, (330 - x) / 330); p.box(x, deckAt(x), 7 * k + 1.5, 30 * k + 5) } }
        g.stroke(road, with: .color(hex("#ffcf8a", 0.9)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [0.1, 9]))
        // Apollo Bunder: the Taj behind, the Gateway in front of it.
        let quay = h - 34
        taj(placed(g, w - 116, quay, scale: 0.98))
        glow(w - 296, quay - 60, 150, "#ffb765", 0.36)
        fill(g, hex("#241d4c")) { $0.move(to: pt(w - 440, quay)); $0.addLine(to: pt(w, quay)); $0.addLine(to: pt(w, h)); $0.addLine(to: pt(w - 470, h)); $0.closeSubpath() }
        fill(g, hex("#4a3a78")) { $0.box(w - 440, quay, 440, 3) }
        gateway(placed(g, w - 304, quay, scale: 1.02))
        taxi(placed(g, w - 128, h - 8, scale: 1.05), hex("#16132e"), hex("#f7bd1c"), hex("#ffe0a0"), hex("#0a0818")); taxi(mirrored(placed(g, w - 46, h - 6, scale: 1), about: 0), hex("#16132e"), hex("#f7bd1c"), hex("#ffe0a0"), hex("#0a0818"))
        // Fishing boats riding at anchor, lamps lit.
        for (x, y, k) in [(w * 0.46, h - 24, CGFloat(1)), (w * 0.37, h - 48, 0.66), (w * 0.56, h - 52, 0.6)] {
            let c = placed(g, x, y, scale: k)
            c.fill(Path(svg: "M-52 -12C-30 -4 30 -4 56 -20L46 6C20 12 -24 12 -44 6Z"), with: .color(hex("#c2453f"))); c.fill(Path(svg: "M-48 -3C-26 4 28 4 51 -8L49 -2C24 9 -24 9 -46 3Z"), with: .color(hex("#f3e6d2")))
            c.fill(Path(svg: "M-26 -9L-24 -26L2 -26L4 -8Z"), with: .color(hex("#2f7f8f"))); fill(c, hex("#ffe0a0")) { $0.box(-20, -22, 7, 7); $0.box(-9, -22, 7, 7) }
            line(c, hex("#120f2c"), 1.8) { $0.line(pt(16, -8), pt(16, -58)); $0.line(pt(16, -54), pt(52, -20)); $0.line(pt(16, -54), pt(-24, -26)) }
            dot(c, 16, -60, 7, hex("#ffb74f", 0.35)); dot(c, 16, -60, 2.6, hex("#fff0c4"))
        }
    }

    private func gateway(_ c: GraphicsContext) {
        // Basalt, lit gold: the tall arch, one low arch each side, four turrets.
        let stone = hex("#f0b56e"), light = hex("#ffd99a"), deep = hex("#b8693f"), dark = hex("#4a2550")
        fill(c, deep) { $0.box(-104, -5, 208, 6) }
        var body = Path(); body.box(-98, -78, 196, 73); body.box(-46, -108, 92, 103); c.fill(body, with: .color(stone)); shaded(c, body, from: 46, hex("#6a2a4a", 0.24))
        fill(c, light) { $0.box(-101, -82, 56, 5); $0.box(45, -82, 56, 5); $0.box(-50, -112, 100, 5) }
        fill(c, stone) { $0.teeth(-98, -82, 52, 7, 6); $0.teeth(46, -82, 52, 7, 6); $0.teeth(-48, -112, 96, 7, 7) }
        fill(c, light) { $0.arch(0, -5, 60, 86, point: 1) }; fill(c, dark) { $0.arch(0, -5, 50, 78, point: 1) }; fill(c, hex("#c65f78", 0.55)) { $0.arch(0, -5, 28, 46, point: 1) }
        for x in [CGFloat(-72), 72] {
            fill(c, light) { $0.arch(x, -5, 36, 54, point: 1) }; fill(c, dark) { $0.arch(x, -5, 28, 47, point: 1) }
            line(c, deep, 0.9) { p in for i in 0..<6 { p.line(pt(x - 17 + CGFloat(i) * 6.8, -62), pt(x - 17 + CGFloat(i) * 6.8, -72)) } }
        }
        fill(c, deep) { p in for i in 0..<15 { p.box(-41 + CGFloat(i) * 5.7, -103, 3, 5) } }
        for x in [CGFloat(-50), 50] {
            fill(c, stone) { $0.box(x - 8, -124, 16, 120); $0.box(x - 10, -127, 20, 4) }; fill(c, dark) { $0.arch(x, -108, 7, 14, point: 1); $0.arch(x, -60, 6, 16, point: 1); $0.arch(x, -26, 6, 16, point: 1) }
            fill(c, stone) { $0.box(x - 6, -140, 12, 14); $0.box(x - 8.4, -142, 16.8, 3) }; fill(c, dark) { $0.box(x - 3.4, -138, 2.6, 10); $0.box(x + 0.8, -138, 2.6, 10) }
            fill(c, light) { $0.dome(x, -142, 14, 12, bulge: 0.12, peak: 0.6); $0.box(x - 0.7, -161, 1.4, 9) }
        }
        var d = Path(); d.dome(0, -118, 44, 22); c.fill(d, with: .color(stone)); shaded(c, d, from: 3, hex("#6a2a4a", 0.22)); fill(c, light) { $0.box(-24, -120, 48, 3) }
    }

    private func taj(_ c: GraphicsContext) {
        let wall = hex("#6b4f86"), light = hex("#8a6799"), red = hex("#c4565a"), lit = hex("#ffdc98")
        fill(c, wall) { $0.box(-104, -136, 240, 137) }; fill(c, light) { $0.box(-106, -139, 244, 4); $0.box(-104, -92, 240, 2); $0.box(-104, -48, 240, 2) }
        for r in 0..<6 { row(c, (r % 2 == 0 ? lit : hex("#ffc873")).opacity(0.86), -98, 130, 19, -8 - CGFloat(r) * 22, 5.4, 12) }
        fill(c, red) { $0.shape(pt(-104, -139), pt(136, -139), pt(128, -152), pt(-96, -152)) }
        for x in [CGFloat(-98), -34, 104] { fill(c, light) { $0.box(x - 12, -158, 24, 158) }; for r in 0..<6 { row(c, lit, x - 9, x + 9, 2, -12 - CGFloat(r) * 24, 5, 13) }; fill(c, red) { $0.dome(x, -158, 26, 26, bulge: 0.06, peak: 0.4); $0.box(x - 0.8, -196, 1.6, 13) } }
        fill(c, light) { $0.box(12, -172, 50, 24) }; row(c, lit, 14, 60, 6, -152, 4.4, 14)
        var d = Path(); d.dome(37, -172, 52, 48, bulge: 0.04, peak: 0.24); c.fill(d, with: .color(red)); shaded(c, d, from: 40, hex("#2a1440", 0.26))
        fill(c, light) { $0.box(32, -230, 10, 12); $0.dome(37, -230, 11, 9, peak: 0.5); $0.box(36.2, -250, 1.6, 13) }
    }

    // MARK: - Bengaluru

    func bengaluru() {
        heavens([("#f5effb", 0), ("#efe5f8", 0.45), ("#f9dfe6", 0.78), ("#fdebd2", 1)])
        glow(w * 0.42, h - 170, 330, "#fff4d8", 0.8); cloud(96, 124, 1.1, .white.opacity(0.85)); cloud(330, 78, 0.8, .white.opacity(0.75)); cloud(w - 560, 118, 0.7, .white.opacity(0.7))
        let foot = h - 104
        skyline(0, w, foot + 4, 40, 128, hex("#d9cbe8"), seed: 41); skyline(0, w, foot + 4, 20, 70, hex("#c9b8de"), seed: 47)
        // Glass towers of the tech parks, and UB City with its stepped crown.
        for (x, wide, tall, one, two) in [(CGFloat(26), CGFloat(46), CGFloat(186), "#9fb6df", "#7f98cb"), (232, 40, 148, "#b9a7dc", "#9a86c8"), (278, 34, 112, "#9fc7d8", "#7fadc4")] {
            var t = Path(); t.move(to: pt(x, foot)); t.addLine(to: pt(x, foot - tall)); t.addLine(to: pt(x + wide, foot - tall - 16)); t.addLine(to: pt(x + wide, foot)); t.closeSubpath()
            g.fill(t, with: .color(hex(one))); shaded(g, t, from: x + wide * 0.56, hex(two))
            clipped(g, t) { c in line(c, .white.opacity(0.42), 0.9) { p in for y in stride(from: foot, to: foot - tall - 20, by: -9) { p.line(pt(x, y), pt(x + wide, y - 6)) }; for k in 1..<4 { p.line(pt(x + wide * CGFloat(k) / 4, foot), pt(x + wide * CGFloat(k) / 4, foot - tall - 20)) } } }
        }
        let ub: CGFloat = 146
        fill(g, hex("#e9b8a4")) { p in p.box(ub - 28, foot - 176, 56, 180); p.box(ub - 21, foot - 200, 42, 26); p.box(ub - 14, foot - 218, 28, 20); p.box(ub - 7, foot - 232, 14, 16); p.box(ub - 1.1, foot - 262, 2.2, 32); p.box(ub - 42, foot - 108, 84, 112) }
        fill(g, hex("#c98a86", 0.55)) { $0.box(ub + 8, foot - 176, 20, 180); $0.box(ub + 6, foot - 200, 15, 26); $0.box(ub + 28, foot - 108, 14, 112) }
        fill(g, hex("#8f7fb8", 0.72)) { p in for r in 0..<17 { for q in 0..<4 { p.box(ub - 22 + CGFloat(q) * 12, foot - 168 + CGFloat(r) * 9.6, 7, 5.4) } }; for q in 0..<3 { p.box(ub - 15 + CGFloat(q) * 11, foot - 195, 7, 14) } }
        // Cubbon Park, and the Vidhana Soudha rising from it.
        for i in 0..<18 { let x = CGFloat(i) * 72 - 10 + CGFloat((i * 29) % 22); tree(g, x, foot + 12, 22 + CGFloat((i * 13) % 11), [hex("#8fb98a"), hex("#7aa97c"), hex("#a3c48e")][i % 3], [hex("#abce9c"), hex("#97c091"), hex("#bcd6a2")][i % 3], hex("#7b6a5c")) }
        soudha(placed(g, w / 2 - 6, foot + 14, scale: 0.84))
        fill(g, hex("#9cc48b")) { $0.move(to: pt(0, foot + 10)); $0.addCurve(to: pt(w, foot + 10), control1: pt(w * 0.3, foot + 22), control2: pt(w * 0.7, foot + 22)); $0.addLine(to: pt(w, h)); $0.addLine(to: pt(0, h)); $0.closeSubpath() }
        fill(g, hex("#86b27c")) { $0.move(to: pt(0, foot + 36)); $0.addCurve(to: pt(w, foot + 30), control1: pt(w * 0.3, foot + 20), control2: pt(w * 0.65, foot + 48)); $0.addLine(to: pt(w, h)); $0.addLine(to: pt(0, h)); $0.closeSubpath() }
        for (i, x) in stride(from: CGFloat(340), to: w - 330, by: 44).enumerated() { for k in -1...1 { dot(g, x + CGFloat(k) * 6, foot + 24 + CGFloat(abs(k)) * 2, 4.6, hex(i % 2 == 0 ? "#e7698f" : "#f3b04a")) }; dot(g, x, foot + 19, 4, hex(i % 2 == 0 ? "#f59ab5" : "#f8cf7e")) }
        palace(placed(g, w - 216, foot + 24, scale: 0.92))
        // Namma Metro on its viaduct.
        let rail = h - 46
        fill(g, hex("#d8cfe0")) { p in for x in stride(from: CGFloat(46), to: w, by: 156) { p.box(x - 7, rail + 8, 14, 50); p.shape(pt(x - 24, rail + 8), pt(x + 24, rail + 8), pt(x + 7, rail + 22), pt(x - 7, rail + 22)) } }
        fill(g, hex("#ece5f1")) { $0.box(0, rail, w, 9) }; fill(g, hex("#c4b7d2")) { $0.box(0, rail + 7, w, 3) }
        let head = w * 0.6
        fill(g, hex("#f7f4fa")) { p in p.addRoundedRect(in: CGRect(x: 60, y: rail - 28, width: head - 90, height: 26), cornerSize: CGSize(width: 4, height: 4)); p.move(to: pt(head - 40, rail - 28)); p.addLine(to: pt(head - 26, rail - 28)); p.addCurve(to: pt(head, rail - 2), control1: pt(head - 8, rail - 27), control2: pt(head - 1, rail - 14)); p.addLine(to: pt(head - 40, rail - 2)); p.closeSubpath() }
        fill(g, hex("#7a3f98")) { p in p.box(60, rail - 11, head - 62, 5); for i in 0...4 { p.box(60 + CGFloat(i) * (head - 90) / 4 - 1, rail - 28, 2.4, 26) } }
        fill(g, hex("#4e4468")) { p in for x in stride(from: CGFloat(68), to: head - 40, by: 17) { p.addRoundedRect(in: CGRect(x: x, y: rail - 24, width: 12, height: 9.5), cornerSize: CGSize(width: 2, height: 2)) }; p.move(to: pt(head - 25, rail - 24)); p.addCurve(to: pt(head - 6, rail - 14), control1: pt(head - 14, rail - 24), control2: pt(head - 8, rail - 20)); p.addLine(to: pt(head - 25, rail - 14)); p.closeSubpath() }
        // The pink trumpet trees in flower, over everything.
        blossom([(pt(w + 34, h - 40), pt(w - 20, h - 230), pt(w + 10, h - 380), pt(w - 40, 190), 14, 6), (pt(w - 40, 192), pt(w - 66, 120), pt(w - 150, 76), pt(w - 268, 74), 6, 1.6), (pt(w - 40, 192), pt(w - 34, 130), pt(w - 62, 60), pt(w - 80, -10), 6, 2.4), (pt(w - 6, h - 360), pt(w - 60, h - 386), pt(w - 130, h - 416), pt(w - 214, h - 410), 6.4, 1.5), (pt(w - 6, h - 270), pt(w - 40, h - 310), pt(w - 70, h - 316), pt(w - 118, h - 296), 5, 1.4), (pt(w - 128, 96), pt(w - 170, 120), pt(w - 200, 150), pt(w - 222, 178), 3, 1.2)], seed: 6)
        var rng = Seeded(13)
        for _ in 0..<26 { let x = w - CGFloat.random(in: 20...520, using: &rng), y = CGFloat.random(in: 250...(h - 60), using: &rng); guard strewn(x, y) > 0.3 else { continue }; var p = Path(); let a = CGFloat.random(in: 0...6, using: &rng); p.leaf(pt(x, y), pt(x + cos(a) * 7, y + sin(a) * 7), 2.4); g.fill(p, with: .color(hex("#e583b4", 0.8))) }
        flock([(430, 158, 0.9), (456, 146, 0.8), (480, 160, 0.8)], hex("#8f7fb8", 0.7))
    }

    /// Branches with clusters of trumpet flowers.
    private func blossom(_ limbs: [(CGPoint, CGPoint, CGPoint, CGPoint, CGFloat, CGFloat)], seed: UInt64) {
        var rng = Seeded(seed &* 31337), spots: [(CGPoint, CGFloat)] = []
        for (a, b, c, d, from, to) in limbs {
            var left: [CGPoint] = [], right: [CGPoint] = []
            for i in 0...30 {
                let t = CGFloat(i) / 30, u = 1 - t
                let p = pt(u * u * u * a.x + 3 * u * u * t * b.x + 3 * u * t * t * c.x + t * t * t * d.x, u * u * u * a.y + 3 * u * u * t * b.y + 3 * u * t * t * c.y + t * t * t * d.y)
                let half = from + (to - from) * t; left.append(pt(p.x - half * 0.8, p.y - half * 0.5)); right.append(pt(p.x + half * 0.8, p.y + half * 0.5))
                if i > 7, from < 10, i % 2 == 0 { for _ in 0..<3 { spots.append((pt(p.x + .random(in: -24...24, using: &rng), p.y + .random(in: -22...22, using: &rng)), .random(in: 0.72...1.2, using: &rng))) } }
            }
            var limb = Path(); limb.addLines(left + right.reversed()); limb.closeSubpath(); g.fill(limb, with: .color(hex("#6d5560")))
        }
        let pinks = ["#f3a9cb", "#ea86b6", "#dd6aa3", "#f8c6dc"]
        for (n, (p, k)) in spots.enumerated() {
            fill(g, hex(pinks[(n * 7) % 4])) { q in for i in 0..<5 { let a = CGFloat(i) / 5 * 2 * .pi + CGFloat(n); q.circle(p.x + cos(a) * 7 * k, p.y + sin(a) * 7 * k, 5.8 * k) } }
            fill(g, hex(pinks[(n * 7 + 1) % 4], 0.9)) { q in for i in 0..<3 { let a = CGFloat(i) / 3 * 2 * .pi + CGFloat(n) * 2; q.circle(p.x + cos(a) * 4 * k, p.y + sin(a) * 4 * k, 3.2 * k) } }
            dot(g, p.x, p.y, 2.1 * k, hex("#fbe08a"))
        }
    }

    private func soudha(_ c: GraphicsContext) {
        // Granite: long wings of three storeys, the pillared porch, one great
        // dome with the lions on it, and a smaller at each shoulder and end.
        let wall = hex("#f3ddc0"), light = hex("#fff0d9"), deep = hex("#d9b48d"), dark = hex("#9a7568"), gold = hex("#e9b872")
        fill(c, deep) { $0.box(-222, -6, 444, 7) }
        fill(c, wall) { $0.box(-214, -62, 428, 57) }; fill(c, light) { $0.box(-217, -66, 434, 5); $0.box(-214, -44, 428, 2.4); $0.box(-214, -25, 428, 2.4) }
        fill(c, wall) { $0.teeth(-214, -66, 428, 8, 5) }
        for (x0, x1) in [(CGFloat(-190), CGFloat(-62)), (62, 190)] { for r in 0..<3 { row(c, dark, x0, x1, 12, -47 + CGFloat(r) * 20, 6, 12.5) } }
        for x in [CGFloat(-202), 202] { fill(c, wall) { $0.box(x - 14, -78, 28, 73); $0.box(x - 16, -81, 32, 4) }; for r in 0..<3 { row(c, dark, x - 10, x + 10, 2, -52 + CGFloat(r) * 20, 5, 11) }; fill(c, gold) { $0.dome(x, -81, 26, 20, bulge: 0.08, peak: 0.36); $0.box(x - 0.8, -110, 1.6, 11) } }
        // The middle.
        fill(c, wall) { $0.box(-62, -92, 124, 87); $0.box(-66, -96, 132, 5) }; fill(c, light) { $0.box(-50, -84, 100, 7) }
        fill(c, dark) { $0.box(-44, -76, 88, 58) }; fill(c, light) { p in for i in 0..<9 { p.box(-46 + CGFloat(i) * 11, -77, 4.4, 60) } }
        fill(c, light) { p in for i in 0..<5 { p.box(-52 - CGFloat(i) * 5, -18 + CGFloat(i) * 3.4, 104 + CGFloat(i) * 10, 3.6) } }
        fill(c, wall) { $0.teeth(-64, -96, 128, 8, 6) }
        for x in [CGFloat(-53), 53] { fill(c, wall) { $0.box(x - 11, -113, 22, 20); $0.box(x - 13, -115, 26, 3) }; row(c, dark, x - 9, x + 9, 3, -97, 3.6, 12); fill(c, gold) { $0.dome(x, -115, 22, 18, bulge: 0.08, peak: 0.36); $0.box(x - 0.8, -142, 1.6, 11) } }
        fill(c, wall) { $0.box(-32, -120, 64, 28); $0.box(-36, -124, 72, 5) }; row(c, dark, -30, 30, 8, -98, 4.4, 18); fill(c, wall) { $0.box(-27, -132, 54, 9) }
        var d = Path(); d.dome(0, -132, 56, 38, bulge: 0.08, peak: 0.16); c.fill(d, with: .color(gold)); shaded(c, d, from: 4, hex("#b87a4a", 0.32))
        line(c, hex("#fbe0b0", 0.8), 1.1) { p in for k in [CGFloat(-0.7), -0.36, 0] { p.bend(pt(k * 28, -133), pt(k * 32, -156), pt(k * 5, -169)) } }
        fill(c, light) { $0.box(-7, -176, 14, 7); $0.box(-4.4, -186, 8.8, 11); $0.circle(-3, -189, 3); $0.circle(3, -189, 3); $0.circle(0, -191, 3) }
        line(c, hex("#7b6a5c"), 1.2) { $0.line(pt(0, -92), pt(0, -112)) }; fill(c, hex("#f08a3c")) { $0.box(0.6, -112, 13, 3) }; fill(c, .white) { $0.box(0.6, -109, 13, 3) }; fill(c, hex("#3f9a5c")) { $0.box(0.6, -106, 13, 3) }
    }

    private func palace(_ c: GraphicsContext) {
        // Bangalore Palace: Tudor, with ivy on its walls and one tall tower.
        let wall = hex("#ecc79a"), light = hex("#f8e0bd"), deep = hex("#c99a70"), dark = hex("#7f5f63"), ivy = hex("#7aa06c")
        func turret(_ x: CGFloat, _ wide: CGFloat, _ tall: CGFloat) { fill(c, wall) { $0.box(x - wide / 2, -tall, wide, tall); $0.box(x - wide / 2 - 3, -tall - 10, wide + 6, 11); $0.teeth(x - wide / 2 - 3, -tall - 10, wide + 6, 6, 6) }; fill(c, deep) { $0.box(x + wide * 0.18, -tall, wide * 0.32, tall); $0.box(x - wide / 2 - 3, -tall - 1, wide + 6, 2) }; fill(c, dark) { $0.arch(x - wide * 0.1, -tall + 26, wide * 0.24, 15); $0.arch(x - wide * 0.1, -tall + 54, wide * 0.24, 15) } }
        fill(c, wall) { $0.box(-118, -56, 236, 57); $0.teeth(-118, -56, 236, 8, 6) }; fill(c, ivy) { p in p.box(-118, -30, 236, 31); for i in 0..<24 { p.circle(-116 + CGFloat(i) * 10.2, -30 - CGFloat((i * 7) % 9), 6.6) } }
        row(c, dark, -112, -58, 4, -34, 7, 14); row(c, dark, 60, 112, 4, -34, 7, 14)
        turret(-104, 22, 74); turret(-66, 20, 82); turret(76, 24, 84); turret(108, 20, 70); turret(24, 22, 138)
        fill(c, light) { $0.box(-40, -66, 58, 67); $0.box(-44, -70, 66, 5) }; row(c, dark, -38, 16, 4, 0, 10, 27); row(c, dark, -38, 16, 6, -42, 6, 14); fill(c, .white.opacity(0.85)) { $0.box(-42, -40, 62, 3) }
        fill(c, deep) { $0.shape(pt(-42, -70), pt(20, -70), pt(8, -82), pt(-30, -82)) }
    }

    // MARK: - Chennai

    func chennai() {
        heavens([("#e6f4f1", 0), ("#eef6ec", 0.36), ("#fdeccf", 0.62), ("#ffcba0", 0.8), ("#ff9f7d", 1)])
        let sea = h - 128
        glow(w * 0.57, sea, 330, "#fff1c9", 0.95)
        clipped(g, Path(CGRect(x: 0, y: 0, width: w, height: sea))) { c in dot(c, w * 0.57, sea + 6, 70, hex("#ff7a59")); dot(c, w * 0.57, sea + 6, 60, hex("#ff8f63")) }
        cloud(w - 420, 128, 0.9, .white.opacity(0.8)); cloud(270, 96, 1.05, .white.opacity(0.85)); cloud(w - 210, 74, 1, .white.opacity(0.75))
        // The Bay of Bengal.
        water(sea, ["#ffb48c", "#5fb8b2", "#2f9aa0"], .white.opacity(0.6), seed: 15)
        fill(g, hex("#fff1c9", 0.75)) { p in for i in 0..<9 { let l = 96 - CGFloat(i) * 7 + CGFloat((i * 23) % 17); p.addRoundedRect(in: CGRect(x: w * 0.57 - l / 2 + CGFloat((i * 31) % 13) - 6, y: sea + 4 + CGFloat(i) * 7, width: l, height: 2.8), cornerSize: CGSize(width: 1.4, height: 1.4)) } }
        for (x, y, k, sail) in [(w * 0.44, sea + 6, CGFloat(0.44), "#ffffff"), (w * 0.69, sea + 12, 0.56, "#d9483b"), (w * 0.38, sea + 16, 0.6, "#2b6fb3")] {
            let c = placed(g, x, y, scale: k); c.fill(Path(svg: "M-36 -4C-16 4 20 4 40 -8L30 8L-26 8Z"), with: .color(hex("#5b3a34"))); c.fill(Path(svg: "M-2 -66L34 -10L-2 -8Z"), with: .color(hex(sail))); c.fill(Path(svg: "M-6 -58L-26 -10L-6 -8Z"), with: .color(hex(sail, 0.75))); line(c, hex("#5b3a34"), 2) { $0.line(pt(-4, -68), pt(-4, 0)) }
        }
        // The town on the left: Central's red brick behind, the gopuram before it.
        let shore = h - 66
        skyline(0, 330, shore, 40, 110, hex("#f2b9a0", 0.7), seed: 51); skyline(w - 300, w, shore, 40, 118, hex("#f0b6a2", 0.7), seed: 58)
        fill(g, hex("#e7a48f", 0.85)) { $0.box(w - 246, shore - 152, 44, 154) }; fill(g, hex("#fff1dc", 0.7)) { p in for r in 0..<14 { p.box(w - 242, shore - 146 + CGFloat(r) * 10.4, 36, 3.4) } }
        fill(g, hex("#f3d9a4")) { p in p.move(to: pt(0, shore - 12)); p.addCurve(to: pt(520, shore + 24), control1: pt(200, shore - 10), control2: pt(380, shore + 4)); p.addCurve(to: pt(w, shore - 16), control1: pt(700, shore + 46), control2: pt(w - 260, shore + 6)); p.addLine(to: pt(w, h)); p.addLine(to: pt(0, h)); p.closeSubpath() }
        line(g, .white, 3.4) { $0.move(to: pt(-4, shore - 14)); $0.addCurve(to: pt(520, shore + 22), control1: pt(200, shore - 12), control2: pt(380, shore + 2)); $0.addCurve(to: pt(w + 4, shore - 18), control1: pt(700, shore + 44), control2: pt(w - 260, shore + 4)) }
        central(placed(g, 332, shore + 7, scale: 0.84))
        palm(g, 246, shore + 4, 150, 16, hex("#8a5a3c"), hex("#3f8f6c"), hex("#5faa7e"))
        gopuram(placed(g, 128, shore + 8, scale: 1.04))
        palm(g, 18, shore + 16, 196, 20, hex("#8a5a3c"), hex("#3f8f6c"), hex("#5faa7e")); palm(g, 442, shore + 16, 88, 18, hex("#8a5a3c"), hex("#4a9a74"), hex("#6ab389"))
        // The lighthouse on the Marina, and palms round it.
        lighthouse(placed(g, w - 148, shore - 2))
        palm(g, w - 80, shore + 2, 164, -18, hex("#8a5a3c"), hex("#3f8f6c"), hex("#5faa7e")); palm(g, w - 34, shore + 8, 206, -26, hex("#8a5a3c"), hex("#4a9a74"), hex("#6ab389")); palm(g, w - 214, shore + 2, 116, -12, hex("#8a5a3c"), hex("#4a9a74"), hex("#6ab389"))
        // Boats drawn up on the sand, painted as their owners like.
        for (x, y, k, one, two, turn) in [(w * 0.41, h - 16, CGFloat(1), "#2b7fb8", "#f4c22e", CGFloat(-3)), (w * 0.56, h - 11, 1.08, "#d9483b", "#ffffff", 2), (w * 0.70, h - 20, 0.9, "#2f9a6c", "#f49a3c", -2)] {
            let c = placed(g, x, y, turn: turn, scale: k)
            fill(c, hex("#c99a62", 0.5)) { $0.ring(0, 9, 68, 5) }
            c.fill(Path(svg: "M-72 -22C-50 -8 44 -8 74 -30C70 -4 56 9 30 10L-36 10C-58 8 -70 -4 -72 -22Z"), with: .color(hex(one)))
            c.fill(Path(svg: "M-71 -14C-46 0 44 0 72 -21L70 -13C44 7 -44 7 -69 -6Z"), with: .color(hex(two)))
            c.fill(Path(svg: "M-60 -17C-40 -9 36 -9 60 -23C40 -14 -36 -14 -60 -17Z"), with: .color(hex("#4a2f2a"))); dot(c, 58, -11, 3.6, .white); dot(c, 59, -11, 1.8, hex("#1f2a2c"))
            line(c, hex("#4a2f2a"), 1.6) { $0.line(pt(-40, -16), pt(30, -36)); $0.line(pt(-30, -15), pt(40, -33)) }
        }
        // A kolam on the sand.
        let k = placed(g, w - 174, h - 22); line(k, .white, 1.7) { p in for i in 0..<8 { let a = CGFloat(i) / 8 * 2 * .pi; p.leaf(.zero, pt(cos(a) * 40, sin(a) * 14), 5) }; p.ring(0, 0, 25, 8.6); p.ring(0, 0, 46, 16) }
        flock([(w * 0.62, 470, 0.7), (w * 0.645, 462, 0.6), (w - 300, 196, 1), (w - 270, 184, 0.9), (430, 168, 0.9), (456, 156, 0.8)], hex("#a8644e", 0.7))
    }

    private func gopuram(_ c: GraphicsContext) {
        // Kapaleeshwarar's: a stone base, seven tiers drawn in as they climb,
        // every one crowded with painted figures, and a barrel roof of kalasams.
        let stone = hex("#d9b48c"), deep = hex("#a87a5c"), dark = hex("#5b3a3a"), paints = ["#e2574c", "#f2b134", "#3f9fb0", "#6fae6a", "#e98a5c", "#b86aa8", "#f6d9a8"]
        fill(c, deep) { $0.box(-92, -6, 184, 8) }
        fill(c, stone) { $0.box(-84, -66, 168, 61); $0.box(-88, -70, 176, 6); $0.box(-86, -38, 172, 4) }
        line(c, deep, 1.6) { p in for i in 0..<8 where i != 3 && i != 4 { let x = -73.5 + CGFloat(i) * 21; p.line(pt(x, -8), pt(x, -36)); p.line(pt(x, -42), pt(x, -62)) } }
        fill(c, deep) { $0.box(-22, -60, 44, 55) }; fill(c, dark) { $0.box(-16, -54, 32, 49) }; fill(c, hex("#ffcf8a")) { $0.box(-6, -34, 12, 29) }
        var y: CGFloat = -70, half: CGFloat = 78
        let tiers = 7
        for n in 0..<tiers {
            let tall: CGFloat = 31 - CGFloat(n) * 1.9, next = half - 6.4
            fill(c, hex(n % 2 == 0 ? "#f3d6ab" : "#ecc79c")) { $0.shape(pt(-half, y), pt(half, y), pt(next, y - tall), pt(-next, y - tall)) }
            // Little shrines side by side, a figure in each.
            let m = max(5, Int(half * 2 / 13)) | 1, each = (half + next) / CGFloat(m)
            for i in 0..<m {
                let x = -(half + next) / 2 + (CGFloat(i) + 0.5) * each, mid = i == m / 2, colour = hex(paints[(i * 3 + n * 2) % paints.count])
                fill(c, colour) { $0.box(x - each * 0.36, y - tall * 0.62, each * 0.72, tall * 0.5); $0.dome(x, y - tall * 0.6, each * 0.8, tall * 0.34, bulge: 0.1, peak: 0.4) }
                if mid { fill(c, dark) { $0.arch(x, y - tall * 0.1, each * 0.66, tall * 0.56) } } else {
                    dot(c, x, y - tall * 0.46, each * 0.13, hex("#fff1dc")); fill(c, hex(paints[(i + n * 3 + 2) % paints.count])) { $0.shape(pt(x - each * 0.2, y - tall * 0.14), pt(x + each * 0.2, y - tall * 0.14), pt(x + each * 0.1, y - tall * 0.38), pt(x - each * 0.1, y - tall * 0.38)) }
                }
            }
            fill(c, deep) { $0.box(-next - 4, y - tall - 1, next * 2 + 8, 3) }; fill(c, hex("#fff1dc")) { p in p.box(-next - 5, y - tall - 3, next * 2 + 10, 2.4); for i in 0..<Int(next / 4) { p.circle(-next + 2 + CGFloat(i) * 8.2, y - tall - 3.4, 1.7) } }
            var side = Path(); side.shape(pt(half * 0.42, y), pt(half, y), pt(next, y - tall), pt(next * 0.42, y - tall)); c.fill(side, with: .color(hex("#8a3f3a", 0.12)))
            y -= tall + 2; half = next - 1
        }
        // The roof, with its horned ends and nine gold pots.
        var roof = Path(); roof.move(to: pt(-half - 2, y)); roof.addCurve(to: pt(-half + 3, y - 25), control1: pt(-half - 9, y - 9), control2: pt(-half - 6, y - 21)); roof.addLine(to: pt(half - 3, y - 25)); roof.addCurve(to: pt(half + 2, y), control1: pt(half + 6, y - 21), control2: pt(half + 9, y - 9)); roof.closeSubpath()
        c.fill(roof, with: .color(hex("#3f9fb0"))); line(c, hex("#fff1dc"), 1.1) { p in for i in 1..<9 { let x = -half + CGFloat(i) * half * 2 / 9; p.bend(pt(x, y), pt(x + 2, y - 14), pt(x, y - 25)) } }
        for s in [CGFloat(-1), 1] { dot(c, s * (half + 1), y - 12, 9, hex("#f2b134")); dot(c, s * (half + 1), y - 12, 5.4, hex("#e2574c")) }
        fill(c, hex("#e0962a")) { p in for i in 0..<9 { let x = -half + 4 + CGFloat(i) * (half * 2 - 8) / 8; p.ring(x, y - 29, 2.7, 3.4); p.shape(pt(x - 1.4, y - 31), pt(x + 1.4, y - 31), pt(x, y - 39)) } }
    }

    private func central(_ c: GraphicsContext) {
        let red = hex("#c8473c"), deep = hex("#9c332f"), white = hex("#fff3e2"), dark = hex("#5f2a2e"), slate = hex("#f3e6dc")
        fill(c, red) { $0.box(-112, -64, 224, 65) }; fill(c, white) { $0.box(-114, -67, 228, 4); $0.box(-112, -35, 224, 3) }
        fill(c, slate) { $0.shape(pt(-114, -67), pt(114, -67), pt(102, -80), pt(-102, -80)) }
        for y in [CGFloat(-40), -5] { row(c, white, -108, 108, 15, y, 11, 24); row(c, dark, -108, 108, 15, y, 7.4, 20) }
        for x in [CGFloat(-104), 104] { fill(c, red) { $0.box(x - 15, -88, 30, 89) }; fill(c, white) { $0.box(x - 17, -91, 34, 4) }; row(c, white, x - 13, x + 13, 1, -56, 18, 28); row(c, dark, x - 13, x + 13, 2, -56, 5.6, 20); fill(c, slate) { $0.shape(pt(x - 17, -91), pt(x + 17, -91), pt(x + 5, -118), pt(x - 5, -118)); $0.box(x - 0.8, -128, 1.6, 11) } }
        var t = Path(); t.box(8, -172, 38, 173); c.fill(t, with: .color(red)); shaded(c, t, from: 32, hex("#5f2a2e", 0.24))
        fill(c, white) { $0.box(5, -138, 44, 3.4); $0.box(5, -98, 44, 3.4); $0.box(4, -176, 46, 5) }
        row(c, white, 10, 44, 2, -104, 12, 26); row(c, dark, 10, 44, 2, -104, 8, 22); row(c, dark, 12, 42, 2, -72, 8, 20)
        dot(c, 27, -157, 14, white); dot(c, 27, -157, 11.4, hex("#fffaf0")); line(c, dark, 1.6) { $0.line(pt(27, -157), pt(27, -165)); $0.line(pt(27, -157), pt(33, -154)) }
        fill(c, slate) { $0.shape(pt(4, -176), pt(50, -176), pt(35, -212), pt(19, -212)); $0.box(26, -226, 2, 15) }; fill(c, deep) { $0.shape(pt(30, -176), pt(50, -176), pt(35, -212), pt(30, -212)) }
    }

    private func lighthouse(_ c: GraphicsContext) {
        // Eleven storeys, three-sided, banded red and white, a wide head.
        let red = hex("#df4a3f"), white = hex("#fff6ea"), shade = hex("#a8403c", 0.2)
        fill(c, white) { $0.box(-34, -26, 68, 27) }; fill(c, red) { $0.box(-36, -29, 72, 4) }; row(c, hex("#6a4a4a"), -30, 30, 5, -5, 7, 14)
        var body = Path(); body.box(-15, -238, 30, 212); c.fill(body, with: .color(white))
        fill(c, red) { p in for i in 0..<5 { p.box(-15, -220 + CGFloat(i) * 40, 30, 20) } }
        shaded(c, body, from: 3, shade); fill(c, hex("#6a4a4a")) { p in for i in 0..<10 { p.box(-9, -214 + CGFloat(i) * 20, 5, 8) } }
        fill(c, red) { $0.shape(pt(-15, -238), pt(15, -238), pt(25, -250), pt(-25, -250)) }; fill(c, white) { $0.box(-26, -255, 52, 6) }
        fill(c, hex("#7fc4c4")) { $0.box(-19, -270, 38, 15) }; line(c, white, 1.8) { p in for i in 0..<5 { p.line(pt(-19 + CGFloat(i) * 9.5, -270), pt(-19 + CGFloat(i) * 9.5, -255)) } }
        fill(c, red) { $0.box(-23, -275, 46, 5); $0.dome(0, -275, 24, 14) }; fill(c, white) { $0.box(-1, -304, 2, 17) }; dot(c, 0, -281, 4, hex("#ffe08a"))
    }

    // MARK: - Hyderabad

    func hyderabad() {
        heavens([("#072523", 0), ("#0b332f", 0.42), ("#11504a", 0.7), ("#2c7a63", 0.88), ("#b79a5a", 1)])
        stars(60, seed: 9, below: 0.55, hex("#fdf0cf"))
        glow(w - 210, 136, 150, "#f3dc9a", 0.24); crescent(w - 210, 136, 32, 13, -7, 0.875, hex("#fbe9b8"))
        dot(g, w - 176, 142, 2.6, hex("#fbe9b8"))
        let lake = h - 100
        // Golconda on its hill, far off.
        fill(g, hex("#1a5a50")) { p in p.move(to: pt(180, lake + 2)); p.addCurve(to: pt(478, lake - 104), control1: pt(280, lake - 20), control2: pt(380, lake - 96)); p.addLine(to: pt(560, lake - 108)); p.addCurve(to: pt(820, lake + 2), control1: pt(660, lake - 96), control2: pt(720, lake - 16)); p.closeSubpath() }
        fill(g, hex("#236b5c")) { p in p.box(484, lake - 136, 70, 32); p.teeth(484, lake - 136, 70, 7, 6); p.box(508, lake - 154, 22, 20); p.teeth(508, lake - 154, 22, 6, 5); for (x, y) in [(CGFloat(392), lake - 72), (434, lake - 92), (604, lake - 94), (652, lake - 70), (350, lake - 46)] { p.box(x - 11, y - 14, 22, 40); p.teeth(x - 12, y - 14, 24, 6, 5) }; p.shape(pt(350, lake - 46), pt(484, lake - 112), pt(484, lake - 96), pt(350, lake - 28)); p.shape(pt(554, lake - 112), pt(652, lake - 72), pt(652, lake - 56), pt(554, lake - 96)) }
        fill(g, hex("#ffd98a", 0.85)) { p in for (x, y) in [(CGFloat(500), lake - 122), (519, lake - 143), (538, lake - 122), (392, lake - 62), (434, lake - 82), (604, lake - 84), (652, lake - 60)] { p.arch(x, y + 4, 4.4, 9, point: 1) } }
        // HITEC City's glass on the right, lit.
        skyline(w - 520, w, lake + 3, 60, 150, hex("#17564e"), seed: 61, lit: hex("#bfe8c8", 0.5), wide: 24...46); skyline(w - 480, w, lake + 3, 30, 92, hex("#0f433d"), seed: 66, lit: hex("#ffd98a", 0.75))
        g.fill(Path(CGRect(x: 0, y: lake, width: w, height: h - lake)), with: .linearGradient(Gradient(colors: [hex("#3a7f63"), hex("#12534b"), hex("#083430")]), startPoint: pt(0, lake), endPoint: pt(0, h)))
        var rng = Seeded(31)
        fill(g, hex("#f3dc9a", 0.3)) { p in for _ in 0..<130 { let l = CGFloat.random(in: 8...40, using: &rng); p.addRoundedRect(in: CGRect(x: CGFloat.random(in: 0...w, using: &rng), y: CGFloat.random(in: (lake + 5)...h, using: &rng), width: l, height: 1.5), cornerSize: CGSize(width: 0.7, height: 0.7)) } }
        // The cable bridge at Durgam Cheruvu.
        let deck = lake - 8
        for (x, k) in [(w - 126, CGFloat(1)), (w - 346, 0.76)] {
            let t = 214 * k
            for s in [CGFloat(-1), 1] { for i in 0..<14 { let q = CGFloat(i) / 13; line(g, hex(["#f3dc9a", "#e9b85a", "#8fe0c0"][i % 3], 0.75), 1) { $0.line(pt(x, deck - t * (0.95 - q * 0.36)), pt(x + s * (112 - q * 88) * k, deck)) } } }
            fill(g, hex("#fbeccb")) { p in p.move(to: pt(x - 7, deck + 26)); p.addLine(to: pt(x - 5, deck - t * 0.66)); p.addQuadCurve(to: pt(x, deck - t - 16), control: pt(x - 8, deck - t * 0.9)); p.addQuadCurve(to: pt(x + 5, deck - t * 0.66), control: pt(x + 8, deck - t * 0.9)); p.addLine(to: pt(x + 7, deck + 26)); p.closeSubpath() }
            glow(x, deck - t * 0.7, 80, "#f3dc9a", 0.2)
        }
        fill(g, hex("#0a2e2b")) { $0.box(w - 500, deck, 500, 7) }; fill(g, hex("#ffe6a6")) { p in for i in 0..<34 { p.circle(w - 494 + CGFloat(i) * 15, deck - 2, 1.5) } }
        // The Buddha of Hussain Sagar, on his rock in the lake.
        buddha(placed(g, w / 2 + 4, lake + 24, scale: 0.92))
        // The old city: shops lit along the street, and the Charminar over them.
        let street = h - 34
        glow(200, street - 130, 250, "#ffc765", 0.3)
        fill(g, hex("#0c3a35")) { p in p.move(to: pt(0, street - 34)); p.addCurve(to: pt(440, street + 14), control1: pt(200, street - 36), control2: pt(390, street - 20)); p.addLine(to: pt(400, h)); p.addLine(to: pt(0, h)); p.closeSubpath() }
        for (x, wide, tall, colour) in [(CGFloat(-10), CGFloat(66), CGFloat(92), "#18584f"), (50, 48, 70, "#1f6a5c"), (302, 56, 76, "#1f6a5c"), (352, 48, 54, "#18584f")] {
            fill(g, hex(colour)) { $0.box(x, street - tall, wide, tall + 10); $0.teeth(x, street - tall, wide, 8, 6) }; row(g, hex("#ffd98a"), x + 4, x + wide - 4, 3, street - tall + 34, 8, 18, point: 1); row(g, hex("#ffc765"), x + 4, x + wide - 4, 2, street, 16, 26, point: 1)
            fill(g, hex("#e2574c")) { p in p.shape(pt(x, street - 30), pt(x + wide, street - 30), pt(x + wide + 5, street - 20), pt(x - 5, street - 20)) }
        }
        charminar(placed(g, 198, street + 2, scale: 1.0))
        line(g, hex("#fbe9b8", 0.6), 0.9) { p in p.bend(pt(0, street - 104), pt(56, street - 78), pt(116, street - 120)); p.bend(pt(282, street - 120), pt(350, street - 70), pt(410, street - 62)) }
        fill(g, hex("#ffe6a6")) { p in for i in 0...10 { let t = CGFloat(i) / 10, u = 1 - t; p.circle(56 * 2 * u * t + 116 * t * t, (street - 104) * u * u + (street - 78) * 2 * u * t + (street - 120) * t * t, 1.9); p.circle(282 * u * u + 350 * 2 * u * t + 410 * t * t, (street - 120) * u * u + (street - 70) * 2 * u * t + (street - 62) * t * t, 1.9) } }
        auto(placed(g, 78, h - 8, scale: 1.05), hex("#f4c22e"), hex("#1a1a1a"), hex("#061a18")); auto(mirrored(placed(g, 318, h - 8, scale: 1), about: 0), hex("#f4c22e"), hex("#1a1a1a"), hex("#061a18"))
    }

    private func buddha(_ c: GraphicsContext) {
        let stone = hex("#f3e2bd"), shade = hex("#c9ac78")
        fill(c, hex("#0c3a35")) { $0.ring(0, 4, 70, 8) }; fill(c, hex("#1f6a5c")) { $0.box(-44, -14, 88, 17); $0.box(-32, -24, 64, 11) }; fill(c, hex("#ffd98a")) { p in for i in 0..<9 { p.circle(-38 + CGFloat(i) * 9.5, -8, 1.6) } }
        fill(c, stone) { $0.ring(0, -25, 25, 5) }
        let body = Path(svg: "M-13 -28C-15 -56 -17 -80 -14 -98C-12 -107 -7 -109 -4 -110L4 -110C8 -109 13 -107 15 -98C19 -80 18 -56 15 -28Z"); c.fill(body, with: .color(stone)); shaded(c, body, from: 4, hex("#8a6a3a", 0.26))
        c.fill(Path(svg: "M14 -98C20 -92 21 -84 17 -76L12 -80Z"), with: .color(stone)); c.fill(Path(svg: "M14 -80L17 -92L21 -91L19 -78Z"), with: .color(stone))
        line(c, shade, 1.1) { $0.bend(pt(-13, -92), pt(2, -76), pt(14, -90)); $0.bend(pt(-14, -80), pt(2, -62), pt(15, -76)); $0.bend(pt(-14, -64), pt(1, -46), pt(16, -60)); $0.bend(pt(-13, -48), pt(1, -32), pt(15, -44)) }
        dot(c, 0, -118, 8.6, stone); dot(c, 0, -126, 4.2, shade); fill(c, shade) { $0.dome(0, -118.6, 17, 9) }
    }

    private func charminar(_ c: GraphicsContext) {
        // A square with a great arch in each face, two galleries of small
        // arches over it, and a minaret of four storeys at every corner.
        let wall = hex("#f5d79a"), light = hex("#fff0c6"), deep = hex("#c9954e"), dark = hex("#1b3f39")
        // The two behind.
        for x in [CGFloat(-42), 42] { fill(c, deep) { $0.box(x - 7, -232, 14, 100); $0.box(x - 10, -206, 20, 4); $0.dome(x, -232, 15, 16, bulge: 0.14, peak: 0.5); $0.box(x - 0.8, -256, 1.6, 10) } }
        var body = Path(); body.box(-66, -146, 132, 147); c.fill(body, with: .color(wall)); shaded(c, body, from: 34, hex("#7a4a1e", 0.16))
        fill(c, light) { $0.arch(0, 0, 80, 102, point: 1) }; fill(c, deep) { $0.arch(0, 0, 70, 94, point: 1) }; fill(c, dark) { $0.arch(0, 0, 58, 84, point: 1) }; fill(c, hex("#ffc765", 0.9)) { $0.arch(0, 0, 26, 42, point: 1) }
        dot(c, -47, -88, 5.4, light); dot(c, 47, -88, 5.4, light); dot(c, -47, -88, 3, deep); dot(c, 47, -88, 3, deep)
        fill(c, deep) { $0.box(-70, -112, 140, 3.4) }; row(c, dark, -56, 56, 13, -114, 5.4, 13, point: 1)
        fill(c, light) { $0.box(-72, -133, 144, 4) }; row(c, dark, -58, 58, 9, -136, 8.4, 15, point: 1); fill(c, light) { $0.box(-72, -155, 144, 4); $0.teeth(-68, -155, 136, 7, 7) }
        fill(c, hex("#ffe6a6")) { $0.circle(0, -141, 5.6) }; line(c, dark, 1) { $0.line(pt(0, -141), pt(0, -145)); $0.line(pt(0, -141), pt(3, -140)) }
        for x in [CGFloat(-70), 70] {
            var m = Path(); m.shape(pt(x - 14, 0), pt(x + 14, 0), pt(x + 11, -160), pt(x - 11, -160)); c.fill(m, with: .color(wall)); shaded(c, m, from: x + 3, hex("#7a4a1e", 0.2))
            line(c, deep.opacity(0.8), 1) { p in for k in [CGFloat(-6), 0, 6] { p.line(pt(x + k, -4), pt(x + k * 0.8, -104)) } }
            var y: CGFloat = -112, half: CGFloat = 12
            for (n, tall) in [CGFloat(38), 34, 32, 28].enumerated() {
                // A gallery of arches, on brackets.
                fill(c, deep) { $0.shape(pt(x - half + 1, y + 5), pt(x + half - 1, y + 5), pt(x + half + 6, y - 1), pt(x - half - 6, y - 1)) }
                fill(c, light) { $0.box(x - half - 6, y - 4, half * 2 + 12, 4) }
                if n > 0 { fill(c, wall) { $0.box(x - half - 3, y - 18, half * 2 + 6, 15) }; row(c, dark, x - half - 2, x + half + 2, 4, y - 4, 4.4, 12, point: 1); fill(c, light) { $0.box(x - half - 5, y - 20, half * 2 + 10, 3) } }
                fill(c, wall) { $0.box(x - half + 1, y - tall, half * 2 - 2, tall) }; fill(c, hex("#7a4a1e", 0.18)) { $0.box(x + half * 0.3, y - tall, half * 0.7 - 1, tall) }
                if n > 0 { fill(c, wall) { $0.box(x - half - 3, y - 18, half * 2 + 6, 14) }; row(c, dark, x - half - 2, x + half + 2, 4, y - 4, 4.4, 12, point: 1); fill(c, light) { $0.box(x - half - 5, y - 20, half * 2 + 10, 3) } }
                y -= tall; half -= 1.1
            }
            fill(c, light) { p in p.box(x - half - 2, y - 3, half * 2 + 4, 4) }
            var d = Path(); d.dome(x, y - 3, half * 2 + 1, 22, bulge: 0.18, peak: 0.5); c.fill(d, with: .color(light)); shaded(c, d, from: x + 2, hex("#7a4a1e", 0.2)); fill(c, hex("#ffe6a6")) { $0.box(x - 0.9, y - 39, 1.8, 15); $0.circle(x, y - 28, 2.2) }
        }
        fill(c, deep) { $0.box(-88, -3, 176, 5) }
    }

    // MARK: - Ahmedabad

    func ahmedabad() {
        heavens([("#d9eef9", 0), ("#e8f3f5", 0.42), ("#fdeed3", 0.72), ("#ffd49a", 0.9), ("#ffc07c", 1)])
        glow(w * 0.5, h - 110, 380, "#fff6dc", 0.85); cloud(w * 0.32, 92, 0.8, .white.opacity(0.85)); cloud(w - 420, 66, 0.9, .white.opacity(0.8))
        let river = h - 88
        skyline(300, w - 280, river + 3, 22, 76, hex("#f3c79a", 0.75), seed: 71); skyline(330, w - 300, river + 3, 12, 40, hex("#e9b384", 0.75), seed: 79)
        water(river, ["#f2c190", "#7fb8bf", "#4f98a8"], .white.opacity(0.55), seed: 19)
        // Atal Bridge: a long bow of white steel over the Sabarmati, coloured
        // sails between its ribs, as on the day it was built for.
        let x0 = 330 as CGFloat, x1 = w - 250, n = 26, sails = ["#e2574c", "#f2b134", "#3f9fb0", "#e98a5c", "#6fae6a", "#c85a96"]
        func low(_ t: CGFloat) -> CGFloat { river - 6 - sin(t * .pi) * 26 }
        func high(_ t: CGFloat) -> CGFloat { low(t) - 9 - sin(t * .pi) * 27 }
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(n), b = CGFloat(i + 1) / CGFloat(n), m = (a + b) / 2, xa = x0 + (x1 - x0) * a, xb = x0 + (x1 - x0) * b, xm = (xa + xb) / 2
            fill(g, hex(sails[i % sails.count], 0.92)) { i % 2 == 0 ? $0.shape(pt(xa, high(a)), pt(xb, high(b)), pt(xm, low(m))) : $0.shape(pt(xa, low(a)), pt(xb, low(b)), pt(xm, high(m))) }
            line(g, .white, 2) { $0.line(pt(xa, low(a)), pt(xm, high(m)), pt(xb, low(b))); $0.line(pt(xa, high(a)), pt(xm, low(m)), pt(xb, high(b))) }
        }
        line(g, .white, 3.2) { p in for f in [low, high] { p.move(to: pt(x0, f(0))); for i in 1...60 { let t = CGFloat(i) / 60; p.addLine(to: pt(x0 + (x1 - x0) * t, f(t))) } } }
        fill(g, hex("#c9d3d6")) { p in for t in [CGFloat(0.12), 0.38, 0.62, 0.88] { let x = x0 + (x1 - x0) * t; p.shape(pt(x - 16, low(t) + 2), pt(x + 16, low(t) + 2), pt(x + 5, river + 14), pt(x - 5, river + 14)) } }
        // The old city's side: pol houses of carved wood, then the Friday
        // mosque's town gate of three arches.
        let bank = h - 44
        fill(g, hex("#d99a62")) { p in p.move(to: pt(0, bank - 16)); p.addCurve(to: pt(430, bank + 20), control1: pt(200, bank - 18), control2: pt(370, bank - 6)); p.addLine(to: pt(380, h)); p.addLine(to: pt(0, h)); p.closeSubpath() }
        polHouse(placed(g, 40, bank - 6), 82, 206, "#e8a15f", "#7a4327", "#f7e2bd"); polHouse(placed(g, 116, bank - 4), 72, 172, "#6fb0ae", "#7a4327", "#f7efd8"); polHouse(placed(g, 330, bank + 4), 66, 134, "#e27a62", "#7a4327", "#f9e3c2")
        teenDarwaza(placed(g, 224, bank + 4, scale: 0.92))
        // Children on the roofs.
        flyer(62, bank - 6 - 206 - 10, 40, "#d9483b", "#2b5f8f", 1); flyer(24, bank - 6 - 206 - 10, 33, "#2f9a6c", "#6b2d0b", 1); flyer(124, bank - 4 - 172 - 10, 36, "#f2b134", "#8a2f5a", -1)
        // The tree of life in stone, from Sidi Saiyyed's mosque.
        jali(placed(g, w - 172, h - 4, scale: 1.04))
        flyer(w - 70, h - 258, 35, "#3f7fb8", "#5a2f16", -1); flyer(w - 131, h - 258, 31, "#e98a2c", "#2b5f5f", -1)
        // The sky on Uttarayan.
        for (x, y, s, turn, a, b, c, tx, ty) in [(min(236, w / 2 - 356), CGFloat(250), CGFloat(36), CGFloat(18), "#d9483b", "#f7a08f", "#f2b134", CGFloat(70), bank - 262), (min(128, w / 2 - 440), 150, 30, -12, "#2b6fb3", "#9cc9f0", "#ffffff", 32, bank - 252), (min(330, w / 2 - 230), 128, 25, 14, "#f2b134", "#ffe08a", "#d9483b", 118, bank - 222),
                                                 (max(w - 250, w / 2 + 356), 250, 34, -16, "#2f9a6c", "#a4d9b0", "#f2b134", w - 82, h - 296), (w - 118, 146, 40, 14, "#c85a96", "#f3b0cf", "#ffffff", w + 30, h - 300), (max(w - 330, w / 2 + 230), 128, 24, 20, "#e2574c", "#ffd98a", "#2b6fb3", w - 142, h - 292), (w - 50, 316, 24, -10, "#2b6fb3", "#f2b134", "#ffffff", w + 30, h - 200)] { patang(x, y, s, turn, a, b, c, pt(tx, ty)) }
        for (x, y, s, colour) in [(CGFloat(424), CGFloat(76), CGFloat(8), "#d9483b"), (460, 128, 6, "#2f9a6c"), (w - 430, 110, 8, "#2b6fb3"), (w - 470, 60, 6, "#f2a02e"), (70, 74, 8, "#c85a96"), (w - 40, 60, 8, "#f2a02e"), (300, 60, 6, "#2b6fb3")] { let c = placed(g, x, y, turn: CGFloat(Int(x) % 40) - 20, scale: s); fill(c, hex(colour)) { $0.shape(pt(0, -1), pt(0.86, 0), pt(0, 1), pt(-0.86, 0)) } }
        let c = placed(g, w * 0.5, h - 18); c.fill(Path(svg: "M-60 -12C-40 -2 40 -2 64 -16L52 6C24 11 -28 11 -50 6Z"), with: .color(.white)); c.fill(Path(svg: "M-54 -4C-30 4 32 4 58 -8L56 -2C28 8 -28 8 -52 2Z"), with: .color(hex("#e2574c"))); c.fill(Path(svg: "M-38 -10L-34 -30L30 -30L34 -10Z"), with: .color(hex("#fdf6e8"))); fill(c, hex("#4f98a8")) { p in for i in 0..<5 { p.box(-28 + CGFloat(i) * 12, -26, 8, 10) } }
    }

    private func patang(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ turn: CGFloat, _ a: String, _ b: String, _ c: String, _ end: CGPoint) {
        line(g, hex("#6b5a4a", 0.42), 0.9) { $0.bend(pt(x, y + s * 0.2), pt((x + end.x) / 2 + 10, (y + end.y) / 2 + 40), end) }
        let k = placed(g, x, y, turn: turn, scale: s)
        k.fill(Path(svg: "M0 -1L.86 0L0 1.02L-.86 0Z"), with: .color(hex(a))); k.fill(Path(svg: "M0 -1L.86 0L0 1.02Z"), with: .color(hex(b)))
        k.fill(Path(svg: "M0 -.44L.34 0L0 .44L-.34 0Z"), with: .color(hex(c))); k.stroke(Path(svg: "M0 -1V1.02M-.86 0Q0 -.62 .86 0"), with: .color(hex("#5a3510", 0.55)), lineWidth: 0.03)
        k.fill(Path(svg: "M0 .92L.24 1.34H-.24Z"), with: .color(hex(a)))
    }

    private func flyer(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ shirt: String, _ legs: String, _ d: CGFloat) {
        dot(g, x, y - s * 0.98, s * 0.13, hex("#5a2f16"))
        line(g, hex(legs), s * 0.1) { $0.line(pt(x - s * 0.07, y - s * 0.34), pt(x - s * 0.1, y)); $0.line(pt(x + s * 0.08, y - s * 0.34), pt(x + s * 0.12, y)) }
        fill(g, hex(shirt)) { $0.shape(pt(x - s * 0.16, y - s * 0.32), pt(x - s * 0.1, y - s * 0.84), pt(x + s * 0.1, y - s * 0.84), pt(x + s * 0.18, y - s * 0.32)) }
        line(g, hex("#5a2f16"), s * 0.075) { $0.line(pt(x, y - s * 0.78), pt(x + d * s * 0.34, y - s * 1.1)); $0.line(pt(x, y - s * 0.76), pt(x + d * s * 0.42, y - s * 0.94)) }
    }

    private func polHouse(_ c: GraphicsContext, _ wide: CGFloat, _ tall: CGFloat, _ wall: String, _ wood: String, _ trim: String) {
        let r = wide / 2, floors = Int(tall / 46)
        var body = Path(); body.box(-r, -tall, wide, tall + 6); c.fill(body, with: .color(hex(wall))); shaded(c, body, from: r * 0.5, .black.opacity(0.07))
        fill(c, hex(wood)) { p in p.box(-r - 5, -tall - 5, wide + 10, 6); for i in 0..<Int(wide / 9) { p.box(-r + CGFloat(i) * 9 + 2, -tall + 1, 4, 6) } }
        for f in 0..<floors {
            let y = -CGFloat(f) * tall / CGFloat(floors), up = tall / CGFloat(floors)
            if f == 0 { fill(c, hex(wood)) { $0.box(-r + 6, -34, 20, 40); $0.box(r - 30, -30, 24, 18) }; fill(c, hex(trim)) { $0.box(-r + 9, -30, 6, 36); $0.box(-r + 17, -30, 6, 36) } } else {
                // A carved balcony on brackets, shutters behind.
                row(c, hex(wood), -r + 5, r - 5, 3, y - 9, (wide - 10) / 3 - 6, up * 0.66, point: 0.6); row(c, hex(trim), -r + 5, r - 5, 3, y - 9, (wide - 10) / 3 - 12, up * 0.54, point: 0.6)
                fill(c, hex(wood)) { p in p.box(-r - 3, y - 12, wide + 6, 3); p.box(-r - 3, y - 2, wide + 6, 3); for i in 0...Int(wide / 5) { p.box(-r - 2 + CGFloat(i) * 5, y - 12, 1.8, 11) }; for x in [-r + 4, 0, r - 4] { p.shape(pt(x - 3, y + 1), pt(x + 3, y + 1), pt(x, y + 10)) } }
            }
        }
        fill(c, hex(wall)) { $0.teeth(-r, -tall - 5, wide, 9, 7) }
    }

    private func teenDarwaza(_ c: GraphicsContext) {
        let wall = hex("#f0c48c"), light = hex("#fde2b8"), deep = hex("#c98c55"), dark = hex("#7d4a35")
        var b = Path(); b.box(-84, -96, 168, 98); c.fill(b, with: .color(wall)); shaded(c, b, from: 58, hex("#7d4a35", 0.12))
        for (x, wide, tall) in [(CGFloat(0), CGFloat(44), CGFloat(76)), (-56, 32, 62), (56, 32, 62)] { fill(c, light) { $0.arch(x, 0, wide + 8, tall + 6, point: 1) }; fill(c, dark) { $0.arch(x, 0, wide, tall, point: 1) }; fill(c, hex("#ffd9a0")) { $0.arch(x, 0, wide * 0.6, tall * 0.62, point: 1) } }
        for x in [CGFloat(-30), 30] { fill(c, light) { $0.box(x - 8, -98, 16, 99) }; line(c, deep, 1.2) { p in for y in stride(from: CGFloat(-90), to: 0, by: 10) { p.line(pt(x - 8, y), pt(x + 8, y)) } }; fill(c, dark) { $0.arch(x, -58, 6, 14, point: 1) } }
        fill(c, light) { $0.box(-88, -101, 176, 6) }; fill(c, wall) { $0.box(-84, -112, 168, 12); $0.teeth(-84, -112, 168, 9, 8) }; row(c, deep, -78, 78, 13, -101, 6, 9, point: 1)
    }

    private func jali(_ c: GraphicsContext) {
        // A piece of the wall, and in its arch the famous window: a trunk
        // that divides and curls, palm leaves at its head, the ground between
        // carved through.
        let stone = hex("#e8bb80"), light = hex("#f8dbae"), deep = hex("#bd8250"), sky = hex("#7d4a35")
        var wall = Path(); wall.box(-176, -214, 360, 220); c.fill(wall, with: .color(stone))
        line(c, deep.opacity(0.4), 1) { p in for r in 0..<9 { let y = -196 + CGFloat(r) * 24; p.line(pt(-176, y), pt(184, y)); for i in 0..<8 { let x = -166 + CGFloat(i) * 48 + (r % 2 == 0 ? 0 : 24); p.line(pt(x, y), pt(x, y + 24)) } } }
        fill(c, light) { $0.box(-180, -220, 368, 8); $0.box(-176, -204, 360, 3) }; fill(c, stone) { $0.teeth(-176, -220, 360, 13, 12) }
        for x in [CGFloat(-146), 146] { dot(c, x, -172, 14, light); dot(c, x, -172, 10.4, deep); dot(c, x, -172, 6.6, light); dot(c, x, -172, 2.8, deep) }
        func window(_ k: CGFloat) -> Path { Path { p in let r = 128 * k; p.move(to: pt(-r, -22 + 6 * k)); p.addCurve(to: pt(0, -22 - 152 * k), control1: pt(-r, -22 - 96 * k), control2: pt(-r * 0.52, -22 - 138 * k)); p.addCurve(to: pt(r, -22 + 6 * k), control1: pt(r * 0.52, -22 - 138 * k), control2: pt(r, -22 - 96 * k)); p.closeSubpath() } }
        c.fill(window(1.13), with: .color(light)); c.fill(window(1.05), with: .color(deep)); c.fill(window(1), with: .color(sky))
        clipped(c, window(1)) { inside in
            inside.fill(Path(CGRect(x: -140, y: -190, width: 280, height: 190)), with: .linearGradient(Gradient(colors: [hex("#a65a3c"), hex("#f08a4f")]), startPoint: pt(0, -180), endPoint: pt(0, -20)))
            // The fine foliage: rings of little leaves over the whole of it.
            line(inside, light.opacity(0.62), 1.3) { p in
                for r in 0..<11 { for q in 0..<18 { let x = -140 + CGFloat(q) * 17 + (r % 2 == 0 ? 0 : 8.5), y = -178 + CGFloat(r) * 16; p.circle(x, y, 5.4); for k in 0..<4 { let a = CGFloat(k) * .pi / 2 + .pi / 4; p.move(to: pt(x + cos(a) * 5.4, y + sin(a) * 5.4)); p.addLine(to: pt(x + cos(a) * 11, y + sin(a) * 11)) } } }
            }
            // The trunk and its scrolls.
            func scroll(_ from: CGPoint, _ mid: CGPoint, _ at: CGPoint, _ r: CGFloat, _ d: CGFloat, _ wide: CGFloat) {
                var p = Path(); p.move(to: from); let a0 = atan2(mid.y - at.y, mid.x - at.x); p.addQuadCurve(to: pt(at.x + cos(a0) * r, at.y + sin(a0) * r), control: mid)
                for i in 1...40 { let t = CGFloat(i) / 40, a = a0 + d * t * 2 * .pi * 1.12, q = r * (1 - t * 0.42); p.addLine(to: pt(at.x + cos(a) * q, at.y + sin(a) * q)) }
                inside.stroke(p, with: .color(hex("#6b3a28", 0.5)), style: Art.round(wide + 2.4)); inside.stroke(p, with: .color(light), style: Art.round(wide))
            }
            for s in [CGFloat(-1), 1] {
                scroll(pt(0, -40), pt(s * 26, -66), pt(s * 58, -46), 27, s, 4); scroll(pt(0, -66), pt(s * 30, -106), pt(s * 78, -88), 24, s, 3.8); scroll(pt(0, -92), pt(s * 18, -128), pt(s * 46, -122), 20, s, 3.4)
                scroll(pt(s * 60, -20), pt(s * 88, -40), pt(s * 104, -42), 16, s, 3)
            }
            for (wide, colour) in [(CGFloat(13), hex("#6b3a28", 0.5)), (10, light)] { var t = Path(); t.move(to: pt(-3, -10)); t.addCurve(to: pt(2, -128), control1: pt(10, -52), control2: pt(-12, -92)); inside.stroke(t, with: .color(colour), style: Art.round(wide)) }
            line(inside, deep, 1) { p in for i in 0..<9 { let y = -24 - CGFloat(i) * 11; p.bend(pt(-4, y), pt(1, y + 4), pt(6, y - 1)) } }
            fill(inside, light) { p in for i in 0..<11 { let a = -CGFloat.pi * 1.02 + CGFloat(i) / 10 * .pi * 1.04; p.leaf(pt(2, -128), pt(2 + cos(a) * 32, -130 + sin(a) * 30), 3.4) } }
        }
        fill(c, light) { $0.box(-146, -20, 292, 6) }; fill(c, deep) { $0.box(-176, -8, 360, 3) }
    }

    // MARK: - Pune

    func pune() {
        heavens([("#dfe9e6", 0), ("#e6eee7", 0.44), ("#e9efd9", 0.7), ("#d5e4c3", 1)])
        // Rain clouds lying along the hills.
        for (x, y, k, a) in [(CGFloat(60), CGFloat(82), CGFloat(1.9), 0.75), (330, 44, 1.3, 0.6), (w - 330, 58, 2, 0.75), (w - 560, 30, 1.2, 0.55), (w - 150, 150, 1.1, 0.55), (-30, 168, 1.3, 0.55)] { cloud(x, y, k, hex("#b9c9cc", a)) }
        let foot = h - 78
        // The Sahyadris, range before range, flat-topped as they are.
        func range(_ points: [(CGFloat, CGFloat)], _ top: String, _ low: String) {
            var p = Path(); p.move(to: pt(-10, h)); p.addLine(to: pt(points[0].0, foot - points[0].1))
            for i in 1..<points.count { let a = points[i - 1], b = points[i], m = (a.0 + b.0) / 2; p.addCurve(to: pt(b.0, foot - b.1), control1: pt(m, foot - a.1), control2: pt(m, foot - b.1)) }
            p.addLine(to: pt(w + 10, h)); p.closeSubpath()
            g.fill(p, with: .linearGradient(Gradient(colors: [hex(top), hex(low)]), startPoint: pt(0, foot - 220), endPoint: pt(0, foot)))
        }
        range([(-10, 150), (120, 186), (210, 182), (330, 96), (470, 74), (600, 84), (730, 70), (w - 330, 126), (w - 210, 238), (w - 60, 242), (w + 10, 196)], "#b3cbc4", "#d5e2d3")
        // Sinhagad on its rock: walls, a gate, and the flag.
        fill(g, hex("#8fa9a2")) { p in p.box(w - 214, foot - 253, 168, 18); p.teeth(w - 214, foot - 253, 168, 9, 7); for x in [w - 212, w - 130, w - 48] { p.box(x - 13, foot - 262, 26, 32); p.teeth(x - 14, foot - 262, 28, 8, 7) } }
        fill(g, hex("#5f7f79")) { $0.arch(w - 130, foot - 232, 12, 20, point: 1) }
        line(g, hex("#6a7f78"), 2) { $0.line(pt(w - 130, foot - 266), pt(w - 130, foot - 312)) }; g.fill(Path(svg: "M0 0C12 -6 22 6 38 0L28 9L38 20C22 26 12 14 0 20Z").applying(CGAffineTransform(translationX: w - 129, y: foot - 312)), with: .color(hex("#f08a2c")))
        range([(-10, 110), (90, 128), (200, 84), (330, 50), (520, 58), (700, 40), (w - 390, 74), (w - 250, 160), (w - 120, 176), (w + 10, 130)], "#8fb59b", "#bcd3ae")
        // Falls down the rock face.
        for (x, y, tall) in [(w - 182, foot - 166, CGFloat(96)), (w - 90, foot - 168, 118), (74, foot - 116, 74)] { g.fill(Path { p in p.move(to: pt(x - 3, y)); p.addCurve(to: pt(x - 9, y + tall), control1: pt(x - 8, y + tall * 0.4), control2: pt(x - 1, y + tall * 0.7)); p.addLine(to: pt(x + 10, y + tall)); p.addCurve(to: pt(x + 3, y), control1: pt(x + 8, y + tall * 0.6), control2: pt(x + 1, y + tall * 0.4)); p.closeSubpath() }, with: .linearGradient(Gradient(colors: [.white, .white.opacity(0.25)]), startPoint: pt(0, y), endPoint: pt(0, y + tall))) }
        for (x, y, k) in [(w - 300, foot - 118, CGFloat(1.5)), (w - 90, foot - 74, 1.2), (30, foot - 92, 1.4), (300, foot - 60, 1.3)] { cloud(x, y, k, .white.opacity(0.5)) }
        // The new city between, in the mist.
        skyline(430, w - 330, foot + 3, 22, 92, hex("#a9c2bb", 0.8), seed: 87); skyline(400, w - 300, foot + 3, 12, 44, hex("#8fb0a4", 0.85), seed: 91)
        range([(-10, 26), (200, 20), (420, 8), (700, 6), (w - 330, 14), (w - 100, 34), (w + 10, 30)], "#5f9a6c", "#7fb277")
        agaKhan(placed(g, w - 226, foot + 12, scale: 0.98))
        for (x, r) in [(w - 398, CGFloat(20)), (w - 74, 29), (w - 26, 38), (396, 24), (438, 17), (14, 26)] { tree(g, x, foot + 14, r, hex("#3f7f56"), hex("#5f9a6c"), hex("#5a4636")) }
        palm(g, w - 350, foot + 12, 116, 8, hex("#6a523c"), hex("#3f7f56"), hex("#5f9a6c"))
        shaniwar(placed(g, 196, foot + 14, scale: 1.0))
        // The road after rain, holding the sky.
        g.fill(Path(CGRect(x: 0, y: h - 50, width: w, height: 50)), with: .linearGradient(Gradient(colors: [hex("#8ea6a6"), hex("#6f8a8d")]), startPoint: pt(0, h - 50), endPoint: pt(0, h)))
        fill(g, hex("#5f9a6c")) { p in p.box(0, h - 53, w, 5); for i in 0..<Int(w / 9) { p.shape(pt(CGFloat(i) * 9, h - 52), pt(CGFloat(i) * 9 + 5, h - 52), pt(CGFloat(i) * 9 + 2 + CGFloat(i % 3), h - 58 - CGFloat((i * 7) % 5))) } }
        var rng = Seeded(23)
        for _ in 0..<15 { let x = CGFloat.random(in: 0...w, using: &rng), y = CGFloat.random(in: (h - 38)...(h - 6), using: &rng), r = CGFloat.random(in: 16...52, using: &rng); fill(g, hex("#c9dbd8", 0.5)) { $0.ring(x, y, r, r * 0.12) }; line(g, .white.opacity(0.6), 0.9) { $0.ring(x, y, r * 0.42, r * 0.055) } }
        // Going home by bicycle, under umbrellas.
        for (x, k, umbrella, shirt, d) in [(w * 0.41, CGFloat(1), "#e2574c", "#f2b134", CGFloat(1)), (w * 0.50, 0.94, "#f2b134", "#2b7f8f", 1), (w * 0.63, 1, "#2b7f8f", "#c85a96", -1)] { let c = placed(g, x, h - 14, scale: k); cyclist(d > 0 ? c : mirrored(c, about: 0), umbrella, shirt) }
        // Rain over all of it, but thin where the words are.
        for _ in 0..<270 { let x = CGFloat.random(in: -20...w, using: &rng), y = CGFloat.random(in: 0...h, using: &rng), l = CGFloat.random(in: 9...24, using: &rng), a = 0.08 + 0.4 * strewn(x, y); line(g, hex(y > foot - 100 ? "#ffffff" : "#8fa9ac", a), 1.1) { $0.line(pt(x, y), pt(x - l * 0.24, y + l)) } }
    }

    private func cyclist(_ c: GraphicsContext, _ umbrella: String, _ shirt: String) {
        let dark = hex("#33443f"), skin = hex("#7a4a2c")
        line(c, dark, 1.8) { $0.circle(-15, -10, 10); $0.circle(17, -10, 10); $0.line(pt(-15, -10), pt(-2, -10), pt(12, -26), pt(-8, -26), pt(-2, -10)); $0.line(pt(-8, -26), pt(-15, -10)); $0.line(pt(17, -10), pt(12, -31), pt(17, -33)); $0.line(pt(-13, -29), pt(-4, -29)) }
        line(c, hex("#3f5f78"), 4.6) { $0.line(pt(-7, -31), pt(4, -23), pt(0, -10)) }
        c.fill(Path(svg: "M-12 -30L-5 -52C-2 -55 4 -54 5 -50L0 -29Z"), with: .color(hex(shirt))); line(c, skin, 3) { $0.line(pt(2, -48), pt(9, -38), pt(15, -34)); $0.line(pt(0, -49), pt(6, -58)) }
        dot(c, 3, -60, 5.6, skin); fill(c, hex("#2a1a14")) { $0.dome(2.4, -60, 12, 7) }
        line(c, dark, 1.5) { $0.line(pt(6, -56), pt(5, -88)) }
        c.fill(Path(svg: "M-29 -76C-26 -98 36 -98 39 -76C34 -81 29 -81 25 -76C20 -81 12 -81 5 -76C-2 -81 -10 -81 -15 -76C-19 -81 -25 -81 -29 -76Z"), with: .color(hex(umbrella))); c.fill(Path(svg: "M-15 -76C-10 -88 -2 -92 5 -93C12 -92 20 -88 25 -76C20 -81 12 -81 5 -76C-2 -81 -10 -81 -15 -76Z"), with: .color(.white.opacity(0.28)))
    }

    private func shaniwar(_ c: GraphicsContext) {
        // The Delhi Darwaza: a spiked door in a tall pointed arch, the
        // wooden gallery over it, and a many-sided bastion to each side.
        let stone = hex("#8a8d86"), light = hex("#a9aca2"), deep = hex("#666b68"), dark = hex("#3c4140"), wood = hex("#8a5434"), brick = hex("#b5705a")
        for s in [CGFloat(-1), 1] {
            // The wall going off, then the bastion.
            fill(c, stone) { p in p.box(s < 0 ? -230 : 128, -76, 102, 78); p.teeth(s < 0 ? -230 : 128, -76, 102, 12, 9) }; line(c, deep, 1) { p in for r in 1..<6 { p.line(pt(s < 0 ? -230 : 128, -CGFloat(r) * 13), pt(s < 0 ? -128 : 230, -CGFloat(r) * 13)) } }
            let x = s * 92
            var b = Path(); b.shape(pt(x - 48, 2), pt(x + 48, 2), pt(x + 42, -112), pt(x - 42, -112)); c.fill(b, with: .color(stone))
            fill(c, light) { $0.shape(pt(x - 20, 2), pt(x + 12, 2), pt(x + 10, -112), pt(x - 17, -112)) }; fill(c, deep) { $0.shape(pt(x + 34, 2), pt(x + 48, 2), pt(x + 42, -112), pt(x + 30, -112)) }
            clipped(c, b) { i in line(i, deep.opacity(0.6), 0.9) { p in for r in 0..<9 { let y = -CGFloat(r) * 13; p.line(pt(x - 50, y), pt(x + 50, y)); for q in 0..<6 { let z = x - 46 + CGFloat(q) * 19 + (r % 2 == 0 ? 0 : 9); p.line(pt(z, y), pt(z, y - 13)) } } } }
            fill(c, brick) { $0.box(x - 45, -132, 90, 21); $0.teeth(x - 45, -132, 90, 13, 11) }; fill(c, dark) { p in for q in [CGFloat(-28), 0, 28] { p.arch(x + q, -116, 6, 11, point: 1) }; for (q, y) in [(CGFloat(-30), CGFloat(-74)), (-4, -80), (24, -74), (-18, -40), (14, -40)] { p.box(x + q, y, 3, 13) } }
        }
        fill(c, light) { $0.box(-48, -118, 96, 120) }; line(c, deep.opacity(0.5), 0.9) { p in for r in 1..<9 { p.line(pt(-48, -CGFloat(r) * 13), pt(48, -CGFloat(r) * 13)) } }
        fill(c, hex("#d8d2bf")) { $0.arch(0, 2, 66, 104, point: 1) }; fill(c, dark) { $0.arch(0, 2, 56, 95, point: 1) }; fill(c, wood) { $0.arch(0, 2, 50, 88, point: 1) }
        fill(c, hex("#5a3422")) { $0.box(-0.8, -84, 1.6, 86) }; fill(c, hex("#d9b48c")) { p in for r in 0..<7 { for q in [CGFloat(-18), -11, -5, 5, 11, 18] where abs(q) < 24 - CGFloat(max(0, r - 4)) * 5 { p.circle(q, -8 - CGFloat(r) * 10.4, 1.4) } } }
        for x in [CGFloat(-39), 39] { dot(c, x, -98, 5.4, hex("#d8d2bf")); dot(c, x, -98, 2.8, wood) }
        // The gallery.
        fill(c, wood) { p in p.box(-54, -124, 108, 7); for i in 0..<9 { p.shape(pt(-50 + CGFloat(i) * 12.5 - 4, -118), pt(-50 + CGFloat(i) * 12.5 + 4, -118), pt(-50 + CGFloat(i) * 12.5, -109)) } }
        fill(c, hex("#5a3422")) { $0.box(-50, -158, 100, 35) }; row(c, hex("#ffd28a"), -48, 48, 5, -132, 14, 23); fill(c, hex("#ab6a42")) { p in p.box(-52, -133, 104, 9); for i in 0...5 { p.box(-51 + CGFloat(i) * 19.6, -158, 4, 35) } }
        fill(c, hex("#c46a4a")) { $0.shape(pt(-62, -157), pt(62, -157), pt(50, -172), pt(-50, -172)) }
        line(c, dark, 1.6) { $0.line(pt(0, -172), pt(0, -218)) }; c.fill(Path(svg: "M1 -218C11 -223 20 -213 34 -218L25 -210L34 -200C20 -195 11 -205 1 -200Z"), with: .color(hex("#f08a2c")))
    }

    private func agaKhan(_ c: GraphicsContext) {
        // Italian arches round a long verandah, red roofs, and the tower.
        let wall = hex("#fbf1dc"), shade = hex("#dccbaa"), dark = hex("#7f6f62"), red = hex("#c9563f")
        fill(c, wall) { $0.box(-112, -46, 224, 47); $0.box(-116, -50, 232, 5) }; row(c, dark, -108, 108, 13, 0, 11.6, 33)
        fill(c, shade) { p in for i in 0..<38 { p.box(-114 + CGFloat(i) * 6.1, -57, 2.6, 7) }; p.box(-116, -59, 232, 2.4) }
        fill(c, wall) { $0.box(-30, -90, 60, 46); $0.shape(pt(-34, -89), pt(34, -89), pt(0, -112)) }; row(c, dark, -26, 26, 3, -58, 9, 23); dot(c, 0, -97, 5, dark)
        fill(c, red) { $0.shape(pt(-62, -59), pt(-24, -59), pt(-30, -72), pt(-54, -72)); $0.shape(pt(24, -59), pt(64, -59), pt(56, -72), pt(30, -72)) }
        fill(c, wall) { $0.box(38, -132, 34, 74); $0.box(35, -136, 40, 5) }; for y in [CGFloat(-104), -72] { row(c, dark, 40, 70, 2, y, 8, 20) }; fill(c, red) { $0.shape(pt(33, -136), pt(77, -136), pt(55, -155)) }; fill(c, shade) { $0.box(54, -166, 2, 12) }
        for x in [CGFloat(-104), -84, 104] { fill(c, wall) { $0.box(x - 4, -76, 8, 18); $0.dome(x, -76, 10, 10, peak: 0.6); $0.box(x - 0.7, -96, 1.4, 11) } }
        fill(c, wall) { $0.box(-3, -124, 6, 12); $0.box(-0.8, -136, 1.6, 13) }
    }
}
