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

        /// From the four a theme chooses; the rest mixed from ink toward page.
        init(window: String, page: String, ink: String, accent: String, highlight: String? = nil) {
            let w = Hex.color(window), p = Hex.color(page), i = Hex.color(ink)
            self.window = w
            self.page = p
            self.ink = i
            self.accent = Hex.color(accent)
            self.highlight = highlight.map(Hex.color) ?? self.accent
            muted = Self.quiet(i, page: p, window: w)
            faint = Hex.mix(i, p, 0.80)
            hairline = Hex.mix(i, p, 0.90)
            wash = Hex.mix(i, p, 0.925)
            hover = Hex.mix(i, p, 0.958)
            resting = Hex.mix(i, p, 0.78)
        }

        /// The quiet text: halfway from ink to page, or nearer the ink where
        /// halfway is too pale to read. 4.5 to 1 on the page and on the
        /// window's ground, WCAG's line for small text, as far as the ink
        /// itself allows.
        static func quiet(_ ink: NSColor, page: NSColor, window: NSColor) -> NSColor {
            var share: CGFloat = 0.50
            var tone = Hex.mix(ink, page, share)
            while share > 0.24, min(Hex.contrast(tone, page), Hex.contrast(tone, window)) < 4.5 {
                share -= 0.02
                tone = Hex.mix(ink, page, share)
            }
            return tone
        }

        /// Every one given: Plain's, which are the first greys exactly.
        init(greys window: CGFloat, page: CGFloat, ink: CGFloat, muted: CGFloat, faint: CGFloat,
             hairline: CGFloat, wash: CGFloat, hover: CGFloat, resting: CGFloat) {
            func g(_ v: CGFloat) -> NSColor { NSColor(white: v, alpha: 1) }
            self.window = g(window)
            self.page = g(page)
            self.ink = g(ink)
            self.accent = .controlAccentColor
            self.highlight = .controlAccentColor
            self.muted = g(muted)
            self.faint = g(faint)
            self.hairline = g(hairline)
            self.wash = g(wash)
            self.hover = g(hover)
            self.resting = g(resting)
        }
    }

    /// The same colours as SwiftUI wants them, one set per theme: a view that
    /// read a Palette colour before a switch is handed a different value
    /// after it, so it draws again.
    struct Swatch {
        let ground, frame, ink, muted, faint, hairline, wash, hover, accent, highlight: Color
    }

    let id: String
    let name: String
    let group: String
    let note: String
    let light: Tones?
    let dark: Tones?
    let swatch: Swatch

    init(_ id: String, _ name: String, group: String, note: String, light: Tones?, dark: Tones?) {
        precondition(light != nil || dark != nil, "a theme needs a look")
        self.id = id
        self.name = name
        self.group = group
        self.note = note
        self.light = light
        self.dark = dark
        func live(_ pick: @escaping (Tones) -> NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                pick(MoyurTheme.tones(light: light, dark: dark, for: appearance))
            })
        }
        swatch = Swatch(ground: live(\.page), frame: live(\.window), ink: live(\.ink), muted: live(\.muted),
                        faint: live(\.faint), hairline: live(\.hairline), wash: live(\.wash),
                        hover: live(\.hover), accent: live(\.accent), highlight: live(\.highlight))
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

    /// The first greys: the one theme that changes nothing. Its quiet text in
    /// light was 0.55, 3.4 to 1 on white, until it was made readable.
    static let plain = MoyurTheme("plain", "Plain", group: "Plain", note: "Greys that follow the Mac",
        light: Tones(greys: 0.955, page: 1.0, ink: 0.09, muted: 0.44, faint: 0.83, hairline: 0.91,
                     wash: 0.937, hover: 0.965, resting: 0.80),
        dark: Tones(greys: 0.075, page: 0.11, ink: 0.93, muted: 0.58, faint: 0.32, hairline: 0.20,
                    wash: 0.175, hover: 0.15, resting: 0.30))

    static let all: [MoyurTheme] = [
        // Moyur's own: the mor pankh, the peacock feather of its mark, its
        // teal-green vane and its gold eye, light and dark. The id stays
        // "moyur", so whoever chose Moyur's own theme before keeps it.
        MoyurTheme("moyur", "Mor pankh", group: "Moyur", note: "Feather teal, a gold eye",
                    light: Tones(window: "#e6f0ec", page: "#fafcfa", ink: "#0e2a27", accent: "#0b7a6e", highlight: "#b8862c"),
                    dark: Tones(window: "#0a1a18", page: "#10241f", ink: "#e2f0ec", accent: "#3cc2a8", highlight: "#d4a84b")),
        // Navarasa: the moods of Indian art. Shanta, peace, is the ninth, and Moyur's own.
        MoyurTheme("shanta", "Shanta", group: "Navarasa", note: "Peace",
                    light: Tones(window: "#eef1ec", page: "#f9fbf7", ink: "#1c2420", accent: "#3f7a68"),
                    dark: Tones(window: "#111613", page: "#19201c", ink: "#e3ebe6", accent: "#6cc0a6")),
        MoyurTheme("shringara", "Shringara", group: "Navarasa", note: "Beauty",
                    light: Tones(window: "#f5e7eb", page: "#fdf6f7", ink: "#3a1c29", accent: "#b8436a"), dark: nil),
        MoyurTheme("hasya", "Hasya", group: "Navarasa", note: "Joy",
                    light: Tones(window: "#f8edd2", page: "#fffaec", ink: "#2c230e", accent: "#c97d07"), dark: nil),
        MoyurTheme("karuna", "Karuna", group: "Navarasa", note: "Compassion",
                    light: Tones(window: "#eaecf8", page: "#f8f9ff", ink: "#1d2240", accent: "#5a63c2"),
                    dark: Tones(window: "#11132a", page: "#191c38", ink: "#e6e8fa", accent: "#9aa1f0")),
        MoyurTheme("veera", "Veera", group: "Navarasa", note: "Courage",
                    light: nil, dark: Tones(window: "#141619", page: "#1d2025", ink: "#f1ede6", accent: "#ff8a2a")),
        MoyurTheme("adbhuta", "Adbhuta", group: "Navarasa", note: "Wonder",
                    light: nil, dark: Tones(window: "#0e1130", page: "#161a44", ink: "#ebeaff", accent: "#34d0c0")),
        // Indian craft.
        MoyurTheme("kolam", "Kolam", group: "Craft", note: "Rice-flour lines",
                    light: nil, dark: Tones(window: "#2f2420", page: "#3a2d28", ink: "#f3ebe1", accent: "#f2c46d")),
        MoyurTheme("warli", "Warli", group: "Craft", note: "Village painting",
                    light: nil, dark: Tones(window: "#5e3623", page: "#6e432d", ink: "#f6ecdd", accent: "#f6d9a8")),
        MoyurTheme("ajrakh", "Ajrakh", group: "Craft", note: "Indigo block print",
                    light: nil, dark: Tones(window: "#16233f", page: "#1e2d4f", ink: "#eef1f8", accent: "#e0604e")),
        // Seasons.
        MoyurTheme("monsoon", "Monsoon", group: "Seasons", note: "Rain on glass",
                    light: Tones(window: "#dbe4ea", page: "#f0f5f7", ink: "#16232b", accent: "#2c6e8e"),
                    dark: Tones(window: "#0f171c", page: "#172129", ink: "#e2ebf0", accent: "#6fb3d4")),
        MoyurTheme("chai", "Chai", group: "Seasons", note: "Evening cup",
                    light: Tones(window: "#eadfcf", page: "#f7efe5", ink: "#2c1e13", accent: "#8a5527"),
                    dark: Tones(window: "#1c1510", page: "#261d16", ink: "#f0e6da", accent: "#d39a62")),
        MoyurTheme("neem", "Neem", group: "Seasons", note: "Fresh leaves",
                    light: Tones(window: "#e4eee0", page: "#f5faf2", ink: "#17261a", accent: "#3b7a36"), dark: nil),
        MoyurTheme("holi", "Holi", group: "Seasons", note: "Colour everywhere",
                    light: Tones(window: "#fbe1ee", page: "#fff8fb", ink: "#2b1530", accent: "#d92f84"), dark: nil),
        // Plain.
        plain,
        MoyurTheme("paper", "Paper", group: "Plain", note: "Nothing extra",
                    light: Tones(window: "#f4f4f4", page: "#ffffff", ink: "#111111", accent: "#111111"), dark: nil),
        MoyurTheme("ink", "Ink", group: "Plain", note: "Nothing extra, dark",
                    light: nil, dark: Tones(window: "#0b0b0c", page: "#141416", ink: "#e8e8e8", accent: "#e8e8e8")),
        // Pure black: the window, the column, the new tab, Settings and the
        // panels are #000 exactly, the words and everything chosen white.
        // What sits on the accent is drawn in the ground's colour (a badge,
        // a filled button), so it reads black on white.
        MoyurTheme("pitchblack", "Pitch black", group: "Plain", note: "Pure black and white",
                    light: nil, dark: Tones(window: "#000000", page: "#000000", ink: "#ffffff", accent: "#ffffff", highlight: "#ffffff")),
        MoyurTheme("midnight", "Midnight", group: "Plain", note: "Deep blue",
                    light: nil, dark: Tones(window: "#0d1626", page: "#152139", ink: "#e4ebf6", accent: "#6aa6ff")),
        // Loud.
        MoyurTheme("neon", "Neon", group: "Loud", note: "For a busy desk",
                    light: nil, dark: Tones(window: "#09090f", page: "#12121c", ink: "#f2f0ff", accent: "#ff2bd6"))
    ]

    static let groups = ["Moyur", "Navarasa", "Craft", "Seasons", "Plain", "Loud"]
    /// Where the themes someone made go, before every other group.
    static let yours = "Yours"

    static func named(_ id: String) -> MoyurTheme? { all.first { $0.id == id } }

    /// This theme's four colours for each look, as a recipe to start a new
    /// theme from.
    func recipe(id: String, name: String) -> ThemeRecipe {
        func four(_ tones: Tones?) -> ThemeRecipe.Four? {
            tones.map { .init(window: Hex.string($0.window), page: Hex.string($0.page),
                              ink: Hex.string($0.ink), accent: Hex.string($0.accent)) }
        }
        return ThemeRecipe(id: id, name: name, light: four(light), dark: four(dark))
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
/// Also the themes someone made (`custom`), and a theme being made, worn by
/// the whole window while it is (`preview`).
@Observable
final class ThemeStore: @unchecked Sendable {
    static let shared = ThemeStore()
    static let key = "moyur.theme"
    static let customKey = "moyur.themes.custom"

    /// What the window wears: the chosen theme, or one being made.
    private(set) var current: MoyurTheme
    /// The theme chosen, whatever is being tried on.
    private(set) var chosenID: String
    /// The themes someone made, newest last, and as themes to wear.
    private(set) var custom: [ThemeRecipe]
    private(set) var customThemes: [MoyurTheme]
    /// Asked for from a menu: Settings opens the theme maker on a new one.
    var wantsNew = false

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

    /// A theme being made, worn by every window until it is saved or let
    /// go; nil puts the chosen one back.
    @MainActor
    func preview(_ recipe: ThemeRecipe?) {
        if let recipe, recipe.valid {
            wear(recipe.theme)
        } else if let chosen = theme(chosenID) {
            wear(chosen)
        }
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
        if chosenID == id { select(MoyurTheme.defaultID) } else { preview(nil) }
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
