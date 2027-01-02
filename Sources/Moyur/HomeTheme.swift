import SwiftUI
import AppKit

/// What is behind a blank tab: the theme's own art (ThemeArt.swift), a
/// picture of your own, or nothing. The theme's art unless changed.
///
/// Before 1.1 the blank tab had walls of its own (ten scenes), stickers, a
/// colour or a gradient, chosen apart from the theme. They made way for the
/// art each theme brings: one choice, the theme, and the new tab follows.
enum HomeTheme: String, CaseIterable, Identifiable {
    case art, custom, off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .art: return "Theme's picture"
        case .custom: return "Your picture"
        case .off: return "Nothing"
        }
    }

    /// Where the choice is kept since 1.1.
    static let key = "home.background"

    /// The choice as kept, or, the first time, from what was kept before
    /// 1.1: a picture of your own stays; anything else is the theme's art.
    static func stored(_ store: UserDefaults) -> HomeTheme {
        if let kept = store.string(forKey: key).flatMap(HomeTheme.init) { return kept }
        return store.string(forKey: "home.theme") == "custom" ? .custom : .art
    }

    /// Where a chosen image is kept: a copy, so moving or deleting the
    /// original never leaves the home screen bare.
    static var folder: URL {
        Store.folder.appendingPathComponent("Theme", isDirectory: true)
    }

    /// Copies a picture into the theme folder and returns where it went.
    /// Nil when it can't be copied; the caller then keeps what it had.
    static func keep(_ source: URL) -> String? {
        let files = FileManager.default
        // The kept copy chosen again: removing the old one would delete it.
        if source.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path) { return source.path }
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appendingPathComponent("home." + (source.pathExtension.isEmpty ? "img" : source.pathExtension))
            // One picture at a time: the old one goes, so none pile up.
            for old in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where old.lastPathComponent.hasPrefix("home.") { try? files.removeItem(at: old) }
            try files.copyItem(at: source, to: target)
            return target.path
        } catch {
            return nil
        }
    }

    /// Drops the kept copy, if any.
    static func forget(_ path: String?) {
        guard let path, path.hasPrefix(folder.path) else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    /// Asks for a picture; nil when cancelled or not copied.
    @MainActor
    static func choose() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return keep(url)
    }
}

extension Color {
    /// "#RRGGBB"; anything else is a mid grey rather than a crash.
    init(hex: String) {
        let c = HomeBackground.channels(hex)
        self.init(red: c.0, green: c.1, blue: c.2)
    }

    var hex: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#888888" }
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
}

/// A small generator with a fixed seed, so a wall is the same wall on every
/// render: SystemRandomNumberGenerator would give a new one each time.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

/// Renders a theme's art once into an image and remembers it. Nothing here
/// runs on a timer or per frame: the image is made when the theme, its
/// colours, the size or the screen's scale is new, and shown as it is until
/// one of them changes.
@MainActor
enum HomeRender {
    private struct Key: Hashable {
        let theme: String, tones: ArtTones, width: Int, height: Int, scale: CGFloat, place: ThemeArt.Place
    }
    private static var made: [Key: NSImage] = [:]
    private static var order: [Key] = []
    /// The themes' small pictures: a few kilobytes each, all kept.
    private static var tiles: [Key: NSImage] = [:]

    static let tileSize = CGSize(width: 240, height: 137)
    private static var queue = 0

    /// A theme's small picture, if it has been drawn.
    static func tile(_ theme: String, _ tones: ArtTones, scale: CGFloat) -> NSImage? {
        tiles[Key(theme: theme, tones: tones, width: Int(tileSize.width), height: Int(tileSize.height), scale: scale, place: .tile)]
    }

    /// Waits its turn to draw: a frame apart, so the window keeps moving.
    static func turn() async {
        queue += 1
        try? await Task.sleep(for: .milliseconds(16 * queue))
        queue -= 1
    }

    static func image(_ theme: String, _ tones: ArtTones, size: CGSize, scale: CGFloat, place: ThemeArt.Place = .tab) -> NSImage? {
        guard size.width >= 1, size.height >= 1 else { return nil }
        let key = Key(theme: theme, tones: tones, width: Int(size.width), height: Int(size.height), scale: scale, place: place)
        if let image = made[key] ?? tiles[key] { return image }
        let canvas = Canvas { context, size in
            ThemeArt.paint(theme, context, size: size, tones: tones, place: place)
        }
        .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: canvas)
        renderer.scale = scale
        guard let cg = renderer.cgImage else { return nil }
        if place == .tile {
            let image = NSImage(cgImage: cg, size: size)
            tiles[key] = image
            return image
        }
        // A full-window image is tens of megabytes at Retina scale, so only a
        // handful are kept: the current one and the few a resize or a look
        // change steps through. Older sizes and themes go first.
        if made.count >= 4, let oldest = order.first { made[oldest] = nil; order.removeFirst() }
        order.append(key)
        let image = NSImage(cgImage: cg, size: size)
        made[key] = image
        return image
    }
}

/// The background itself: the theme's art, or the chosen picture.
struct HomeBackground: View {
    let theme: HomeTheme
    var image: String?
    var place: ThemeArt.Place = .tab
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    /// The size last drawn for: the picture is drawn to fit exactly once a
    /// window being dragged is let go, and the last one stretched to cover
    /// until then, so a drag doesn't draw it again at every step.
    @State private var settled: CGSize?

    /// Whether anything is drawn for this choice: art for a theme that has
    /// some, a picture that can be read.
    @MainActor static func shows(_ theme: HomeTheme, image: String?) -> Bool {
        switch theme {
        case .off: return false
        case .art: return ThemeArt.has(ThemeStore.shared.current.id)
        case .custom: return load(image) != nil
        }
    }

    var body: some View {
        GeometryReader { box in
            ZStack {
                Palette.ground
                if theme == .custom, let picture = HomeBackground.load(image) {
                    Image(nsImage: picture)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: box.size.width, height: box.size.height)
                        .clipped()
                } else if theme == .art, let made = art(settled ?? box.size) {
                    Image(nsImage: made)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: box.size.width, height: box.size.height, alignment: .bottomTrailing)
                        .clipped()
                }
            }
            .task(id: box.size) {
                if settled != nil { try? await Task.sleep(for: .milliseconds(120)) }
                if !Task.isCancelled { settled = box.size }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The art of the theme being worn, in the tones of this look.
    private func art(_ size: CGSize) -> NSImage? {
        let worn = ThemeStore.shared.current
        guard ThemeArt.has(worn.id), let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua) else { return nil }
        let dark = worn.light == nil || (scheme == .dark && worn.dark != nil)
        let tones = ArtTones(worn.tones(for: appearance), dark: dark)
        return HomeRender.image(worn.id, tones, size: size, scale: scale, place: place)
    }

    /// Whether the chosen picture can be read; a missing one is Off. Kept
    /// once decoded, since the body runs on every resize; keyed by the file's
    /// date too, because a new pick is copied to the same name.
    @MainActor private static var picture: (key: String, image: NSImage)?
    @MainActor static func load(_ path: String?) -> NSImage? {
        guard let path, !path.isEmpty,
              let date = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        else { return nil }
        let key = path + "@\(date.timeIntervalSince1970)"
        if let picture, picture.key == key { return picture.image }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        picture = (key, image)
        return image
    }

    // MARK: - numbers

    static func channels(_ hex: String) -> (Double, Double, Double) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let n = UInt32(digits, radix: 16) else { return (0.53, 0.53, 0.53) }
        return (Double((n >> 16) & 255) / 255, Double((n >> 8) & 255) / 255, Double(n & 255) / 255)
    }

    /// A fixed number from a name (FNV-1a), so a wall is the same on every render.
    static func seed(_ name: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for byte in name.utf8 { h = (h ^ UInt64(byte)) &* 0x100000001b3 }
        return h
    }
}
