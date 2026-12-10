import SwiftUI
import AppKit
import AVFoundation
import NaturalLanguage

// What Moyur adds around the page: a button for everything a gesture used to
// do, the greeting on a new tab, Read Aloud, and the menus for the dial,
// the language and focus.

// MARK: - Gestures

/// Swipes between pages and spaces, and the folded column sliding out when
/// the pointer reaches the window's edge: off unless View › Tools turns them
/// on. Many people never find a gesture, or set one off by accident, so each
/// has a button: Back and Forward, the space buttons, and Show Tabs.
///
/// Kept here as well as in DockStore so code outside the main actor (the
/// event monitors, the edge watch) can read it without a hop.
enum Gestures {
    nonisolated(unsafe) static var on: Bool = Store.settings.bool(forKey: DockStore.gesturesKey)
}

// MARK: - Show Tabs

/// With the column or the strip folded away, a small button on that edge
/// brings it back: the edge itself doesn't, unless gestures are on. For the
/// column, at the window's bottom corner on its side, where Hide Tabs was
/// at the end of the column's foot; for the strip, at the top.
struct ShowTabsButton: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @State private var hovering = false

    init(browser: Browser) {
        self.browser = browser
        self.prefs = browser.prefs
    }

    var body: some View {
        if browser.folded, !browser.peeking, !browser.welcoming {
            let side = prefs.sidebar
            let right = side && prefs.sidePosition == .right
            Button { browser.toggleFold() } label: {
                Image(systemName: side ? (right ? "sidebar.right" : "sidebar.left") : "chevron.down")
                    .font(.system(size: side ? 12 : 11, weight: .semibold))
                    .foregroundStyle(hovering ? Palette.ink : Palette.muted)
                    .frame(width: side ? 30 : 46, height: side ? 30 : 22)
                    .background(Palette.ground.opacity(hovering ? 1 : 0.92),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(hovering ? 0.16 : 0.08), radius: hovering ? 8 : 4, y: 1)
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help("\(L.t("showTabs"))  ⌘S")
            .accessibilityLabel(L.t("showTabs"))
            // With the tabs down the side, at the window's bottom corner on
            // their side: where Hide Tabs was, at the column foot's far end.
            .padding(side ? [.horizontal, .bottom] : Edge.Set.top, side ? 10 : 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: side ? (right ? .bottomTrailing : .bottomLeading) : .top)
            .animation(Motion.quick, value: hovering)
            .transition(.opacity)
        }
    }
}

// MARK: - The new tab's greeting

/// Over the field on a new tab: good morning, afternoon or evening, in the
/// language chosen, with the time and the date under it. Quiet, and gone the
/// moment anything is typed.
struct MoyurGreeting: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var typing: FieldState

    init(browser: Browser) {
        self.browser = browser
        typing = browser.typing
    }

    var body: some View {
        if DockStore.shared.greets, browser.active?.isBlank == true, typing.typed.isEmpty {
            GeometryReader { page in
                TimelineView(.everyMinute) { context in
                    VStack(spacing: 6) {
                        Text(Self.greeting(at: context.date))
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(Palette.ink)
                        Text(Self.when(context.date))
                            .font(.system(size: 13).monospacedDigit())
                            .foregroundStyle(Palette.muted)
                    }
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: max(0, min(560, page.size.width - 40)))
                    // The field is centred, lifted 30 and 50 tall: its top is
                    // 55 above the middle. The greeting stands 28 over it.
                    .position(x: page.size.width / 2, y: page.size.height / 2 - 55 - 28 - 24)
                }
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    @MainActor static func greeting(at date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        return L.t(hour < 12 && hour >= 4 ? "greet.morning" : hour < 17 && hour >= 12 ? "greet.afternoon" : "greet.evening")
    }

    /// "10:42 · Tuesday 1 December", in the language chosen.
    @MainActor static func when(_ date: Date) -> String {
        let locale = Locale(identifier: DockStore.shared.language == "en" ? Locale.current.identifier : DockStore.shared.language + "_IN")
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
        let day = date.formatted(Date.FormatStyle(locale: locale).weekday(.wide).day().month(.wide))
        return "\(time) · \(day)"
    }
}

// MARK: - Read Aloud

/// The page in front read aloud by the Mac's own voices, in the page's own
/// language where the Mac has a voice for it: the article if the page marks
/// one, or its main text. Nothing leaves the Mac.
@MainActor
@Observable
final class MoyurSpeech: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = MoyurSpeech()

    private let voice = AVSpeechSynthesizer()
    /// The tab being read, while one is.
    private(set) var reading: UUID?

    override private init() {
        super.init()
        voice.delegate = self
    }

    private static let script = """
    (() => {
      const pick = document.querySelector('article') || document.querySelector('main') || document.body;
      return [document.documentElement.lang || '', (pick ? pick.innerText : '').slice(0, 40000)];
    })()
    """

    func toggle(_ browser: Browser) {
        if reading != nil { return stop() }
        guard let tab = browser.active, !tab.isBlank else { return }
        let id = tab.id
        tab.web.evaluateJavaScript(Self.script) { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let self, let pair = result as? [String], pair.count == 2 else {
                    browser.announce(L.t("tool.readAloud") + " · —")
                    return
                }
                let text = pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return browser.announce(L.t("tool.readAloud") + " · —") }
                self.speak(text, language: pair[0], tab: id)
            }
        }
    }

    func stop() {
        voice.stopSpeaking(at: .immediate)
        reading = nil
    }

    private func speak(_ text: String, language: String, tab: UUID) {
        let utterance = AVSpeechUtterance(string: text)
        // The page's own word for its language first, then what the text
        // reads as: many pages in Hindi or Tamil still say lang="en".
        let said = language.split(separator: "-").first.map(String.init)
        let heard = NLLanguageRecognizer.dominantLanguage(for: String(text.prefix(2000)))?.rawValue
        let wanted = [heard, said].compactMap { $0 }
        if let voice = wanted.lazy.compactMap({ code in
            AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix(code) }
        }).first {
            utterance.voice = voice
        }
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        reading = tab
        voice.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in MoyurSpeech.shared.reading = nil }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in MoyurSpeech.shared.reading = nil }
    }
}

/// Read Aloud as a door: a waveform, and a stop square while it reads.
struct ReadAloudDoor: View {
    @ObservedObject var browser: Browser

    var body: some View {
        let reading = MoyurSpeech.shared.reading != nil
        Door(icon: reading ? "stop.circle" : "waveform", on: reading,
             help: L.t(reading ? "readAloud.stop" : "tool.readAloud")) {
            MoyurSpeech.shared.toggle(browser)
        }
    }
}

// MARK: - Menus

/// View › Lean to Loaded: the dial's five stops, the last one ticked.
struct DialMenu: View {
    let browser: Browser

    var body: some View {
        Picker("Lean to Loaded", selection: Binding(
            get: { DockStore.shared.stop },
            set: { stop in if let stop { DockStore.shared.turn(to: stop, in: browser) } }
        )) {
            ForEach(DockStore.Stop.allCases) { stop in
                Text(stop.title).tag(Optional(stop))
            }
        }
        .pickerStyle(.inline)
    }
}

/// View › Language: English, twelve Indian languages and twenty more, each
/// in its own script.
struct LanguageMenu: View {
    var body: some View {
        Picker("Language", selection: Binding(
            get: { DockStore.shared.language },
            set: { DockStore.shared.speak($0) }
        )) {
            LanguageChoices()
        }
        .pickerStyle(.inline)
    }
}

/// Every language a picker offers, in three runs set apart by a line:
/// English, the Indian languages, then the rest.
struct LanguageChoices: View {
    var body: some View {
        let groups = L.languageGroups
        ForEach(groups.indices, id: \.self) { index in
            Section {
                ForEach(groups[index]) { language in
                    Text(language.label).tag(language.id)
                }
            }
        }
    }
}

/// The focus menu: start or stop, and whether the site in front is one a
/// focus session keeps quiet.
struct FocusMenu: View {
    let browser: Browser

    var body: some View {
        let store = DockStore.shared
        Button(store.focusEnds == nil ? "Start Focus (\(store.focusLength) min)" : "Stop Focus") { store.toggleFocus() }
        if let site = DockStore.site(of: browser.active?.address) {
            Toggle("Quiet \(site) During Focus", isOn: Binding(
                get: { store.isQuiet(site) },
                set: { _ in store.toggleQuiet(site) }
            ))
        }
    }
}
