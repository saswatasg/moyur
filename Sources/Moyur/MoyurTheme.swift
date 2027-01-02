import SwiftUI
import AppKit
import Observation

// Moyur's themes: one look for the whole browser. A theme gives four tones,
// the window's ground, the page-side surfaces, the ink and the accent, for a
// light window, a dark one, or both. Everything else Palette hands out (the
// muted ink, the hairlines, the washes under a live tab) is mixed from them,
// so every view that already reads Palette wears the theme without knowing
// themes exist.
//
// A theme with both looks follows Settings › Look (light, dark or the
// Mac's). A theme with one look sets the app to it, so pages that have a
// dark look of their own follow along.

struct MoyurTheme: Identifiable, Equatable {
    /// Every colour Palette hands out, for one look.
    struct Tones {
        let window, page, ink, accent: NSColor
        /// The peacock's eye: the dot in ChosenEye and the mark's pupil. A
        /// theme that names none uses its accent, so the four a theme maker
        /// chooses are still all a theme needs.
        let highlight: NSColor
        let muted, faint, hairline, wash, hover, resting: NSColor
        /// The address field on a new tab and the tiles under it: the page's
        /// own colour, or a step off it where the page is painted or dark.
        let field: NSColor

        /// From the four a theme chooses; the rest mixed from ink toward page.
        init(window: String, page: String, ink: String, accent: String, highlight: String? = nil, field: String? = nil,
             hairline: String? = nil, wash: String? = nil, hover: String? = nil) {
            let w = Hex.color(window), p = Hex.color(page), i = Hex.color(ink)
            self.window = w
            self.page = p
            self.ink = i
            self.accent = Hex.color(accent)
            self.highlight = highlight.map(Hex.color) ?? self.accent
            muted = Self.quiet(i, page: p, window: w)
            faint = Hex.mix(i, p, 0.80)
            self.hairline = hairline.map(Hex.color) ?? Hex.mix(i, p, 0.87)
            self.wash = wash.map(Hex.color) ?? Hex.mix(i, p, 0.925)
            self.hover = hover.map(Hex.color) ?? Hex.mix(i, p, 0.958)
            self.field = field.map(Hex.color) ?? p
            resting = Hex.mix(i, p, 0.78)
        }

        /// The quiet text: halfway from ink to page, or nearer the ink where
        /// halfway is too pale to read. 5 to 1 on the page and on the
        /// window's ground: WCAG's line for small text is 4.5, and a row's
        /// wash or a space's colour under it takes a little off.
        static func quiet(_ ink: NSColor, page: NSColor, window: NSColor) -> NSColor {
            var share: CGFloat = 0.50
            var tone = Hex.mix(ink, page, share)
            while share > 0.24, min(Hex.contrast(tone, page), Hex.contrast(tone, window)) < 5 {
                share -= 0.02
                tone = Hex.mix(ink, page, share)
            }
            return tone
        }
    }

    /// The same colours as SwiftUI wants them, one set per theme: a view that
    /// read a Palette colour before a switch is handed a different value
    /// after it, so it draws again.
    struct Swatch {
        let ground, frame, ink, muted, faint, hairline, wash, hover, accent, highlight, field: Color
    }

    let id: String
    let name: String
    let group: String
    let note: String
    let light: Tones?
    let dark: Tones?
    let swatch: Swatch
    /// The page's ground for AppKit's corners, one of its own for each theme:
    /// Palette.NS.ground is the same colour object whatever is on, so a view
    /// that compares colours never saw it change.
    let ground: NSColor

    init(_ id: String, _ name: String, group: String, note: String, light: Tones?, dark: Tones?) {
        precondition(light != nil || dark != nil, "a theme needs a look")
        self.id = id
        self.name = name
        self.group = group
        self.note = note
        self.light = light
        self.dark = dark
        ground = NSColor(name: nil) { MoyurTheme.tones(light: light, dark: dark, for: $0).page }
        func live(_ pick: @escaping (Tones) -> NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                pick(MoyurTheme.tones(light: light, dark: dark, for: appearance))
            })
        }
        swatch = Swatch(ground: live(\.page), frame: live(\.window), ink: live(\.ink), muted: live(\.muted),
                        faint: live(\.faint), hairline: live(\.hairline), wash: live(\.wash),
                        hover: live(\.hover), accent: live(\.accent), highlight: live(\.highlight), field: live(\.field))
    }

    static func == (a: MoyurTheme, b: MoyurTheme) -> Bool { a.id == b.id }

    /// The tones for a window of this appearance: its own look, or the only
    /// one the theme has.
    static func tones(light: Tones?, dark: Tones?, for appearance: NSAppearance) -> Tones {
        let dim = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return (dim ? dark ?? light : light ?? dark)!
    }

    func tones(for appearance: NSAppearance) -> Tones {
        MoyurTheme.tones(light: light, dark: dark, for: appearance)
    }

    /// What the app has to be for this theme, or nil to follow Settings ›
    /// Appearance.
    var forcedAppearance: NSAppearance? {
        if light == nil { return NSAppearance(named: .darkAqua) }
        if dark == nil { return NSAppearance(named: .aqua) }
        return nil
    }

    var looks: String {
        light != nil && dark != nil ? "Light and dark" : light != nil ? "Light" : "Dark"
    }
}

extension MoyurTheme {
    static let defaultID = "moyur"

    /// What Moyur comes with, in three parts: the arts, eight cities, and
    /// three with nothing on them at all. The ids of the plain three are
    /// from when they were called Paper, Ink and Pitch black, so whoever
    /// wore one of those still does.
    static let all: [MoyurTheme] = arts + places + plain

    private static let arts: [MoyurTheme] = [
        MoyurTheme("moyur", "Moyur Classic", group: art, note: "A peacock at rest",
                   light: Tones(window: "#dcebe4", page: "#f8fbf8", ink: "#0e2a27", accent: "#0b7a6e", highlight: "#b8862c"), dark: Tones(window: "#081713", page: "#0f231e", ink: "#e6f2ee", accent: "#45c9af", highlight: "#d4a84b", field: "#163029")),
        MoyurTheme("warli", "Warli", group: art, note: "A village on red earth",
                   light: nil, dark: Tones(window: "#5a2615", page: "#7c3a24", ink: "#f9efe0", accent: "#f4cf8e", field: "#6c2f1b")),
        MoyurTheme("pattachitra", "Pattachitra", group: art, note: "Odisha's cloth paintings, an elephant by the lotus pond",
                   light: nil, dark: Tones(window: "#10173a", page: "#1a2348", ink: "#fbf3e0", accent: "#f3b52f", field: "#26305a")),
        MoyurTheme("madhubani", "Madhubani", group: art, note: "Mithila's peacock, fish and sun, on handmade paper",
                   light: Tones(window: "#efdcb2", page: "#f8ecd2", ink: "#24190f", accent: "#b8321a", highlight: "#1f64ad", field: "#fdf6e6"), dark: nil),
        MoyurTheme("kalamkari", "Kalamkari", group: art, note: "A flowering tree, drawn with a pen on cotton",
                   light: Tones(window: "#e3cf9f", page: "#f3e6c6", ink: "#2a1a14", accent: "#9c2822", highlight: "#28485f", field: "#fbf3de"), dark: nil),
        MoyurTheme("shatranj", "Shatranj", group: art, note: "A chessboard that won't lie flat",
                   light: Tones(window: "#e9e9e7", page: "#fbfbf9", ink: "#101010", accent: "#101010", highlight: "#d8321f"), dark: Tones(window: "#050505", page: "#0e0e0f", ink: "#f2f1ee", accent: "#f2f1ee", highlight: "#e2432e", field: "#1b1b1c")),
        MoyurTheme("maya", "Maya", group: art, note: "Colour in slow ripples",
                   light: Tones(window: "#f6dfd3", page: "#fdf4ea", ink: "#33204d", accent: "#8a3f8f", highlight: "#d0567a", field: "#fffaf4"), dark: Tones(window: "#150b2b", page: "#1f1239", ink: "#fbeede", accent: "#f3a36b", highlight: "#f8c56c", field: "#2f2149")),
        MoyurTheme("hasya", "Hasya", group: art, note: "Kites and marigolds",
                   light: Tones(window: "#fbe2ab", page: "#fffaf0", ink: "#3a2410", accent: "#b83a0b"), dark: nil)
    ]

    private static let places: [MoyurTheme] = [
        MoyurTheme("kolkata", "Kolkata", group: cities, note: "Howrah Bridge and the Victoria Memorial, in autumn gold",
                   light: Tones(window: "#f6d79b", page: "#ffeec9", ink: "#3a2414", accent: "#a3521a", highlight: "#2f6f8f", field: "#fff8e8"), dark: nil),
        MoyurTheme("delhi", "Delhi", group: cities, note: "India Gate, the Qutub Minar and the Lotus Temple, at dusk",
                   light: nil, dark: Tones(window: "#23142f", page: "#3a2042", ink: "#ffeedd", accent: "#ffb979", highlight: "#f3b562", field: "#492e53")),
        MoyurTheme("mumbai", "Mumbai", group: cities, note: "The Gateway and the Sea Link, by night",
                   light: nil, dark: Tones(window: "#0f1029", page: "#1c1a45", ink: "#f3efff", accent: "#ffc873", highlight: "#ff8fa3", field: "#2b2955")),
        MoyurTheme("bengaluru", "Bengaluru", group: cities, note: "The Vidhana Soudha, when the trees flower",
                   light: Tones(window: "#e2d5f0", page: "#f3ebf9", ink: "#34264a", accent: "#7a3f98", highlight: "#d64d8a", field: "#fcf9fe"), dark: nil),
        MoyurTheme("chennai", "Chennai", group: cities, note: "Sunrise on the Marina, a gopuram and the lighthouse",
                   light: Tones(window: "#cfe8e3", page: "#ebf5ee", ink: "#1d3a3c", accent: "#b83d2e", highlight: "#2f9aa0", field: "#f9fdf9"), dark: nil),
        MoyurTheme("hyderabad", "Hyderabad", group: cities, note: "The Charminar, under a new moon",
                   light: nil, dark: Tones(window: "#062220", page: "#0b302c", ink: "#fdf3da", accent: "#f0c665", highlight: "#8fe0c0", field: "#1c403b")),
        MoyurTheme("ahmedabad", "Ahmedabad", group: cities, note: "Kites over the Sabarmati",
                   light: Tones(window: "#c4e0ef", page: "#e4f2f6", ink: "#2f2a26", accent: "#b5432f", highlight: "#2b6fb3", field: "#f7fbfc"), dark: nil),
        MoyurTheme("pune", "Pune", group: cities, note: "Shaniwar Wada in the rains",
                   light: Tones(window: "#cbdcd4", page: "#e4ede6", ink: "#20352f", accent: "#2f6f52", highlight: "#c4561f", field: "#f6faf6"), dark: nil)
    ]

    private static let plain: [MoyurTheme] = [
        MoyurTheme("paper", "Light", group: bare, note: "White, nothing extra",
                   light: Tones(window: "#efefee", page: "#ffffff", ink: "#161616", accent: "#161616"), dark: nil),
        MoyurTheme("ink", "Dark", group: bare, note: "Slate, easy on the eyes",
                   light: nil, dark: Tones(window: "#13161a", page: "#1c2026", ink: "#e3e7ec", accent: "#a9bdd1", field: "#242931")),
        // Black: the window, the page and the panels are #000 exactly, so a
        // line round the open page is what tells them apart.
        MoyurTheme("pitchblack", "Black", group: bare, note: "True black, edge to edge",
                   light: nil, dark: Tones(window: "#000000", page: "#000000", ink: "#e2e2e2", accent: "#ffffff", field: "#0d0d0d",
                                           hairline: "#333333", wash: "#1a1a1a", hover: "#111111"))
    ]

    /// A theme Moyur no longer has, and the one nearest to it:
    /// whoever wore it wears that instead.
    static let retired: [String: String] = [
        "shanta": "moyur", "neem": "moyur", "monsoon": "moyur",
        "holi": "hasya", "shringara": "hasya", "chai": "hasya",
        "kolam": "warli",
        "karuna": "paper",
        "veera": "ink", "adbhuta": "ink", "ajrakh": "ink", "midnight": "ink", "neon": "pitchblack",
        // The greys that followed the Mac: whichever of the two is on now.
        "plain": dimNow ? "ink" : "paper"
    ]

    /// Dark now, by Settings › Light or dark, or by the Mac where that
    /// follows it. Asked of the settings alone: there is no window yet.
    private static var dimNow: Bool {
        (Look(rawValue: Store.settings.string(forKey: "look") ?? "") ?? .system).dim
    }

    static let art = "Art", cities = "Cities", bare = "Plain"
    static let groups = [art, cities, bare]

    static func of(_ group: String) -> [MoyurTheme] { all.filter { $0.group == group } }
    /// Where the themes someone made go, before every other group.
    static let yours = "Yours"

    /// The theme by its id, or the one a retired theme gave way to.
    static func named(_ id: String) -> MoyurTheme? {
        let id = retired[id] ?? id
        return all.first { $0.id == id }
    }
}

/// A theme someone made: four colours for each of its looks, kept in the
/// settings file and shared as a small .moyurtheme file (JSON).
struct ThemeRecipe: Codable, Equatable, Identifiable {
    struct Four: Codable, Equatable {
        var window, page, ink, accent: String
        var tones: MoyurTheme.Tones { .init(window: window, page: page, ink: ink, accent: accent) }
        var valid: Bool { [window, page, ink, accent].allSatisfy(Hex.valid) }
    }

    var id: String
    var name: String
    var light: Four?
    var dark: Four?

    static let maxName = 40

    var shownName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : String(trimmed.prefix(Self.maxName))
    }

    /// Something to wear: at least one look, and every colour a real one.
    var valid: Bool { (light != nil || dark != nil) && (light?.valid ?? true) && (dark?.valid ?? true) }

    var theme: MoyurTheme {
        MoyurTheme(id, shownName, group: MoyurTheme.yours,
                  note: light != nil && dark != nil ? "Light and dark" : light != nil ? "Light" : "Dark",
                  light: light?.tones, dark: dark?.tones)
    }

    static func newID() -> String { "mine-" + UUID().uuidString.prefix(8).lowercased() }

    // MARK: Sharing

    /// What goes in a .moyurtheme file: no id, which each Mac gives its own.
    private struct File: Codable {
        var moyurTheme = 1
        var name: String
        var light: Four?
        var dark: Four?
    }

    func file() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(File(name: shownName, light: light, dark: dark))
    }

    /// A theme from a .moyurtheme file or text, given an id of its own here;
    /// nil for anything that isn't one, or whose colours aren't colours.
    static func from(_ data: Data) -> ThemeRecipe? {
        guard data.count < 64_000, let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        let recipe = ThemeRecipe(id: newID(), name: String(file.name.prefix(maxName)), light: file.light, dark: file.dark)
        return recipe.valid ? recipe : nil
    }
}

/// Which theme is on, for SwiftUI (`current`, observed: a view that read a
/// Palette colour draws again when it changes) and for AppKit's colours,
/// which are asked at drawing time from wherever (`live`, under a lock).
/// Also the themes someone made (`custom`) while Moyur still had a maker for
/// them: kept, and still worn by whoever likes theirs.
@Observable
final class ThemeStore: @unchecked Sendable {
    static let shared = ThemeStore()
    static let key = "moyur.theme"
    static let customKey = "moyur.themes.custom"

    /// What the window wears.
    private(set) var current: MoyurTheme
    /// The theme chosen, by its id.
    private(set) var chosenID: String
    /// The themes someone made, newest last, and as themes to wear.
    private(set) var custom: [ThemeRecipe]
    private(set) var customThemes: [MoyurTheme]

    @ObservationIgnored private let lock = NSLock()
    @ObservationIgnored private var held: MoyurTheme

    var live: MoyurTheme {
        lock.lock()
        defer { lock.unlock() }
        return held
    }

    /// Every theme there is: yours first, then Moyur's own.
    var themes: [MoyurTheme] { customThemes + MoyurTheme.all }
    var groups: [String] { (custom.isEmpty ? [] : [MoyurTheme.yours]) + MoyurTheme.groups }

    func theme(_ id: String) -> MoyurTheme? { customThemes.first { $0.id == id } ?? MoyurTheme.named(id) }
    func recipe(_ id: String) -> ThemeRecipe? { custom.first { $0.id == id } }

    private init() {
        let kept = Store.settings.data(forKey: Self.customKey)
            .flatMap { try? JSONDecoder().decode([ThemeRecipe].self, from: $0) }?
            .filter(\.valid) ?? []
        custom = kept
        customThemes = kept.map(\.theme)
        let wanted = Store.settings.string(forKey: Self.key) ?? MoyurTheme.defaultID
        let theme = kept.first { $0.id == wanted }?.theme ?? MoyurTheme.named(wanted) ?? MoyurTheme.named(MoyurTheme.defaultID)!
        // One of the retired ones: the nearest is written down, so the
        // choice syncs and backs up as what is worn.
        if MoyurTheme.retired[wanted] != nil { Store.settings.set(theme.id, forKey: Self.key) }
        current = theme
        held = theme
        chosenID = theme.id
    }

    @MainActor
    func select(_ id: String) {
        guard let theme = theme(id) else { return }
        chosenID = theme.id
        Store.settings.set(theme.id, forKey: Self.key)
        wear(theme)
    }

    /// A theme kept, new or changed. Worn at once if it is the chosen one.
    @MainActor
    func save(_ recipe: ThemeRecipe) {
        guard recipe.valid else { return }
        if let at = custom.firstIndex(where: { $0.id == recipe.id }) { custom[at] = recipe } else { custom.append(recipe) }
        keep()
    }

    @MainActor
    func delete(_ id: String) {
        custom.removeAll { $0.id == id }
        keep()
        if chosenID == id { select(MoyurTheme.defaultID) }
    }

    /// The themes made on another Mac (Sync with iCloud), in place of
    /// these. The chosen one, gone there, gives way to Moyur's own.
    @MainActor
    func adopt(_ recipes: [ThemeRecipe]) {
        let valid = recipes.filter(\.valid)
        guard valid != custom else { return }
        custom = valid
        keep()
        if theme(chosenID) == nil { select(MoyurTheme.defaultID) } else if let chosen = theme(chosenID), chosen != current { wear(chosen) }
    }

    @MainActor
    private func keep() {
        customThemes = custom.map(\.theme)
        if let data = try? JSONEncoder().encode(custom) { Store.settings.set(data, forKey: Self.customKey) }
    }

    @MainActor
    private func wear(_ theme: MoyurTheme) {
        lock.lock()
        held = theme
        lock.unlock()
        current = theme
        Look.chosen.apply()
        // AppKit's own corners ask for their colours when they draw: draw
        // them again, now that the answer has changed.
        DispatchQueue.main.async {
            for window in NSApp.windows { ThemeStore.redraw(window.contentView) }
        }
    }

    @MainActor
    private static func redraw(_ view: NSView?) {
        guard let view else { return }
        view.needsDisplay = true
        view.subviews.forEach { redraw($0) }
    }
}

enum Hex {
    static func color(_ hex: String) -> NSColor {
        var v: UInt64 = 0
        Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&v)
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                       blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }

    /// "#1a2b3c" for a colour, in sRGB.
    static func string(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? NSColor.black
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }

    /// Six hex digits, with or without the #.
    static func valid(_ hex: String) -> Bool {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        return digits.count == 6 && digits.allSatisfy(\.isHexDigit)
    }

    /// WCAG's relative luminance.
    static func luminance(_ color: NSColor) -> CGFloat {
        let c = color.usingColorSpace(.sRGB) ?? NSColor.black
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
    }

    /// WCAG's contrast ratio, 1 to 21.
    static func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// `a` moved `t` of the way toward `b`.
    static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        let x = a.usingColorSpace(.sRGB) ?? a, y = b.usingColorSpace(.sRGB) ?? b
        return NSColor(srgbRed: x.redComponent + (y.redComponent - x.redComponent) * t,
                       green: x.greenComponent + (y.greenComponent - x.greenComponent) * t,
                       blue: x.blueComponent + (y.blueComponent - x.blueComponent) * t, alpha: 1)
    }
}
