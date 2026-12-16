import SwiftUI

/// The first time, once more after an update that changes it (`edition`),
/// and again from Help › Welcome Tour: Moyur's setup, eight short steps over
/// the window in its own language, with quiet music of its own (MoyurMusic).
/// Hello and the language; how much to see (the dial); the layout; the look
/// (themes, light or dark); everyday moves, tried in small scenes
/// (WelcomeMoves); what Moyur can do; what to bring over from another
/// browser; and the last touches — iCloud, Handoff and the default browser.
/// Each step starts from what is already chosen, so going through it again
/// changes nothing unless something is changed. Every step can be skipped.
///
/// The first page also holds Sync with iCloud and Handoff, on for a new
/// install (SyncDefault.swift): there, before Skip or Continue, so nobody
/// leaves without having seen them. They take effect when the welcome is
/// left, however it is; nothing goes anywhere while it is up.
struct WelcomePanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences

    @State private var page = 0
    // Sync with iCloud and Handoff, as they will be once the welcome is
    // left (SyncDefault.starts).
    @State private var syncs = SyncDefault.startsNow().sync
    @State private var handsOff = SyncDefault.startsNow().handoff
    @State private var forward = true

    // Bringing things over. Nil until one is picked, which means the first:
    // finding them looks through each browser's folders, and as an initial
    // value that ran every time the panel was made, the first window's
    // included, for a page that isn't showing yet.
    @State private var source: ImportSource?
    @State private var wantsPasswords = true
    @State private var wantsHistory = true
    @State private var wantsBookmarks = true
    @State private var bringing = false
    @State private var brought: String?
    /// What of each kind was left out in its list (ImportPicks): all of it
    /// comes until something is unticked. The full sheet has the rest.
    @State private var picks: [ImportKind: ImportPick] = [:]
    @State private var opened: ImportKind?
    @State private var lists: [String: [PickRow]] = [:]

    // The default browser.
    @State private var isDefault = Links.isDefault
    @State private var asked = false

    private var importsPasswords: Bool { (source ?? ImportSource.installed().first)?.importsPasswords ?? false }

    /// For pictures: the page to open at.
    var startPage = 0
    /// Set by a test run (Bench `ui welcomepage N`): the page the welcome opens at.
    @MainActor static var benchPage = 0
    @State private var began = false

    /// Moyur: the page alone, the column folded away behind its button,
    /// as the welcome is left.
    @State private var bare = false

    private var pages: Int { 8 }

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
                    case 0: welcome
                    case 1: dial
                    case 2: hold
                    case 3: look
                    case 4: moves
                    case 5: tour
                    case 6: bring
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
            // Shown again after an update: the layout as it is now.
            bare = prefs.sidebar && browser.folded
        }
        .onDisappear { WelcomeMusic.shared.stop() }
    }

    // MARK: - the pages

    private var welcome: some View {
        VStack(spacing: 22) {
            DrawnMark(size: 88)
            VStack(spacing: 10) {
                Text("Moyur")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(Palette.ink)
                Text(L.t("wiz.hello.line"))
                    .font(.system(size: 14.5))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 400)
            }
            language
                .padding(.top, 10)
        }
    }

    /// How much to see: the dial's five stops, turned as they are picked.
    private var dial: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading(L.t("wiz.dial.title"), L.t("wiz.dial.line"))
            DialStops(browser: browser)
            // What the stop picked does; before one is, what Calm does,
            // which is how Moyur starts, without claiming it was picked.
            let picked = DockStore.shared.stop
            let stop = picked ?? .calm
            HStack(spacing: 8) {
                if picked != nil { ChosenEye(size: 10) }
                Text("\(stop.title): \(L.t("stop.\(stop.rawValue)Note"))")
                    .font(.system(size: 13))
                    .foregroundStyle(picked != nil ? Palette.ink : Palette.muted)
            }
            .animation(Motion.settle, value: stop)
        }
    }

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
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 4), spacing: 14) {
                ForEach(store.themes.prefix(8)) { theme in
                    ThemeCard(theme: theme, chosen: store.chosenID == theme.id) { store.select(theme.id) }
                }
            }
            Text(L.t("wiz.look.more"))
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
        }
    }

    /// Everyday moves: four small scenes, each tried right there.
    private var moves: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading(L.t("moves.title"), L.t("moves.line"))
            WelcomeMoves()
        }
    }

    /// What Moyur can do: eight things worth knowing, each with its way in.
    private var tour: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading(L.t("wiz.tour.title"), L.t("feat.line"))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                Feature(icon: "timer", title: L.t("tour.focus.title"), line: L.t("tour.focus.line"), key: nil)
                Feature(icon: "doc.plaintext", title: L.t("tour.read.title"), line: L.t("tour.read.line"),
                        key: ShortcutStore.shared.key(for: "view.reader")?.display)
                Feature(icon: "square.stack.3d.up", title: L.t("feat.groups.title"), line: L.t("feat.groups.line"),
                        key: ShortcutStore.shared.key(for: "tabs.tidy")?.display)
                Feature(icon: "camera.viewfinder", title: L.t("feat.capture.title"), line: L.t("feat.capture.line"),
                        key: ShortcutStore.shared.key(for: "view.captureWhole")?.display)
                Feature(icon: "play.circle", title: L.t("tour.media.title"), line: L.t("tour.media.line"), key: nil)
                Feature(icon: "app.dashed", title: L.t("feat.apps.title"), line: L.t("feat.apps.line"), key: nil)
                Feature(icon: "command", title: L.t("tour.keys.title"), line: L.t("tour.keys.line"),
                        key: ShortcutStore.shared.key(for: "view.shortcuts")?.display)
                Feature(icon: "shield", title: L.t("feat.shield.title"), line: L.t("feat.shield.line"), key: nil)
            }
        }
    }

    /// The last touches: iCloud and Handoff, and the default browser.
    private var lastTouches: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading(L.t("wiz.finish.title"), L.t("wiz.finish.line"))
            devices
            HStack(spacing: 12) {
                if isDefault {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .medium))
                        Text(L.t("wiz.isDefault"))
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink)
                } else {
                    Big(L.t("wiz.default")) {
                        asked = true
                        Links.becomeDefault { _ in isDefault = Links.isDefault }
                    }
                    if asked, !isDefault {
                        Text("macOS asks in its own dialog")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.faint)
                    }
                }
            }
            .animation(Motion.settle, value: isDefault)
            Text(L.t("wiz.replay"))
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
            reports
        }
    }

    /// Usage reports, said before anything goes (UsageReports.swift):
    /// Start Browsing accepts; Settings › Privacy turns them off.
    private var reports: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Moyur sends anonymous usage and crash reports once a week: your Mac's kind, its settings, which features you use. Never pages, addresses or anything you type.")
                .fixedSize(horizontal: false, vertical: true)
            // One sentence, the policy a link in it, opened in a tab.
            Text("By continuing you accept the [Privacy Policy](https://moyur.saswatasg.com/privacy#usage). Off in Settings › Privacy and passwords.")
                .tint(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.openURL, OpenURLAction { url in
                    _ = browser.open(url, foreground: true)
                    return .handled
                })
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Palette.muted)
        .frame(maxWidth: 440, alignment: .leading)
    }

    /// Moyur: the language of Moyur's own words, from the first page.
    private var language: some View {
        HStack(spacing: 10) {
            Image(systemName: "character.bubble")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.muted)
            Text("Language")
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            Picker("", selection: Binding(get: { DockStore.shared.language }, set: { DockStore.shared.speak($0) })) {
                LanguageChoices()
            }
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: 440)
    }

    /// Sync with iCloud and Handoff, in sight before anything starts.
    private var devices: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 14) {
                Choice("Sync with iCloud", "Open tabs, pins, spaces, bookmarks and a few settings, on your other Macs. End-to-end encrypted, in your own iCloud.", on: $syncs, plain: true)
                Rule(inset: 0)
                Choice("Handoff", "The page in front shows up on your iPhone and iPad.", on: $handsOff, plain: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            // The step's own line says nothing starts until it is left.
            Text("Both are in Settings › Sync and backup.")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.muted)
                .padding(.horizontal, 4)
        }
        .frame(maxWidth: 440)
    }

    private var bring: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Bring things over", "Passwords go into your keychain, bookmarks into the menu, and history means the address field already knows where you go. Nothing in the other browser changes.")

            let sources = ImportSource.installed()
            let unreadable = Chromium.unreadable()
            if sources.isEmpty {
                if unreadable.isEmpty {
                    Text("No other browser found on this Mac, so nothing to bring")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    if sources.count > 1 {
                        Segmented(
                            options: sources.map { ($0, $0.name) },
                            selection: Binding(get: { source ?? sources[0] }, set: {
                                if source != $0 { picks = [:]; opened = nil }
                                source = $0
                            })
                        )
                    } else {
                        Text("From \(sources[0].name)")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.muted)
                    }
                    // What can come from it at all; spaces and open tabs
                    // are in the full sheet (File › Bring Things Over…).
                    Text("\((source ?? sources[0]).name) can bring: \((source ?? sources[0]).canBringLine.lowercased())")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.faint)
                    if importsPasswords {
                        Choice("Passwords", "macOS will ask once for that browser's keychain key", on: $wantsPasswords,
                               chooser: chooser(.passwords, source ?? sources[0], on: wantsPasswords))
                        chosenList(.passwords, source ?? sources[0])
                    } else {
                        Text((source ?? sources[0]).passwordsInPasswordsApp
                             ? "\((source ?? sources[0]).name) keeps passwords in the Passwords app: export them there, then bring in the file below."
                             : "Passwords from \((source ?? sources[0]).name) aren't supported yet.")
                            .font(.system(size: 13)).foregroundStyle(Palette.muted)
                    }
                    Choice("Bookmarks", "Folders and all, behind the bookmark button", on: $wantsBookmarks,
                           chooser: chooser(.bookmarks, source ?? sources[0], on: wantsBookmarks))
                    chosenList(.bookmarks, source ?? sources[0])
                    Choice("History", "The last few thousand places, for finishing addresses", on: $wantsHistory,
                           chooser: chooser(.history, source ?? sources[0], on: wantsHistory))
                    chosenList(.history, source ?? sources[0])
                }

                HStack(spacing: 12) {
                    Big(bringing ? "Bringing…" : "Bring them in", filled: true) { bringAll() }
                        .disabled(bringing || brought != nil || !((importsPasswords && wantsPasswords && gives(.passwords, source ?? sources[0]))
                                                                    || (wantsHistory && gives(.history, source ?? sources[0]))
                                                                    || (wantsBookmarks && gives(.bookmarks, source ?? sources[0]))))
                    if bringing { Ring(size: 10) }
                    if let brought {
                        Text(brought)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.muted)
                            .transition(.opacity)
                    }
                }
                .animation(Motion.settle, value: brought)
            }

            if !unreadable.isEmpty {
                Text(unreadable.map(\.message).joined(separator: "\n"))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Safari, a browser on another Mac, one Moyur can't read: what
            // it exported, bookmarks, passwords or Safari's own ZIP.
            Pill("From a file another browser exported…") { browser.importFile() }

            // Welcome back: Moyur on another Mac, through iCloud as this
            // welcome is left, or from a backup now (Backup.swift).
            VStack(alignment: .leading, spacing: 10) {
                Text(syncs
                     ? "Had Moyur on another Mac? Sync with iCloud is on, so its pins, bookmarks, history, themes and settings come here once you start browsing. Or restore a backup you made there."
                     : "Had Moyur on another Mac? Turn on Sync with iCloud on the first page and its pins, bookmarks, history, themes and settings come here. Or restore a backup you made there.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Pill("Restore a Moyur backup…") {
                    BackupPanel.restore(browser) {
                        SyncDefault.welcomeLeft(sync: syncs, handoff: handsOff, prefs: prefs, icloud: ICloudSync.shared)
                        prefs.welcomed = true
                        Self.editionSeen()
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private var hold: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading(L.t("layout.title"), L.t("layout.change"))
            HStack(spacing: 12) {
                Way(title: L.t("layout.side"), note: L.t("layout.sideNote"), sidebar: true, glyph: prefs.glyph, chosen: prefs.sidebar && !bare) {
                    bare = false
                    withAnimation(Motion.glide) { prefs.sidebar = true }
                }
                Way(title: L.t("layout.top"), note: L.t("layout.topNote"), sidebar: false, glyph: prefs.glyph, chosen: !prefs.sidebar) {
                    bare = false
                    withAnimation(Motion.glide) { prefs.sidebar = false }
                }
                Way(title: L.t("layout.page"), note: L.t("layout.pageNote"), sidebar: true, bare: true, glyph: prefs.glyph, chosen: bare) {
                    bare = true
                    withAnimation(Motion.glide) { prefs.sidebar = true }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Text("Tabs wear")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                Segmented(options: Glyph.allCases.map { ($0, $0.title) }, selection: $prefs.glyph)
            }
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
            if page < pages - 1 {
                Button(L.t("wiz.skip")) { finish() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
            }
            Big(page < pages - 1 ? L.t("wiz.continue") : L.t("wiz.start"), filled: true) {
                if page < pages - 1 { forward = true; page += 1 } else { finish() }
            }
            .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: 520)
    }

    // MARK: - doing

    private func bringAll() {
        guard let source = source ?? ImportSource.installed().first else { return }
        // The profile used most recently, without asking: the sheet in
        // Settings › Privacy › Passwords is where another is chosen.
        let profile = source.usual
        let picked = picks
        bringing = true
        var lines: [String] = []
        let group = DispatchGroup()
        if wantsPasswords && source.importsPasswords && gives(.passwords, source) {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let outcome = Result { try source.read(profile: profile) }
                DispatchQueue.main.async {
                    if case .failure(let error) = outcome { UsageReports.shared.problem("import", error) }
                    switch outcome {
                    case .success(let all):
                        let found = ImportLists.pruned(all, picked[.passwords] ?? ImportPick())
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
        if wantsBookmarks && gives(.bookmarks, source) {
            lines.append("\(browser.takeBookmarks(from: source, profile: profile, pick: picked[.bookmarks] ?? ImportPick()).added) bookmarks")
        }
        if wantsHistory && gives(.history, source) {
            group.enter()
            browser.takePlaces(from: source, profile: profile, pick: picked[.history] ?? ImportPick()) { count in
                lines.append("\(count) places")
                group.leave()
            }
        }
        group.notify(queue: .main) {
            bringing = false
            brought = lines.joined(separator: " · ")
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
        // Just the page: the column folds away once the welcome has gone,
        // its Show Tabs button on the edge.
        if bare, !browser.folded {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { if !browser.folded { browser.toggleFold() } }
        }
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

    /// One thing Moyur can do: its icon, its name, a line, and its key.
    private struct Feature: View {
        let icon: String
        let title: String
        let line: String
        let key: String?

        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.ink)
                        if let key {
                            Text(key)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Palette.muted)
                                .padding(.horizontal, 4)
                                .frame(height: 16)
                                .background(Palette.wash, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                    Text(line)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        }
    }

    /// The mark alone, at whatever height the page wants — no plate behind
    /// it, the same as everywhere else it's drawn.
    private struct Plate: View {
        let size: CGFloat
        var body: some View {
            // In the theme's accent and highlight: teal and gold in Moyur's own.
            MoyurMark()
                .frame(height: size * 0.56)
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

    private func listKey(_ kind: ImportKind, _ source: ImportSource) -> String { "\(source.id)#\(kind.rawValue)" }

    /// Whether a kind brings anything once its list has had its say.
    private func gives(_ kind: ImportKind, _ source: ImportSource) -> Bool {
        guard let rows = lists[listKey(kind, source)] else { return true }
        return rows.isEmpty || rows.chosen(by: picks[kind] ?? ImportPick()) > 0
    }

    /// Choose, beside a kind's switch while it is on.
    private func chooser(_ kind: ImportKind, _ source: ImportSource, on: Bool) -> AnyView? {
        guard on else { return nil }
        let key = listKey(kind, source)
        let rows = lists[key]
        return AnyView(ChooseButton(chosen: rows?.chosen(by: picks[kind] ?? ImportPick()), total: rows?.leaves.count,
                                    open: opened == kind) {
            withAnimation(Motion.settle) { opened = opened == kind ? nil : kind }
            guard lists[key] == nil else { return }
            let profile = source.usual
            DispatchQueue.global(qos: .userInitiated).async {
                let rows = ImportLists.load(kind, from: source, profile: profile, preview: nil)
                DispatchQueue.main.async { lists[key] = rows }
            }
        })
    }

    /// A kind's list, under its line, while open: shorter than the sheet's.
    @ViewBuilder
    private func chosenList(_ kind: ImportKind, _ source: ImportSource) -> some View {
        if opened == kind {
            if let rows = lists[listKey(kind, source)] {
                PickList(rows: rows, pick: Binding(get: { picks[kind] ?? ImportPick() }, set: { picks[kind] = $0 }),
                         maxRows: 5, inset: 0)
                    .transition(.opacity)
            } else {
                HStack(spacing: 8) {
                    Ring(size: 10)
                    Text("Reading…").font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
            }
        }
    }

    private struct Choice: View {
        let title: String
        let detail: String
        @Binding var on: Bool
        /// The line under in the darker grey, for one that must be read.
        var plain = false
        /// Choose, for a kind that opens into a list.
        var chooser: AnyView? = nil

        init(_ title: String, _ detail: String, on: Binding<Bool>, plain: Bool = false, chooser: AnyView? = nil) {
            self.title = title
            self.detail = detail
            _on = on
            self.plain = plain
            self.chooser = chooser
        }

        var body: some View {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13.5)).foregroundStyle(Palette.ink)
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(plain ? Palette.muted : Palette.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if let chooser { chooser }
                Switch(on: $on)
            }
        }
    }

    /// One of the three ways, as a small drawing of the window.
    private struct Way: View {
        let title: String
        var note: String = ""
        let sidebar: Bool
        /// Moyur: the page alone, with the button that brings the tabs.
        var bare = false
        let glyph: Glyph
        let chosen: Bool
        let pick: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: pick) {
                VStack(alignment: .leading, spacing: 10) {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.ground)
                        if bare {
                            ZStack(alignment: .leading) {
                                VStack(alignment: .leading, spacing: 5) {
                                    RoundedRectangle(cornerRadius: 2).fill(Palette.faint).frame(width: 60, height: 6)
                                    RoundedRectangle(cornerRadius: 2).fill(Palette.hover).frame(width: 90, height: 5)
                                    RoundedRectangle(cornerRadius: 2).fill(Palette.hover).frame(width: 76, height: 5)
                                }
                                .padding(.leading, 22)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(Palette.ground)
                                    .overlay(Image(systemName: "sidebar.left").font(.system(size: 6.5, weight: .semibold)).foregroundStyle(Palette.muted))
                                    .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                                    .frame(width: 11, height: 22)
                                    .padding(.leading, 4)
                            }
                        } else if sidebar {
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
                                // Three, narrower: three ways now share the width.
                                ForEach(0..<3, id: \.self) { i in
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
                // From nothing to all the room there is, so the three share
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
