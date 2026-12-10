// The picture a link to moyur.saswatasg.com shows when it's shared:
// 1200 by 630, the lockup in white on the site's night green, the headline
// in New York, and the window's night picture rising from the foot.
//
//   swift site/og.swift NIGHT.png site/src/img/og.png
// (NIGHT.png: the picture Tests/site_pictures.py takes as night.png)
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let shot = NSImage(contentsOfFile: args[1]) else {
    FileHandle.standardError.write("usage: swift site/og.swift HERO.png OUT.png\n".data(using: .utf8)!)
    exit(1)
}
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let lockupSVG = try String(contentsOf: root.appendingPathComponent("Icon/brand/moyur-lockup-white.svg"), encoding: .utf8)
// The lockup in white, as the brand draws it on teal.
guard let lockup = NSImage(data: Data(lockupSVG.utf8)) else { fatalError("the lockup didn't load") }

let size = NSSize(width: 1200, height: 630)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

NSColor(red: 0x05 / 255.0, green: 0x0d / 255.0, blue: 0x0b / 255.0, alpha: 1).setFill()
NSRect(origin: .zero, size: size).fill()

let lockupHeight: CGFloat = 50
let lockupWidth = lockupHeight * lockup.size.width / lockup.size.height
lockup.draw(in: NSRect(x: 72, y: size.height - 72 - lockupHeight, width: lockupWidth, height: lockupHeight))

let serif = NSFont(descriptor: NSFont.systemFont(ofSize: 54).fontDescriptor.withDesign(.serif)!, size: 54)!
let headline = NSMutableAttributedString(string: "The browser that\nkeeps its calm", attributes: [
    .font: serif, .foregroundColor: NSColor(white: 0.96, alpha: 1)])
let style = NSMutableParagraphStyle()
style.lineHeightMultiple = 0.95
headline.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: headline.length))
headline.draw(in: NSRect(x: 72, y: size.height - 300, width: 560, height: 160))

let small = NSAttributedString(string: "Free and open source · for the Mac · moyur.saswatasg.com", attributes: [
    .font: NSFont.systemFont(ofSize: 20, weight: .medium), .foregroundColor: NSColor(white: 0.98, alpha: 0.7)])
small.draw(at: NSPoint(x: 72, y: 72))

// The window, on the right, cut by the picture's foot.
let shotWidth: CGFloat = 640
let shotHeight = shotWidth * shot.size.height / shot.size.width
let frame = NSRect(x: size.width - shotWidth + 60, y: -shotHeight * 0.32, width: shotWidth, height: shotHeight)
NSGraphicsContext.current?.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor(white: 0, alpha: 0.7)
shadow.shadowBlurRadius = 40
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12).fill()
NSGraphicsContext.current?.restoreGraphicsState()
NSGraphicsContext.current?.saveGraphicsState()
NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12).addClip()
shot.draw(in: frame)
NSGraphicsContext.current?.restoreGraphicsState()
// A hairline round the window, as on the site, so it reads on the dark.
NSColor(white: 1, alpha: 0.14).setStroke()
NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12).stroke()

NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("wrote \(args[2])")
