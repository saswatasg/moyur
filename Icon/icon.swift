// The app's icon, drawn rather than exported: Moyur's mark, read from its own
// path data rather than loaded as an image, so it stays a crisp vector at
// every size instead of a raster scaled up. The icon puts the feather in
// paper white, its eye in gold, on a plate of the feather's teal — a Dock
// icon has to be an opaque square whether the logo itself wants a
// background or not. The masters, and how the mark is built,
// are in Icon/brand (make_mark.py).

import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset")

/// A dev build (build.sh) puts the mark on a yellow plate rather than a teal
/// one, as Chrome Canary does, so the build from a worktree and the installed
/// app are told apart at a glance: in the Dock, in ⌘Tab, at 16 points.
let dev = ProcessInfo.processInfo.environment["MOYUR_DEV"] == "1"
/// The feather's teal, #0b7a6e: Moyur's own colour, the accent of Mor pankh.
let teal = NSColor(srgbRed: 11 / 255, green: 122 / 255, blue: 110 / 255, alpha: 1)
/// Mor pankh's page colour, #fafcfa, for the feather on the teal.
let paper = NSColor(srgbRed: 250 / 255, green: 252 / 255, blue: 250 / 255, alpha: 1)
/// The eye's gold, #d4a84b: Mor pankh's highlight in the dark.
let gold = NSColor(srgbRed: 212 / 255, green: 168 / 255, blue: 75 / 255, alpha: 1)
/// Mor pankh's ink, #0e2a27, for the mark on a dev build's yellow.
let ink = NSColor(srgbRed: 14 / 255, green: 42 / 255, blue: 39 / 255, alpha: 1)
let plateColor = dev ? NSColor(srgbRed: 1.0, green: 0.8, blue: 0.2, alpha: 1) : teal
let markColor = dev ? ink : paper
let eyeColor = dev ? ink : gold
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

/// Moyur's mark: a mor pankh, the peacock feather Krishna wears, its eye
/// near the tip (moyur is Bengali for peacock), on a 256 × 256 canvas. The
/// same paths are in Design.swift's `Logomark`; Icon/brand/make_mark.py
/// builds them. Shapes run clockwise and holes the other way: nonzero fill.
let canvas = (width: 256.0, height: 256.0)
let markData = "M70.43 190.19L70.68 187.94L70.91 185.6L71.11 183.18L71.3 180.67L71.48 178.09L71.66 175.42L71.84 172.68L72.03 169.86L72.24 166.97L72.47 164L72.72 160.97L73 157.86L73.32 154.75L83.37 173.64L75.42 139.55L75.71 137.88L76.38 134.33L77.14 130.74L77.97 127.09L78.9 123.38L79.93 119.63L80.19 118.75L92.56 139.57L84.61 105.48L85.1 104.15L86.7 100.17L88.43 96.15L90.29 92.09L92.3 88L94.45 83.87L96.76 79.7L99.23 75.51L101.87 71.28L104.68 67.03L107.67 62.75L110.84 58.44L114.21 54.11L117.77 49.76L119.44 47.83L121.17 45.98L122.95 44.21L124.77 42.51L126.64 40.9L128.55 39.36L130.49 37.9L132.47 36.52L134.49 35.22L136.53 34L138.6 32.87L140.7 31.81L142.82 30.84L144.96 29.94L147.11 29.14L149.29 28.41L151.47 27.77L153.66 27.21L155.86 26.73L158.06 26.34L160.27 26.04L162.47 25.82L164.67 25.69L166.87 25.64L169.05 25.68L171.23 25.81L173.39 26.02L175.53 26.33L177.65 26.72L179.75 27.2L181.83 27.77L183.88 28.43L185.9 29.18L187.89 30.02L189.84 30.95L191.75 31.97L193.63 33.08L195.46 34.29L197.25 35.59L198.99 36.98L200.66 38.45L202.25 39.98L203.75 41.58L205.17 43.23L206.51 44.94L207.77 46.7L208.94 48.51L210.03 50.37L211.04 52.28L211.96 54.22L212.79 56.21L213.55 58.23L214.22 60.29L214.81 62.38L215.31 64.5L215.73 66.64L216.06 68.81L216.31 71L216.48 73.21L216.56 75.43L216.56 77.67L216.48 79.92L216.31 82.18L216.06 84.44L215.72 86.7L215.3 88.96L214.79 91.23L214.2 93.48L213.52 95.73L212.76 97.97L211.92 100.19L210.99 102.4L209.97 104.59L208.88 106.76L207.69 108.91L206.42 111.03L205.07 113.12L203.63 115.17L202.11 117.2L200.5 119.18L196.83 123.44L193.15 127.51L189.47 131.38L185.77 135.07L182.07 138.57L178.36 141.91L174.66 145.07L170.96 148.07L167.27 150.91L163.58 153.6L159.91 156.14L156.25 158.53L152.61 160.79L151.38 161.52L116.44 159.6L139.09 168.17L138.26 168.58L134.75 170.24L131.26 171.8L127.81 173.26L124.4 174.62L121.03 175.9L119.43 176.48L84.48 174.57L104.82 181.19L101.82 182.04L98.81 182.86L95.86 183.63L92.98 184.37L90.17 185.08L87.43 185.75L84.76 186.41L82.16 187.05L79.65 187.68L77.22 188.3L74.87 188.92L72.6 189.55L70.43 190.19ZM75.08 178.42L81.21 183.57L46.5 224.93C45.08 226.62 42.55 226.85 40.86 225.43C39.17 224.01 38.95 221.48 40.37 219.79L75.08 178.42ZM123.14 127.37C140.1 128.44 166.91 131.21 186.71 107.61C200.91 90.69 200.08 66.61 184.85 53.83C169.61 41.05 145.76 44.41 131.56 61.33C111.76 84.93 119.14 110.86 123.14 127.37Z"
let eyeData = "M135.99 112.05C132.53 101.39 130.98 88.46 142.65 74.56C150.11 65.67 162.67 63.94 170.7 70.68C178.74 77.43 179.22 90.1 171.76 98.98C160.09 112.89 147.09 113.61 135.99 112.05Z"
/// The same mark cut for small sizes: one split, a wider ring and a larger
/// eye, so the gaps between them stay a whole pixel.
let smallMarkData = "M69.66 190.73L69.84 188.42L69.99 186.02L70.12 183.53L70.23 180.95L70.32 178.3L70.41 175.56L70.5 172.74L70.6 169.84L70.7 166.86L70.83 163.82L70.98 160.7L71.17 157.51L71.39 154.25L71.65 150.93L71.97 147.54L72.33 144.09L72.71 141.07L84.43 159.39L75.92 122.87L76.07 122.19L77 118.36L78.03 114.48L79.18 110.56L80.45 106.6L81.84 102.59L83.36 98.55L85.01 94.47L86.81 90.36L88.75 86.21L90.85 82.03L93.11 77.82L95.54 73.59L98.13 69.33L100.91 65.05L103.87 60.75L107.03 56.43L110.38 52.09L113.94 47.73L115.62 45.81L117.35 43.96L119.14 42.2L120.98 40.52L122.87 38.92L124.8 37.4L126.78 35.97L128.8 34.62L130.85 33.36L132.94 32.18L135.06 31.08L137.21 30.07L139.39 29.14L141.59 28.3L143.81 27.55L146.05 26.88L148.3 26.29L150.57 25.8L152.84 25.39L155.13 25.07L157.42 24.84L159.71 24.69L162 24.63L164.29 24.67L166.57 24.79L168.84 25L171.11 25.3L173.35 25.69L175.58 26.17L177.79 26.74L179.98 27.4L182.14 28.16L184.28 29L186.38 29.94L188.46 30.97L190.49 32.09L192.49 33.31L194.44 34.62L196.35 36.02L198.22 37.52L200.02 39.1L201.73 40.74L203.36 42.43L204.9 44.19L206.36 46L207.74 47.86L209.03 49.77L210.23 51.73L211.35 53.72L212.38 55.76L213.33 57.84L214.19 59.95L214.96 62.1L215.65 64.27L216.26 66.48L216.77 68.7L217.2 70.95L217.54 73.22L217.8 75.5L217.96 77.79L218.04 80.1L218.04 82.41L217.94 84.73L217.76 87.05L217.49 89.37L217.13 91.69L216.69 94.01L216.15 96.31L215.53 98.6L214.82 100.88L214.02 103.14L213.13 105.38L212.15 107.6L211.08 109.8L209.93 111.97L208.68 114.1L207.34 116.21L205.92 118.28L204.4 120.31L202.8 122.3L199.13 126.55L195.44 130.61L191.73 134.46L188 138.13L184.27 141.61L180.53 144.91L176.78 148.03L173.03 150.99L169.28 153.78L165.53 156.42L161.79 158.9L158.06 161.24L154.34 163.43L150.64 165.5L146.96 167.43L143.29 169.24L139.66 170.94L136.05 172.52L135.4 172.79L97.96 170.74L118.04 179.11L115.13 180L111.8 180.96L108.52 181.86L105.29 182.69L102.12 183.48L99.01 184.21L95.96 184.9L92.98 185.56L90.07 186.18L87.24 186.78L84.48 187.36L81.79 187.92L79.19 188.48L76.67 189.03L74.25 189.59L71.91 190.15L69.66 190.73ZM75.35 174.62L84.54 182.33L48.55 225.23C46.42 227.77 42.63 228.1 40.09 225.97C37.56 223.84 37.22 220.05 39.35 217.51L75.35 174.62ZM126.23 123.32C140.98 123.48 164.25 124.68 182.63 102.77C194.7 88.38 194.2 68.09 181.51 57.44C168.81 46.79 148.74 49.81 136.67 64.2C118.29 86.11 123.51 108.82 126.23 123.32Z"
let smallEyeData = "M136.51 111.06C131.59 100.59 128.23 88.25 137.78 76.88C145.95 67.15 159.77 65.3 168.65 72.76C177.54 80.21 178.12 94.15 169.95 103.88C160.41 115.25 147.68 114.09 136.51 111.06Z"
/// A tiny reader for the one path the mark is: absolute M, L, H, V, C, Z —
/// what Figma writes for a flattened shape, and nothing else.
func svgCommands(_ d: String) -> [(Character, [CGFloat])] {
    var out: [(Character, [CGFloat])] = []
    var current: Character?
    var numbers: [CGFloat] = []
    var token = ""
    func flushNumber() {
        if !token.isEmpty, let v = Double(token) { numbers.append(CGFloat(v)) }
        token = ""
    }
    for ch in d {
        if "MLHVCZmlhvcz".contains(ch) {
            flushNumber()
            if let current { out.append((current, numbers)) }
            current = ch
            numbers = []
        } else if ch == " " || ch == "," {
            flushNumber()
        } else if ch == "-" && !token.isEmpty && !token.hasSuffix("e") {
            flushNumber()
            token = "-"
        } else {
            token.append(ch)
        }
    }
    flushNumber()
    if let current { out.append((current, numbers)) }
    return out
}

/// The mark, fit to `fraction` of `plate`'s width and centred on it. SVG's y
/// grows downward and AppKit's upward, so every y is flipped on the way in;
/// the eye's ring is a hole running the other way, so nonzero fill.
func markPath(in plate: NSRect, fraction: CGFloat, data: String = markData) -> NSBezierPath {
    let scale = plate.width * fraction / canvas.width
    let ox = plate.midX - canvas.width * scale / 2
    let oy = plate.midY - canvas.height * scale / 2
    func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: ox + x * scale, y: oy + (canvas.height - y) * scale)
    }
    let path = NSBezierPath()
    path.windingRule = .nonZero
    var last = NSPoint.zero
    var start = NSPoint.zero
    for (c, n) in svgCommands(data) {
        switch c {
        case "M": last = NSPoint(x: n[0], y: n[1]); start = last; path.move(to: pt(n[0], n[1]))
        case "L": last = NSPoint(x: n[0], y: n[1]); path.line(to: pt(n[0], n[1]))
        case "H": last.x = n[0]; path.line(to: pt(last.x, last.y))
        case "V": last.y = n[0]; path.line(to: pt(last.x, last.y))
        case "C":
            var k = 0
            while k + 5 < n.count {
                path.curve(to: pt(n[k + 4], n[k + 5]), controlPoint1: pt(n[k], n[k + 1]), controlPoint2: pt(n[k + 2], n[k + 3]))
                last = NSPoint(x: n[k + 4], y: n[k + 5])
                k += 6
            }
        case "Z": path.close(); last = start
        default: break
        }
    }
    return path
}

func draw(_ size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    defer { image.unlockFocus() }

    // Apple's grid: the shape takes 824 of 1024, and its corners are 22.37%.
    let s = size / 1024
    let plate = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let radius = 824 * 0.2237 * s
    let shape = NSBezierPath(roundedRect: plate, xRadius: radius, yRadius: radius)

    // A soft shadow under the plate, the way every icon on the Dock has one.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
    shadow.shadowBlurRadius = 24 * s
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.set()
    plateColor.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    // The feather in paper white on the teal and its eye in gold, filling
    // about two thirds of the plate, as the glyphs of Apple's own icons do;
    // cut for small sizes below 64 pixels.
    let small = size < 64
    markColor.setFill()
    markPath(in: plate, fraction: 0.8, data: small ? smallMarkData : markData).fill()
    eyeColor.setFill()
    markPath(in: plate, fraction: 0.8, data: small ? smallEyeData : eyeData).fill()
    return image
}

func write(_ image: NSImage, to url: URL, pixels: Int) {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff)
    else { return }
    // The bitmap is asked for at the pixel size, whatever the screen thinks.
    let sized = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    sized.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sized)
    NSGraphicsContext.current?.imageInterpolation = .high
    rep.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    guard let png = sized.representation(using: .png, properties: [:]) else { return }
    try? png.write(to: url)
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let image = draw(CGFloat(pixels))
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        write(image, to: out.appendingPathComponent(name), pixels: pixels)
    }
}
print("drew: \(out.path)")

// The same icon as an Icon Composer document, when a second path is given.
// macOS 26 lets the Dock show icons Dark, Clear or Tinted, and it can only
// do that well with an icon that says what each style should be: from the
// flat image above it made a darkened plate with the black mark still on
// it, black on black (#337). Here the plate, the feather and its eye are
// separate, so Dark puts the light teal feather and the gold eye on the
// night colour, and Tinted gets a white feather and eye whose brightness the
// system tints. The light look is left as it is: the same paper, the same
// gold, the mark at the same size, and no glass, gloss or shadow of its own.
// build.sh compiles it with actool; the images above stay the .icns.
if CommandLine.arguments.count > 2 {
    let doc = URL(fileURLWithPath: CommandLine.arguments[2])
    let assets = doc.appendingPathComponent("Assets")
    try? FileManager.default.removeItem(at: doc)
    try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

    // An Icon Composer canvas is the plate, 1024 points across; the mark
    // takes the same share of it as it does of the plate drawn above.
    let width = 1024 * 0.8
    let height = width * canvas.height / canvas.width
    let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="\(width)" height="\(height)" viewBox="0 0 \(Int(canvas.width)) \(Int(canvas.height))">\
    <path fill="#fafcfa" d="\(markData)"/></svg>
    """
    try svg.write(to: assets.appendingPathComponent("mark.svg"), atomically: true, encoding: .utf8)
    let eyeSVG = """
    <svg xmlns="http://www.w3.org/2000/svg" width="\(width)" height="\(height)" viewBox="0 0 \(Int(canvas.width)) \(Int(canvas.height))">\
    <path fill="#d4a84b" d="\(eyeData)"/></svg>
    """
    try eyeSVG.write(to: assets.appendingPathComponent("eye.svg"), atomically: true, encoding: .utf8)

    let white = #"{ "solid" : "srgb:1.00000,1.00000,1.00000,1.00000" }"#
    let yellow = #"{ "solid" : "srgb:1.00000,0.80000,0.20000,1.00000" }"#
    let paperFill = #"{ "solid" : "srgb:0.98039,0.98824,0.98039,1.00000" }"#
    let tealFill = #"{ "solid" : "srgb:0.04314,0.47843,0.43137,1.00000" }"#
    // Mor pankh's dark accent, #3cc2a8, for the feather on the dark plate.
    let tealLight = #"{ "solid" : "srgb:0.23529,0.76078,0.65882,1.00000" }"#
    // The eye's gold, #d4a84b, in light and dark alike.
    let goldFill = #"{ "solid" : "srgb:0.83137,0.65882,0.29412,1.00000" }"#
    // Mor pankh's dark window colour, #0a1a18.
    let ink = #"{ "solid" : "srgb:0.03922,0.10196,0.09412,1.00000" }"#
    // A dev build keeps its yellow in Dark too: the plate yellow in light,
    // the mark yellow on ink in dark.
    let plate = dev ? yellow : tealFill
    let mark = dev ? ink : paperFill
    let darkMark = dev ? yellow : tealLight
    let eyeFill = dev ? ink : goldFill
    let darkEye = dev ? yellow : goldFill
    let json = """
    {
      "fill" : \(plate),
      "fill-specializations" : [
        { "value" : \(plate) },
        { "appearance" : "dark", "value" : \(ink) }
      ],
      "groups" : [
        {
          "layers" : [
            {
              "name" : "eye",
              "image-name" : "eye.svg",
              "glass" : false,
              "fill-specializations" : [
                { "value" : \(eyeFill) },
                { "appearance" : "dark", "value" : \(darkEye) },
                { "appearance" : "tinted", "value" : \(white) }
              ]
            },
            {
              "name" : "mark",
              "image-name" : "mark.svg",
              "glass" : false,
              "fill-specializations" : [
                { "value" : \(mark) },
                { "appearance" : "dark", "value" : \(darkMark) },
                { "appearance" : "tinted", "value" : \(white) }
              ]
            }
          ],
          "shadow" : { "kind" : "none", "opacity" : 0.5 },
          "specular" : false,
          "translucency" : { "enabled" : false, "value" : 0.5 }
        }
      ],
      "supported-platforms" : { "squares" : [ "macOS" ] }
    }
    """
    try json.write(to: doc.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)
    print("wrote: \(doc.path)")
}
