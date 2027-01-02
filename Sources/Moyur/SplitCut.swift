import AppKit
import SwiftUI

// Split View as one page cut in two, three or four.
//
// The pages of a split are one sheet: the sheet's own outer corners are the
// page card's, as with one page, and a cut runs through it from top to
// bottom. Each side of the cut turns away from it in the same curve as the
// tab turns out of the page (AppleCorner), only wider, so it reads as a cut
// through one thing rather than as two cards side by side. Nothing is
// written on the pages.
//
// The cut's grip is its only control: dragged, it moves the cut; clicked, it
// opens three buttons. A tab carried over the page opens a cut of its own
// before it is let go, so what will happen is on screen already.

enum SplitCut {
    /// The width of a cut.
    static let gap: CGFloat = 8
    /// The corners on either side of it.
    static let corner: CGFloat = 22
    /// How far down from the page's top those corners reach.
    static var reach: CGFloat { (corner * AppleCorner.reach).rounded(.up) }

    /// How far the page still holds together under a tab that stands across
    /// the cut, before the cut begins.
    static let bridge: CGFloat = 14
}

extension AppleCorner {
    /// A rectangle whose corners are round by different amounts, every one of
    /// them Apple's: `round` is asked for each, as Core Animation names them.
    static func sheet(_ rect: CGRect, _ round: (CACornerMask) -> CGFloat) -> CGPath {
        let most = min(rect.width, rect.height) / 2 / reach
        func r(_ corner: CACornerMask) -> CGFloat { max(0, min(round(corner), most)) }
        let up = CGVector(dx: 0, dy: -1), down = CGVector(dx: 0, dy: 1), on = CGVector(dx: 1, dy: 0), back = CGVector(dx: -1, dy: 0)
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        turn(&path, at: CGPoint(x: rect.maxX, y: rect.minY), from: on, to: down, radius: r(.layerMaxXMinYCorner))
        turn(&path, at: CGPoint(x: rect.maxX, y: rect.maxY), from: down, to: back, radius: r(.layerMaxXMaxYCorner))
        turn(&path, at: CGPoint(x: rect.minX, y: rect.maxY), from: back, to: up, radius: r(.layerMinXMaxYCorner))
        turn(&path, at: CGPoint(x: rect.minX, y: rect.minY), from: up, to: on, radius: r(.layerMinXMinYCorner))
        path.closeSubpath()
        return path.cgPath
    }
}

/// Where the tab in front stands on its page, and in what colour: told by the
/// shape drawn for it (JoinedGround), read by what else is drawn to match.
@MainActor
final class JoinedInk: ObservableObject {
    /// The page under the tab is dark, or not; nil when nothing is said of it.
    @Published var dark: Bool?
    /// The stretch of the page's top the tab grows out of, across the window,
    /// its feet included, and its colour.
    @Published var foot: Foot?

    struct Foot: Equatable {
        let left: CGFloat, right: CGFloat
        let colour: NSColor
    }
}

/// The grip's three buttons, under it.
struct CutChoices: View {
    static let size = CGSize(width: 146, height: 40)
    let swap: () -> Void
    let even: () -> Void
    let one: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Choice(icon: "arrow.left.arrow.right", title: "Swap Pages", act: swap)
            Choice(icon: "rectangle.split.2x1", title: "Make Pages Equal", act: even)
            Choice(icon: "rectangle", title: "Show One Page", act: one)
        }
        .padding(.horizontal, 4)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: Round.box, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Round.box, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .depth(.menu)
        .padding(Self.air)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Split view")
    }

    /// Room for its shadow.
    static let air: CGFloat = 28

    private struct Choice: View {
        let icon: String
        let title: String
        let act: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: act) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(hovering ? Palette.ink : Palette.muted)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(hovering ? Palette.hover : .clear, in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(title)
            .accessibilityLabel(title)
        }
    }
}

/// The room a page makes for the tab carried over it: where it would open.
struct CarriedRoom: View {
    let side: TabDrag.Side
    /// The hand is over New Window instead.
    var leaving = false

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.split.2x1")
                .font(.system(size: 22, weight: .light))
            Text(side == .left ? "Let go to open on the left" : "Let go to open on the right")
                .font(.system(size: 17, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .foregroundStyle(Palette.ink)
        .padding(20)
        .opacity(leaving ? 0.35 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.accent.opacity(leaving ? 0 : 0.04))
        .background(Palette.ground)
        .animation(Motion.quick, value: leaving)
        .animation(Motion.quick, value: side)
    }
}

/// The other two places a carried tab can go, at the foot of the page it is
/// over. Places to let go on, not buttons to press: the hand is full.
struct CarriedPlaces: View {
    let side: TabDrag.Side
    /// A window of its own is a choice (not for a pin, or a window's only tab).
    let leaves: Bool
    var leaving = false

    static let height: CGFloat = 40
    static let window: CGFloat = 138
    static let other: CGFloat = 130
    static let gap: CGFloat = 8
    /// From the page's foot.
    static let foot: CGFloat = 24

    var body: some View {
        HStack(spacing: Self.gap) {
            place("rectangle.split.2x1", side == .left ? "On the right" : "On the left", lit: false).frame(width: Self.other)
            if leaves { place("macwindow.badge.plus", "New window", lit: leaving).frame(width: Self.window) }
        }
        .animation(Motion.quick, value: leaving)
    }

    private func place(_ icon: String, _ title: String, lit: Bool) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
            Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(lit ? Palette.ground : Palette.ink)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background(lit ? Palette.ink : Palette.ground, in: RoundedRectangle(cornerRadius: Round.box, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Round.box, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .depth(.menu)
    }

    /// Where New Window is on a page this large, from its top-left corner.
    static func windowPlace(in page: CGSize) -> CGRect {
        let all = other + gap + window
        return CGRect(x: (page.width - all) / 2 + other + gap, y: page.height - foot - height, width: window, height: height)
    }
}
