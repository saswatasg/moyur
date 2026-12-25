import SwiftUI

/// The first time, and again from Help › Welcome Tour: Moyur's setup, four
/// short steps over the window with quiet music of its own (MoyurMusic).
/// What to bring from another browser; where the tabs go; the look; and the
/// last switches, the default browser, iCloud and Handoff. What Moyur can do
/// beyond that is tried one thing at a time from the list on a new tab
/// (Primer.swift), not read about here (Moyur 1.9; it was eight steps).
/// Each step starts from what is already chosen, so going through it again
/// changes nothing unless something is changed.
///
/// Sync with iCloud and Handoff, on for a new install (SyncDefault.swift),
/// are on the last step, and Skip goes there rather than past it, so nobody
/// leaves without having seen them. They take effect when the welcome is
/// left; nothing goes anywhere while it is up.
struct WelcomePanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences

    @State private var page = 0
    // Sync with iCloud and Handoff, as they will be once the welcome is
    // left (SyncDefault.starts).
    @State private var syncs = SyncDefault.startsNow().sync
    @State private var handsOff = SyncDefault.startsNow().handoff
    @State private var forward = true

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

    private var pages: Int { 4 }

    /// Which welcome this is. Raised when it changes enough to be worth
    /// walking through again: everyone who has seen an older one sees this
    /// one once, after the update (2: Moyur 1.5, everyday moves).
    static let edition = 2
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
        ZStack {
            Palette.ground.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                ZStack {
                    switch page {
                    case 0: bring
                    case 1: hold
                    case 2: look
                    default: lastTouches
                    }
                }
                .frame(maxWidth: 520)
                .id(page)
                .transition(.asymmetric(
                    insertion: .offset(x: forward ? 40 : -40).combined(with: .opacity),
                    removal: .offset(x: forward ? -40 : 40).combined(with: .opacity)
                ))
                Spacer(minLength: 0)
                foot
            }
            .padding(40)
        }
        .animation(Motion.glide, value: page)
        .transition(.opacity)
        .onAppear {
            WelcomeMusic.shared.play()
            guard !began else { return }
            began = true
            page = min(startPage, pages - 1)
            sources = ImportSource.installed()
            source = sources.first
        }
        .onDisappear { WelcomeMusic.shared.stop() }
        .onReceive(NotificationCenter.default.publisher(for: Self.benchPress)) { _ in if Store.testing, !bringing { press() } }
        .onChange(of: [String(page), brought ?? ""], initial: true) { if Store.testing { Self.benchState = ["page": page, "brought": brought ?? ""] } }
    }

    // MARK: - the pages

    /// The look: light, dark or as the Mac is, and a theme.
    private var look: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading(L.t("wiz.look.title"), L.t("wiz.look.line"))
            HStack(spacing: 12) {
                Text(L.t("wiz.look.mode"))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                Segmented(options: [(Look.light, L.t("wiz.look.light")), (Look.dark, L.t("wiz.look.dark")), (Look.system, L.t("wiz.look.auto"))],
                          selection: $prefs.look)
            }
            let store = ThemeStore.shared
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 14) {
                ForEach(store.themes.prefix(6)) { theme in
                    ThemeCard(theme: theme, chosen: store.chosenID == theme.id) { store.select(theme.id) }
                }
            }
            Text(L.t("wiz.look.more"))
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
        }
    }

    /// The last step: the default browser, iCloud and Handoff, and what
    /// Moyur sends.
    private var lastTouches: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading(L.t("wiz.finish.title"), L.t("wiz.finish.line"))
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    words(L.t(isDefault ? "wiz.isDefault" : "wiz.default"),
                          asked && !isDefault ? "macOS asks in its own window" : "Links from Mail, Slack and other apps open here")
                    Spacer()
                    if isDefault {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(Palette.accent)
                            .accessibilityHidden(true)
                    } else {
                        Pill("Make default", filled: true) {
                            asked = true
                            Links.becomeDefault { _ in isDefault = Links.isDefault }
                        }
                    }
                }
                .animation(Motion.settle, value: isDefault)
                Rule(inset: 0)
                Choice("Sync with iCloud", "Tabs, pins, bookmarks and history on your other Macs. End-to-end encrypted, in your own iCloud.", on: $syncs)
                Rule(inset: 0)
                Choice("Handoff", "The page in front shows up on your iPhone and iPad.", on: $handsOff)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            reports
        }
    }

    /// Usage reports, said before anything goes (UsageReports.swift):
    /// Start Browsing accepts; Settings › Privacy and security turns them off.
    private var reports: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Moyur sends anonymous usage and crash reports once a week: your Mac's kind, its settings, which features you use. Never pages, addresses or anything you type.")
                .fixedSize(horizontal: false, vertical: true)
            // One sentence, the policy a link in it, opened in a tab.
            Text("By continuing you accept the [Privacy Policy](https://moyur.saswatasg.com/privacy#usage). Turn it off in Settings › Privacy and security.")
                .tint(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.openURL, OpenURLAction { url in
                    _ = browser.open(url, foreground: true)
                    return .handled
                })
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Palette.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Moyur's own words in another language, at the top of the first step.
    private var language: some View {
        Picker("Language", selection: Binding(get: { DockStore.shared.language }, set: { DockStore.shared.speak($0) })) {
            LanguageChoices()
        }
        .labelsHidden()
        .fixedSize()
        .help("Language")
        .accessibilityLabel("Language")
    }

    /// Welcome, and what to bring: the browsers found here, or nothing.
    private var bring: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                DrawnMark(size: 64)
                Spacer()
                language
            }
            heading("Welcome to Moyur", sources.isEmpty
                    ? "No other browser was found on this Mac, so you start fresh."
                    : "Bring your things from the browser you use now. Nothing in it changes.")
            if !sources.isEmpty {
                VStack(spacing: 0) {
                    // Four in sight, the rest a scroll away.
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(sources) { from in
                                From(title: from.name, icon: Self.icon(of: from), symbol: "globe", on: !fresh && source == from) {
                                    fresh = false
                                    if source != from { brought = nil }
                                    source = from
                                }
                                Rule(inset: 0)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(4.5, CGFloat(sources.count)) * (From.height + 1))
                    From(title: "Start fresh", detail: "Bring things later from File › Bring Things Over", symbol: "sparkles", on: fresh) { fresh = true }
                }
                .disabled(bringing)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                if !fresh, let source {
                    VStack(alignment: .leading, spacing: 8) {
                        Ticks(items: (importsPasswords ? [("Passwords", $wantsPasswords)] : [])
                              + [("Bookmarks", $wantsBookmarks), ("History", $wantsHistory)])
                            .disabled(bringing || brought != nil)
                        if let said = brought ?? passwordsLine(source) {
                            Text(said)
                                .font(.system(size: 12))
                                .foregroundStyle(brought == nil ? Palette.muted : Palette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            let unreadable = Chromium.unreadable()
            if !unreadable.isEmpty {
                Text(unreadable.map(\.message).joined(separator: "\n"))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                // Safari, or a browser on another Mac: what it exported.
                Pill("From a file…") { browser.importFile() }
                // Moyur on another Mac (Backup.swift).
                Pill("Restore a Moyur backup…") {
                    BackupPanel.restore(browser) {
                        SyncDefault.welcomeLeft(sync: syncs, handoff: handsOff, prefs: prefs, icloud: ICloudSync.shared)
                        prefs.welcomed = true
                        Self.editionSeen()
                    }
                }
            }
        }
    }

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

    private var hold: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading(L.t("layout.title"), L.t("layout.change"))
            HStack(spacing: 12) {
                Way(title: L.t("layout.top"), note: L.t("layout.topNote"), sidebar: false, glyph: prefs.glyph, chosen: !prefs.sidebar) {
                    withAnimation(Motion.glide) { prefs.sidebar = false }
                }
                Way(title: L.t("layout.side"), note: L.t("layout.sideNote"), sidebar: true, glyph: prefs.glyph, chosen: prefs.sidebar) {
                    withAnimation(Motion.glide) { prefs.sidebar = true }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - the bottom edge

    private var foot: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                ForEach(0..<pages, id: \.self) { i in
                    Circle()
                        .fill(i == page ? Palette.ink : Palette.faint.opacity(0.6))
                        .frame(width: 6, height: 6)
                }
            }
            // The music, on or off, on every step.
            Button { music.on.toggle() } label: {
                Image(systemName: music.on ? "speaker.wave.2" : "speaker.slash")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.t(music.on ? "wiz.sound.off" : "wiz.sound.on"))
            .accessibilityLabel(L.t(music.on ? "wiz.sound.off" : "wiz.sound.on"))
            .padding(.leading, 8)
            Spacer()
            if page > 0 {
                Button(L.t("wiz.back")) { forward = false; page -= 1 }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
            }
            // To the last step, where what starts and what is sent are said.
            if page < pages - 1 {
                Button(L.t("wiz.skip")) { forward = true; page = pages - 1 }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .disabled(bringing)
            }
            if bringing { Ring(size: 10) }
            Big(next, filled: true) {
                press()
            }
            .disabled(bringing)
            .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: 520)
    }

    /// The first step's button brings what is ticked, then goes on.
    private var brings: Bool {
        page == 0 && !fresh && source != nil && brought == nil
            && ((importsPasswords && wantsPasswords) || wantsBookmarks || wantsHistory)
    }

    private var next: String {
        if bringing { return "Bringing…" }
        if brings { return "Bring them in" }
        return page < pages - 1 ? L.t("wiz.continue") : L.t("wiz.start")
    }

    // MARK: - doing

    /// The big button: brings what is picked, then on, then out.
    private func press() {
        if brings { bringAll() } else if page < pages - 1 { forward = true; page += 1 } else { finish() }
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
        // Told on the last page only: skipped, the card after tells instead.
        if page == pages - 1 { UsageReports.shared.markTold() }
        UsageReports.shared.welcomeLeft(page: page, of: pages)
        SyncDefault.welcomeLeft(sync: syncs, handoff: handsOff, prefs: prefs, icloud: ICloudSync.shared)
        prefs.welcomed = true
        Self.editionSeen()
        withAnimation(Motion.settle) { browser.welcoming = false }
        Primer.shared.welcomeLeft()
    }

    private func heading(_ title: String, _ line: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(Palette.ink)
            Text(line)
                .font(.system(size: 14))
                .foregroundStyle(Palette.muted)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - pieces

    /// The mark, drawn as a pen would: its outline traced, then filled. At
    /// once with Reduce Motion.
    private struct DrawnMark: View {
        let size: CGFloat
        @State private var traced: CGFloat = 0
        @State private var filled = false

        var body: some View {
            ZStack {
                Logomark()
                    .trim(from: 0, to: traced)
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                MoyurMark()
                    .opacity(filled ? 1 : 0)
            }
            .aspectRatio(Logomark.canvas.width / Logomark.canvas.height, contentMode: .fit)
            .frame(height: size * 0.56)
            .accessibilityLabel("Moyur")
            .onAppear {
                guard !Motion.reduced, !Store.testing else { traced = 1; filled = true; return }
                withAnimation(.easeInOut(duration: 1.4)) { traced = 1 }
                withAnimation(.easeIn(duration: 0.6).delay(1.1)) { filled = true }
            }
        }
    }

    private struct Big: View {
        let title: String
        var filled = false
        let act: () -> Void
        @State private var hovering = false

        init(_ title: String, filled: Bool = false, act: @escaping () -> Void) {
            self.title = title
            self.filled = filled
            self.act = act
        }

        var body: some View {
            Button(action: act) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(filled ? Palette.ground : Palette.ink)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(filled ? Palette.ink : (hovering ? Palette.hover : Palette.wash), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
        }
    }

    // MARK: choosing

    private func words(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 13.5)).foregroundStyle(Palette.ink)
            Text(detail).font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// One place to come from: its icon, its name, and a tick on the one
    /// picked.
    private struct From: View {
        static let height: CGFloat = 46
        let title: String
        var detail = ""
        var icon: NSImage? = nil
        let symbol: String
        let on: Bool
        let pick: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: pick) {
                HStack(spacing: 12) {
                    Group {
                        if let icon { Image(nsImage: icon).resizable() } else {
                            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.muted)
                        }
                    }
                    .frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.system(size: 13.5, weight: on ? .medium : .regular)).foregroundStyle(Palette.ink)
                        if !detail.isEmpty { Text(detail).font(.system(size: 11.5)).foregroundStyle(Palette.muted).lineLimit(1) }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15))
                        .foregroundStyle(on ? Palette.accent : Palette.faint)
                }
                .padding(.horizontal, 14)
                .frame(height: Self.height)
                .background(on ? Palette.wash : (hovering ? Palette.hover : .clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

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
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13.5)).foregroundStyle(Palette.ink)
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Switch(on: $on)
            }
        }
    }

    /// One of the two ways, as a small drawing of the window.
    private struct Way: View {
        let title: String
        var note: String = ""
        let sidebar: Bool
        let glyph: Glyph
        let chosen: Bool
        let pick: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: pick) {
                VStack(alignment: .leading, spacing: 10) {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.ground)
                        if sidebar {
                            HStack(spacing: 0) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Circle().fill(Palette.faint).frame(width: 5, height: 5) } }
                                        .padding(.bottom, 4)
                                    ForEach(0..<4, id: \.self) { i in
                                        HStack(spacing: 3) {
                                            Wear(glyph: glyph, tab: i)
                                            RoundedRectangle(cornerRadius: 3).fill(i == 0 ? Palette.wash : Palette.hover).frame(height: 8)
                                        }
                                    }
                                }
                                .padding(8)
                                .frame(width: 62)
                                Rectangle().fill(Palette.hairline).frame(width: 1)
                                Spacer()
                            }
                        } else {
                            HStack(spacing: 3) {
                                HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Circle().fill(Palette.faint).frame(width: 5, height: 5) } }
                                    .padding(.trailing, 6)
                                ForEach(0..<4, id: \.self) { i in
                                    HStack(spacing: 3) {
                                        Wear(glyph: glyph, tab: i)
                                        RoundedRectangle(cornerRadius: 3).fill(i == 0 ? Palette.wash : Palette.hover).frame(width: 14, height: 8)
                                    }
                                    .padding(.trailing, 2)
                                }
                            }
                            .padding(8)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(title)
                                .font(.system(size: 13, weight: chosen ? .medium : .regular))
                                .foregroundStyle(chosen ? Palette.ink : Palette.muted)
                            if chosen { ChosenEye(size: 10) }
                        }
                        if !note.isEmpty {
                            Text(note)
                                .font(.system(size: 11))
                                .foregroundStyle(Palette.muted)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(12)
                // From nothing to all the room there is, so the two share
                // the row equally whichever is chosen.
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(chosen ? Palette.wash : (hovering ? Palette.hover : .clear))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(chosen ? Palette.ink.opacity(0.35) : Palette.hairline, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
            .animation(Motion.settle, value: chosen)
        }
    }

    /// What a tab wears in the two small pictures, as Tabs wear has it: a
    /// letter in a faint square, as Mark draws one, or a patch of colour
    /// where a site's own icon would be. Seen before it is chosen: letters
    /// were taken for icons that hadn't loaded (#1271).
    private struct Wear: View {
        let glyph: Glyph
        let tab: Int

        private static let letters = ["G", "M", "Y", "W"]
        private static let tints: [NSColor] = [.systemRed, .systemBlue, .systemGreen, .systemOrange]
        // Toned down: a hint of a site's icon, not four bright patches.

        var body: some View {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(glyph == .icons ? Color(nsColor: Wear.tints[tab]).opacity(0.45) : Palette.ink.opacity(0.06))
                .frame(width: 10, height: 10)
                .overlay {
                    if glyph == .letters {
                        Text(Wear.letters[tab])
                            .font(.system(size: 6.5, weight: .medium))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .animation(Motion.quick, value: glyph)
        }
    }

}
