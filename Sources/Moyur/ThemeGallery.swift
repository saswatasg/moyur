import SwiftUI
import AppKit

// Settings › Look › Themes, and the welcome's fourth step: each theme as a
// small picture of itself, by the same drawing a new tab gets.

struct ThemeGallery: View {
    @State private var deleting: ThemeRecipe?

    /// Settings, open at Look › Themes.
    @MainActor static func open() {
        Browsers.front?.showSettings(.init(.look, "themes"))
    }

    var body: some View {
        let store = ThemeStore.shared
        VStack(alignment: .leading, spacing: 24) {
            // Made while Moyur still had a maker: theirs to keep and wear.
            if !store.customThemes.isEmpty {
                part(MoyurTheme.yours) { ThemeTiles(themes: store.customThemes) { theme in deleting = store.recipe(theme.id) } }
            }
            ForEach(MoyurTheme.groups, id: \.self) { group in
                part(group) { ThemeTiles(themes: MoyurTheme.of(group)) }
            }
        }
        .confirmationDialog("Delete “\(deleting?.shownName ?? "")”?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        )) {
            Button("Delete Theme", role: .destructive) {
                if let deleting { store.delete(deleting.id) }
                deleting = nil
            }
        } message: {
            Text("It can't be brought back.")
        }
    }

    private func part(_ title: String, @ViewBuilder _ tiles: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.leading, 12)
                .accessibilityAddTraits(.isHeader)
            tiles()
        }
    }
}

/// Themes four across, the one that is on ringed.
struct ThemeTiles: View {
    static let most = 4
    let themes: [MoyurTheme]
    var across = most
    var delete: ((MoyurTheme) -> Void)?

    var body: some View {
        let store = ThemeStore.shared
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 96, maximum: 240), spacing: 8, alignment: .top), count: across),
                  alignment: .leading, spacing: 8) {
            ForEach(themes) { theme in
                ThemeTile(theme: theme, chosen: store.chosenID == theme.id, pick: { store.select(theme.id) }, delete: delete.map { act in { act(theme) } })
            }
        }
    }
}

/// One theme: its new tab in small, and its name under it. Its ring is there
/// whether it shows or not, so choosing one moves nothing.
struct ThemeTile: View {
    let theme: MoyurTheme
    let chosen: Bool
    let pick: () -> Void
    var delete: (() -> Void)?
    @State private var hovering = false

    private static let ring: CGFloat = 18
    private static let air: CGFloat = 9

    var body: some View {
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 8) {
                ThemePicture(theme: theme)
                    .aspectRatio(1184 / 676, contentMode: .fit)
                Text(theme.name)
                    .font(.system(size: 13, weight: chosen ? .semibold : .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                    .padding(.trailing, delete == nil ? 0 : 20)
                    .padding(.bottom, 2)
            }
            .padding(Self.air)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: Self.ring, style: .continuous)
                    .fill(chosen ? Palette.field : hovering ? Palette.hover : .clear)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Self.ring, style: .continuous)
                    .strokeBorder(Palette.accent, lineWidth: 2)
                    .opacity(chosen ? 1 : 0)
            }
            .contentShape(RoundedRectangle(cornerRadius: Self.ring, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) {
            if let delete {
                Button(action: delete) {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(8)
                .help("Delete \(theme.name)")
                .accessibilityLabel("Delete \(theme.name)")
            }
        }
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .help("\(theme.name): \(theme.note)")
        .accessibilityLabel("\(theme.name) theme")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A theme's new tab in small, in the look it would be worn in now.
struct ThemePicture: View {
    let theme: MoyurTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    /// Drawn after the tile is there, one at a time, so a page with all of
    /// them on it opens at once.
    @State private var drawn: NSImage?

    private struct Wanted: Equatable { let id: String, dim: Bool, scale: CGFloat }

    var body: some View {
        // Its own Settings › Light or dark, and not the window's: the window
        // may be dark only because the theme on now is.
        let dim = theme.light == nil || (theme.dark != nil && Look.chosen.dim)
        let tones = (dim ? theme.dark : theme.light) ?? theme.light ?? theme.dark!
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        GeometryReader { box in
            ZStack {
                Color(nsColor: tones.page)
                if ThemeArt.has(theme.id), let made = HomeRender.tile(theme.id, ArtTones(tones, dark: dim), scale: max(2, scale)) ?? drawn {
                    Image(nsImage: made).resizable().interpolation(.high)
                }
            }
            .frame(width: box.size.width, height: box.size.height)
        }
        .task(id: Wanted(id: theme.id, dim: dim, scale: scale)) {
            guard ThemeArt.has(theme.id), HomeRender.tile(theme.id, ArtTones(tones, dark: dim), scale: max(2, scale)) == nil else { return }
            await HomeRender.turn()
            guard !Task.isCancelled else { return }
            drawn = HomeRender.image(theme.id, ArtTones(tones, dark: dim), size: HomeRender.tileSize, scale: max(2, scale), place: .tile)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.22 : 0.14), lineWidth: 1))
        .accessibilityHidden(true)
    }
}
