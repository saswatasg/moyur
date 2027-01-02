import SwiftUI
import Observation

// Moyur's own rows of Settings (language, theme, focus, gestures): rows like any other, so Find a setting finds them too. Where
// each is shown is SettingsRooms.swift's.

extension SettingsIndex {
    /// Moyur's own rows: the language, the theme and its maker, focus,
    /// and gestures.
    static let moyurItems: [SettingsItem] = [
        .init(id: "moyur.language", group: "language", icon: "character.bubble",
              title: "Language", detail: "Moyur's tools, the welcome and the greeting. The rest of the window is English for now",
              more: "English, twelve Indian languages (Hindi, Bengali, Marathi, Telugu, Tamil, Gujarati, Urdu, Kannada, Odia, Malayalam, Punjabi, Assamese) and Spanish, French, German, Portuguese, Italian, Russian, Japanese, Korean, Chinese, Arabic, Turkish, Indonesian, Vietnamese, Thai, Dutch, Polish, Ukrainian, Persian and Swahili. The words were written with care but not yet read by a native speaker of each.",
              keys: [DockStore.languageKey],
              words: ["language", "hindi", "bengali", "bangla", "marathi", "telugu", "tamil", "gujarati", "urdu", "kannada",
                      "odia", "oriya", "malayalam", "punjabi", "assamese", "indian", "translate", "interface",
                      "spanish", "español", "french", "français", "german", "deutsch", "portuguese", "português", "italian", "italiano",
                      "russian", "русский", "japanese", "日本語", "korean", "한국어", "chinese", "中文", "arabic", "العربية",
                      "turkish", "türkçe", "indonesian", "vietnamese", "thai", "dutch", "nederlands", "polish", "polski",
                      "ukrainian", "українська", "persian", "farsi", "فارسی", "swahili", "kiswahili"]
                  // Every language by its own name too, as the View menu lists it.
                  + L.languages.flatMap { [$0.native.lowercased(), $0.english.lowercased()] }),
        .init(id: "moyur.theme", group: "moyurtheme", icon: "paintpalette",
              title: "Theme", detail: "One look for the whole browser, new tabs and all",
              keys: [ThemeStore.key],
              // Each theme by its name too, as View › Theme lists them.
              words: ["theme", "colour", "color", "palette", "accent", "peacock", "dark theme", "black", "oled"]
                  + MoyurTheme.all.map { $0.name.lowercased() }),
        .init(id: "moyur.focus", group: "focus", icon: "timer",
              title: "Focus session", detail: "A quiet stretch, with a ring that empties as the time goes",
              words: ["focus", "pomodoro", "timer", "concentrate", "study", "work"]),
        .init(id: "moyur.focus.minutes", group: "focus", icon: "hourglass",
              title: "Length", detail: "How long a focus session lasts",
              keys: [DockStore.focusLengthKey], words: ["minutes", "pomodoro", "duration"]),
        .init(id: "moyur.focus.quiet", group: "focus", icon: "speaker.slash",
              title: "Quiet during focus", detail: "Sites that don't open while a session runs",
              keys: [DockStore.quietKey], words: ["block", "distraction", "youtube", "social", "quiet", "instagram", "reddit"],
              kind: .wide),
        .init(id: "moyur.breaks", group: "focus", icon: "cup.and.saucer",
              title: "Remind me to take breaks", detail: "A word after an hour of steady use",
              keys: [DockStore.breaksKey], words: ["break", "rest", "health", "eyes", "reminder"]),
        .init(id: "moyur.greeting", group: "themes", icon: "sun.horizon",
              title: "Greeting on new tabs", detail: "Good morning, the time and the date over the address field",
              keys: [DockStore.greetingKey], words: ["greeting", "clock", "time", "date", "good morning", "new tab"]),
        .init(id: "moyur.gestures", group: "mouse", icon: "hand.draw",
              title: "More swipes, and the window's edge", detail: "Two fingers over the tabs change spaces, and the window's edge brings out hidden tabs",
              more: "Off, the space buttons and Show Tabs do the same. On, you have both.",
              keys: [DockStore.gesturesKey], words: ["gesture", "swipe", "trackpad", "edge", "reveal", "magic mouse", "two fingers"]),
    ]
}

/// The control of one of Moyur's own rows.
struct MoyurSettingControl: View {
    let id: String
    @ObservedObject var browser: Browser

    var body: some View {
        let store = DockStore.shared
        switch id {
        case "moyur.language":
            Picker("", selection: Binding(get: { store.language }, set: { store.speak($0) })) {
                LanguageChoices()
            }
            .labelsHidden()
            .fixedSize()
        case "moyur.theme":
            Picker("", selection: Binding(get: { ThemeStore.shared.chosenID }, set: { ThemeStore.shared.select($0) })) {
                ForEach(ThemeStore.shared.themes) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
            .fixedSize()
        case "moyur.focus":
            if let ends = store.focusEnds {
                HStack(spacing: 8) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = max(0, Int(ends.timeIntervalSince(context.date)))
                        Text(String(format: "%d:%02d left", left / 60, left % 60))
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(Palette.muted)
                    }
                    Pill("Stop") { store.toggleFocus() }
                }
            } else {
                Pill("Start", filled: true) { store.toggleFocus() }
            }
        case "moyur.focus.minutes":
            Picker("", selection: Binding(get: { store.focusLength }, set: { store.setFocusLength($0) })) {
                ForEach(DockStore.focusLengths, id: \.self) { Text("\($0) minutes").tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        case "moyur.focus.quiet":
            QuietSites()
        case "moyur.breaks":
            Switch(on: Binding(get: { store.breaks }, set: { store.allowBreaks($0) }))
        case "moyur.greeting":
            Switch(on: Binding(get: { store.greets }, set: { store.greet($0) }))
        case "moyur.gestures":
            Switch(on: Binding(get: { store.gestures }, set: { store.allowGestures($0) }))
        default:
            EmptyView()
        }
    }
}

/// The sites a focus session keeps quiet: each with a button to let it
/// go, and a field to add another.
private struct QuietSites: View {
    @State private var adding = ""

    var body: some View {
        let store = DockStore.shared
        VStack(alignment: .leading, spacing: 8) {
            FlowRow(spacing: 6) {
                ForEach(store.quietSites, id: \.self) { site in
                    HStack(spacing: 4) {
                        Text(site).font(.system(size: 12)).foregroundStyle(Palette.ink)
                        Button { store.toggleQuiet(site) } label: {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Palette.muted)
                                .frame(width: 14, height: 14).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Let \(site) open during focus")
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 4)
                    .frame(height: 24)
                    .background(Palette.wash, in: Capsule())
                }
            }
            HStack(spacing: 6) {
                TextField("Add a site, like news.example.com", text: $adding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .frame(maxWidth: 260)
                    .onSubmit(add)
                Pill("Add") { add() }
                    .disabled(DockStore.site(of: URL(string: "https://" + typedHost)) == nil)
            }
        }
    }

    private var typedHost: String {
        var text = adding.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let url = URL(string: text), let host = url.host { text = host }
        return text.split(separator: "/").first.map(String.init) ?? ""
    }

    private func add() {
        guard let site = DockStore.site(of: URL(string: "https://" + typedHost)), site.contains("."),
              !DockStore.shared.isQuiet(site) else { adding = ""; return }
        DockStore.shared.toggleQuiet(site)
        adding = ""
    }
}

/// Views in rows that wrap to the width they are given.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { y += line + spacing; x = 0; line = 0 }
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { y += line + spacing; x = bounds.minX; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}
