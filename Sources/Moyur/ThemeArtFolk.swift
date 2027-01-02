import SwiftUI

// The folk arts, each drawn by its own rules rather than as one style in
// five colours.
//
// Pattachitra, of Odisha: a picture always inside its bands, on a night of
// lamp black and indigo, everything edged in shell white, and the sky never
// left bare. Madhubani, of Mithila: a double line with ticks between, colour
// laid flat, scales and feathers filled with fine lines, a pair of fish for
// good fortune. Kalamkari, of the Andhra coast: a flowering tree on a mound
// of scalloped rocks, in madder, indigo and iron black on cloth the colour
// of myrobalan.

private func hex(_ s: String, _ alpha: Double = 1) -> Color { ArtTone(hex: s).colour(alpha) }
private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

extension Path {
    /// A leaf from `a` to `b`, `wide` across its middle, bent to one side.
    mutating func leaf(_ a: CGPoint, _ b: CGPoint, _ wide: CGFloat, bend: CGFloat = 0) {
        let d = CGPoint(x: b.x - a.x, y: b.y - a.y), l = max(0.01, hypot(d.x, d.y)), n = CGPoint(x: -d.y / l, y: d.x / l)
        func at(_ t: CGFloat, _ o: CGFloat) -> CGPoint { CGPoint(x: a.x + d.x * t + n.x * o, y: a.y + d.y * t + n.y * o) }
        move(to: a)
        addCurve(to: b, control1: at(0.3, wide + bend), control2: at(0.72, wide * 0.8 + bend))
        addCurve(to: a, control1: at(0.72, -wide * 0.8 + bend), control2: at(0.3, -wide + bend))
        closeSubpath()
    }

    mutating func ring(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) {
        addEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }
}

extension Art {
    /// A shape filled and outlined.
    func shape(_ c: GraphicsContext, _ p: Path, _ fill: Color?, _ line: Color? = nil, _ width: CGFloat = 1.4) {
        if let fill { c.fill(p, with: .color(fill)) }
        if let line { c.stroke(p, with: .color(line), style: Art.round(width)) }
    }

    func clipped(_ c: GraphicsContext, _ p: Path, _ draw: (GraphicsContext) -> Void) {
        var inside = c
        inside.clip(to: p)
        draw(inside)
    }

    /// The other way round about a line down the page.
    func mirrored(_ c: GraphicsContext, about x: CGFloat) -> GraphicsContext {
        var c = c
        c.translateBy(x: x * 2, y: 0)
        c.scaleBy(x: -1, y: 1)
        return c
    }

    /// How much of a pattern strewn over the whole page shows here: none of
    /// it behind the words in the middle, all of it toward the edges.
    func strewn(_ x: CGFloat, _ y: CGFloat) -> Double {
        let d = hypot((x - w / 2) / 390, (y - h * 0.44) / 205)
        return Double(min(1, max(0, (d - 0.72) / 0.75)))
    }

    // MARK: Pattachitra

    private struct Patta {
        static let white = hex("#fbf3e0"), red = hex("#cf3a22"), yellow = hex("#f3b52f"), green = hex("#2f8f5d"), leaf = hex("#1f6b4a"),
                   blue = hex("#4f9fc4"), black = hex("#0a0d1c"), night = hex("#1a2348"), pink = hex("#e98a84"), brown = hex("#8a3d22"), grey = hex("#8fa3b8")
    }

    /// One side of the frame, laid along the top from 0 to `long`: red line,
    /// shell teeth on black, a creeper on red, yellow line.
    private func pattaBand(_ c: GraphicsContext, _ long: CGFloat) {
        func bar(_ y: CGFloat, _ tall: CGFloat, _ colour: Color) { c.fill(Path(CGRect(x: 0, y: y, width: long, height: tall)), with: .color(colour)) }
        bar(0, 38, Patta.black)
        bar(0, 3.5, Patta.red); bar(3.5, 1.2, Patta.white)
        let n = max(2, Int(long / 11)), each = long / CGFloat(n)
        var teeth = Path(), hearts = Path()
        for i in 0..<n {
            let x = CGFloat(i) * each + each / 2
            teeth.leaf(pt(x, 14.5), pt(x, 5.8), 4.4)
            hearts.leaf(pt(x, 13.2), pt(x, 8.6), 1.7)
        }
        c.fill(teeth, with: .color(Patta.white)); c.fill(hearts, with: .color(Patta.red))
        bar(14.8, 1.2, Patta.white)
        bar(16, 17, Patta.red)
        // The creeper: a wave, a flower in each of its bends.
        let m = max(2, Int(long / 44)) * 2, step = long / CGFloat(m)
        var stem = Path(); stem.move(to: pt(0, 24.5))
        for i in 0..<m {
            let x = CGFloat(i) * step, up: CGFloat = i % 2 == 0 ? -1 : 1
            stem.addCurve(to: pt(x + step, 24.5), control1: pt(x + step * 0.3, 24.5 + up * 9), control2: pt(x + step * 0.7, 24.5 + up * 9))
        }
        c.stroke(stem, with: .color(Patta.white), lineWidth: 1.1)
        for i in 0..<m {
            let x = (CGFloat(i) + 0.5) * step, up: CGFloat = i % 2 == 0 ? 1 : -1
            var petals = Path(), leaves = Path()
            for k in 0..<6 { let a = CGFloat(k) * .pi / 3; petals.circle(x + cos(a) * 3.1, 24.5 + up * 2 + sin(a) * 3.1, 2) }
            leaves.leaf(pt(x - step * 0.42, 24.5 + up * 1), pt(x - step * 0.2, 24.5 + up * 5), 1.8)
            leaves.leaf(pt(x + step * 0.42, 24.5 + up * 1), pt(x + step * 0.2, 24.5 + up * 5), 1.8)
            c.fill(petals, with: .color(i % 4 < 2 ? Patta.yellow : Patta.white)); c.fill(leaves, with: .color(Patta.white))
            dot(c, x, 24.5 + up * 2, 1.7, Patta.black)
        }
        bar(33, 1.2, Patta.white); bar(34.2, 3, Patta.yellow); bar(37.2, 0.8, Patta.white)
    }

    private func pattaFrame() {
        for (long, x, y, turn) in [(w, CGFloat(0), CGFloat(0), CGFloat(0)), (w, w, h, 180), (h, 0, h, -90), (h, w, 0, 90)] {
            pattaBand(placed(g, x, y, turn: turn), long)
        }
        // A flower on a square where two bands meet.
        for (x, y) in [(CGFloat(19), CGFloat(19)), (w - 19, 19), (19, h - 19), (w - 19, h - 19)] {
            shape(g, Path(CGRect(x: x - 19, y: y - 19, width: 38, height: 38)), Patta.black, Patta.white, 1.2)
            shape(g, Path(CGRect(x: x - 15, y: y - 15, width: 30, height: 30)), Patta.night, Patta.yellow, 1.6)
            pattaFlower(g, x, y, 12.5, Patta.red, Patta.yellow)
        }
    }

    private func pattaFlower(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ petal: Color, _ heart: Color, petals: Int = 8) {
        var p = Path()
        for k in 0..<petals { let a = CGFloat(k) / CGFloat(petals) * 2 * .pi; p.leaf(pt(x, y), pt(x + cos(a) * r, y + sin(a) * r), r * 0.36) }
        shape(c, p, petal, Patta.white, max(0.6, r * 0.07))
        dot(c, x, y, r * 0.34, Patta.white); dot(c, x, y, r * 0.24, heart)
    }

    /// The cloth hung along the top, gathered, with tassels.
    private func pattaCanopy(_ top: CGFloat) {
        let left: CGFloat = 38, long = w - 76, n = max(3, Int((long / 138).rounded())), each = long / CGFloat(n)
        for i in 0..<n {
            let a = left + CGFloat(i) * each, b = a + each, m = (a + b) / 2
            func swag(_ d: CGFloat) -> Path {
                Path { p in
                    p.move(to: pt(a, top)); p.addLine(to: pt(b, top))
                    p.addLine(to: pt(b, top + d * 0.16)); p.addQuadCurve(to: pt(a, top + d * 0.16), control: pt(m, top + d * 1.7)); p.closeSubpath()
                }
            }
            for (d, colour) in [(CGFloat(44), Patta.red), (34, Patta.yellow), (27, Patta.green), (17, Patta.black)] { shape(g, swag(d), colour, Patta.white, 1.1) }
            var beads = Path()
            for k in 1..<18 {
                let t = CGFloat(k) / 18, u = 1 - t, d: CGFloat = 39
                beads.circle(a * u * u + 2 * m * u * t + b * t * t, top + d * 0.16 * (u * u + t * t) + 2 * u * t * d * 1.7, 1.15)
            }
            g.fill(beads, with: .color(Patta.white))
            pattaFlower(g, m, top + 7.5, 5.4, Patta.yellow, Patta.red, petals: 6)
        }
        for i in 0...n {
            let x = left + CGFloat(i) * each
            var cord = Path(); cord.line(pt(x, top), pt(x, top + 30)); g.stroke(cord, with: .color(Patta.white), lineWidth: 1.2)
            dot(g, x, top + 20, 4.6, Patta.white); dot(g, x, top + 20, 3.5, Patta.red)
            var tassel = Path(); tassel.leaf(pt(x, top + 25), pt(x, top + 46), 6)
            shape(g, tassel, Patta.yellow, Patta.white, 1)
            var threads = Path(); threads.line(pt(x, top + 30), pt(x, top + 45)); threads.bend(pt(x, top + 29), pt(x - 3.4, top + 37), pt(x - 1, top + 44)); threads.bend(pt(x, top + 29), pt(x + 3.4, top + 37), pt(x + 1, top + 44))
            g.stroke(threads, with: .color(Patta.red), lineWidth: 0.7)
        }
    }

    /// A tree the way a chitrakar fills one: a slender trunk and, over all of
    /// its crown, tufts of leaves, every leaf edged in white.
    private func pattaTree(_ c: GraphicsContext, _ x: CGFloat, _ foot: CGFloat, crown: CGPoint, _ rx: CGFloat, _ ry: CGFloat, seed: UInt64) {
        var rng = Seeded(seed)
        var trunk = Path()
        trunk.move(to: pt(x - 15, foot))
        trunk.addCurve(to: pt(crown.x - 5, crown.y + ry * 0.2), control1: pt(x + 4, foot - 60), control2: pt(crown.x - 22, crown.y + ry * 1.1))
        trunk.addLine(to: pt(crown.x + 6, crown.y + ry * 0.2))
        trunk.addCurve(to: pt(x + 17, foot), control1: pt(crown.x - 2, crown.y + ry * 1.1), control2: pt(x + 20, foot - 66))
        trunk.closeSubpath()
        shape(c, trunk, Patta.brown, Patta.white, 1.6)
        var bark = Path()
        for i in 0..<11 { let t = CGFloat(i) / 11, y = foot - 8 - t * (foot - crown.y - ry * 0.7); let mx = x + (crown.x - x) * t * t + 1; bark.bend(pt(mx - 7, y), pt(mx, y + 5), pt(mx + 7, y - 1)) }
        c.stroke(bark, with: .color(Patta.white.opacity(0.45)), lineWidth: 0.9)
        // The dark of the crown, then tufts, the farthest from the middle
        // first, so each lies on those round it.
        var shade = Path(); shade.ring(crown.x, crown.y, rx * 1.06, ry * 1.06); c.fill(shade, with: .color(hex("#123f33")))
        var spots: [(CGPoint, CGFloat)] = []
        var ring: CGFloat = 1
        while ring > 0 {
            let n = max(1, Int(ring * (rx + ry) * .pi / 27))
            for i in 0..<n {
                let a = (CGFloat(i) + CGFloat.random(in: 0...0.5, using: &rng)) / CGFloat(n) * 2 * .pi
                let wob = ring * CGFloat.random(in: 0.93...1.05, using: &rng)
                spots.append((pt(crown.x + cos(a) * rx * wob, crown.y + sin(a) * ry * wob), a))
            }
            ring -= 23 / ((rx + ry) / 2)
        }
        for (n, (s, a)) in spots.enumerated() {
            var under = Path(), over = Path(), veins = Path()
            for k in -3...3 {
                let turn = a + CGFloat(k) * 0.5, long: CGFloat = 25 - abs(CGFloat(k)) * 2.2, tip = pt(s.x + cos(turn) * long, s.y + sin(turn) * long)
                if k % 2 == 0 { over.leaf(s, tip, 5) } else { under.leaf(s, tip, 5) }
                veins.line(s, pt(s.x + cos(turn) * long * 0.8, s.y + sin(turn) * long * 0.8))
            }
            shape(c, under, Patta.leaf, Patta.white, 0.9); shape(c, over, Patta.green, Patta.white, 0.9)
            c.stroke(veins, with: .color(Patta.white.opacity(0.55)), lineWidth: 0.5)
            if n % 4 == 1 {
                // Kadamba: a gold ball bristling with white.
                dot(c, s.x, s.y, 6.6, Patta.white); dot(c, s.x, s.y, 5.4, Patta.yellow)
                var bristle = Path()
                for k in 0..<10 { let t = CGFloat(k) / 10 * 2 * .pi; bristle.circle(s.x + cos(t) * 3.6, s.y + sin(t) * 3.6, 0.75) }
                c.fill(bristle, with: .color(Patta.red)); dot(c, s.x, s.y, 1.4, Patta.red)
            } else { dot(c, s.x, s.y, 3.2, Patta.white); dot(c, s.x, s.y, 2.2, Patta.red) }
        }
    }

    private func pattaElephant(_ c: GraphicsContext) {
        // Standing on 0, facing right, about 190 long and 150 tall.
        let skin = Patta.grey, line = Patta.white
        for x in [CGFloat(38), 112] {
            shape(c, Path(svg: "M\(x) -62L\(x - 2) -3Q\(x + 12) 3 \(x + 27) -3L\(x + 27) -60Z"), hex("#73879e"), line, 1.4)
        }
        shape(c, Path(svg: "M14 -74Q2 -50 8 -28Q9 -18 5 -10Q14 -12 14 -24Q12 -50 24 -68Z"), skin, line, 1.3)
        shape(c, Path(svg: "M12 -78C14 -112 52 -124 88 -120C112 -118 122 -116 132 -122C140 -142 168 -146 182 -128C192 -114 190 -96 184 -84C180 -66 186 -46 192 -30C196 -18 212 -14 214 -26C222 -14 212 0 196 -2C178 -4 170 -28 166 -54C158 -60 150 -62 144 -62L142 -3Q128 3 114 -3L112 -48Q84 -36 52 -46L48 -3Q34 3 18 -3L20 -46Q10 -58 12 -78Z"), skin, line, 1.8)
        // Ear, tusk, eye.
        shape(c, Path(svg: "M134 -122C116 -124 110 -100 116 -78C122 -66 134 -68 138 -82C144 -92 146 -108 134 -122Z"), Patta.pink, line, 1.6)
        shape(c, Path(svg: "M131 -114C120 -114 118 -98 121 -84C126 -78 131 -80 133 -90C137 -98 138 -106 131 -114Z"), Patta.red, line, 0.9)
        shape(c, Path(svg: "M172 -78Q190 -66 208 -70Q194 -58 172 -66Z"), Patta.white, Patta.black, 0.8)
        shape(c, Path(svg: "M152 -106Q162 -118 176 -106Q163 -98 152 -106Z"), Patta.white, Patta.black, 1.1)
        dot(c, 164, -107, 4, Patta.black)
        // The forehead cloth, painted with a flower.
        shape(c, Path(svg: "M138 -132Q160 -152 182 -130Q174 -112 160 -124Q148 -116 138 -132Z"), Patta.red, line, 1.2)
        var pearls = Path()
        for i in 0..<9 { let t = CGFloat(i) / 8; pearls.circle(140 + t * 41, -131 + sin(t * .pi) * 10 - (t > 0.35 && t < 0.65 ? 2 : 0), 1.3) }
        c.fill(pearls, with: .color(Patta.yellow))
        // The rug across its back, and the seat on it.
        let rug = Path(svg: "M44 -121Q74 -128 106 -121L110 -62Q76 -50 40 -62Z")
        shape(c, rug, Patta.red, line, 1.6)
        clipped(c, rug) { r in
            shape(r, Path(svg: "M50 -121L47 -72Q76 -62 104 -72L100 -121"), nil, Patta.yellow, 3)
            var fringe = Path(); for i in 0..<20 { fringe.circle(40 + CGFloat(i) * 3.8, -60 + sin(CGFloat(i) / 19 * .pi) * 6 - 2, 1.4) }
            r.fill(fringe, with: .color(Patta.white))
        }
        pattaFlower(c, 75, -93, 15, Patta.yellow, Patta.red)
        for (x, y) in [(CGFloat(56), CGFloat(-110)), (94, -110), (56, -78), (94, -78)] { pattaFlower(c, x, y, 5, Patta.white, Patta.green, petals: 6) }
        shape(c, Path(svg: "M46 -122Q75 -132 104 -122L101 -136Q75 -146 49 -136Z"), Patta.yellow, line, 1.3)
        shape(c, Path(svg: "M54 -140L54 -176M96 -140L96 -176"), nil, line, 4); shape(c, Path(svg: "M54 -140L54 -176M96 -140L96 -176"), nil, Patta.red, 2.2)
        shape(c, Path(svg: "M42 -174Q46 -206 75 -212Q104 -206 108 -174Q75 -186 42 -174Z"), Patta.green, line, 1.4)
        shape(c, Path(svg: "M58 -178Q62 -204 75 -212Q88 -204 92 -178Q75 -183 58 -178Z"), Patta.yellow, line, 1)
        shape(c, Path(svg: "M69 -181Q71 -204 75 -212Q79 -204 81 -181Q75 -182 69 -181Z"), Patta.red, line, 0.8)
        shape(c, Path(svg: "M75 -212L75 -224M75 -224L94 -219L75 -214"), Patta.red, line, 1)
        var tassels = Path(); for i in 0..<9 { let x = 44 + CGFloat(i) * 7.8; tassels.leaf(pt(x, -176 - sin(CGFloat(i) / 8 * .pi) * 6), pt(x, -166 - sin(CGFloat(i) / 8 * .pi) * 6), 2) }
        c.fill(tassels, with: .color(Patta.white))
        // Anklets and painted toes.
        for x in [CGFloat(19), 113] {
            var band = Path(); band.line(pt(x + 1, -15), pt(x + 29, -15)); c.stroke(band, with: .color(Patta.white), lineWidth: 6); c.stroke(band, with: .color(Patta.red), lineWidth: 3.6)
            for k in 0..<3 { dot(c, x + 6 + CGFloat(k) * 8.4, -4, 3, Patta.white) }
        }
        shape(c, Path(svg: "M176 -58L189 -62M178 -46L192 -51M183 -34L195 -39M190 -22L200 -29"), nil, Patta.white.opacity(0.7), 1.1)
    }

    private func pattaSwan(_ c: GraphicsContext, _ gold: Color) {
        // On the water at 0, facing right, about 96 long.
        shape(c, Path(svg: "M-44 -18C-58 -30 -56 -46 -42 -48C-46 -40 -36 -32 -22 -32C-6 -44 14 -42 24 -30C30 -38 28 -50 22 -60C14 -76 26 -92 40 -86C48 -82 48 -74 44 -70C38 -76 32 -72 35 -62C42 -44 46 -26 32 -12C16 2 -28 2 -44 -18Z"), Patta.white, Patta.black, 1.4)
        shape(c, Path(svg: "M44 -82L60 -76L46 -71Z"), Patta.red, Patta.white, 0.8)
        dot(c, 38, -79, 2.4, Patta.black)
        shape(c, Path(svg: "M-30 -14C-34 -28 -14 -38 2 -34C16 -30 20 -20 12 -12C0 -4 -20 -4 -30 -14Z"), gold, Patta.black, 1.2)
        var plumes = Path()
        for i in 0..<5 { let x = -25 + CGFloat(i) * 8; plumes.bend(pt(x, -13), pt(x + 3, -24), pt(x + 12, -29)) }
        c.stroke(plumes, with: .color(Patta.red), lineWidth: 1.2)
        shape(c, Path(svg: "M24 -58Q32 -60 36 -56M27 -50Q35 -52 39 -47"), nil, Patta.red, 2)
        shape(c, Path(svg: "M38 -88Q34 -98 40 -102M40 -88Q42 -98 48 -99"), nil, Patta.yellow, 1.5)
        shape(c, Path(svg: "M-46 -44Q-40 -34 -24 -30M-50 -36Q-42 -26 -30 -24"), nil, Patta.black.opacity(0.6), 0.9)
    }

    func lotus(_ c: GraphicsContext, _ r: CGFloat, _ petal: Color, _ inner: Color, _ line: Color, _ width: CGFloat = 1.1, heart: Color? = nil) {
        // Seen from the side, standing on 0.
        for (n, spread) in [CGFloat(1.32), 0.88, 0.44].enumerated() {
            var p = Path()
            for s in [CGFloat(-1), 1] { let a = s * spread; p.leaf(.zero, pt(sin(a) * r * (1.12 - CGFloat(n) * 0.02), -cos(a) * r * 1.02), r * 0.25) }
            shape(c, p, n % 2 == 0 ? petal : inner, line, width)
        }
        var mid = Path(); mid.leaf(.zero, pt(0, -r * 1.08), r * 0.27)
        shape(c, mid, petal, line, width)
        if let heart { var h = Path(); h.leaf(pt(0, -r * 0.1), pt(0, -r * 0.7), r * 0.12); c.fill(h, with: .color(heart)) }
    }

    func pattachitra(frame: Bool) {
        // Night, darker to the edges, with sprigs all over it.
        g.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .radialGradient(
            Gradient(colors: [hex("#1c2650"), hex("#151c3d")]), center: pt(w / 2, h * 0.42), startRadius: 40, endRadius: w * 0.6))
        var row = 0
        for y in stride(from: CGFloat(58), to: h - 60, by: 38) {
            for x in stride(from: CGFloat(row % 2 == 0 ? 56 : 80), to: w - 40, by: 48) {
                let there = strewn(x, y)
                guard there > 0.02 else { continue }
                var sprig = Path()
                for k in -1...1 { sprig.leaf(pt(x, y), pt(x + CGFloat(k) * 4.4, y - 6.4 + abs(CGFloat(k)) * 1.8), 1.3) }
                g.fill(sprig, with: .color(Patta.white.opacity(0.2 * there))); dot(g, x, y + 3.2, 0.9, Patta.yellow.opacity(0.3 * there))
            }
            row += 1
        }
        if frame { pattaCanopy(38) }
        let edge: CGFloat = 38, bottom = h - edge
        // The pond along the foot: rows of scalloped water.
        let pond: CGFloat = 54, water = bottom - pond
        g.fill(Path(CGRect(x: 0, y: water, width: w, height: pond + edge)), with: .color(hex("#1d4f78")))
        for r in 0..<4 {
            var arcs = Path(), y = water + 8 + CGFloat(r) * 14
            y += 0
            for i in -1...Int(w / 26) + 1 {
                let x = CGFloat(i) * 26 + (r % 2 == 0 ? 0 : 13)
                arcs.move(to: pt(x, y + 7)); arcs.addQuadCurve(to: pt(x + 26, y + 7), control: pt(x + 13, y - 9))
                arcs.move(to: pt(x + 6, y + 6)); arcs.addQuadCurve(to: pt(x + 20, y + 6), control: pt(x + 13, y - 3))
            }
            g.stroke(arcs, with: .color(hex("#8cc6df", 0.62)), lineWidth: 1)
        }
        // The bank on either side, and what stands on it.
        for side in [CGFloat(-1), 1] {
            let c = side < 0 ? g : mirrored(g, about: w / 2), reach: CGFloat = side < 0 ? 330 : 176
            var bank = Path()
            bank.move(to: pt(0, water - 6)); bank.addCurve(to: pt(reach, water + 4), control1: pt(reach * 0.36, water - 18), control2: pt(reach * 0.76, water - 12))
            bank.addQuadCurve(to: pt(reach - 50, water + 22), control: pt(reach - 4, water + 18)); bank.addQuadCurve(to: pt(0, water + 28), control: pt(150, water + 14)); bank.closeSubpath()
            shape(c, bank, hex("#2c6b46"), Patta.white, 1.5)
            var grass = Path()
            for i in 0..<Int(reach / 13.7) { let x = 46 + CGFloat(i) * 11.4, y = water + 3 - sin(CGFloat(i) / 24 * .pi) * 6 + CGFloat(i % 3) * 5; for k in -1...1 { grass.line(pt(x, y), pt(x + CGFloat(k) * 3, y - 6)) } }
            c.stroke(grass, with: .color(hex("#8fcf9d", 0.8)), lineWidth: 0.9)
            pattaTree(c, 92, water - 2, crown: pt(124, water - 262), 88, 80, seed: side < 0 ? 5 : 11)
        }
        pattaElephant(placed(g, 128, water + 1, scale: 0.84))
        // Lotuses, and a pair of swans meeting.
        let blooms: [(CGFloat, CGFloat, CGFloat)] = [(0.31, 34, 24), (0.36, 50, 17), (0.43, 40, 20), (0.5, 52, 25), (0.57, 40, 20), (0.63, 52, 17), (0.89, 46, 21), (0.95, 54, 17), (0.07, 48, 20), (0.16, 54, 16)]
        for (n, (x, y, r)) in blooms.enumerated() {
            let c = placed(g, w * x, water + y)
            var pad = Path(); pad.ring(0, 1, r * 1.25, r * 0.26); shape(c, pad, Patta.leaf, Patta.white, 0.9)
            lotus(c, r, n % 3 == 1 ? Patta.white : Patta.pink, n % 3 == 1 ? Patta.pink : Patta.white, Patta.black, 0.9, heart: Patta.yellow)
        }
        let sx = w - 290
        pattaSwan(placed(g, sx - 62, water + 26, scale: 0.98), Patta.yellow)
        pattaSwan(mirrored(placed(g, sx + 62, water + 26, scale: 0.98), about: 0), Patta.pink)
        if frame { pattaFrame() } else {
            pattaBand(placed(g, w, h, turn: 180), w)
        }
    }

    // MARK: Madhubani

    private struct Mithila {
        static let ink = hex("#1f1711"), paper = hex("#fbf3e0"), red = hex("#d23a1e"), gold = hex("#f2a81d"), green = hex("#2f8140"),
                   blue = hex("#1f64ad"), pink = hex("#cf3a78"), orange = hex("#ea6a1f")
    }

    /// The line it is known by: two, with ticks between them.
    private func ticked(_ c: GraphicsContext, _ p: Path, _ wide: CGFloat = 5, paper: Color = Mithila.paper) {
        c.stroke(p, with: .color(Mithila.ink), style: StrokeStyle(lineWidth: wide, lineCap: .butt, lineJoin: .round))
        c.stroke(p, with: .color(paper), style: StrokeStyle(lineWidth: wide - 2.2, lineCap: .butt, lineJoin: .round))
        c.stroke(p, with: .color(Mithila.ink), style: StrokeStyle(lineWidth: wide - 2, lineCap: .butt, lineJoin: .round, dash: [0.75, 2.5]))
    }

    private func mithilaBand(_ y: CGFloat, _ tall: CGFloat, up: Bool) {
        g.fill(Path(CGRect(x: 0, y: y, width: w, height: tall)), with: .color(Mithila.paper))
        let n = max(2, Int(w / 26)), each = w / CGFloat(n), colours = [Mithila.red, Mithila.gold, Mithila.green, Mithila.gold, Mithila.blue, Mithila.gold]
        let a = y + 5, b = y + tall - 5, base = up ? b : a, tip = up ? a : b
        for i in 0..<n {
            let x = CGFloat(i) * each
            var t = Path(); t.shape(pt(x, base), pt(x + each, base), pt(x + each / 2, tip))
            shape(g, t, colours[i % colours.count], Mithila.ink, 1.2)
            var small = Path(); small.shape(pt(x + each * 0.3, base + (tip - base) * 0.12), pt(x + each * 0.7, base + (tip - base) * 0.12), pt(x + each / 2, base + (tip - base) * 0.56))
            shape(g, small, Mithila.paper, Mithila.ink, 0.8)
            dot(g, x, tip + (up ? 5 : -5), 2.1, Mithila.ink)
        }
        for at in [y + 1.5, y + tall - 1.5] { var l = Path(); l.line(pt(0, at), pt(w, at)); ticked(g, l, 5) }
    }

    private func mithilaFlower(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ petal: Color, _ heart: Color, petals: Int = 8) {
        var p = Path(), lines = Path()
        for k in 0..<petals {
            let a = CGFloat(k) / CGFloat(petals) * 2 * .pi
            p.leaf(pt(x + cos(a) * r * 0.3, y + sin(a) * r * 0.3), pt(x + cos(a) * r, y + sin(a) * r), r * 0.27)
            lines.line(pt(x + cos(a) * r * 0.5, y + sin(a) * r * 0.5), pt(x + cos(a) * r * 0.86, y + sin(a) * r * 0.86))
        }
        shape(c, p, petal, Mithila.ink, max(0.8, r * 0.06)); c.stroke(lines, with: .color(Mithila.ink), lineWidth: 0.7)
        dot(c, x, y, r * 0.36, Mithila.ink); dot(c, x, y, r * 0.3, heart); dot(c, x, y, r * 0.1, Mithila.ink)
    }

    /// A sprig: a bent stem with leaves by twos and a flower at its end.
    private func sprig(_ c: GraphicsContext, _ from: CGPoint, _ by: CGPoint, _ to: CGPoint, leaf: CGFloat, flower: Color?, _ size: CGFloat = 9) {
        func at(_ t: CGFloat) -> CGPoint { let u = 1 - t; return pt(u * u * from.x + 2 * u * t * by.x + t * t * to.x, u * u * from.y + 2 * u * t * by.y + t * t * to.y) }
        var stem = Path(); stem.bend(from, by, to); c.stroke(stem, with: .color(Mithila.ink), lineWidth: 1.6)
        let n = max(2, Int(hypot(to.x - from.x, to.y - from.y) / (leaf * 0.9)))
        for i in 1...n {
            let t = CGFloat(i) / CGFloat(n + 1), p = at(t), q = at(min(1, t + 0.02)), a = atan2(q.y - p.y, q.x - p.x)
            for s in [CGFloat(-1), 1] {
                var l = Path(); l.leaf(p, pt(p.x + cos(a + s * 0.85) * leaf, p.y + sin(a + s * 0.85) * leaf), leaf * 0.27)
                shape(c, l, Mithila.green, Mithila.ink, 0.9)
                var v = Path(); v.line(p, pt(p.x + cos(a + s * 0.85) * leaf * 0.75, p.y + sin(a + s * 0.85) * leaf * 0.75)); c.stroke(v, with: .color(Mithila.paper), lineWidth: 0.7)
            }
        }
        if let flower { mithilaFlower(c, to.x, to.y, size, flower, Mithila.gold) }
    }

    /// One fish, curled along a ring about 0: `r` the ring, `fat` the fish.
    private func mithilaFish(_ c: GraphicsContext, _ r: CGFloat, _ fat: CGFloat, _ a: Color, _ b: Color, _ head: Color) {
        // From the tail's root round to the nose.
        let begin: CGFloat = 0.16 * .pi, sweep: CGFloat = 0.86 * .pi
        func half(_ s: CGFloat) -> CGFloat { fat * (0.2 + 0.8 * pow(sin(min(1, s * 0.94 + 0.06) * .pi * 0.62), 1.3)) * (s > 0.8 ? sqrt(max(0, 1 - pow((s - 0.8) / 0.2, 2))) * 0.94 + 0.06 : 1) }
        func at(_ s: CGFloat, _ v: CGFloat) -> CGPoint { let t = begin + sweep * s, q = r + v * half(s); return pt(cos(t) * q, sin(t) * q) }
        var body = Path(), out: [CGPoint] = [], back: [CGPoint] = []
        for i in 0...60 { let s = CGFloat(i) / 60; out.append(at(s, 1)); back.append(at(s, -1)) }
        body.addLines(out + back.reversed()); body.closeSubpath()
        // The tail.
        let root = at(0, 0), away = begin - .pi / 2
        func tail(_ long: CGFloat, _ side: CGFloat) -> CGPoint { pt(root.x + cos(away) * long + cos(begin) * side, root.y + sin(away) * long + sin(begin) * side) }
        var fin = Path()
        fin.move(to: tail(-3, fat * 0.2)); fin.addQuadCurve(to: tail(fat * 1.24, fat * 1.02), control: tail(fat * 0.5, fat * 0.24))
        fin.addQuadCurve(to: tail(fat * 0.74, 0), control: tail(fat * 0.86, fat * 0.42)); fin.addQuadCurve(to: tail(fat * 1.24, -fat * 0.92), control: tail(fat * 0.86, -fat * 0.42))
        fin.addQuadCurve(to: tail(-3, -fat * 0.2), control: tail(fat * 0.5, -fat * 0.24)); fin.closeSubpath()
        shape(c, fin, head, Mithila.ink, 1.8)
        var rays = Path()
        for k in -4...4 where k != 0 { let v = CGFloat(k) / 4; rays.bend(tail(3, v * fat * 0.14), tail(fat * 0.5, v * fat * 0.3), tail(fat * (0.7 + abs(v) * 0.36), v * fat * 0.76)) }
        clipped(c, fin) { $0.stroke(rays, with: .color(Mithila.paper), lineWidth: 1) }
        // Fins, on the outside and in.
        for (s, v, long) in [(CGFloat(0.46), CGFloat(1), CGFloat(0.52)), (0.56, -1, 0.42)] {
            var f = Path(); let p = at(s - 0.09, v * 0.94), q = at(s + 0.1, v * 0.94), t = at(s - 0.13, v * (1 + long))
            f.move(to: p); f.addQuadCurve(to: t, control: at(s - 0.12, v * 1.2)); f.addQuadCurve(to: q, control: at(s + 0.05, v * (1 + long * 0.9))); f.closeSubpath()
            shape(c, f, Mithila.gold, Mithila.ink, 1.4)
            var fr = Path(); for k in 1..<6 { let e = CGFloat(k) / 6; let m = pt(p.x + (q.x - p.x) * e, p.y + (q.y - p.y) * e); fr.line(m, pt(m.x + (t.x - m.x) * 0.72, m.y + (t.y - m.y) * 0.72)) }
            c.stroke(fr, with: .color(Mithila.ink), lineWidth: 0.7)
        }
        shape(c, body, a, nil)
        // Scales, each a small fan, the ones toward the head on top.
        clipped(c, body) { inside in
            let rows = 15
            for i in 0..<rows {
                let s = 0.02 + 0.68 * CGFloat(i) / CGFloat(rows - 1), t = begin + sweep * s, away = t - .pi / 2, size = fat * 0.27
                for k in -4...4 {
                    let v = (CGFloat(k) + (i % 2 == 0 ? 0 : 0.5)) * 0.31 * fat / half(s)
                    if abs(v) > 1.2 { continue }
                    let m = at(s, v)
                    var fan = Path(); fan.addArc(center: m, radius: size, startAngle: .radians(away - 1.75), endAngle: .radians(away + 1.75), clockwise: false); fan.addLine(to: m); fan.closeSubpath()
                    shape(inside, fan, (i + k + 40) % 2 == 0 ? a : b, Mithila.ink, 1.1)
                    var lines = Path(); for q in -2...2 { let e = away + CGFloat(q) * 0.42; lines.line(pt(m.x + cos(e) * size * 0.22, m.y + sin(e) * size * 0.22), pt(m.x + cos(e) * size * 0.8, m.y + sin(e) * size * 0.8)) }
                    inside.stroke(lines, with: .color(Mithila.ink), lineWidth: 0.7)
                }
            }
            // The collar, then the head.
            var face = Path(); face.addLines((0...20).map { at(0.74 + 0.26 * CGFloat($0) / 20, 1.3) } + (0...20).map { at(1 - 0.26 * CGFloat($0) / 20, -1.3) }); face.closeSubpath()
            inside.fill(face, with: .color(head))
            var collar = Path(); collar.addLines([at(0.735, 1.3), at(0.765, 0.6), at(0.775, 0), at(0.765, -0.6), at(0.735, -1.3)])
            inside.stroke(collar, with: .color(Mithila.ink), lineWidth: fat * 0.3 + 2.4); inside.stroke(collar, with: .color(Mithila.gold), lineWidth: fat * 0.3)
            var zig = Path(); for k in 0...16 { let v = -1.1 + 2.2 * CGFloat(k) / 16, p = at(k % 2 == 0 ? 0.735 : 0.79, v); if k == 0 { zig.move(to: p) } else { zig.addLine(to: p) } }
            inside.stroke(zig, with: .color(Mithila.ink), lineWidth: 1.3)
        }
        ticked(c, body, 5.4)
        let eye = at(0.875, 0.34)
        dot(c, eye.x, eye.y, fat * 0.21, Mithila.ink); dot(c, eye.x, eye.y, fat * 0.175, Mithila.paper); dot(c, eye.x, eye.y, fat * 0.085, Mithila.ink)
        var mouth = Path(); mouth.bend(at(0.998, -0.1), at(0.965, -0.24), at(0.93, -0.36)); c.stroke(mouth, with: .color(Mithila.paper), style: Art.round(1.8))
    }

    private func mithilaPeacock(_ c: GraphicsContext) {
        // Standing on 0, facing right; the train sweeps up and to the left.
        let root = pt(-20, -92), feathers = 9
        for i in 0..<feathers {
            let t = CGFloat(i) / CGFloat(feathers - 1), a = (-172 + 92 * t) * .pi / 180, long: CGFloat = 176 + sin(t * .pi) * 30
            let tip = pt(root.x + cos(a) * long, root.y + sin(a) * long), n = pt(-sin(a), cos(a))
            let colours = [Mithila.green, Mithila.blue, Mithila.gold, Mithila.red][i % 4]
            var f = Path(); f.leaf(root, tip, 25)
            shape(c, f, colours, Mithila.ink, 1.7)
            // Barbs in fine lines, a rib, and the eye at its end.
            clipped(c, f) { inside in
                var barbs = Path()
                for k in 0..<26 {
                    let s = 0.16 + CGFloat(k) / 26 * 0.62, p = pt(root.x + cos(a) * long * s, root.y + sin(a) * long * s)
                    for q in [CGFloat(-1), 1] { barbs.line(p, pt(p.x + cos(a) * 13 + n.x * q * 22, p.y + sin(a) * 13 + n.y * q * 22)) }
                }
                inside.stroke(barbs, with: .color(Mithila.ink.opacity(0.85)), lineWidth: 0.8)
            }
            var rib = Path(); rib.line(root, pt(root.x + cos(a) * long * 0.7, root.y + sin(a) * long * 0.7)); ticked(c, rib, 4.6)
            let e = placed(c, root.x + cos(a) * long * 0.79, root.y + sin(a) * long * 0.79, turn: a * 180 / .pi + 90)
            for (k, colour) in [(CGFloat(1), Mithila.paper), (0.74, Mithila.red), (0.48, Mithila.gold), (0.24, Mithila.ink)] { var o = Path(); o.ring(0, 0, 14.5 * k, 19 * k); shape(e, o, colour, Mithila.ink, 1.1) }
        }
        // Legs.
        shape(c, Path(svg: "M2 -44L-2 0M18 -44L22 0M-12 1L-2 0L10 2M12 1L22 0L34 2M-2 0L2 5M22 0L26 5"), nil, Mithila.ink, 2.6)
        // Body and neck in one sweep.
        let body = Path(svg: "M-44 -84C-34 -48 -4 -30 28 -40C60 -50 66 -84 62 -112C58 -138 60 -162 76 -168C92 -174 104 -162 100 -148C98 -140 90 -138 84 -140C82 -142 78 -190 50 -176C28 -164 34 -132 26 -112C14 -92 -18 -104 -44 -84Z")
        _ = body
        let form = Path(svg: "M-46 -92C-40 -54 -8 -32 26 -42C60 -52 74 -84 70 -118C67 -142 70 -160 82 -168C94 -174 96 -196 78 -202C56 -208 38 -188 38 -160C38 -134 34 -114 14 -108C-8 -102 -28 -106 -46 -92Z")
        shape(c, form, Mithila.blue, nil)
        clipped(c, form) { inside in
            // Rows of small arcs down the neck and over the breast.
            for r in 0..<15 {
                var arcs = Path(); let y = -188 + CGFloat(r) * 10.4
                for k in -5...8 { let x = CGFloat(k) * 13 + (r % 2 == 0 ? 0 : 6.5); arcs.move(to: pt(x, y)); arcs.addQuadCurve(to: pt(x + 13, y), control: pt(x + 6.5, y + 11)) }
                inside.stroke(arcs, with: .color(Mithila.paper.opacity(0.9)), lineWidth: 1)
            }
            shape(inside, Path(svg: "M60 -178L112 -160L112 -214L52 -214Z"), Mithila.gold, Mithila.ink, 1.4)
        }
        ticked(c, form, 5)
        // The folded wing.
        let wing = Path(svg: "M-40 -88C-20 -104 22 -98 40 -74C26 -54 -14 -54 -40 -88Z")
        shape(c, wing, Mithila.red, Mithila.ink, 1.5)
        shape(c, Path(svg: "M-28 -86C-10 -94 14 -90 28 -75M-24 -80C-8 -84 8 -80 20 -70M-16 -73C-6 -75 4 -72 10 -67"), nil, Mithila.gold, 2.6)
        // Head: the long eye, the beak, the crest.
        shape(c, Path(svg: "M86 -196L116 -184L88 -178Z"), Mithila.orange, Mithila.ink, 1.3)
        shape(c, Path(svg: "M58 -188Q72 -200 88 -188Q73 -178 58 -188Z"), Mithila.paper, Mithila.ink, 1.3); dot(c, 73, -188.5, 4.2, Mithila.ink)
        for k in 0..<5 {
            let a = (-122 + CGFloat(k) * 17) * .pi / 180, b = pt(68 + CGFloat(k) * 2, -203), e = pt(b.x + cos(a) * 25, b.y + sin(a) * 25)
            var q = Path(); q.line(b, e); c.stroke(q, with: .color(Mithila.ink), lineWidth: 1.4)
            dot(c, e.x, e.y, 5, Mithila.ink); dot(c, e.x, e.y, 3.8, k % 2 == 0 ? Mithila.red : Mithila.gold)
        }
    }

    /// The sun, with a face: long eyes, a round mark, and two rings of rays.
    private func mithilaSun(_ c: GraphicsContext, _ r: CGFloat) {
        let n = 20
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(n) * 2 * .pi, d = CGFloat.pi / CGFloat(n)
            var ray = Path(); ray.shape(pt(cos(a - d) * r * 1.24, sin(a - d) * r * 1.24), pt(cos(a + d) * r * 1.24, sin(a + d) * r * 1.24), pt(cos(a) * r * 1.76, sin(a) * r * 1.76))
            shape(c, ray, i % 2 == 0 ? Mithila.red : Mithila.gold, Mithila.ink, 1.2)
            var mid = Path(); mid.line(pt(cos(a) * r * 1.3, sin(a) * r * 1.3), pt(cos(a) * r * 1.6, sin(a) * r * 1.6)); c.stroke(mid, with: .color(Mithila.ink), lineWidth: 0.8)
        }
        dot(c, 0, 0, r * 1.26, Mithila.ink); dot(c, 0, 0, r * 1.22, Mithila.paper)
        var beads = Path(); for i in 0..<34 { let a = CGFloat(i) / 34 * 2 * .pi; beads.circle(cos(a) * r * 1.11, sin(a) * r * 1.11, r * 0.05) }
        c.fill(beads, with: .color(Mithila.red))
        dot(c, 0, 0, r * 1.02, Mithila.ink); dot(c, 0, 0, r * 0.98, Mithila.gold)
        let f = placed(c, 0, 0, scale: r / 50)
        for s in [CGFloat(-1), 1] {
            let e = s < 0 ? f : mirrored(f, about: 0)
            shape(e, Path(svg: "M-40 -4Q-24 -22 -6 -4Q-24 8 -40 -4Z"), Mithila.paper, Mithila.ink, 1.8); dot(e, -23, -5, 5, Mithila.ink)
            shape(e, Path(svg: "M-42 -18Q-24 -34 -5 -17"), nil, Mithila.ink, 2.2); dot(e, -28, 17, 6, Mithila.orange)
        }
        shape(f, Path(svg: "M-2 -8L-7 12Q0 18 7 12M-15 25Q0 37 15 25Q0 29 -15 25Z"), Mithila.red, Mithila.ink, 1.6); dot(f, 0, -29, 5, Mithila.red)
    }

    func madhubani(border: Bool) {
        // Hand-made paper, its fibres showing.
        var rng = Seeded(21), fibre = Path()
        for _ in 0..<170 {
            let x = CGFloat.random(in: 0...w, using: &rng), y = CGFloat.random(in: 0...h, using: &rng), a = CGFloat.random(in: 0...(2 * .pi), using: &rng), l = CGFloat.random(in: 4...12, using: &rng)
            fibre.bend(pt(x, y), pt(x + cos(a) * l * 0.5 + 2, y + sin(a) * l * 0.5 - 2), pt(x + cos(a) * l, y + sin(a) * l))
        }
        g.stroke(fibre, with: .color(hex("#a27a3c", 0.12)), lineWidth: 0.7)
        let foot = h - 34
        // The pond the fish and lotuses belong to: rows of fine waves.
        let top = foot - 58
        for r in 0..<6 {
            var wave = Path(); let y = top + 10 + CGFloat(r) * 9
            wave.move(to: pt(0, y))
            for i in 0...Int(w / 22) { let x = CGFloat(i) * 22; wave.addCurve(to: pt(x + 22, y), control1: pt(x + 7, y - 6), control2: pt(x + 15, y + 6)) }
            g.stroke(wave, with: .color(Mithila.blue.opacity(0.5)), lineWidth: 1.1)
        }
        // Lotuses standing in it.
        for (x, tall, r, one) in [(w * 0.335, CGFloat(66), CGFloat(24), true), (w * 0.395, 42, 18, false), (w * 0.46, 58, 21, true), (w * 0.535, 38, 17, false), (w * 0.6, 62, 23, true), (w * 0.655, 40, 17, false)] {
            var stem = Path(); stem.bend(pt(x + 6, foot), pt(x - 5, foot - tall * 0.5), pt(x, foot - tall)); g.stroke(stem, with: .color(Mithila.ink), lineWidth: 4); g.stroke(stem, with: .color(Mithila.green), lineWidth: 2)
            lotus(placed(g, x, foot - tall), r, one ? Mithila.pink : Mithila.paper, one ? Mithila.paper : Mithila.pink, Mithila.ink, 1.2, heart: Mithila.gold)
        }
        var small = Path()
        for (x, y, d) in [(w * 0.365, foot - 14, CGFloat(1)), (w * 0.495, foot - 20, -1), (w * 0.57, foot - 12, 1), (w * 0.635, foot - 22, -1)] {
            small = Path(); small.leaf(pt(x - 13 * d, y), pt(x + 13 * d, y), 7); small.shape(pt(x - 11 * d, y), pt(x - 21 * d, y - 6), pt(x - 21 * d, y + 6))
            shape(g, small, Mithila.orange, Mithila.ink, 1.1); dot(g, x + 7 * d, y - 1.5, 1.5, Mithila.ink)
            var gill = Path(); for k in 0..<3 { gill.bend(pt(x + CGFloat(k * 4 - 5) * d, y - 4), pt(x + CGFloat(k * 4 - 2) * d, y), pt(x + CGFloat(k * 4 - 5) * d, y + 4)) }; g.stroke(gill, with: .color(Mithila.ink), lineWidth: 0.7)
        }
        // The pair of fish, and the lotus they circle.
        let fx = w - 176, fy = h - 222
        for (dx, dy, bx, by, ex, ey, colour) in [(CGFloat(-168), CGFloat(30), CGFloat(-190), CGFloat(-60), CGFloat(-150), CGFloat(-128), Mithila.red),
                                                 (120, -122, 80, -170, 20, -176, Mithila.pink), (-120, -128, -90, -166, -44, -168, Mithila.blue)] {
            sprig(g, pt(fx + dx, fy + dy), pt(fx + bx, fy + by), pt(fx + ex, fy + ey), leaf: 17, flower: colour, 12)
        }
        let ring = placed(g, fx, fy, turn: -24)
        mithilaFish(ring, 86, 38, Mithila.paper, Mithila.gold, Mithila.red)
        mithilaFish(placed(ring, 0, 0, turn: 180), 86, 38, Mithila.paper, hex("#7fb4de"), Mithila.blue)
        mithilaFlower(g, fx, fy, 38, Mithila.pink, Mithila.gold, petals: 12)
        mithilaFlower(g, fx, fy, 18, Mithila.paper, Mithila.red)
        // The peacock among its flowers.
        sprig(g, pt(250, foot - 40), pt(300, foot - 90), pt(286, foot - 170), leaf: 17, flower: Mithila.red, 13)
        sprig(g, pt(24, foot - 6), pt(6, foot - 40), pt(40, foot - 66), leaf: 14, flower: Mithila.blue, 11)
        sprig(g, pt(92, foot - 4), pt(84, foot - 36), pt(104, foot - 58), leaf: 14, flower: Mithila.pink, 11)
        mithilaPeacock(placed(g, 188, foot - 12, scale: 0.94))
        // Sun, and a vine hung over the other corner.
        mithilaSun(placed(g, w - 128, border ? 128 : 150), 40)
        if border {
            sprig(g, pt(20, 60), pt(120, 120), pt(230, 66), leaf: 18, flower: Mithila.red, 13)
            sprig(g, pt(20, 60), pt(24, 130), pt(78, 160), leaf: 17, flower: Mithila.gold, 12)
            mithilaBand(0, 31, up: false)
        }
        mithilaBand(h - 34, 34, up: true)
    }

    // MARK: Kalamkari

    private struct Kalam {
        static let ink = hex("#2a1a14"), madder = hex("#a62c26"), rose = hex("#d47f6b"), blush = hex("#ecc3a5"), indigo = hex("#28485f"),
                   sky = hex("#6f93a3"), ochre = hex("#c78f35"), green = hex("#66743a"), cloth = hex("#f3e6c6")
    }

    /// A flower with toothed petals in two rows, shaded by the pen.
    private func bloom(_ c: GraphicsContext, _ r: CGFloat, _ outer: Color, _ inner: Color, _ heart: Color, petals: Int = 9) {
        for (row, k, colour) in [(0, CGFloat(1), outer), (1, 0.66, inner)] {
            var p = Path(), pen = Path()
            for i in 0..<petals {
                let a = (CGFloat(i) + CGFloat(row) * 0.5) / CGFloat(petals) * 2 * .pi, half = .pi / CGFloat(petals) * 1.02, q = r * k
                func at(_ d: CGFloat, _ t: CGFloat) -> CGPoint { pt(cos(a + d) * q * t, sin(a + d) * q * t) }
                // Three teeth on each.
                p.move(to: at(0, 0.2)); p.addQuadCurve(to: at(-half * 0.8, 0.86), control: at(-half * 1.25, 0.52))
                p.addQuadCurve(to: at(-half * 0.3, 0.93), control: at(-half * 0.5, 0.82)); p.addQuadCurve(to: at(0, 1.04), control: at(-half * 0.12, 0.93))
                p.addQuadCurve(to: at(half * 0.3, 0.93), control: at(half * 0.12, 0.93)); p.addQuadCurve(to: at(half * 0.8, 0.86), control: at(half * 0.5, 0.82))
                p.addQuadCurve(to: at(0, 0.2), control: at(half * 1.25, 0.52)); p.closeSubpath()
                for d in [CGFloat(-0.4), 0, 0.4] { pen.line(at(d * half * 0.7, 0.42), at(d * half, d == 0 ? 0.86 : 0.76)) }
            }
            shape(c, p, colour, Kalam.ink, max(0.8, r * 0.035)); c.stroke(pen, with: .color(Kalam.ink.opacity(0.6)), lineWidth: 0.7)
        }
        dot(c, 0, 0, r * 0.27, Kalam.ink); dot(c, 0, 0, r * 0.235, heart)
        var seeds = Path(); for i in 0..<7 { let a = CGFloat(i) / 7 * 2 * .pi; seeds.circle(cos(a) * r * 0.14, sin(a) * r * 0.14, r * 0.028) }; seeds.circle(0, 0, r * 0.03)
        c.fill(seeds, with: .color(Kalam.ink))
    }

    /// The other flower: a palmette opening like a pomegranate, from 0 up.
    private func palmette(_ c: GraphicsContext, _ r: CGFloat) {
        for (spread, long, colour) in [(CGFloat(1.5), CGFloat(0.86), Kalam.indigo), (1.02, 1.0, Kalam.madder), (0.56, 1.14, Kalam.rose)] {
            for s in [CGFloat(-1), 1] {
                let a = s * spread, tip = pt(sin(a) * r * long, -cos(a) * r * long)
                var p = Path(); p.leaf(.zero, tip, r * 0.22, bend: s * r * 0.1); shape(c, p, colour, Kalam.ink, 1.1)
                var v = Path(); v.bend(pt(tip.x * 0.2, tip.y * 0.2), pt(tip.x * 0.5 + r * 0.03, tip.y * 0.55), pt(tip.x * 0.84, tip.y * 0.84)); c.stroke(v, with: .color(Kalam.cloth.opacity(0.9)), lineWidth: 0.9)
            }
        }
        var bud = Path(); bud.leaf(.zero, pt(0, -r * 1.2), r * 0.33); shape(c, bud, Kalam.ochre, Kalam.ink, 1.2)
        clipped(c, bud) { inside in
            var net = Path(); for i in -6...10 { let y = -CGFloat(i) * r * 0.13; net.line(pt(-r * 0.4, y), pt(r * 0.4, y - r * 0.5)); net.line(pt(-r * 0.4, y - r * 0.5), pt(r * 0.4, y)) }
            inside.stroke(net, with: .color(Kalam.madder), lineWidth: 0.9)
        }
        shape(c, bud, nil, Kalam.ink, 1.2)
        var cup = Path(); cup.leaf(pt(-r * 0.3, 0), pt(r * 0.3, 0), r * 0.13); shape(c, cup, Kalam.green, Kalam.ink, 1)
    }

    /// A long leaf with teeth, half one colour and half another.
    private func fern(_ c: GraphicsContext, _ from: CGPoint, _ angle: CGFloat, _ long: CGFloat, _ one: Color, _ two: Color, curl: CGFloat = 0.5) {
        let c = placed(c, from.x, from.y, turn: angle)
        func spine(_ t: CGFloat) -> CGPoint { pt(long * t, -curl * long * 0.34 * t * t) }
        let n = 7
        for (s, colour) in [(CGFloat(-1), one), (1, two)] {
            var p = Path(); p.move(to: .zero)
            for i in 0..<n {
                let t = CGFloat(i + 1) / CGFloat(n), wide = long * 0.17 * sin(pow(t, 0.8) * .pi * 0.94), a = spine(t - 0.1), b = spine(t)
                p.addQuadCurve(to: pt(b.x - long * 0.01, b.y + s * wide), control: pt(a.x, a.y + s * wide * 1.35)); p.addLine(to: pt(b.x - long * 0.045, b.y + s * wide * 0.66))
            }
            p.addLine(to: spine(1.03)); for i in stride(from: 10, through: 0, by: -1) { p.addLine(to: spine(CGFloat(i) / 10)) }
            p.closeSubpath(); shape(c, p, colour, Kalam.ink, 0.9)
        }
        var rib = Path(); rib.addLines((0...10).map { spine(CGFloat($0) / 10) }); c.stroke(rib, with: .color(Kalam.ink), lineWidth: 1.2)
    }

    /// The rocks at the tree's foot: lobes over lobes, each filled its own way.
    private func rocks(_ c: GraphicsContext, _ x: CGFloat, _ foot: CGFloat, _ k: CGFloat) {
        let lobes: [(CGFloat, CGFloat, CGFloat, Int)] = [(-10, -96, 52, 0), (-76, -66, 48, 1), (62, -70, 50, 2), (-128, -34, 44, 2), (118, -36, 46, 0), (-30, -46, 50, 2), (30, -34, 48, 1), (-86, -12, 46, 0), (86, -8, 48, 1), (-170, -2, 40, 1), (164, 0, 40, 2), (0, 6, 50, 0), (-130, 12, 42, 2), (132, 14, 42, 1)]
        for (dx, dy, r, kind) in lobes {
            let c = placed(c, x + dx * k, foot + dy * k, scale: k)
            var rim = Path(); let n = 9
            for i in 0..<n {
                let a = -CGFloat.pi * 1.12 + CGFloat(i) / CGFloat(n) * .pi * 1.24, b = a + .pi * 1.24 / CGFloat(n), m = (a + b) / 2
                if i == 0 { rim.move(to: pt(cos(a) * r, sin(a) * r)) }
                rim.addQuadCurve(to: pt(cos(b) * r, sin(b) * r), control: pt(cos(m) * r * 1.24, sin(m) * r * 1.24))
            }
            rim.addLine(to: pt(r, r * 2)); rim.addLine(to: pt(-r, r * 2)); rim.closeSubpath()
            let ground = [Kalam.indigo, Kalam.madder, Kalam.ochre][kind], fine = [Kalam.sky, Kalam.blush, Kalam.cloth][kind]
            shape(c, rim, ground, Kalam.ink, 1.6)
            clipped(c, rim) { inside in
                var net = Path()
                for row in 0..<12 { let y = -r + CGFloat(row) * 9; for i in -6...6 { let q = CGFloat(i) * 12 + (row % 2 == 0 ? 0 : 6); net.move(to: pt(q, y + 9)); net.addQuadCurve(to: pt(q + 12, y + 9), control: pt(q + 6, y - 4)) } }
                inside.stroke(net, with: .color(fine.opacity(0.75)), lineWidth: 1)
                inside.stroke(rim, with: .color(Kalam.cloth), lineWidth: 6); inside.stroke(rim, with: .color(Kalam.ink), lineWidth: 1.6)
            }
        }
    }

    private struct Stem { let p: [CGPoint]; let from, to: CGFloat }

    private func on(_ b: [CGPoint], _ t: CGFloat) -> CGPoint {
        let u = 1 - t, f = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t]
        return pt(zip(f, b).reduce(0) { $0 + $1.0 * $1.1.x }, zip(f, b).reduce(0) { $0 + $1.0 * $1.1.y })
    }

    /// A branch from thick to thin, lined along its length.
    private func branch(_ c: GraphicsContext, _ s: Stem) {
        var left: [CGPoint] = [], right: [CGPoint] = [], pen = Path()
        for i in 0...36 {
            let t = CGFloat(i) / 36, a = on(s.p, t), b = on(s.p, min(1, t + 0.01)), z = on(s.p, max(0, t - 0.01)), l = max(0.01, hypot(b.x - z.x, b.y - z.y)), n = pt(-(b.y - z.y) / l, (b.x - z.x) / l)
            let half = (s.from + (s.to - s.from) * pow(t, 0.75)) * (1 + 0.09 * sin(t * 26))
            left.append(pt(a.x + n.x * half, a.y + n.y * half)); right.append(pt(a.x - n.x * half, a.y - n.y * half))
            if i % 2 == 0, half > 3 { pen.bend(pt(a.x + n.x * half * 0.85, a.y + n.y * half * 0.85), pt(b.x, b.y), pt(a.x - n.x * half * 0.1, a.y - n.y * half * 0.1)) }
        }
        var p = Path(); p.addLines(left + right.reversed()); p.closeSubpath()
        shape(c, p, hex("#5b3426"), Kalam.ink, 1.3); c.stroke(pen, with: .color(Kalam.rose.opacity(0.75)), lineWidth: 0.9)
    }

    private func parrot(_ c: GraphicsContext, _ body: Color, _ wing: Color) {
        // On a branch at 0, facing right, tail hanging behind.
        shape(c, Path(svg: "M-14 -8C-30 14 -44 44 -58 78C-46 66 -34 56 -28 40C-32 62 -36 74 -40 90C-22 62 -10 30 -2 2Z"), Kalam.indigo, Kalam.ink, 1.1)
        shape(c, Path(svg: "M-18 4C-26 -20 -16 -46 4 -58C10 -72 28 -76 38 -66C46 -58 44 -46 36 -42C36 -20 22 0 4 6C-4 8 -12 8 -18 4Z"), body, Kalam.ink, 1.4)
        shape(c, Path(svg: "M42 -64C56 -64 58 -52 50 -44C50 -50 46 -54 40 -54Z"), Kalam.madder, Kalam.ink, 1)
        shape(c, Path(svg: "M-16 0C-26 -18 -8 -44 10 -42C20 -34 14 -10 -4 4C-14 20 -22 26 -30 32C-26 20 -20 12 -16 0Z"), wing, Kalam.ink, 1.2)
        shape(c, Path(svg: "M-10 -8Q-4 -24 10 -32M-8 0Q2 -14 12 -22M-16 12Q-8 0 -2 -4"), nil, Kalam.cloth, 1.3)
        shape(c, Path(svg: "M8 -48Q20 -40 34 -44"), nil, Kalam.madder, 2.8)
        dot(c, 30, -60, 3.6, Kalam.cloth); dot(c, 30, -60, 1.9, Kalam.ink)
        shape(c, Path(svg: "M2 5L0 13M10 3L10 11"), nil, Kalam.ink, 2)
    }

    /// The border along the foot: an arcade, a posy under every arch.
    private func arcade(_ tall: CGFloat) {
        let y = h - tall
        g.fill(Path(CGRect(x: 0, y: y, width: w, height: tall)), with: .color(Kalam.madder))
        let n = max(2, Int((w / 58).rounded())), each = w / CGFloat(n)
        for i in 0..<n {
            let x = CGFloat(i) * each, m = x + each / 2
            var arch = Path(); arch.move(to: pt(x + 3, h)); arch.addLine(to: pt(x + 3, y + tall * 0.62)); arch.addCurve(to: pt(m, y + 7), control1: pt(x + 4, y + tall * 0.3), control2: pt(m - 9, y + 13))
            arch.addCurve(to: pt(x + each - 3, y + tall * 0.62), control1: pt(m + 9, y + 13), control2: pt(x + each - 4, y + tall * 0.3)); arch.addLine(to: pt(x + each - 3, h)); arch.closeSubpath()
            shape(g, arch, Kalam.cloth, Kalam.ink, 1.1)
            let c = placed(g, m, h - 3)
            for (a, colour) in [(CGFloat(-0.95), Kalam.indigo), (0.95, Kalam.indigo), (-0.5, Kalam.green), (0.5, Kalam.green)] { var l = Path(); l.leaf(.zero, pt(sin(a) * 22, -cos(a) * 24), 4); shape(c, l, colour, Kalam.ink, 0.8) }
            bloom(placed(c, 0, -25), 8.6, Kalam.madder, Kalam.blush, Kalam.ochre, petals: 7)
            dot(g, x, y + 13, 3.4, Kalam.ochre)
        }
        for (at, wide, colour) in [(y, CGFloat(4.5), Kalam.ink), (y, 2, Kalam.ochre)] { var l = Path(); l.line(pt(0, at), pt(w, at)); g.stroke(l, with: .color(colour), lineWidth: wide) }
    }

    func kalamkari(top: Bool) {
        // The weave of the cloth, and sprigs strewn over it.
        var weave = Path(), rng = Seeded(4)
        for y in stride(from: CGFloat(0), to: h, by: 3) { weave.line(pt(0, y), pt(w, y)) }
        for x in stride(from: CGFloat(0), to: w, by: 3) { weave.line(pt(x, 0), pt(x, h)) }
        g.stroke(weave, with: .color(hex("#8a5a22", 0.05)), lineWidth: 0.8)
        var row = 0
        for y in stride(from: CGFloat(42), to: h - 70, by: 58) {
            for x in stride(from: CGFloat(row % 2 == 0 ? 30 : 68), to: w, by: 76) {
                let there = strewn(x, y), c = placed(g, x, y, turn: CGFloat.random(in: -24...24, using: &rng))
                guard there > 0.02 else { continue }
                var stem = Path(), leaves = Path(); stem.bend(pt(0, 10), pt(3, 2), pt(0, -5)); leaves.leaf(pt(1, 5), pt(9, 0), 2.2); leaves.leaf(pt(1, 7), pt(-8, 3), 2.2)
                c.stroke(stem, with: .color(Kalam.ink.opacity(0.24 * there)), lineWidth: 0.9); c.fill(leaves, with: .color(Kalam.indigo.opacity(0.24 * there)))
                var f = Path(); for k in 0..<5 { let a = CGFloat(k) / 5 * 2 * .pi; f.circle(cos(a) * 3, -8 + sin(a) * 3, 2) }; c.fill(f, with: .color(Kalam.madder.opacity(0.28 * there)))
            }
            row += 1
        }
        let band: CGFloat = 46, foot = h - band
        func tree(_ c: GraphicsContext, _ root: CGPoint, _ k: CGFloat, _ stems: [Stem], leaves: [(Int, CGFloat, CGFloat, CGFloat)], blooms: [(Int, CGFloat, CGFloat, CGFloat, CGFloat, Int)]) {
            for s in stems.reversed() { branch(c, s) }
            for (n, (i, t, turn, long)) in leaves.enumerated() { fern(c, on(stems[i].p, t), turn, long, n % 3 == 1 ? Kalam.green : Kalam.indigo, n % 3 == 1 ? hex("#93a05b") : Kalam.sky, curl: n % 2 == 0 ? 0.6 : -0.6) }
            for (i, t, dx, dy, r, kind) in blooms {
                let a = on(stems[i].p, t), b = pt(a.x + dx, a.y + dy)
                var stalk = Path(); stalk.bend(a, pt(a.x + dx * 0.2 - dy * 0.12, a.y + dy * 0.6), b); c.stroke(stalk, with: .color(Kalam.ink), lineWidth: 2.4)
                let f = placed(c, b.x, b.y, turn: atan2(dx, -dy) * 180 / .pi)
                switch kind {
                case 0: bloom(f, r, Kalam.madder, Kalam.rose, Kalam.ochre)
                case 1: bloom(f, r, Kalam.blush, Kalam.madder, Kalam.ochre, petals: 11)
                case 2: palmette(f, r)
                default: bloom(f, r, Kalam.indigo, Kalam.blush, Kalam.madder, petals: 8)
                }
            }
        }
        // The great tree, on the right, leaning over the top of the cloth.
        // Its longest branch stops short of the greeting.
        let R = pt(w - 168, foot - 78), end = max(w - 366, w / 2 + 204)
        let big = [Stem(p: [R, pt(w - 250, foot - 210), pt(w - 20, foot - 300), pt(w - 122, foot - 440)], from: 14, to: 7),
                   Stem(p: [pt(w - 122, foot - 440), pt(w - 164, foot - 526), pt(end + 104, foot - 584), pt(end, foot - 562)], from: 7, to: 2),
                   Stem(p: [pt(w - 158, foot - 214), pt(w - 196, foot - 250), pt(w - 236, foot - 258), pt(w - 256, foot - 326)], from: 6, to: 1.8),
                   Stem(p: [pt(w - 98, foot - 330), pt(w - 60, foot - 390), pt(w - 40, foot - 440), pt(w - 34, foot - 520)], from: 5, to: 1.8),
                   Stem(p: [pt(w - 134, foot - 268), pt(w - 90, foot - 262), pt(w - 60, foot - 230), pt(w - 44, foot - 180)], from: 5, to: 1.8)]
        tree(g, R, 1, big,
             leaves: [(0, 0.24, 196, 54), (0, 0.34, -14, 50), (0, 0.72, 170, 50), (0, 0.86, 10, 44), (1, 0.18, 200, 48), (1, 0.36, 60, 46), (1, 0.55, 150, 46), (1, 0.72, 50, 42), (1, 0.9, 175, 40), (2, 0.35, 130, 44), (2, 0.55, 255, 42), (2, 0.82, 190, 40), (3, 0.45, 190, 40), (3, 0.75, 330, 34), (4, 0.4, 300, 40), (4, 0.75, 110, 42), (1, 0.08, 300, 40), (1, 0.46, 250, 40), (1, 0.64, 290, 36), (1, 0.82, 260, 34), (0, 0.5, 352, 44), (0, 0.62, 200, 40), (3, 0.25, 20, 32)],
             blooms: [(1, 0.28, 4, 44, 27, 0), (1, 0.62, -18, 36, 23, 3), (1, 0.98, -20, 14, 22, 1), (2, 1, -2, -18, 28, 0), (2, 0.52, -40, 40, 21, 1), (3, 1, -4, -10, 24, 2), (3, 0.5, 30, -6, 20, 3), (4, 1, 6, 16, 25, 1), (0, 0.56, -52, -16, 24, 2), (0, 0.98, 34, -46, 27, 1)])
        rocks(g, w - 164, foot - 6, 0.86)
        // A smaller one, across from it.
        let L = pt(116, foot - 44)
        let low = [Stem(p: [L, pt(168, foot - 130), pt(48, foot - 190), pt(96, foot - 292)], from: 9, to: 3),
                   Stem(p: [pt(112, foot - 120), pt(168, foot - 150), pt(196, foot - 160), pt(218, foot - 214)], from: 4.4, to: 1.6),
                   Stem(p: [pt(84, foot - 214), pt(50, foot - 230), pt(34, foot - 262), pt(32, foot - 316)], from: 3.6, to: 1.6)]
        tree(g, L, 1, low,
             leaves: [(0, 0.3, 200, 44), (0, 0.5, 340, 40), (0, 0.85, 340, 40), (1, 0.45, 20, 42), (1, 0.75, 210, 34), (2, 0.5, 170, 32), (0, 0.16, 330, 40)],
             blooms: [(0, 1, 6, -22, 28, 0), (1, 1, 4, -10, 24, 1), (2, 1, -2, -10, 19, 3), (0, 0.62, 44, -20, 21, 2), (1, 0.55, 26, 30, 18, 3)])
        rocks(g, 116, foot - 4, 0.6)
        parrot(placed(g, w - 226, foot - 262, scale: 0.72), hex("#7f8f45"), Kalam.ochre)
        parrot(mirrored(placed(g, 172, foot - 152, scale: 0.6), about: 0), Kalam.rose, Kalam.madder)
        arcade(band)
        if top { for (at, wide, colour) in [(CGFloat(3), CGFloat(6), Kalam.madder), (8, 1.4, Kalam.ink)] { var l = Path(); l.line(pt(0, at), pt(w, at)); g.stroke(l, with: .color(colour), lineWidth: wide) } }
    }

    // MARK: Shatranj: the board, not lying still

    /// A chessboard that swells like the sea, its far edge lost in the page,
    /// and four pieces standing on it, each light where the other is dark.
    func shatranj(_ t: ArtTones) {
        let dark = t.ink, light = t.ground, line = t.ink.colour()
        // The board's height at a place on it: calm in the middle, and
        // rising to either side in long waves.
        func lift(_ x: CGFloat, _ z: CGFloat) -> CGFloat {
            let side = min(1, max(0, (abs(x) - 1.7) / 5.4)), s = side * side * (3 - 2 * side)
            return s * (1.9 + 1.25 * sin(z * 0.72 + (x < 0 ? 0.4 : 2.1)) + 0.7 * sin(x * 1.15 + z * 0.4)) + 0.1 * sin(z * 1.1) * (1 - s)
        }
        let eye: CGFloat = 3.1, far: CGFloat = 26, focus = min(h * 0.98, w * 0.585), horizon = h - min(h * 0.44, w * 0.262)
        func see(_ x: CGFloat, _ z: CGFloat) -> CGPoint { pt(w / 2 + x / z * focus, horizon + (eye - lift(x, z)) / z * focus) }
        var z = far
        let step: CGFloat = 0.6, fine = 3
        while z > 2.2 {
            let near = z - step, row = Int((z / step).rounded())
            let away = Double(min(1, max(0, (far - z) / 13))), reach = Int((w / 2 / focus * z) / step) + 5
            for col in -reach..<reach {
                let x = CGFloat(col) * step, black = (row + col) % 2 == 0
                var q = Path(), edge: [CGPoint] = []
                for i in 0...fine { edge.append(see(x + step * CGFloat(i) / CGFloat(fine), z)) }
                for i in 0...fine { edge.append(see(x + step, z - step * CGFloat(i) / CGFloat(fine))) }
                for i in 0...fine { edge.append(see(x + step - step * CGFloat(i) / CGFloat(fine), near)) }
                for i in 0...fine { edge.append(see(x, near + step * CGFloat(i) / CGFloat(fine))) }
                guard edge.contains(where: { $0.x > -40 && $0.x < w + 40 && $0.y < h + 60 }) else { continue }
                q.addLines(edge); q.closeSubpath()
                // Gone behind the words in the middle.
                let there = away * (edge[0].y > h * 0.68 ? 1 : min(1, strewn(edge[0].x, edge[0].y) * 1.3 + Double(max(0, (edge[0].y - h * 0.6) / (h * 0.08)))))
                // Lit from the left: the slopes that face away are a tone deeper.
                let slope = lift(x + step, z) - lift(x, z), tone = Double(max(-0.16, min(0.16, slope * 0.42)))
                let c = black ? dark.mixed(light, 0.02 + max(0, -tone)) : light.mixed(dark, max(0, 0.05 + tone))
                let shown = light.mixed(c, min(1, there * there)).colour()
                g.fill(q, with: .color(shown)); g.stroke(q, with: .color(shown), lineWidth: 0.5)
            }
            z = near
        }
        // The pieces, farthest first.
        func stand(_ x: CGFloat, _ z: CGFloat, _ tall: CGFloat, _ piece: Path, flip: Bool, red: Bool = false) {
            let foot = see(x, z), k = tall / z * focus / 100, c = placed(g, foot.x, foot.y, scale: k)
            var shadow = Path(); shadow.ring(14, 1, 40, 7); c.fill(shadow, with: .color(ArtTone(hex: "#000000").colour(t.dark ? 0.5 : 0.24)))
            let body = red ? t.highlight.colour() : (flip ? light : dark).colour(), other = red ? t.highlight.mixed(ArtTone(hex: "#000000"), 0.26).colour() : (flip ? dark : light).colour()
            c.fill(piece, with: .color(body))
            clipped(c, piece) { inside in
                // The other half: split down a curve, as the board's own light is.
                inside.fill(Path(svg: "M4 -140C16 -100 -8 -70 6 -40C14 -20 2 -8 4 20L90 20L90 -140Z"), with: .color(other))
                // Bands round it, light on dark and dark on light.
                for y in [CGFloat(-10), -22] {
                    var band = Path(); band.bend(pt(-60, y), pt(0, y + 7), pt(60, y)); inside.stroke(band, with: .color(body), lineWidth: 2.2)
                    var left = inside; left.clip(to: Path(svg: "M4 -140C16 -100 -8 -70 6 -40C14 -20 2 -8 4 20L-90 20L-90 -140Z")); left.stroke(band, with: .color(other), lineWidth: 2.2)
                }
            }
            c.stroke(piece, with: .color(line), style: Art.round(1.5))
        }
        let base = "M-33 0C-35 -9 -31 -13 -27 -15C-29 -20 -25 -25 -19 -27"
        let king = Path(svg: base + "C-11 -42 -11 -62 -14 -76L-20 -79L-16 -84C-24 -96 -20 -106 -10 -107L-4 -106L-4 -113L-11 -113L-11 -120L-4 -120L-4 -127L4 -127L4 -120L11 -120L11 -113L4 -113L4 -106L10 -107C20 -106 24 -96 16 -84L20 -79L14 -76C11 -62 11 -42 19 -27C25 -25 29 -20 27 -15C31 -13 35 -9 33 0C20 5 -20 5 -33 0Z")
        let queen = Path(svg: base + "C-10 -42 -9 -60 -11 -70L-18 -73L-13 -78C-17 -86 -22 -96 -25 -107L-15 -98L-12 -112L-5 -99L0 -115L5 -99L12 -112L15 -98L25 -107C22 -96 17 -86 13 -78L18 -73L11 -70C9 -60 10 -42 19 -27C25 -25 29 -20 27 -15C31 -13 35 -9 33 0C20 5 -20 5 -33 0Z")
        let knight = Path(svg: base + "C-21 -44 -8 -52 -4 -64C-12 -60 -20 -58 -26 -52C-30 -48 -37 -49 -39 -55C-41 -62 -36 -68 -30 -74C-26 -84 -20 -94 -9 -99L-8 -110L2 -101C22 -96 32 -74 29 -52C28 -42 22 -34 21 -27C26 -25 29 -20 27 -15C31 -13 35 -9 33 0C20 5 -20 5 -33 0Z")
        let pawn = Path(svg: base + "C-9 -36 -8 -46 -9 -52L-15 -55L-9 -59C-19 -68 -14 -86 0 -86C14 -86 19 -68 9 -59L15 -55L9 -52C8 -46 9 -36 19 -27C25 -25 29 -20 27 -15C31 -13 35 -9 33 0C20 5 -20 5 -33 0Z")
        stand(-6.5, 9.4, 2.5, queen, flip: true)
        stand(6.7, 9.2, 1.6, pawn, flip: false)
        stand(-4.2, 8, 2.8, king, flip: false)
        stand(1.75, 8.2, 1.3, pawn, flip: false, red: true)
        stand(4.2, 7.3, 2.6, knight, flip: true)
        // The knight's eye and mane.
        let foot = see(4.2, 7.3), k = 2.6 / 7.3 * focus / 100, c = placed(g, foot.x, foot.y, scale: k)
        dot(c, -12, -80, 3.4, line); dot(c, -11.2, -81, 1.1, light.colour())
        var mane = Path(); for i in 0..<6 { let a = CGFloat(i) * 7.4; mane.bend(pt(24 - a * 0.42 + 3, -56 - a * 0.98), pt(15 - a * 0.36, -60 - a * 0.7), pt(12 - a * 0.36, -51 - a * 0.8)) }
        c.stroke(mane, with: .color(light.colour()), style: Art.round(1.8))
    }

    // MARK: Maya: colour that breathes

    /// Bands of colour flowing round two suns, as marbled paper does: many
    /// colours, all of one softness, and still in the middle.
    func maya(dark: Bool) {
        let bands = (dark ? ["#2a1a4a", "#3d2163", "#5a2b7a", "#813585", "#ad4486", "#d45a7c", "#ec7a68", "#f59f5e", "#f8c56c", "#f6e3a4", "#a8d5a6", "#5bb5a8", "#2f8ba3", "#2d5f95", "#353f7f"]
                          : ["#fbeadb", "#f9dccb", "#f7c9bd", "#f3adb0", "#e88fa8", "#cf7bab", "#a974b5", "#8279bd", "#6394c4", "#5fb3bd", "#7fcab0", "#b4dba0", "#ecdf96", "#f9c67c", "#f6a06b"]).map { hex($0) }
        let ink = hex(dark ? "#1a1033" : "#fff9f0")
        func ring(_ m: CGPoint, _ r: CGFloat, _ n: CGFloat, _ turn: CGFloat, _ wild: CGFloat) -> Path {
            Path { p in
                let steps = 220
                for i in 0...steps {
                    let a = CGFloat(i) / CGFloat(steps) * 2 * .pi
                    let q = r * (1 + wild * (0.115 * sin(3 * a + turn + n * 0.16) + 0.075 * sin(5 * a - turn * 1.7 + n * 0.22) + 0.045 * sin(8 * a + n * 0.31 + turn)))
                    let at = pt(m.x + cos(a) * q * 1.08, m.y + sin(a) * q * 0.94)
                    if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
                }
                p.closeSubpath()
            }
        }
        // Threads of the same flow over the quiet middle.
        for (m, turn) in [(pt(70, h - 40), CGFloat(0.4)), (pt(w - 60, 90), 2.6)] {
            for i in 0..<9 { let r = 356 + CGFloat(i) * 26; g.stroke(ring(m, r, r / 24, turn, 1), with: .color(bands[(i + 3) % bands.count].opacity(0.26 - Double(i) * 0.027)), lineWidth: 1.4) }
        }
        // Two suns, their colours going opposite ways.
        for (m, turn, out, back) in [(pt(70, h - 40), CGFloat(0.4), CGFloat(338), false), (pt(w - 60, 90), 2.6, 330, true)] {
            var r = out, i = 0
            while r > 30 {
                let c = bands[back ? (bands.count - 1 - i % bands.count + 1) % bands.count : i % bands.count], p = ring(m, r, r / 24, turn, 1)
                g.fill(p, with: .color(c))
                g.stroke(p, with: .color(ink.opacity(dark ? 0.4 : 0.75)), lineWidth: 1.5)
                r -= 24 - CGFloat(i) * 0.42; i += 1
            }
            // A lotus opening at the heart, looked down on.
            for (row, n) in [16, 12, 8].enumerated() {
                let long: CGFloat = [66, 47, 29][row]
                for q in 0..<n {
                    let a = (CGFloat(q) + CGFloat(row) * 0.5) / CGFloat(n) * 2 * .pi
                    var petal = Path(); petal.leaf(m, pt(m.x + cos(a) * long, m.y + sin(a) * long), long * 0.2)
                    shape(g, petal, bands[(row * 3 + (back ? 6 : 8)) % bands.count], ink, 1.3)
                }
            }
            dot(g, m.x, m.y, 9, ink); dot(g, m.x, m.y, 6.5, bands[8])
        }
        // Drops let go by the bands, each with its own rings.
        for (n, (x, y, r)) in [(CGFloat(452), h - 74, CGFloat(23)), (512, h - 38, 12), (402, h - 178, 11), (w - 458, 74, 20), (w - 512, 38, 11), (w - 402, 176, 12), (w - 96, h - 88, 34), (w - 172, h - 50, 18), (w - 52, h - 168, 15), (86, 92, 28), (150, 52, 15), (50, 168, 12)].enumerated() {
            var q = r, i = n
            while q > 2 { g.fill(ring(pt(x, y), q, CGFloat(n), CGFloat(n), 0.55), with: .color(bands[(i * 2 + 3) % bands.count])); q -= max(3, r * 0.19); i += 1 }
        }
    }
}
