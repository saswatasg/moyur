import SwiftUI
import AppKit

// The page *is* the ground, and everything the browser draws has to get out
// of its way.
//
// Every colour is a pair — one for a light window, one for a dark — and
// resolves itself against whatever appearance the window has. The window
// takes its appearance from the app, and the app from Settings › Look:
// light, dark, or whatever the Mac is doing. Nothing else in the code knows
// which it is.
enum Palette {
    // Moyur: every one comes from the theme that is on (MoyurTheme.swift).
    // Read in a view's body, ThemeStore is observed, so the view draws again
    // when the theme changes. Plain is the greys these always were.
    static var ground: Color { ThemeStore.shared.current.swatch.ground }
    static var ink: Color { ThemeStore.shared.current.swatch.ink }
    static var muted: Color { ThemeStore.shared.current.swatch.muted }
    static var faint: Color { ThemeStore.shared.current.swatch.faint }
    static var hairline: Color { ThemeStore.shared.current.swatch.hairline }
    static var wash: Color { ThemeStore.shared.current.swatch.wash }       // the live tab
    static var hover: Color { ThemeStore.shared.current.swatch.hover }     // the one under the pointer
    /// The theme's accent: the active Dock button, a running timer.
    static var accent: Color { ThemeStore.shared.current.swatch.accent }
    /// The peacock's eye: gold in Moyur's own theme, the accent in a theme
    /// that names none.
    static var highlight: Color { ThemeStore.shared.current.swatch.highlight }
    /// The address field on a new tab, the tiles under it, and what is chosen
    /// on the page's own ground.
    static var field: Color { ThemeStore.shared.current.swatch.field }
    /// Around the page's card, with the tabs down the side: the column, the
    /// bookmarks bar and the gaps share it, a touch off the page's white, so
    /// the card reads as one (see CardEdge).
    static var frame: Color { ThemeStore.shared.current.swatch.frame }
    /// The only two that aren't grey: a connection nobody can read on the
    /// way, and one anybody can (see SiteCard.swift).
    static let safe = Color(nsColor: NS.safe)           // green-700 · green-400
    static let unsafe = Color(nsColor: NS.unsafe)       // amber-700 · amber-400

    /// The same colours for the AppKit corners of the app — a text field's
    /// ink, a window's background — which want an NSColor and keep it.
    enum NS {
        // Asked for at drawing time, so each answers with the theme that is
        // on then (see ThemeStore.live).
        static let ground = themed(\.page)
        static let ink = themed(\.ink)
        static let muted = themed(\.muted)
        static let faint = themed(\.faint)
        static let hairline = themed(\.hairline)
        static let wash = themed(\.wash)
        static let hover = themed(\.hover)
        static let frame = themed(\.window)
        /// The resting traffic lights, drawn by hand when the app is behind.
        static let resting = themed(\.resting)

        private static func themed(_ pick: @escaping (MoyurTheme.Tones) -> NSColor) -> NSColor {
            NSColor(name: nil) { appearance in
                pick(ThemeStore.shared.live.tones(for: appearance))
            }
        }
        static let safe = tint(light: (0.08, 0.50, 0.24), dark: (0.29, 0.87, 0.50))
        static let unsafe = tint(light: (0.71, 0.33, 0.04), dark: (0.98, 0.75, 0.14))

        private static func tint(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> NSColor {
            NSColor(name: nil) { appearance in
                let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
            }
        }

        private static func pair(_ light: CGFloat, _ dark: CGFloat) -> NSColor {
            NSColor(name: nil) { appearance in
                let dim = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return NSColor(white: dim ? dark : light, alpha: 1)
            }
        }
    }
}

/// The greys of the column's rows, pins and buttons, for the ground they lie
/// on: the white's (the strip, a panel, the column with the page edge to
/// edge) or the window's beside the page's card, set by the column for
/// what is in it (see SideBar.onFrame). Read through the environment, so a
/// row, a pin or a door is the same view on either ground.
struct Greys {
    let wash: Color
    let hover: Color
    let tile: Color
    let pinLive: Color
    /// The live and hovered greys for a row lying on a tile (a Split View
    /// tab's panes), so the two together land where the plain ones do.
    let washOnTile: Color
    let hoverOnTile: Color
    /// The quiet ink of a tab's title that isn't live, the same way: on
    /// the plain ground Palette.muted exactly, on a space's Rich or Vivid
    /// colour as far from it as Palette.muted is from the plain ground,
    /// where the opaque grey lost a third of its contrast.
    let muted: Color
    /// The faintest ink, New tab's, the same way: on Vivid the opaque grey
    /// all but vanished into the colour.
    let faint: Color

    // Black in a light window, white in a dark one, at the strength that
    // lands on the same grey as Palette's over the ground they lie on (the
    // white, or the frame beside the card). On that ground nothing changes;
    // on a space's colour or gradient they take its tint, where an opaque
    // grey sat on it as a grey patch (18 Nov 2026).
    static let white = Greys(wash: shade(0.063, 0.073), hover: shade(0.035, 0.045),
                             tile: shade(0.063, 0.073).opacity(0.55), pinLive: shade(0.10, 0.112),
                             washOnTile: shade(0.0294, 0.0342), hoverOnTile: shade(0.004, 0.005),
                             muted: shade(0.60, 0.58), faint: shade(0.17, 0.236))
    static let frame = Greys(wash: shade(0.0628, 0.0865), hover: shade(0.0419, 0.0595),
                             tile: shade(0.0314, 0.0432), pinLive: shade(0.0995, 0.1243),
                             washOnTile: shade(0.0324, 0.0452), hoverOnTile: shade(0.0108, 0.0169),
                             muted: shade(0.62, 0.60), faint: shade(0.1309, 0.2649))

    private static func shade(_ light: CGFloat, _ dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(white: 1, alpha: dark) : NSColor(white: 0, alpha: light)
        })
    }
}

private struct GreysKey: EnvironmentKey {
    static let defaultValue = Greys.white
}

extension EnvironmentValues {
    var greys: Greys {
        get { self[GreysKey.self] }
        set { self[GreysKey.self] = newValue }
    }
}

/// Light, dark, or the Mac's own — the one choice that colours everything.
enum Look: String, CaseIterable, Identifiable {
    case light, dark, system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .system: return "System"
        }
    }

    /// What the app is told to be. Nothing, for "system": the app then
    /// follows the Mac, and changes with it.
    var appearance: NSAppearance? {
        switch self {
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        case .system: return nil
        }
    }

    /// Set on the app rather than on the window, so every panel, alert and
    /// sheet — and every page, which follows the window it is in — agrees.
    ///
    /// Never from inside whatever is happening when it is asked for: the
    /// switch in Settings changes it from within an animation, over a panel
    /// in transition, and re-skinning every window in the middle of that is
    /// how a window ends up with a layer that takes clicks and shows
    /// nothing. The next turn of the run loop is soon enough.
    /// The one Settings › Look asked for last, for a theme that
    /// follows it (see ThemeStore.select).
    nonisolated(unsafe) static var chosen: Look = .system

    /// Whether this is dark now, whatever theme is on.
    var dim: Bool {
        switch self {
        case .light: return false
        case .dark: return true
        case .system: return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        }
    }

    func apply() {
        Look.chosen = self
        // A theme with only one look sets the app to it; otherwise Settings
        // › Appearance decides, as it always did.
        let wanted = ThemeStore.shared.live.forcedAppearance ?? appearance
        DispatchQueue.main.async {
            guard NSApp.appearance !== wanted, NSApp.appearance?.name != wanted?.name else { return }
            NSApp.appearance = wanted
        }
    }
}

/// The roundings there are, each with Apple's curve. One thing inside another
/// is round the same centre: the outer one, less the gap between them.
enum Round {
    /// A mark, a key, a small picture.
    static let mark: CGFloat = 4
    /// Something small inside a button or a row.
    static let chip: CGFloat = 6
    /// Buttons, rows, fields.
    static let button: CGFloat = 9
    /// A group of rows, a card inside a card.
    static let box: CGFloat = 12
    /// The page, menus and small cards.
    static let card: CGFloat = 14
    /// Panels and questions over the page.
    static let panel: CGFloat = 18
}

/// How far something is lifted off what is under it: three heights, no more.
enum Depth {
    /// On the page: a pill, a thumb.
    case page
    /// Menus and cards over the page.
    case menu
    /// A small card in a window of its own, whose margin is all the room
    /// its shadow has: it fades out within 18 points.
    case card
    /// Windows and panels in front of everything.
    case window

    private static func shade(_ light: CGFloat, _ dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { look in
            .black.withAlphaComponent(look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }
    static let onPage = shade(0.12, 0.30), onMenu = shade(0.14, 0.36), onWindow = shade(0.20, 0.50)

    var colour: Color { switch self { case .page, .card: Depth.onPage; case .menu: Depth.onMenu; case .window: Depth.onWindow } }
    var radius: CGFloat { switch self { case .page: 4; case .menu: 20; case .card: 9; case .window: 36 } }
    var drop: CGFloat { switch self { case .page: 1; case .menu: 6; case .card: 3; case .window: 12 } }
}

extension View {
    /// Lifted that far, or, when `on` is false, lying flat.
    func depth(_ depth: Depth, on: Bool = true) -> some View {
        shadow(color: on ? depth.colour : .clear, radius: depth.radius, y: depth.drop)
    }
}

enum Metrics {
    /// The tab strip. The window's title bar is grown to match it so the
    /// traffic lights come down with the tabs — otherwise giving the row room
    /// to breathe just leaves it sitting below three buttons it used to line
    /// up with. The column keeps the full band, as its first row shares it.
    @MainActor static var strip: CGFloat {
        Shared.prefs.sidebar ? 52 : 46
    }
    /// The middle of what stands in the strip: the tabs, the buttons and the
    /// window's own three. A tab grows out of the page under it, so with the
    /// tabs across the top that is the middle of the tab, not of the strip.
    @MainActor static var stripMid: CGFloat { Shared.prefs.sidebar ? strip / 2 : (JoinedTab.top + strip) / 2 }
    /// How far under the strip's own middle that is.
    @MainActor static var stripDrop: CGFloat { stripMid - strip / 2 }
    /// A tool's button, a square, and the air between two of them.
    static let door: CGFloat = 28
    static let doorGap: CGFloat = 4
    /// The symbol in it.
    static let doorGlyph: CGFloat = 13
    /// The page is a card: this far from the window's edges (and from the
    /// column, folded away), and its corners this round, so they share a
    /// middle with the window's own, a gap further out.
    static let cardGap: CGFloat = 8
    static let cardRadius: CGFloat = 14
    /// Where the first tab starts. The traffic lights run from 19 to 79 —
    /// measured, not guessed — so this leaves them the same air on their right
    /// that the window gives them on their left.
    static let lights: CGFloat = 96
    /// Back, forward and reload, at the far end of the row beside the
    /// bookmarks: three doors and the air before the next one.
    static let helm: CGFloat = 3 * door + 2 * doorGap + 8
    /// The same three doors again, in the sidebar, where they sit right of
    /// the lights instead. The column already has 10 of horizontal padding
    /// of its own before this even starts. 72 put the back door's box 3
    /// points from the zoom button and its chevron 12, "a little tight"
    /// (feedback, 22 Oct 2026): at 80 the chevron is 20 points clear of the
    /// lights, about the 19 the window leaves on their left, as a toolbar's
    /// first item sits in Safari. A column too narrow for that gives back
    /// what it must (SideBar.lights), down to where it was.
    static let sideLights: CGFloat = 80
    /// The least of it the fold door may have: its box 3 points clear of
    /// the zoom button (SideBar.folds).
    static let sideLightsLeast: CGFloat = 72
    /// The three doors' own width, without the air after them.
    static let helmDoors: CGFloat = 3 * door + 2 * doorGap
    /// The same two, for the doors Settings leaves shown (idea 815): all
    /// three unless some are hidden, nothing when none is.
    @MainActor static func helm(_ prefs: Preferences) -> CGFloat {
        let n = CGFloat(prefs.helmDoors)
        return n == 0 ? 0 : n * door + (n - 1) * doorGap + 8
    }
    @MainActor static func helmDoors(_ prefs: Preferences) -> CGFloat {
        let n = CGFloat(prefs.helmDoors)
        return n == 0 ? 0 : n * door + (n - 1) * doorGap
    }
    /// Tabs are a fixed width rather than the width of their titles, so the
    /// cross always lands in the same place and the row never rearranges
    /// itself while you read it. They give way when there are too many:
    /// narrower than tabTitled they show their site's mark alone, and they
    /// stop at tabMinWidth, the mark and its air. Past that the row scrolls,
    /// inside its own edges.
    static let tabWidth: CGFloat = 184
    /// A titled tab's own parts, end to end (TabPill.titled): its air at
    /// the left, the mark, a gap, the title, what the cross takes of it, its
    /// air at the right. Everything but the title. Without the cross the
    /// title has its room too: nothing is kept empty for it.
    static let tabLead: CGFloat = 12
    static let tabTrail: CGFloat = 12
    static let tabMark: CGFloat = 16
    static let tabSpacing: CGFloat = 8
    /// The cross's box, how round it is, and how far it stands from the
    /// tab's end: a little past the title's, its x being smaller than it.
    static let tabCross: CGFloat = 20
    static let tabCrossRound: CGFloat = 6
    static let tabCrossTrail: CGFloat = 8
    /// What it takes of the title's end.
    static let tabCrossRoom: CGFloat = 20
    /// A title that runs on past its room fades out over this much of it.
    static let tabFade: CGFloat = 18
    static let tabFixed: CGFloat = tabLead + tabMark + tabSpacing + tabTrail
    /// The least a title is given: three letters and the "…", as most
    /// titles' letters run at 13 points ("Rec…" is 33, "Wea…" 37). Less
    /// than that and a tab showed its mark and a lone "…", or a letter or
    /// two, which says nothing a mark alone doesn't; it shows the mark
    /// alone instead.
    static let tabTitleRoom: CGFloat = 38
    /// A sign before the title (a blocked window, a translation), framed
    /// this wide; the bare ones (a script's flask, a private eye, the
    /// recording dot) are a symbol of 9 or 10 points, about tabGlyph.
    static let tabSign: CGFloat = 17
    static let tabGlyph: CGFloat = 12
    /// 106: narrower than this a tab is its mark alone.
    static let tabTitled: CGFloat = tabFixed + tabTitleRoom
    static let tabMinWidth: CGFloat = 36
    /// Down the side every row starts alike, whatever it is: its icon in a
    /// place this wide, this far in, and its words this far after it.
    static let sideLead: CGFloat = 8
    static let sideIcon: CGFloat = 18
    static let sideIconGap: CGFloat = 8
    /// History and Bookmarks there: how tall, and the air over and under.
    static let placeHeight: CGFloat = 36
    static let placeOver: CGFloat = 4
    static let placeUnder: CGFloat = 16
    static let tabGap: CGFloat = 4
    /// A pinned tab is a square the height of the row, holding one letter.
    static let pinWidth: CGFloat = 30
    /// The square at the end of the row that opens a new page.
    static let plusWidth: CGFloat = 28
    /// Its air after the last tab, past the row's own gap: 12 in all, so it
    /// is a button beside the tabs and not the end of one.
    static let plusAir: CGFloat = 8
    /// What a full row of tabs still leaves past the plus to take the window
    /// by, as Chrome's does: the tabs give way before it. Without it they ran
    /// up to the buttons at the far end, and the corner the lights sit in was
    /// all of the row that moved the window.
    static let tabRowHold: CGFloat = 40
    /// The address field, in both the places it shows up.
    static let fieldWidth: CGFloat = 560
    /// The column of titles down the left, in the way that has one.
    static let side: CGFloat = 232
    static let sideMin: CGFloat = 176
    static let sideMax: CGFloat = 440
}

/// The handle on an edge that pulls: the column's, the side panel's and the
/// one between two pages in Split View. Not a line the edge's whole height —
/// a short pill in the middle of it, as macOS and iPadOS draw theirs, that
/// grows a little and darkens under the pointer and while it is held. What
/// takes the pointer is still the whole edge; only the drawing is small.
enum Grip {
    static let width: CGFloat = 4
    /// Its length at rest, and under the pointer or held.
    static let rest: CGFloat = 28
    static let lit: CGFloat = 40
}

/// The pill itself (see Grip). `resting`: drawn, faint, before the pointer
/// comes; otherwise it is only there once the pointer is on the edge.
struct EdgeGrip: View {
    let lit: Bool
    var resting = false

    var body: some View {
        Capsule(style: .continuous)
            .fill(lit ? Palette.muted : Palette.faint)
            .frame(width: Grip.width, height: lit ? Grip.lit : Grip.rest)
            .opacity(lit || resting ? 1 : 0)
            .animation(Motion.quick, value: lit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// An edge that resizes: the left-right cursor and hover, kept by AppKit.
/// SwiftUI's onHover with NSCursor push and pop missed the edge when the
/// pointer came in fast or from a page, and the page's own cursor then won,
/// so the edge only sometimes took the pointer. A cursor rect, and a
/// tracking area that sets the cursor on every move, hold it the whole time
/// the pointer is over the edge, as the split divider does (PaneStage.swift).
/// The view lets clicks through to the SwiftUI drag under it.
struct ResizeEdgeCursor: NSViewRepresentable {
    let hover: (Bool) -> Void

    func makeNSView(context: Context) -> EdgeCursorView {
        let view = EdgeCursorView()
        view.hover = hover
        return view
    }

    func updateNSView(_ view: EdgeCursorView, context: Context) {
        view.hover = hover
    }

    final class EdgeCursorView: NSView {
        var hover: ((Bool) -> Void)?
        private var inside = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeInActiveApp, .inVisibleRect],
                owner: self, userInfo: nil))
            window?.invalidateCursorRects(for: self)
        }

        override func cursorUpdate(with event: NSEvent) { NSCursor.resizeLeftRight.set() }
        override func mouseMoved(with event: NSEvent) { NSCursor.resizeLeftRight.set() }

        override func mouseEntered(with event: NSEvent) {
            NSCursor.resizeLeftRight.set()
            set(true)
        }

        override func mouseExited(with event: NSEvent) { set(false) }

        private func set(_ on: Bool) {
            guard on != inside else { return }
            inside = on
            hover?(on)
        }
    }
}

extension View {
    /// The left-right cursor over this view, and whether the pointer is on it.
    func resizeEdge(hover: @escaping (Bool) -> Void) -> some View {
        overlay(ResizeEdgeCursor(hover: hover))
    }
}

// One spring for anything that moves between two places, one for anything that
// arrives or leaves. Using the same two everywhere is most of why a thing feels
// like a single piece of software rather than a pile of views.
// When macOS Reduce Motion is on in System Settings, or Reduce animations in
// Moyur's own, transitions become immediate so the interface does not jump
// or slide.
enum Motion {
    /// Whether interface transitions should be immediate, following the
    /// Mac's own accessibility setting or Moyur's Reduce animations.
    static var reduced: Bool {
        instant || (testReduceMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// A test run's stand-in for the Mac's Reduce Motion, so what Reduce
    /// animations does alone can be seen on a Mac that has it on.
    nonisolated(unsafe) static var testReduceMotion: Bool?

    /// Settings › Look › Reduce animations, for Moyur alone: every
    /// transition is immediate, as under Reduce Motion, and so are the fades
    /// Reduce Motion keeps. The tab ⌘1–⌘9 picks is lit at once, the page
    /// shows at once, a panel is there or gone. Kept here rather than read
    /// from the settings each time, since quick is asked for in nearly every
    /// row's body; Preferences sets it as it reads and writes the switch.
    nonisolated(unsafe) static var instant = false

    nonisolated static let instantKey = "motion.instant"

    /// `seconds`, or none with Reduce animations on: for the fades that run
    /// on a length of their own rather than on the animations below.
    static func seconds(_ seconds: TimeInterval) -> TimeInterval {
        instant ? 0 : seconds
    }

    /// `animation`, or none with Reduce animations on, the same way.
    static func timed(_ animation: Animation) -> Animation? {
        instant ? nil : animation
    }

    /// Whether the Mac is short of power: Low Power Mode is on, or it is hot
    /// enough that macOS is holding its processors back. Then the two springs
    /// below become a short ease-out. A spring keeps moving long after it
    /// looks done: glide takes about 0.5 s to settle, 30 frames that SwiftUI
    /// works out one by one on the main thread, which is the thread a busy or
    /// slowed Mac takes time from first, and every frame it misses shows as a
    /// stutter. 0.16 s is 10 frames, and is over before a missed one shows.
    /// Read at the moment something moves, so it follows the switch at once.
    /// Unless it is turned off in Settings › General (Preferences.lightMotion).
    static var light: Bool {
        guard lightOn else { return false }
        return lowPowerMode || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    }

    /// The same switch, with Low Power Mode on and nothing else: idle tabs
    /// sleep sooner then (see Browser.sleepAfter). Heat alone doesn't count,
    /// since what a sleeping tab gives back is mostly memory, and a hot Mac
    /// has enough of that.
    static var savingPower: Bool {
        lightOn && lowPowerMode
    }

    /// The switch itself: on for everyone who never touched it (25
    /// Nov 2026), as Preferences reads it.
    private static var lightOn: Bool {
        Store.settings.object(forKey: lightKey) as? Bool ?? true
    }

    nonisolated static let lightKey = "motion.light"

    /// Low Power Mode, from Battery in System Settings, or a test run's stand-in
    /// for it: only an admin can turn the real one on.
    nonisolated(unsafe) static var testLowPower: Bool?

    private static var lowPowerMode: Bool {
        testLowPower ?? ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    static var glide: Animation? {
        reduced ? nil : light ? .easeOut(duration: 0.16) : .spring(response: 0.34, dampingFraction: 0.82)
    }

    static var settle: Animation? {
        reduced ? nil : light ? .easeOut(duration: 0.16) : .spring(response: 0.30, dampingFraction: 0.86)
    }

    static var quick: Animation? {
        reduced ? nil : .easeOut(duration: 0.14)
    }


    /// The folded column or strip coming out over the page, and going back.
    /// On glide it was slow both ways, next to Arc and Dia timed frame by
    /// frame on the same Mac: each slides its sidebar 90% of the way out in
    /// about 95ms and back in about 70ms, where glide took over 200ms. These
    /// match them. Going in is damped all the way, since nothing is arriving
    /// to settle. Fold.slide moves the window's buttons on the same numbers,
    /// in Core Animation's terms.
    static func fold(out: Bool) -> (response: Double, damping: Double) {
        out ? (0.14, 0.86) : (0.13, 1)
    }

    /// How long the folded column takes to slide back in, or fade, and
    /// is still over the page: the spring's response (Motion.fold) runs a
    /// little past it.
    static var columnAway: TimeInterval {
        if reduced { return 0 }
        return 0.2
    }

    static func folding(out: Bool) -> Animation? {
        if reduced { return nil }
        let spring = fold(out: out)
        return .spring(response: spring.response, dampingFraction: spring.damping)
    }

    /// The curve the column's last move took, on a test run, for the bench
    /// (`foldtime`): in the column the window's buttons ride with it frame
    /// by frame (LightsRide), so this is theirs too. Nil when it moved at
    /// once.
    @MainActor static var lastFolding: [String: Any]?
}

/// Moyur's mark, the mor pankh,
/// read from its own path data rather than loaded from a file, so it stays a
/// crisp vector at any size. No plate, no square behind it: the mark draws exactly
/// what the source file has and nothing it doesn't, the way every other icon
/// in this app is a bare shape rather than a shape on a background. The one
/// exception is the macOS app icon (`Icon/icon.swift`), which needs an
/// opaque square whether the mark wants one or not — that's the Dock's
/// requirement, not the logo's.
/// Moyur's signature: the peacock's eye from its mark, a ring with a dot,
/// beside whatever is chosen of several: a theme, a
/// layout, the browser to bring things from. Nowhere else.
struct ChosenEye: View {
    var size: CGFloat = 12

    var body: some View {
        ZStack {
            Circle().strokeBorder(Palette.accent, lineWidth: max(1.5, size * 0.16))
            Circle().fill(Palette.highlight).frame(width: size * 0.36, height: size * 0.36)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct Logomark: Shape {
    /// The mark's own canvas, as in Icon/brand.
    static let canvas = CGSize(width: 256, height: 256)

    /// Which of the mark to draw: all of it in one colour, or the feather
    /// and its eye apart, for the mark in two (see MoyurMark).
    enum Part { case whole, feather, eye }
    var part: Part = .whole

    /// Moyur's mark: a mor pankh, the peacock feather Krishna wears, with
    /// its eye near the tip. The same paths as Icon/icon.swift; built by
    /// Icon/brand/make_mark.py. Shapes run clockwise and holes the other
    /// way, so it fills with the nonzero rule.
    private static let featherData = "M70.43 190.19L70.68 187.94L70.91 185.6L71.11 183.18L71.3 180.67L71.48 178.09L71.66 175.42L71.84 172.68L72.03 169.86L72.24 166.97L72.47 164L72.72 160.97L73 157.86L73.32 154.75L83.37 173.64L75.42 139.55L75.71 137.88L76.38 134.33L77.14 130.74L77.97 127.09L78.9 123.38L79.93 119.63L80.19 118.75L92.56 139.57L84.61 105.48L85.1 104.15L86.7 100.17L88.43 96.15L90.29 92.09L92.3 88L94.45 83.87L96.76 79.7L99.23 75.51L101.87 71.28L104.68 67.03L107.67 62.75L110.84 58.44L114.21 54.11L117.77 49.76L119.44 47.83L121.17 45.98L122.95 44.21L124.77 42.51L126.64 40.9L128.55 39.36L130.49 37.9L132.47 36.52L134.49 35.22L136.53 34L138.6 32.87L140.7 31.81L142.82 30.84L144.96 29.94L147.11 29.14L149.29 28.41L151.47 27.77L153.66 27.21L155.86 26.73L158.06 26.34L160.27 26.04L162.47 25.82L164.67 25.69L166.87 25.64L169.05 25.68L171.23 25.81L173.39 26.02L175.53 26.33L177.65 26.72L179.75 27.2L181.83 27.77L183.88 28.43L185.9 29.18L187.89 30.02L189.84 30.95L191.75 31.97L193.63 33.08L195.46 34.29L197.25 35.59L198.99 36.98L200.66 38.45L202.25 39.98L203.75 41.58L205.17 43.23L206.51 44.94L207.77 46.7L208.94 48.51L210.03 50.37L211.04 52.28L211.96 54.22L212.79 56.21L213.55 58.23L214.22 60.29L214.81 62.38L215.31 64.5L215.73 66.64L216.06 68.81L216.31 71L216.48 73.21L216.56 75.43L216.56 77.67L216.48 79.92L216.31 82.18L216.06 84.44L215.72 86.7L215.3 88.96L214.79 91.23L214.2 93.48L213.52 95.73L212.76 97.97L211.92 100.19L210.99 102.4L209.97 104.59L208.88 106.76L207.69 108.91L206.42 111.03L205.07 113.12L203.63 115.17L202.11 117.2L200.5 119.18L196.83 123.44L193.15 127.51L189.47 131.38L185.77 135.07L182.07 138.57L178.36 141.91L174.66 145.07L170.96 148.07L167.27 150.91L163.58 153.6L159.91 156.14L156.25 158.53L152.61 160.79L151.38 161.52L116.44 159.6L139.09 168.17L138.26 168.58L134.75 170.24L131.26 171.8L127.81 173.26L124.4 174.62L121.03 175.9L119.43 176.48L84.48 174.57L104.82 181.19L101.82 182.04L98.81 182.86L95.86 183.63L92.98 184.37L90.17 185.08L87.43 185.75L84.76 186.41L82.16 187.05L79.65 187.68L77.22 188.3L74.87 188.92L72.6 189.55L70.43 190.19ZM75.08 178.42L81.21 183.57L46.5 224.93C45.08 226.62 42.55 226.85 40.86 225.43C39.17 224.01 38.95 221.48 40.37 219.79L75.08 178.42ZM123.14 127.37C140.1 128.44 166.91 131.21 186.71 107.61C200.91 90.69 200.08 66.61 184.85 53.83C169.61 41.05 145.76 44.41 131.56 61.33C111.76 84.93 119.14 110.86 123.14 127.37Z"
    private static let eyeData = "M135.99 112.05C132.53 101.39 130.98 88.46 142.65 74.56C150.11 65.67 162.67 63.94 170.7 70.68C178.74 77.43 179.22 90.1 171.76 98.98C160.09 112.89 147.09 113.61 135.99 112.05Z"

    func path(in rect: CGRect) -> Path {
        // Fit the canvas into whatever frame this is given, centred, at the
        // larger scale that still keeps it inside — an SVG viewBox's "meet".
        let scale = min(rect.width / Logomark.canvas.width, rect.height / Logomark.canvas.height)
        let ox = rect.midX - Logomark.canvas.width * scale / 2
        let oy = rect.midY - Logomark.canvas.height * scale / 2
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * scale, y: oy + y * scale) }
        var path = Path()
        var last = CGPoint.zero
        var start = CGPoint.zero
        let parts: [[(Character, [CGFloat])]] = switch part {
        case .whole: [Logomark.feather, Logomark.eye]
        case .feather: [Logomark.feather]
        case .eye: [Logomark.eye]
        }
        for (c, n) in parts.joined() {
            switch c {
            case "M": last = CGPoint(x: n[0], y: n[1]); start = last; path.move(to: pt(n[0], n[1]))
            case "L": last = CGPoint(x: n[0], y: n[1]); path.addLine(to: pt(n[0], n[1]))
            case "H": last.x = n[0]; path.addLine(to: pt(last.x, last.y))
            case "V": last.y = n[0]; path.addLine(to: pt(last.x, last.y))
            case "C":
                var k = 0
                while k + 5 < n.count {
                    path.addCurve(to: pt(n[k + 4], n[k + 5]), control1: pt(n[k], n[k + 1]), control2: pt(n[k + 2], n[k + 3]))
                    last = CGPoint(x: n[k + 4], y: n[k + 5])
                    k += 6
                }
            case "Z": path.closeSubpath(); last = start
            default: break
            }
        }
        return path
    }

    /// Read once. Absolute M, L, H, V, C, Z — what Figma writes for a
    /// flattened shape, and nothing else is needed.
    private static let feather = commands(featherData)
    private static let eye = commands(eyeData)

    private static func commands(_ data: String) -> [(Character, [CGFloat])] {
        var out: [(Character, [CGFloat])] = []
        var current: Character?
        var numbers: [CGFloat] = []
        var token = ""
        func flush() {
            if !token.isEmpty, let v = Double(token) { numbers.append(CGFloat(v)) }
            token = ""
        }
        for ch in data {
            if "MLHVCZ".contains(ch) {
                flush()
                if let current { out.append((current, numbers)) }
                current = ch
                numbers = []
            } else if ch == " " || ch == "," {
                flush()
            } else if ch == "-" && !token.isEmpty {
                flush()
                token = "-"
            } else {
                token.append(ch)
            }
        }
        flush()
        if let current { out.append((current, numbers)) }
        return out
    }
}

/// The mark in its two colours: the feather in the theme's accent, its eye
/// in the theme's highlight (teal and gold in Moyur's own).
struct MoyurMark: View {
    var body: some View {
        ZStack {
            Logomark(part: .feather).fill(Palette.accent)
            Logomark(part: .eye).fill(Palette.highlight)
        }
        .aspectRatio(Logomark.canvas.width / Logomark.canvas.height, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Moyur")
    }
}

/// Wrong address, said without a dialog: the field shivers and stops.
struct Shake: GeometryEffect {
    var travel: CGFloat

    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        guard !Motion.reduced else { return ProjectionTransform(.identity) }
        // Three there-and-backs, tapering to nothing, so it settles rather than
        // stopping mid-swing.
        let decay = 1 - travel
        return ProjectionTransform(
            CGAffineTransform(translationX: sin(travel * .pi * 6) * 7 * decay, y: 0)
        )
    }
}

extension View {
    /// What a popover holds, on the ground colour. From macOS 26 a popover
    /// clips what it holds to its own rounded glass, and the background
    /// fills its arrow too; before, an opaque background was drawn out to the
    /// content's square edges, past the popover's rounded corners (macOS 15,
    /// by email). There the popover is handed the colour and fills its own
    /// shape with it, arrow included. The bookmarks list and card were drawn
    /// as a rounded card of their own inside the popover, which left the
    /// arrow in the popover's lighter glass beside the darker card; they're
    /// on the ground as the rest are now.
    func popoverGround() -> some View {
        modifier(PopoverGround())
    }
}

private struct PopoverGround: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.background(Palette.ground)
        } else {
            content.presentationBackground(Palette.ground)
        }
    }
}

/// The page as a card in the window, with the tabs down the side: round
/// corners, a hairline edge and a soft shadow under it. The shadow is drawn
/// by a shape behind the page, never by the page's own layers, which would
/// make WebKit's drawing go through it; the page's view is rounded by its own
/// layer as well (see StageView), since a web view is AppKit's and a clip of
/// SwiftUI's is not always carried down to it. Two pages side by side are a
/// card each, drawn by the stage that holds them (see PaneStage).
struct CardEdge: ViewModifier {
    let on: Bool
    /// Where the card lies in the view, for a card drawn over a page laid
    /// out larger than it (the window's page as ⌃⌘S moves the column): the
    /// clip, ground and edge follow these, animated, and the page doesn't.
    var insets = EdgeInsets()
    var corner: CGFloat = Metrics.cardRadius
    /// The screen's scale, for the window's page: its edges on whole
    /// pixels, a hairline one pixel wide and no soft shadow around it, so
    /// the white of the page meets the window's grey on a sharp line. Zero
    /// keeps the soft card other cards are (the side panel, downloads).
    var scale: CGFloat = 0
    /// What it is made of: a private window's own grey, or the theme's.
    var ground: Color = Palette.ground

    // One shape of view, on or off: a page whose view were rebuilt as the
    // card comes and goes (the tabs across the top, a video taking the
    // screen) would be handed to a new stage just as WebKit takes it to its
    // full screen window. Off, the clip reaches far past the page and cuts
    // nothing, and the edge and shadow are clear.
    func body(content: Content) -> some View {
        let shape = CardShape(on: on, insets: insets, corner: corner, scale: scale)
        let crisp = scale > 0
        content
            .clipShape(shape)
            .background {
                if crisp {
                    shape.fill(on ? ground : .clear)
                } else {
                    shape
                        .fill(on ? ground : .clear)
                        .shadow(color: .black.opacity(on ? CardEdge.shadow : 0), radius: 6, y: 1)
                }
            }
            .overlay {
                shape
                    .strokeBorder(Color.primary.opacity(on && corner > 0 ? CardEdge.edge : 0),
                                  lineWidth: crisp ? 1 / scale : 1)
                    .allowsHitTesting(false)
            }
    }

    /// How dark the shadow and the edge are, for the stage's own cards too.
    static let shadow: Double = 0.07
    static let edge: Double = 0.08
}

/// The page's sheet over two pages side by side, with the tabs across the
/// top: the address and the bookmarks bar, down to where the pages start and
/// behind their outer corners. Between the two the ground shows from there
/// on, so the sheet reads as one page cut in two under its head.
struct SplitHead: View, Animatable {
    var insets: EdgeInsets
    /// Where the pages start, down from the window's top.
    var foot: CGFloat
    let corner: CGFloat
    let scale: CGFloat
    let ground: Color

    /// With the pages under it, as the bookmarks bar comes and goes.
    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(foot, .init(insets.top, .init(insets.leading, insets.trailing))) }
        set {
            foot = newValue.first
            insets.top = newValue.second.first
            insets.leading = newValue.second.second.first
            insets.trailing = newValue.second.second.second
        }
    }

    var body: some View {
        Canvas { context, size in
            let left = insets.leading, right = size.width - insets.trailing, top = insets.top
            guard right - left > corner * 2, foot > top else { return }
            // The top and the two sides, as far down as the pages' own
            // corners are round.
            var edge = Path()
            edge.move(to: CGPoint(x: left, y: foot + corner))
            edge.addArc(tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: right, y: top), radius: min(corner, foot - top))
            edge.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right, y: foot + corner), radius: min(corner, foot - top))
            edge.addLine(to: CGPoint(x: right, y: foot + corner))
            var fill = edge
            fill.addLine(to: CGPoint(x: right - corner, y: foot + corner))
            fill.addLine(to: CGPoint(x: right - corner, y: foot))
            fill.addLine(to: CGPoint(x: left + corner, y: foot))
            fill.addLine(to: CGPoint(x: left + corner, y: foot + corner))
            fill.closeSubpath()
            context.fill(fill, with: .color(ground))
            context.stroke(edge, with: .color(.primary.opacity(corner > 0 ? CardEdge.edge : 0)), lineWidth: 1 / max(scale, 1))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The card's outline: round at its corners, or, off, a rectangle reaching
/// far past the page on every side.
private struct CardShape: InsettableShape {
    let on: Bool
    var insets = EdgeInsets()
    var corner: CGFloat = Metrics.cardRadius
    var scale: CGFloat = 0
    var inset: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>> {
        get { .init(.init(insets.top, insets.leading), .init(.init(insets.bottom, insets.trailing), corner)) }
        set {
            insets = EdgeInsets(top: newValue.first.first, leading: newValue.first.second,
                                bottom: newValue.second.first.first, trailing: newValue.second.first.second)
            corner = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        guard on else { return Path(rect.insetBy(dx: -10_000, dy: -10_000)) }
        func pixel(_ x: CGFloat) -> CGFloat { scale > 0 ? (x * scale).rounded() / scale : x }
        let card = CGRect(x: pixel(rect.minX + insets.leading), y: pixel(rect.minY + insets.top),
                          width: pixel(rect.width - insets.leading - insets.trailing),
                          height: pixel(rect.height - insets.top - insets.bottom))
        return RoundedRectangle(cornerRadius: max(0, corner), style: .continuous)
            .path(in: card.insetBy(dx: inset, dy: inset))
    }

    func inset(by amount: CGFloat) -> CardShape {
        var shape = self
        shape.inset += amount
        return shape
    }
}

/// An offset kept to the screen's pixels while it animates, so what it
/// moves is never drawn between two of them, resampled and soft.
struct PixelOffset: GeometryEffect {
    var offset: CGSize
    var scale: CGFloat

    var animatableData: CGSize.AnimatableData {
        get { offset.animatableData }
        set { offset.animatableData = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        func pixel(_ x: CGFloat) -> CGFloat { scale > 0 ? (x * scale).rounded() / scale : x }
        return ProjectionTransform(CGAffineTransform(translationX: pixel(offset.width), y: pixel(offset.height)))
    }
}

/// The window's page cut to its card on every frame the card moves (see
/// StageView.clip): what the card is short of the page laid out under it,
/// across and down, and its corners, handed on as SwiftUI works each frame
/// out, so the page's edge and the card's are one.
struct CardClip: ViewModifier, Animatable {
    var card: EdgeInsets
    var corner: CGFloat
    let scale: CGFloat
    let on: Bool

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>> {
        get { .init(.init(card.top, card.leading), .init(.init(card.bottom, card.trailing), corner)) }
        set {
            card = EdgeInsets(top: newValue.first.first, leading: newValue.first.second,
                              bottom: newValue.second.first.first, trailing: newValue.second.first.second)
            corner = newValue.second.second
        }
    }

    func body(content: Content) -> some View {
        func pixel(_ x: CGFloat) -> CGFloat { scale > 0 ? (x * scale).rounded() / scale : x }
        let across = CGSize(width: pixel(card.leading + card.trailing), height: pixel(card.top + card.bottom))
        return content.background(Rider(across: on ? across : nil, corner: on ? max(0, corner) : 0))
    }

    /// The card, measured in the window: the room it leaves across and
    /// down, inside this view's own size. Read as the stage lays itself
    /// out, so the two are always of the same moment: handed a size worked
    /// out before the stage had grown, the card was cut short for a frame.
    private struct Rider: NSViewRepresentable {
        let across: CGSize?
        let corner: CGFloat

        func makeNSView(context: Context) -> NSView { Unseen() }

        func updateNSView(_ view: NSView, context: Context) {
            guard let unseen = view as? Unseen, let window = view.window else { return }
            // The window's stage: two pages' (PaneStage), or the one page's.
            if unseen.stage?.window !== window {
                unseen.stage = Self.find(in: window.contentView)
            }
            let card: (() -> CGSize)? = across.map { across in
                { [weak unseen] in
                    guard let unseen else { return .zero }
                    return CGSize(width: unseen.bounds.width - across.width, height: unseen.bounds.height - across.height)
                }
            }
            switch unseen.stage {
            case let panes as PaneStage: panes.clip(card: card, corner: corner)
            case let one as StageView: one.clip(card: card, corner: corner)
            default: break
            }
        }

        private static func find(in view: NSView?) -> NSView? {
            guard let view else { return nil }
            if view is PaneStage || view is StageView { return view }
            for sub in view.subviews { if let found = find(in: sub) { return found } }
            return nil
        }

        private final class Unseen: NSView {
            weak var stage: NSView?
            override func hitTest(_ point: NSPoint) -> NSView? { nil }
            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                // The first frame's update may come before the window does.
                needsLayout = true
            }
        }
    }
}
