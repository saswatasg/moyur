// The site's picture of the ⋮ menu: `swift Tests/site_picture_menu.swift [dark|light]`.
//
// macOS draws that menu, and only where somebody can see it, so the hidden
// test runs can't picture it. This lays site/raw/calm-rest.png (taken by
// Tests/site_pictures_more.py calm) under the menu for under a second on a
// Retina screen, has macOS draw the menu over it, and saves two pictures:
// site/raw/calm-menu.png, the window with its menu open, and
// site/raw/menu.png, the menu alone.
//
// The lines are MoreMenu.swift's as `moremenu` on the bench reads them with
// a page in front: change them here when they change there.
import AppKit

let raw = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("site/raw")
let dark = !CommandLine.arguments.contains("light")
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)

final class Nothing: NSObject { @objc func go() {} }
let nothing = Nothing()
let menu = NSMenu()
menu.autoenablesItems = false
func add(_ title: String, _ key: String = "", _ flags: NSEvent.ModifierFlags = .command) {
    let item = NSMenuItem(title: title, action: #selector(Nothing.go), keyEquivalent: key)
    item.target = nothing
    item.keyEquivalentModifierMask = flags
    menu.addItem(item)
}
func sub(_ title: String) {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    item.submenu = NSMenu()
    item.submenu?.addItem(withTitle: "", action: nil, keyEquivalent: "")
    menu.addItem(item)
}
func line() { menu.addItem(.separator()) }
add("New Tab", "t"); add("New Window", "n"); add("New Private Window", "n", [.command, .shift]); line()
add("History", "y"); sub("Bookmarks"); add("Passwords", "l", [.command, .option]); add("Extensions"); line()
add("Todo", "u"); add("Notes", "j"); add("Focus Timer (25 min)"); sub("Theme"); line()
add("Find on Page…", "f"); add("Reading Mode", "r", [.command, .shift]); add("Print…", "p"); sub("This Page"); line()
add("Keyboard Shortcuts", "/"); add("Settings…", ",")

guard let screen = NSScreen.screens.first(where: { $0.backingScaleFactor == 2 }),
      let source = NSImage(contentsOf: raw.appendingPathComponent("calm-rest.png")),
      let page = source.cgImage(forProposedRect: nil, context: nil, hints: nil), page.width == 2880
else { print("needs a Retina screen, and site/raw/calm-rest.png at 2880 by 1800"); exit(1) }

// Where it opens in a window 1440 points wide that fills the screen: under
// its button, held in from the right edge.
let size = menu.size, room: CGFloat = 30
let corner = NSPoint(x: 1440 - 6 - size.width, y: 84)
let part = NSRect(x: corner.x - room, y: corner.y - room, width: size.width + 2 * room, height: size.height + 2 * room)

final class Strip: NSView {
    let page: CGImage, part: NSRect
    init(_ page: CGImage, _ part: NSRect) { self.page = page; self.part = part; super.init(frame: NSRect(origin: .zero, size: part.size)) }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirty: NSRect) {
        NSImage(cgImage: page, size: NSSize(width: 1440, height: 900))
            .draw(in: NSRect(x: -part.minX, y: bounds.height - 900 + part.minY, width: 1440, height: 900))
    }
}
let back = NSWindow(contentRect: NSRect(x: screen.frame.maxX - part.width - 200, y: screen.frame.midY - part.height / 2, width: part.width, height: part.height),
                    styleMask: .borderless, backing: .buffered, defer: false)
back.level = .floating
back.ignoresMouseEvents = true
back.hasShadow = false
let strip = Strip(page, part)
back.contentView = strip
back.orderFrontRegardless()
RunLoop.current.run(until: Date().addingTimeInterval(0.15))

let shot = FileManager.default.temporaryDirectory.appendingPathComponent("moyur-menu-\(getpid()).png")
let take = Timer(timeInterval: 0.35, repeats: false) { _ in
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    if let id = all.first(where: { ($0["kCGWindowOwnerPID"] as? Int32) == getpid() && ($0["kCGWindowNumber"] as? Int) != back.windowNumber })?["kCGWindowNumber"] as? Int {
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-l\(id)", shot.path]
        try? capture.run()
        capture.waitUntilExit()
    }
    menu.cancelTrackingWithoutAnimation()
}
RunLoop.current.add(take, forMode: .common)
DispatchQueue.global().asyncAfter(deadline: .now() + 8) { exit(2) }
menu.popUp(positioning: nil, at: NSPoint(x: room, y: strip.bounds.height - room), in: strip)
back.orderOut(nil)

guard let taken = NSImage(contentsOf: shot)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("no picture was taken"); exit(1) }
try? FileManager.default.removeItem(at: shot)
func save(_ image: CGImage?, _ name: String) {
    guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
    try? data.write(to: raw.appendingPathComponent(name))
    print(name, image.width, image.height)
}
// The picture of the menu's window has the strip under it, edge and all, so
// it goes back exactly where it came from.
let whole = CGContext(data: nil, width: 2880, height: 1800, bitsPerComponent: 8, bytesPerRow: 0,
                      space: page.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
whole?.draw(page, in: CGRect(x: 0, y: 0, width: 2880, height: 1800))
whole?.draw(taken, in: CGRect(x: Int(part.minX) * 2, y: 1800 - Int(part.minY) * 2 - taken.height, width: taken.width, height: taken.height))
save(whole?.makeImage(), "calm-menu.png")
let edge = Int(room) * 2
save(taken.cropping(to: CGRect(x: edge, y: edge, width: Int(size.width) * 2, height: Int(size.height) * 2)), "menu.png")
