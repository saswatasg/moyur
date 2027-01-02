import SwiftUI

/// What is behind a new tab: the theme's own art, a picture of your own, or
/// nothing. One choice and a preview; the art itself follows the theme
/// (Moyur › Theme), so there is nothing here to tune.
struct ThemesPage: View {
    @ObservedObject var prefs: Preferences
    private let theme = ThemeStore.shared

    var body: some View {
        // Beside each other, or in a narrow window one over the other: too
        // wide for it, this row pushed all of Settings off both its edges.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) { preview; choices }
            VStack(alignment: .leading, spacing: 12) { preview; choices }
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 10) {
            Segmented(options: HomeTheme.allCases.map { ($0, $0.title) },
                      selection: Binding(get: { prefs.homeTheme }, set: choose))
                .fixedSize()
            // Its ideal width is one long line, which would never fit beside.
            note.frame(idealWidth: 200, maxWidth: .infinity, alignment: .leading)
            if prefs.homeTheme == .custom {
                HStack(spacing: 8) {
                    Pill(prefs.homeThemeImage == nil ? "Choose Picture…" : "Choose Another…") { pick() }
                    if prefs.homeThemeImage != nil {
                        Pill("Remove") {
                            HomeTheme.forget(prefs.homeThemeImage)
                            prefs.homeThemeImage = nil
                            prefs.homeTheme = .art
                        }
                    }
                }
            }
        }
    }

    /// The new tab in small, by the same renderer.
    private var preview: some View {
        HomeBackground(theme: prefs.homeTheme, image: prefs.homeThemeImage)
            .overlay {
                // The field, where it would be.
                RoundedRectangle(cornerRadius: Round.mark, style: .continuous)
                    .fill(Palette.wash)
                    .frame(width: 84, height: 12)
                    .offset(y: -10)
            }
            .frame(width: 192, height: 120)
            .clipShape(RoundedRectangle(cornerRadius: Round.button, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Round.button, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var note: some View {
        let text: String = switch prefs.homeTheme {
        case .art where !ThemeArt.has(theme.current.id):
            "\(theme.current.name) is plain by design. The Art and Cities themes bring a picture of their own."
        case .art: "\(theme.current.name)'s picture, in its colours. It changes with the theme."
        case .custom: prefs.homeThemeImage == nil ? "Choose a picture. A copy is kept inside Moyur." : "A copy is kept inside Moyur; nothing leaves your Mac."
        case .off: "The new tab stays plain."
        }
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func choose(_ next: HomeTheme) {
        // Your picture with none chosen yet asks for one; cancelled, what
        // was there stays.
        if next == .custom, HomeBackground.load(prefs.homeThemeImage) == nil {
            pick()
            return
        }
        prefs.homeTheme = next
    }

    private func pick() {
        guard let kept = HomeTheme.choose() else { return }
        let old = prefs.homeThemeImage
        prefs.homeThemeImage = kept
        if old != kept { HomeTheme.forget(old) }
        prefs.homeTheme = .custom
    }
}
