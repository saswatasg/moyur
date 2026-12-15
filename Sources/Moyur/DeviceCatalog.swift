import AppKit
import Foundation

// Device Preview's devices (Moyur 1.4): phones, tablets and displays by the
// size a page sees them at, in CSS pixels, and the shape drawn round them.
// Sizes are the commonly published viewport figures (December 2026: Apple's
// specifications and the viewport tables built from them); where tables
// disagreed, the one most of them gave.

struct DeviceSpec: Codable, Equatable, Identifiable, Hashable {
    enum Family: String, Codable, CaseIterable {
        case iPhone, iPad, pixel, galaxy, phone, display, custom

        var title: String {
            switch self {
            case .iPhone: return "iPhone"
            case .iPad: return "iPad"
            case .pixel: return "Google Pixel"
            case .galaxy: return "Samsung Galaxy"
            case .phone: return "Phone widths"
            case .display: return "Displays"
            case .custom: return "Your devices"
            }
        }
    }

    /// What is cut out of, or sits on, the screen.
    enum Camera: String, Codable, CaseIterable {
        case none, notch, island, punchHole, homeButton

        var title: String {
            switch self {
            case .none: return "None"
            case .notch: return "Notch"
            case .island: return "Dynamic Island"
            case .punchHole: return "Punch-hole camera"
            case .homeButton: return "Home button"
            }
        }
    }

    /// Who the device says it is.
    enum Agent: String, Codable, CaseIterable {
        case iPhone, iPad, android, desktop

        var title: String {
            switch self {
            case .iPhone: return "Safari on iPhone"
            case .iPad: return "Safari on iPad"
            case .android: return "Chrome on Android"
            case .desktop: return "Moyur on this Mac"
            }
        }

        /// The user agent string. iPad Safari asks for desktop pages, as a
        /// real iPad does; the Mac's own is Moyur's.
        var string: String? {
            switch self {
            case .iPhone:
                return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"
            case .iPad:
                return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
            case .android:
                return "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36"
            case .desktop:
                return nil
            }
        }

        var touch: Bool { self != .desktop }
    }

    var id: String
    var name: String
    var family: Family
    /// The screen in portrait, in CSS pixels.
    var width: Double
    var height: Double
    /// Device pixels to a CSS pixel, which the page is told.
    var scale: Double
    /// The screen's corner, in CSS pixels.
    var corner: Double
    var camera: Camera
    var agent: Agent
    /// The bezel round the screen, in CSS pixels.
    var bezel: Double
    /// The body's colour, as #rrggbb.
    var colour: String

    var isPhone: Bool { [.iPhone, .pixel, .galaxy, .phone].contains(family) || (family == .custom && agent != .desktop && width < 600) }
    var isDisplay: Bool { family == .display || (family == .custom && agent == .desktop) }

    /// The bar along the top of a phone or tablet: time, signal, battery.
    /// The camera sits in it, so a page is never under it.
    var statusBar: Double {
        if isDisplay { return 0 }
        switch camera {
        case .island: return 54
        case .notch: return 47
        case .homeButton: return 20
        case .punchHole: return 32
        case .none: return isPhone ? 28 : 24
        }
    }

    /// The size of the page itself, in CSS pixels: the screen without the
    /// status bar.
    func page(landscape: Bool) -> CGSize {
        let screen = self.screen(landscape: landscape)
        return landscape && isPhone ? screen : CGSize(width: screen.width, height: screen.height - statusBar)
    }

    func screen(landscape: Bool) -> CGSize {
        landscape ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// Extra bezel above and below the screen, for a phone with a home button.
    var chin: Double { camera == .homeButton ? 70 : 0 }

    /// The whole body, in CSS pixels.
    func body(landscape: Bool) -> CGSize {
        let screen = self.screen(landscape: landscape)
        let across = bezel * 2, along = bezel * 2 + chin * 2
        return landscape ? CGSize(width: screen.width + along, height: screen.height + across)
            : CGSize(width: screen.width + across, height: screen.height + along)
    }

    var sizeText: String { "\(Int(width)) \u{00D7} \(Int(height))" }

    /// The least it is drawn at, so that its page still looks as it does on
    /// the device. WebKit draws no text smaller than about 9 points on the
    /// screen, so below half size a page's 16-pixel text comes out larger
    /// than the page laid out for, and runs into what is beside it: an iPad
    /// at a fifth showed its menu over its status bar. Half size for phones
    /// and tablets; a display wider than 1920 is never drawn narrower than
    /// 960 points, where its page is a desktop's and its text larger.
    func leastScale(landscape: Bool) -> Double {
        let across = screen(landscape: landscape).width
        guard isDisplay, across > 1920 else { return 0.5 }
        return max(0.2, 960 / across)
    }
}

extension DeviceSpec {
    private static func phone(_ id: String, _ name: String, _ family: Family, _ w: Double, _ h: Double, _ scale: Double,
                              corner: Double, camera: Camera, agent: Agent, bezel: Double = 11,
                              colour: String = "#1d1d1f") -> DeviceSpec {
        DeviceSpec(id: id, name: name, family: family, width: w, height: h, scale: scale, corner: corner,
                   camera: camera, agent: agent, bezel: bezel, colour: colour)
    }

    /// The devices Moyur comes with.
    static let presets: [DeviceSpec] = [
        phone("iphone-se", "iPhone SE", .iPhone, 375, 667, 2, corner: 0, camera: .homeButton, agent: .iPhone,
              bezel: 14, colour: "#202022"),
        phone("iphone-13-mini", "iPhone 13 mini", .iPhone, 375, 812, 3, corner: 44, camera: .notch, agent: .iPhone),
        phone("iphone-14", "iPhone 14", .iPhone, 390, 844, 3, corner: 47, camera: .notch, agent: .iPhone),
        phone("iphone-16", "iPhone 16", .iPhone, 393, 852, 3, corner: 55, camera: .island, agent: .iPhone),
        phone("iphone-17", "iPhone 17", .iPhone, 402, 874, 3, corner: 62, camera: .island, agent: .iPhone),
        phone("iphone-air", "iPhone Air", .iPhone, 420, 912, 3, corner: 62, camera: .island, agent: .iPhone,
              bezel: 9, colour: "#e9e6df"),
        phone("iphone-17-pro-max", "iPhone 17 Pro Max", .iPhone, 440, 956, 3, corner: 62, camera: .island,
              agent: .iPhone, colour: "#3b4a5a"),
        phone("ipad-mini", "iPad mini", .iPad, 744, 1133, 2, corner: 21, camera: .none, agent: .iPad, bezel: 24,
              colour: "#2c2c2e"),
        phone("ipad-air-11", "iPad Air 11\u{2033}", .iPad, 820, 1180, 2, corner: 18, camera: .none, agent: .iPad,
              bezel: 24, colour: "#2c2c2e"),
        phone("ipad-pro-13", "iPad Pro 13\u{2033}", .iPad, 1032, 1376, 2, corner: 30, camera: .none, agent: .iPad,
              bezel: 22, colour: "#1d1d1f"),
        phone("pixel-8", "Pixel 8", .pixel, 412, 915, 2.625, corner: 40, camera: .punchHole, agent: .android,
              bezel: 12, colour: "#2a2f2d"),
        phone("pixel-10", "Pixel 10", .pixel, 412, 923, 2.625, corner: 42, camera: .punchHole, agent: .android,
              bezel: 12, colour: "#33363d"),
        phone("pixel-10-pro", "Pixel 10 Pro", .pixel, 410, 914, 3.125, corner: 44, camera: .punchHole,
              agent: .android, bezel: 11, colour: "#d9d6cf"),
        phone("galaxy-s24", "Galaxy S24", .galaxy, 360, 780, 3, corner: 34, camera: .punchHole, agent: .android,
              bezel: 9, colour: "#26262b"),
        phone("galaxy-s25-ultra", "Galaxy S25 Ultra", .galaxy, 412, 891, 3.5, corner: 18, camera: .punchHole,
              agent: .android, bezel: 9, colour: "#3a3b3f"),
        phone("phone-375", "375 wide", .phone, 375, 812, 3, corner: 40, camera: .none, agent: .iPhone,
              colour: "#2b2b2e"),
        phone("phone-390", "390 wide", .phone, 390, 844, 3, corner: 40, camera: .none, agent: .iPhone,
              colour: "#2b2b2e"),
        phone("phone-412", "412 wide", .phone, 412, 915, 2.625, corner: 40, camera: .none, agent: .android,
              colour: "#2b2b2e"),
        display("display-1280", "Laptop 1280 \u{00D7} 800", 1280, 800),
        display("display-1440", "Laptop 1440 \u{00D7} 900", 1440, 900),
        display("display-1080p", "Full HD 1920 \u{00D7} 1080", 1920, 1080),
        display("display-1440p", "QHD 2560 \u{00D7} 1440", 2560, 1440),
        display("display-4k", "4K 3840 \u{00D7} 2160", 3840, 2160),
    ]

    private static func display(_ id: String, _ name: String, _ w: Double, _ h: Double) -> DeviceSpec {
        DeviceSpec(id: id, name: name, family: .display, width: w, height: h, scale: 1, corner: 4, camera: .none,
                   agent: .desktop, bezel: 14, colour: "#1c1c1e")
    }

    /// A new custom device to start from.
    static func blank() -> DeviceSpec {
        DeviceSpec(id: "custom-" + UUID().uuidString.prefix(8).lowercased(), name: "My device", family: .custom,
                   width: 390, height: 844, scale: 3, corner: 44, camera: .island, agent: .iPhone, bezel: 11,
                   colour: "#1d1d1f")
    }

    /// A device as typed in: sizes kept to what a window can hold.
    func cleaned() -> DeviceSpec {
        var copy = self
        copy.family = .custom
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "My device" : String(name.prefix(40))
        copy.width = min(7680, max(200, width.rounded()))
        copy.height = min(4320, max(200, height.rounded()))
        copy.scale = min(5, max(1, scale))
        copy.corner = min(min(copy.width, copy.height) / 2, max(0, corner))
        copy.bezel = min(80, max(0, bezel))
        if NSColor(deviceHex: colour) == nil { copy.colour = "#1d1d1f" }
        return copy
    }
}

/// How much of the device fits: shrunk to the screen, never grown.
enum DeviceFit {
    static func scale(body: CGSize, extra: CGSize, in visible: CGSize, zoom: Double? = nil) -> Double {
        if let zoom { return zoom }
        guard body.width > 0, body.height > 0 else { return 1 }
        let across = (visible.width - extra.width) / body.width
        let along = (visible.height - extra.height) / body.height
        return max(0.05, min(1, across, along))
    }
}

extension NSColor {
    /// #rrggbb, or nil.
    convenience init?(deviceHex hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((value >> 16) & 0xff) / 255, green: CGFloat((value >> 8) & 0xff) / 255,
                  blue: CGFloat(value & 0xff) / 255, alpha: 1)
    }

    var deviceHex: String {
        let rgb = usingColorSpace(.sRGB) ?? self
        return String(format: "#%02x%02x%02x", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255),
                      Int(rgb.blueComponent * 255))
    }
}

/// The custom devices, kept in devices.json beside the session.
@MainActor
final class CustomDevices: ObservableObject {
    static let shared = CustomDevices(file: Store.file("devices.json"))

    @Published private(set) var all: [DeviceSpec]
    private let file: URL

    init(file: URL) {
        self.file = file
        all = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([DeviceSpec].self, from: $0) } ?? []
    }

    func save(_ device: DeviceSpec) {
        let device = device.cleaned()
        if let at = all.firstIndex(where: { $0.id == device.id }) { all[at] = device } else { all.append(device) }
        keep()
    }

    func remove(_ id: String) {
        all.removeAll { $0.id == id }
        keep()
    }

    private func keep() {
        let list = all
        Disk.write(file) { try? JSONEncoder().encode(list) }
    }
}
