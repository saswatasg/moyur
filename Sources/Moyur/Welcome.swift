import SwiftUI

/// The first time, and again from Help › Welcome Tour: Moyur's welcome, five
/// short steps over the window, with the theme's art behind them and
/// "Bansuri dawn" playing softly (MoyurMusic). Hello, in every language; what to bring from
/// another browser; where the tabs go; the colours; and three small things,
/// the everyday browser, iCloud and Handoff. What Moyur can do beyond that is
/// tried one thing at a time from the list on a new tab (Primer.swift), not
/// read about here. Each step starts from what is already chosen, so going
/// through it again changes nothing unless something is changed.
///
/// With no other browser on this Mac the second step is left out. The dots
/// go back, or ahead.
///
/// Sync with iCloud and Handoff, on for a new install (SyncDefault.swift),
/// are on the last step, the only one the welcome can be left from. They
/// take effect when it is left; nothing goes anywhere while it is up.
struct WelcomePanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences

    @State private var page = Step.hello
    // Sync with iCloud and Handoff, as they will be once the welcome is
    // left (SyncDefault.starts).
    @State private var syncs = SyncDefault.startsNow().sync
    @State private var handsOff = SyncDefault.startsNow().handoff
    @State private var forward = true
    /// The part of the themes shown: the one with the theme that is on.
    @State private var part = MoyurTheme.groups.contains(ThemeStore.shared.current.group) ? ThemeStore.shared.current.group : MoyurTheme.art

    // Bringing things over: from the first browser found until another, or
    // none, is picked. Looked for once, as the welcome opens.
    @State private var source: ImportSource?
    /// Start fresh: nothing to bring.
    @State private var fresh = false
    @State private var sources: [ImportSource] = []
    @State private var wantsPasswords = true
    @State private var wantsHistory = true
    @State private var wantsBookmarks = true
    @State private var bringing = false
    @State private var brought: String?
    // The default browser.
    @State private var isDefault = Links.isDefault
    @State private var asked = false

    private var importsPasswords: Bool { source?.importsPasswords ?? false }

    /// For pictures: the page to open at.
    var startPage = 0
    /// Set by a test run (Bench `ui welcomepage N`): the page the welcome opens at.
    @MainActor static var benchPage = 0
    /// A test's press of the big button: a hidden window hands SwiftUI's
    /// buttons neither clicks nor Return.
    static let benchPress = Notification.Name("welcome.press")
    /// The step in front, and what was brought, for a test to read.
    @MainActor static var benchState: [String: Any] = [:]
    @State private var began = false

    enum Step: Int, CaseIterable { case hello, bring, tabs, colours, ready }

    /// The steps there are: no other browser found, nothing to bring.
    private var steps: [Step] { sources.isEmpty ? Step.allCases.filter { $0 != .bring } : Step.allCases }

    /// Which welcome this is. Raised when it changes enough to be worth
    /// walking through again: everyone who has seen an older one sees this
    /// one once, after the update (3: the address in sight and
    /// the ⋮ menu).
    static let edition = 3
    static let editionKey = "welcome.edition"

    /// Whether the welcome is due again, for someone welcomed before:
    /// `seen` is the edition they last walked through (0 before editions).
    nonisolated static func due(seen: Int, edition: Int = WelcomePanel.edition) -> Bool { seen < edition }

    /// Due now, outside a test run (a probe's world is welcomed already).
    static func editionDue() -> Bool {
        !Store.testing && due(seen: Store.settings.integer(forKey: editionKey))
    }

    static func editionSeen() { Store.settings.set(edition, forKey: editionKey) }
    @ObservedObject private var music = WelcomeMusic.shared

    var body: some View {
        GeometryReader { window in
            ZStack(alignment: .top) {
                art
                // In a window too short for a step, the step scrolls.
                ScrollView {
                    ZStack {
                        switch page {
                        case .hello: hello
                        case .bring: bring
                        case .tabs: tabs
                        case .colours: colours
                        case .ready: ready
                        }
                    }
                    .id(page)
                    .transition(.asymmetric(
                        insertion: .offset(x: forward ? 40 : -40).combined(with: .opacity),
                        removal: .offset(x: forward ? -40 : 40).combined(with: .opacity)
                    ))
                    .padding(.top, max(60, page == .hello ? (window.size.height - Self.hello) / 2 : window.size.height * Self.high[page.rawValue]))
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if page == .hello { language }
                    tune
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
            }
        }
        .animation(Motion.glide, value: page)
        .transition(.opacity)
        .onAppear {
            WelcomeMusic.shared.play()
            guard !began else { return }
            began = true
            sources = ImportSource.installed()
            // Someone who has been here before (an update's new welcome, or
            // Moyur › Welcome) has brought their things: none is picked, and
            // the button goes on, until they pick one.
            source = prefs.welcomed ? nil : sources.first
            let first = Step(rawValue: startPage) ?? .hello
            page = steps.contains(first) ? first : .tabs
        }
        .onDisappear { WelcomeMusic.shared.stop() }
        .onReceive(NotificationCenter.default.publisher(for: Self.benchPress)) { _ in if Store.testing, !bringing { press() } }
        .onChange(of: [String(page.rawValue), brought ?? ""], initial: true) { if Store.testing { Self.benchState = ["page": page.rawValue, "brought": brought ?? "", "steps": steps.map(\.rawValue)] } }
    }

    /// Where each step starts, as a share of the window's height: the taller
    /// a step, the higher.
    private static let high: [CGFloat] = [0, 0.137, 0.121, 0.079, 0.1]

    /// The first stands in the middle of the window, being this tall.
    private static let hello: CGFloat = 420

    /// The theme's own art behind every step. None for a theme with none.
    private var art: some View {
        ZStack {
            Palette.ground
            HomeBackground(theme: .art, place: .welcome)
        }
        .ignoresSafeArea()
    }

    // MARK: - the steps

    /// One step: its two lines, what there is to choose, the button, and
    /// where you are.
    private func step(_ title: String?, _ line: String, over: CGFloat = 28, _ button: String,
                      @ViewBuilder also: () -> some View = { EmptyView() },
                      @ViewBuilder foot: () -> some View = { EmptyView() },
                      @ViewBuilder choice: () -> some View = { EmptyView() }) -> some View {
        VStack(spacing: 0) {
            if let title {
                Text(title)
                    .font(.system(size: 44, weight: .semibold))
                    .tracking(L.tight(-1.1))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 50)
                    .accessibilityAddTraits(.isHeader)
            } else {
                // The first step's: hello, in every language (Greeting).
                Greeting()
            }
            Text(line)
                .font(.system(size: 17))
                .lineSpacing(5)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 460)
                .padding(.top, 12)
            choice()
                .padding(.top, over)
            HStack(spacing: 8) {
                Big(button) { press() }
                    .disabled(bringing)
                    .keyboardShortcut(.defaultAction)
                also()
            }
            .padding(.top, 28)
            dots
                .padding(.top, 24 - 7)
            foot()
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 740)
        .background { mist }
    }

    /// Over a picture that stands high, the page's own colour behind what is
    /// asked, fading out all round.
    @ViewBuilder
    private var mist: some View {
        if ThemeArt.tall.contains(ThemeStore.shared.current.id) {
            EllipticalGradient(stops: [.init(color: Palette.ground.opacity(0.94), location: 0), .init(color: Palette.ground.opacity(0.9), location: 0.5),
                                       .init(color: Palette.ground.opacity(0.6), location: 0.72), .init(color: Palette.ground.opacity(0), location: 1)])
                .padding(.horizontal, -70)
                .padding(.vertical, -90)
                .accessibilityHidden(true)
        }
    }

    /// The button's words where English has some of its own for this step.
    private func words(_ english: String) -> String {
        DockStore.shared.language == "en" ? english : L.t("wiz.continue")
    }

    private var hello: some View {
        step(nil, L.t("wiz.hello.line"), words("Let\u{2019}s begin"), foot: {
            if sources.isEmpty { elsewhere }
        })
    }

    /// Welcome's second step: the browsers found here, and what to take.
    private var bring: some View {
        step(L.t("wiz.bring"), L.t("wiz.bring.line"), button, also: {
            if bringing {
                Ring(size: 14).padding(.leading, 8)
            } else if brought == nil {
                Quiet(L.t("wiz.bring.fresh")) {
                    fresh = true
                    go(to: .tabs)
                }
            }
        }, foot: { elsewhere }) {
            VStack(spacing: 20) {
                VStack(spacing: 16) {
                    ForEach(Array(stride(from: 0, to: sources.count, by: 3)), id: \.self) { at in
                        HStack(spacing: 16) {
                            ForEach(sources[at..<min(at + 3, sources.count)]) { from in
                                From(title: from.name, icon: Self.icon(of: from), on: source == from) {
                                    fresh = false
                                    if source != from { brought = nil }
                                    source = from
                                }
                            }
                        }
                    }
                }
                .disabled(bringing)
                VStack(spacing: 10) {
                    HStack(spacing: 28) {
                        Tick("Bookmarks", on: $wantsBookmarks)
                        // There whichever browser is picked, so nothing moves.
                        Tick("Passwords", on: importsPasswords ? $wantsPasswords : .constant(false))
                            .disabled(!importsPasswords)
                        Tick("History", on: $wantsHistory)
                    }
                    .disabled(bringing || brought != nil)
                    Text(brought ?? source.flatMap(passwordsLine) ?? " ")
                        .font(.system(size: 13))
                        .foregroundStyle(brought == nil ? Palette.muted : Palette.ink)
                        .frame(maxWidth: 520, minHeight: 18, alignment: .top)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// What isn't a browser on this Mac: a file another one wrote, or a
    /// backup of Moyur's own. And what could not be looked at.
    private var elsewhere: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                // Safari, or a browser on another Mac: what it exported.
                Quiet("From a file…", size: 13) { browser.importFile() }
                // Moyur on another Mac (Backup.swift).
                Quiet("Restore a Moyur backup…", size: 13) {
                    BackupPanel.restore(browser) {
                        SyncDefault.welcomeLeft(sync: syncs, handoff: handsOff, prefs: prefs, icloud: ICloudSync.shared)
                        prefs.welcomed = true
                        Self.editionSeen()
                    }
                }
            }
            .disabled(bringing)
            .background { chip }
            let unreadable = Chromium.unreadable()
            if !unreadable.isEmpty {
                Text(unreadable.map(\.message).joined(separator: "\n"))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: 470)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 12)
    }

    private var tabs: some View {
        step(L.t("layout.title"), L.t("layout.change"), words("Looks good")) {
            HStack(spacing: 20) {
                Way(title: L.t("layout.top"), note: L.t("layout.topNote"), sidebar: false, chosen: !prefs.sidebar) {
                    withAnimation(Motion.glide) { prefs.sidebar = false }
                }
                Way(title: L.t("layout.side"), note: L.t("layout.sideNote"), sidebar: true, chosen: prefs.sidebar) {
                    withAnimation(Motion.glide) { prefs.sidebar = true }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The themes, a part at a time; the window behind wears the one clicked
    /// at once. Two rows of room in every part, so nothing moves between them.
    private var colours: some View {
        step(L.t("wiz.look.title"), L.t("wiz.pick"), over: 24, words("This one")) {
            VStack(spacing: 12) {
                Segmented(options: [(MoyurTheme.art, L.t("wiz.art")), (MoyurTheme.cities, L.t("wiz.cities")), (MoyurTheme.bare, L.t("wiz.plain"))],
                          selection: $part)
                ZStack {
                    ForEach(MoyurTheme.groups, id: \.self) { group in
                        // The three plain ones stand in the middle of the room.
                        ThemeTiles(themes: MoyurTheme.of(group), across: min(ThemeTiles.most, MoyurTheme.of(group).count))
                            .padding(.horizontal, group == MoyurTheme.bare ? 84 : 0)
                            .opacity(part == group ? 1 : 0)
                            .allowsHitTesting(part == group)
                            .accessibilityHidden(part != group)
                    }
                }
            }
                .padding(14)
                .background(Palette.frame, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .frame(maxWidth: 692)
        }
    }

    /// The last step: the everyday browser, iCloud and Handoff, and what
    /// Moyur sends.
    private var ready: some View {
        step(L.t("wiz.finish.title"), L.t("wiz.finish.line"), over: 24, L.t("wiz.start"), foot: { reports }) {
            VStack(spacing: 0) {
                Choice(L.t(isDefault ? "wiz.isDefault" : "wiz.default"),
                       asked && !isDefault ? "macOS asks you in its own window" : "Links from Mail and other apps open here",
                       on: Binding(get: { isDefault }, set: { on in
                           guard on else { return }
                           asked = true
                           Links.becomeDefault { _ in isDefault = Links.isDefault }
                       }))
                    // macOS lets another browser take over, not this one step down.
                    .disabled(isDefault)
                line
                Choice(L.t("wiz.sync"), "Tabs, bookmarks and history, encrypted in your own iCloud", on: $syncs)
                line
                Choice(L.t("wiz.handoff"), "The page in front is waiting there when you pick it up", on: $handsOff)
            }
            .background(Palette.field, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.hairline))
            .frame(maxWidth: 520)
        }
    }

    private var line: some View { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, 18) }

    /// Usage reports, said before anything goes (UsageReports.swift): Open
    /// Moyur accepts; Settings › Privacy and security turns them off.
    private var reports: some View {
        // One paragraph, the policy a link in it, opened in a tab. On the
        // page's own colour, for the art that may be behind it.
        Text("Once a week Moyur sends an anonymous usage and crash report, never pages or anything you type. Turn it off in Settings › Privacy and security. By continuing you accept the [Privacy Policy](https://moyur.saswatasg.com/privacy#usage).")
            .font(.system(size: 12))
            .lineSpacing(3)
            .foregroundStyle(Palette.muted)
            .tint(Palette.accent)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                _ = browser.open(url, foreground: true)
                return .handled
            })
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Palette.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .frame(maxWidth: 480)
            .padding(.top, 12)
    }

    // MARK: - around the steps

    /// Moyur's own words in another language, on the first step.
    private var language: some View {
        Menu {
            Picker("Language", selection: Binding(get: { DockStore.shared.language }, set: { DockStore.shared.speak($0) })) {
                LanguageChoices()
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Corner(symbol: "globe", words: L.languages.first { $0.id == DockStore.shared.language }?.native ?? "English")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Language")
        .accessibilityLabel("Language")
    }

    /// The tune, by its name: on or off, on every step.
    private var tune: some View {
        Button { music.on.toggle() } label: {
            Corner(symbol: music.on ? "speaker.wave.2" : "speaker.slash", words: "Bansuri dawn")
        }
        .buttonStyle(.plain)
        .help(L.t(music.on ? "wiz.sound.off" : "wiz.sound.on"))
        .accessibilityLabel(L.t(music.on ? "wiz.sound.off" : "wiz.sound.on"))
    }

    /// Where you are, and the way back.
    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.element) { index, step in
                Button { go(to: step) } label: {
                    Capsule()
                        .fill(step == page ? Palette.accent : Palette.ink.opacity(0.3))
                        .frame(width: step == page ? 20 : 6, height: 6)
                        .padding(.horizontal, 3)
                        .frame(height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Step \(index + 1) of \(steps.count)")
                .accessibilityLabel("Step \(index + 1) of \(steps.count)")
                .accessibilityAddTraits(step == page ? .isSelected : [])
            }
        }
        .disabled(bringing)
        .background { chip }
    }

    /// Small things over a picture that stands high sit on the page's own colour.
    @ViewBuilder
    private var chip: some View {
        if ThemeArt.tall.contains(ThemeStore.shared.current.id) {
            Capsule().fill(Palette.ground.opacity(0.88)).padding(.horizontal, -6)
        }
    }

    // MARK: - bringing

    /// What to know about this browser's passwords before they are brought.
    private func passwordsLine(_ source: ImportSource) -> String? {
        if source.importsPasswords { return wantsPasswords ? "macOS asks you once before Moyur can copy \(source.name)\u{2019}s passwords." : nil }
        return source.passwordsInPasswordsApp
            ? "\(source.name) keeps passwords in the Passwords app: export them there, then use From a file."
            : "Passwords can\u{2019}t come from \(source.name) yet."
    }

    /// The browser's own icon, where its app is.
    private static func icon(of source: ImportSource) -> NSImage? {
        let names = [source.name, "Google \(source.name)", "Microsoft \(source.name)", "\(source.name) Browser"]
        let folders = ["/Applications", NSHomeDirectory() + "/Applications"]
        for folder in folders {
            for name in names where FileManager.default.fileExists(atPath: "\(folder)/\(name).app") {
                return NSWorkspace.shared.icon(forFile: "\(folder)/\(name).app")
            }
        }
        return nil
    }

    /// The second step's button brings what is ticked, then goes on.
    private var brings: Bool {
        page == .bring && !fresh && source != nil && brought == nil
            && ((importsPasswords && wantsPasswords) || wantsBookmarks || wantsHistory)
    }

    private var button: String {
        if bringing { return "Bringing…" }
        return brings ? L.t("wiz.bring.do") : L.t("wiz.continue")
    }

    // MARK: - doing

    /// The big button: brings what is picked, then on, then out.
    private func press() {
        if brings { bringAll() } else if let at = steps.firstIndex(of: page), at + 1 < steps.count { go(to: steps[at + 1]) } else { finish() }
    }

    private func go(to step: Step) {
        forward = step.rawValue > page.rawValue
        page = step
    }

    private func bringAll() {
        guard let source else { return }
        // The profile used most recently, without asking: the sheet in
        // Settings › Privacy and security › Passwords is where another is chosen.
        let profile = source.usual
        bringing = true
        var lines: [String] = []
        let group = DispatchGroup()
        if wantsPasswords && source.importsPasswords {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let outcome = Result { try source.read(profile: profile) }
                DispatchQueue.main.async {
                    if case .failure(let error) = outcome { UsageReports.shared.problem("import", error) }
                    switch outcome {
                    case .success(let all):
                        let found = all
                        let kept = browser.keep(found)
                        ImportRecords.note(source.name, passwords: kept)
                        lines.append("\(kept) passwords" + (found.undecrypted > 0 ? " (\(found.undecrypted) couldn't be decrypted)" : ""))
                    case .failure(Chromium.Trouble.noPassphrase):
                        lines.append("passwords: macOS didn't hand over the key — allow it and try again")
                    case .failure(Mozilla.Trouble.primaryPassword):
                        lines.append("passwords: \(source.name) has a primary password — export them from it and bring in the CSV")
                    case .failure:
                        lines.append("passwords: nothing readable")
                    }
                    group.leave()
                }
            }
        }
        if wantsBookmarks {
            lines.append("\(browser.takeBookmarks(from: source, profile: profile, pick: ImportPick()).added) bookmarks")
        }
        if wantsHistory {
            group.enter()
            browser.takePlaces(from: source, profile: profile, pick: ImportPick()) { count in
                lines.append("\(count) pages of history")
                group.leave()
            }
        }
        group.notify(queue: .main) {
            bringing = false
            brought = "Here now: " + lines.joined(separator: ", ")
            browser.relist()
        }
    }

    private func finish() {
        WelcomeMusic.shared.stop()
        // Told on the last step, the one this is reached from.
        UsageReports.shared.markTold()
        UsageReports.shared.welcomeLeft(page: page.rawValue, of: Step.allCases.count)
        SyncDefault.welcomeLeft(sync: syncs, handoff: handsOff, prefs: prefs, icloud: ICloudSync.shared)
        let before = prefs.welcomed
        prefs.welcomed = true
        Self.editionSeen()
        withAnimation(Motion.settle) { browser.welcoming = false }
        if before {
            // An update's: what changed comes after it, once (WhatsNew.due).
            // And the list of first things to try stays as they left it.
            if WhatsNew.due(prefs: prefs, welcoming: false) { browser.newsShowing = true }
        } else {
            Primer.shared.welcomeLeft()
        }
    }

    // MARK: - pieces

    /// The one button of a step.
    private struct Big: View {
        let title: String
        let act: () -> Void
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        init(_ title: String, act: @escaping () -> Void) {
            self.title = title
            self.act = act
        }

        var body: some View {
            Button(action: act) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ground)
                    .padding(.horizontal, 24)
                    .frame(height: 44)
                    .background {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Palette.accent)
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.ground.opacity(hovering ? 0.12 : 0)))
                    }
                    .opacity(enabled ? 1 : 0.6)
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }

    /// A second way on: words alone.
    private struct Quiet: View {
        let title: String
        let size: CGFloat
        let act: () -> Void
        @State private var hovering = false

        init(_ title: String, size: CGFloat = 15, act: @escaping () -> Void) {
            self.title = title
            self.size = size
            self.act = act
        }

        var body: some View {
            Button(action: act) {
                Text(title)
                    .font(.system(size: size, weight: size > 13 ? .semibold : .regular))
                    .foregroundStyle(hovering ? Palette.ink : Palette.muted)
                    .padding(.horizontal, size > 13 ? 16 : 10)
                    .frame(height: size > 13 ? 44 : 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }

    /// The two in the top right corner.
    private struct Corner: View {
        let symbol: String
        let words: String
        @State private var hovering = false

        var body: some View {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .regular))
                    .frame(width: 18)
                Text(verbatim: words)
                    .font(.system(size: 13))
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Palette.field)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Palette.hover : .clear))
            }
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onHover { hovering = $0 }
        }
    }

    /// A card to choose: ringed when it is the one, and the same size either
    /// way.
    private struct Card: ViewModifier {
        let on: Bool
        let hovering: Bool

        func body(content: Content) -> some View {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            content
                .background { shape.fill(Palette.field).overlay(shape.fill(hovering && !on ? Palette.hover : .clear)) }
                .overlay(shape.strokeBorder(on ? Palette.accent : Palette.hairline, lineWidth: on ? 2 : 1))
                .contentShape(shape)
                .animation(Motion.quick, value: hovering)
                .animation(Motion.quick, value: on)
        }
    }

    /// One browser to come from: its icon and its name.
    private struct From: View {
        let title: String
        var icon: NSImage?
        let on: Bool
        let pick: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: pick) {
                HStack(spacing: 12) {
                    Group {
                        if let icon { Image(nsImage: icon).resizable() } else {
                            Image(systemName: "globe").font(.system(size: 20)).foregroundStyle(Palette.muted)
                        }
                    }
                    .frame(width: 32, height: 32)
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(16)
                .frame(width: 176)
                .modifier(Card(on: on, hovering: hovering))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    private struct Tick: View {
        let title: String
        @Binding var on: Bool
        @Environment(\.isEnabled) private var enabled

        init(_ title: String, on: Binding<Bool>) {
            self.title = title
            _on = on
        }

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            Button { on.toggle() } label: {
                HStack(spacing: 8) {
                    shape.fill(on ? Palette.accent : Palette.field)
                        .overlay(shape.strokeBorder(on ? .clear : Palette.faint))
                        .frame(width: 20, height: 20)
                        .overlay {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Palette.ground)
                                .opacity(on ? 1 : 0)
                        }
                    Text(title)
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.ink)
                }
                .opacity(enabled ? 1 : 0.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
        }
    }

    /// One thing to turn on: the whole row does.
    private struct Choice: View {
        let title: String
        let detail: String
        @Binding var on: Bool

        init(_ title: String, _ detail: String, on: Binding<Bool>) {
            self.title = title
            self.detail = detail
            _on = on
        }

        var body: some View {
            Button { withAnimation(Motion.settle) { on.toggle() } } label: {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text(detail).font(.system(size: 13)).foregroundStyle(Palette.muted)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Capsule()
                        .fill(on ? Palette.accent : Palette.ink.opacity(0.25))
                        .frame(width: 40, height: 24)
                        .overlay(alignment: on ? .trailing : .leading) {
                            Circle()
                                .fill(on ? Palette.ground : .white)
                                .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                                .padding(2)
                        }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .animation(Motion.settle, value: on)
            .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
        }
    }

    /// One of the two ways, under a small window that has it.
    private struct Way: View {
        let title: String
        let note: String
        let sidebar: Bool
        let chosen: Bool
        let pick: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: pick) {
                VStack(alignment: .leading, spacing: 0) {
                    Mini(sidebar: sidebar)
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.top, 14)
                    Text(note)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.muted)
                        .padding(.top, 3)
                }
                .multilineTextAlignment(.leading)
                .padding(16)
                .frame(maxHeight: .infinity, alignment: .top)
                .modifier(Card(on: chosen, hovering: hovering))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }

    /// A Moyur window in small, in the colours being worn: the tab you are
    /// on and its page are one sheet.
    private struct Mini: View {
        let sidebar: Bool

        /// The sheet's corners in order, each with how round it is.
        private var sheet: [(CGFloat, CGFloat, CGFloat)] {
            sidebar
                ? [(58, 5, 7), (223, 5, 7), (223, 127, 7), (58, 127, 7), (58, 40, 4), (6, 40, 5), (6, 26, 5), (58, 26, 4)]
                : [(5, 24, 7), (44, 24, 4), (44, 7, 5), (100, 7, 5), (100, 24, 4), (223, 24, 7), (223, 127, 7), (5, 127, 7)]
        }

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            let (window, page, ink, accent) = (Palette.frame, Palette.ground, Palette.ink, Palette.accent)
            Canvas { g, _ in
                func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ colour: Color) {
                    g.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: 4), cornerRadius: 2), with: .color(colour))
                }
                let points = sheet
                var path = Path()
                path.move(to: CGPoint(x: (points[0].0 + points[1].0) / 2, y: (points[0].1 + points[1].1) / 2))
                for i in 1...points.count {
                    let at = points[i % points.count], next = points[(i + 1) % points.count]
                    path.addArc(tangent1End: CGPoint(x: at.0, y: at.1), tangent2End: CGPoint(x: next.0, y: next.1), radius: at.2)
                }
                path.closeSubpath()
                g.fill(path, with: .color(page))
                for (at, colour) in [Color(hex: "#ff5f57"), Color(hex: "#febc2e"), Color(hex: "#28c840")].enumerated() {
                    g.fill(Path(ellipseIn: CGRect(x: 10.4 + CGFloat(at) * 8, y: 12.4, width: 5.2, height: 5.2)), with: .color(colour))
                }
                let quiet = ink.opacity(0.3)
                if sidebar {
                    bar(12, 31, 30, accent)
                    for k in 0..<4 { bar(12, 48 + CGFloat(k) * 13, 34 - CGFloat(k) * 5, quiet) }
                } else {
                    bar(52, 13, 34, accent)
                    for k in 0..<2 { bar(110 + CGFloat(k) * 42, 13, 28, quiet) }
                }
            }
            .frame(width: 228, height: 132)
            .background(window)
            .overlay(ink.opacity(0.03))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Palette.hairline))
            .accessibilityHidden(true)
        }
    }
}
