import SwiftUI

/// Bringing things over from another browser, all in one place: which
/// browser, which of its profiles, and what of it. Opened from Settings ›
/// Passwords and from Bring in… in Bookmarks and Passwords; the Welcome has
/// the short version of it. From Settings › Tools › Extensions it opens on the
/// extensions alone.
///
/// What each browser holds is counted as the sheet opens, off the main
/// thread and from its files alone — no key is asked for and nothing is
/// decrypted, so nothing prompts until Bring them in is pressed. Then macOS
/// asks once for that browser's key, if it keeps one.
///
/// Everything starts ticked. Each kind opens into its list (ImportPicks),
/// to leave out single sites, bookmarks, folders, extensions, tabs or
/// spaces. A file another browser exported is read first and shown here the
/// same way (Browser.FileReview).
struct ImportPanel: View {
    @ObservedObject var browser: Browser

    @State private var sources: [ImportSource] = []
    @State private var unreadable: [Chromium.Unavailable] = []
    @State private var folderError: String?
    @State private var looking = true
    @State private var pick: ImportSource?
    /// Each browser's profiles, and the one used most recently.
    @State private var profiles: [String: [ImportSource.Profile]] = [:]
    @State private var usual: [String: String] = [:]
    /// The profile chosen for a browser, where it isn't the usual one:
    /// a folder's name, or "" for all of them.
    @State private var chosen: [String: String] = [:]
    @State private var previews: [String: ImportSource.Preview] = [:]

    @State private var wantsPasswords = true
    @State private var wantsBookmarks = true
    @State private var wantsHistory = true
    @State private var wantsExtensions = true
    /// A browser's open tabs and tab groups (see takeSession).
    @State private var wantsTabs = true
    /// What of each kind was left out in its list, for the browser and
    /// profile chosen; all of it until something is unticked.
    @State private var picks: [ImportKind: ImportPick] = [:]
    /// The kind whose list is open: one at a time.
    @State private var opened: ImportKind?
    /// Each kind's list, by browser, profile and kind, read when first opened.
    @State private var lists: [String: [PickRow]] = [:]
    /// A file's kinds that are on, what of each was left out, and the list
    /// open, while a file waits here (Browser.FileReview).
    @State private var fileWants: Set<ImportKind> = [.bookmarks, .history, .passwords]
    @State private var filePicks: [ImportKind: ImportPick] = [:]
    @State private var fileOpened: ImportKind?
    /// What came from this browser before goes, and its bookmarks come
    /// fresh. Off unless asked for; passwords are never taken out.
    @State private var replaceBookmarks = false
    /// Arc's or Zen's spaces, their pinned tabs, and Arc's favourites or
    /// Zen's Essentials (see takeArc).
    @State private var wantsArc = true
    /// How many spaces and pinned things Arc or Zen has, by browser and profile.
    @State private var arcCounts: [String: (spaces: Int, pinned: Int)] = [:]
    /// Opened for the extensions: the first browser counted with some is
    /// picked, until you pick one yourself.
    @State private var forExtensions = false
    @State private var bringing = false
    @State private var brought: [Said]?
    /// Whether that import left any bookmarks behind, which is what the
    /// offer to show the bar is for.
    @State private var marksLanded = false
    /// The steps for exporting from Safari, shown when asked.
    @State private var safariSteps = false

    /// A probe's: the kind whose list opens as the sheet does.
    static var benchOpens: ImportKind?

    struct Said: Hashable {
        let ok: Bool
        let text: String
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Nothing in the other browser changes. Passwords go into your keychain.")
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.muted)

            if let review = browser.fileReview {
                fileOptions(review)
            } else if looking {
                HStack(spacing: 8) {
                    Ring(size: 10)
                    Text("Looking on this Mac…").font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
            } else if sources.isEmpty {
                Card { Nothing(unreadable.isEmpty ? "No other browser found on this Mac." : "Choose a browser's data folder below to allow Moyur to read it.") }
            } else {
                Caption("On this Mac")
                Card {
                    ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                        if index > 0 { Rule() }
                        Row(name: source.name, detail: detail(of: source), can: source.canBringLine, chosen: pick == source) {
                            guard !bringing else { return }
                            if pick != source {
                                picks = [:]
                                opened = nil
                            }
                            pick = source
                            replaceBookmarks = false
                            forExtensions = false
                            brought = nil
                        }
                    }
                }
            }

            if browser.fileReview == nil {
                notes

                if let source = pick {
                    options(for: source)
                }
            }
        }
    }

    var body: some View {
        Plate("Bring things over", width: 580, close: { browser.bringingIn = nil }) {
            // As tall as it needs to be, and scrolling past what the window
            // can hold: many browsers, or a small window.
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
                    .scrollBounceBehavior(.basedOnSize)
            }
        } foot: {
            VStack(alignment: .leading, spacing: 10) {
                if let brought {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(brought, id: \.self) { said in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: said.ok ? "checkmark" : "exclamationmark.circle")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(said.ok ? Palette.ink : Palette.muted)
                                    .frame(width: 12)
                                Text(said.text)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(said.ok ? Palette.ink : Palette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .transition(.opacity)
                }
                HStack(spacing: 8) {
                    if brought != nil {
                        Pill("Show bookmarks") { browser.lead(to: InternalPage(.bookmarks)) }
                        // The bar is off until it is asked for, and nobody asks
                        // for a row that has nothing in it. Bookmarks having just
                        // arrived is the one moment it is worth offering; the
                        // bar comes in above this page, where it is seen.
                        if marksLanded, !browser.prefs.bookmarksBar {
                            Pill("Show the bookmarks bar") {
                                withAnimation(Motion.glide) { browser.prefs.bookmarksBar = true }
                            }
                        }
                        Pill("Show passwords") { browser.lead(to: InternalPage(.passwords)) }
                    } else if let review = browser.fileReview {
                        Pill(bringing ? "Bringing…" : "Bring them in", filled: true) { bring(review) }
                            .disabled(bringing || !gives(review))
                        if bringing { Ring(size: 10) }
                        TextAction("Cancel") { browser.fileReview = nil }
                            .disabled(bringing)
                    } else if let source = pick {
                        Pill(bringing ? "Bringing…" : "Bring them in", filled: true) { bring(from: source) }
                            .disabled(bringing || !((wantsPasswords && gives(.passwords, source)) || (wantsBookmarks && gives(.bookmarks, source))
                                                     || (wantsHistory && gives(.history, source))
                                                     || (wantsExtensions && !fresh(source).isEmpty && gives(.extensions, source))
                                                     || (wantsArc && arcCounts[key(source, profile(of: source))] != nil && gives(.spaces, source))
                                                     || (wantsTabs && bringsTabs(source) && gives(.tabs, source))))
                        if bringing { Ring(size: 10) }
                    }
                    Spacer(minLength: 8)
                    Pill("File…") { browser.importFile() }
                        .disabled(bringing)
                }
            }
        }
        .animation(Motion.settle, value: brought)
        .animation(Motion.settle, value: pick)
        .animation(Motion.settle, value: opened)
        .animation(Motion.settle, value: fileOpened)
        // A file newly read to choose from starts with all of it ticked.
        .onChange(of: browser.fileReview?.id) { _, id in
            guard id != nil else { return }
            brought = nil
            fileWants = [.bookmarks, .history, .passwords]
            filePicks = [:]
            fileOpened = nil
        }
        .onAppear {
            if browser.bringingExtensions {
                browser.bringingExtensions = false
                forExtensions = true
                wantsExtensions = true
                wantsPasswords = false
                wantsBookmarks = false
                wantsHistory = false
                wantsTabs = false
            }
            look()
            if Store.testing, let kind = Self.benchOpens {
                Self.benchOpens = nil
                opened = kind
            }
        }
        .onChange(of: previews) { _, _ in
            if let kind = opened, let source = pick, lists[listKey(source, kind)] == nil,
               previews[key(source, profile(of: source))] != nil {
                loadList(kind, of: source)
            }
            guard forExtensions, let pick, fresh(pick).isEmpty,
                  let other = sources.first(where: { !fresh($0).isEmpty }) else { return }
            self.pick = other
        }
        // Asked for again at another browser while still open.
        .onChange(of: browser.bringingIn) { _, name in
            guard !bringing, let found = sources.first(where: { $0.name == name }) else { return }
            pick = found
            brought = nil
        }
    }

    /// What Arc's side of the import will do, which depends on whether pinned
    /// rows are on: with them on, the pages Arc keeps loose become rows under
    /// the pins and the ones it filed stay tabs in a group of that folder's
    /// name, so that neither the keeping nor the folder is lost.
    private func arcDetail(_ arc: (spaces: Int, pinned: Int), _ source: ImportSource) -> String {
        let spaces = arc.spaces == 1 ? "1 space" : "\(arc.spaces) spaces"
        let favourites = source.name == "Zen" ? "Essentials" : "favourites"
        // Counted only once its key is handed over, on Bring them in.
        let head = source.sidebarAsksKey
            ? "Its spaces, pinned tabs and folders, read with \(source.name)'s key when you bring them in — each a space here, the \(favourites) as pins"
            : "\(spaces), \(arc.pinned) pinned — each a space here, the \(favourites) as pins"
        if browser.prefs.listsPins && browser.prefs.pinFolders {
            return head + ", its pinned pages as rows under them, in its folders as folders of rows"
        }
        return browser.prefs.listsPins
            ? head + ", its pinned pages as rows under them, and the ones it filed in a folder as tabs in a group of that name"
            : head + ", its pinned tabs asleep in it"
    }

    /// Whether Arc's own spaces are coming over: they hold its tabs, which
    /// its session file holds again, so its open tabs then stay behind.
    /// Zen's open tabs leave its pins out, so both can come.
    private func takesArc(_ source: ImportSource) -> Bool {
        wantsArc && source.sessionRepeatsSpaces && arcCounts[key(source, profile(of: source))] != nil
    }

    /// Whether the open tabs switch, on, would bring anything.
    private func bringsTabs(_ source: ImportSource) -> Bool {
        (previews[key(source, profile(of: source))]?.session.tabs ?? 0) > 0 && !takesArc(source)
    }

    /// What the open tabs side of the import will do.
    private func tabsDetail(_ preview: ImportSource.Preview?, _ source: ImportSource) -> String {
        guard let session = preview?.session, session.tabs > 0 else { return "None open in \(source.name)" }
        if takesArc(source) { return "They come with Arc's spaces; turn those off to bring its open tabs instead" }
        func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(one)s" }
        let tabs = session.found > session.tabs
            ? "The first \(session.tabs.formatted()) of \(session.found.formatted()) tabs" : count(session.tabs, "tab")
        let groups = session.groups.isEmpty ? "" : " in \(count(session.groups.count, "group"))"
        if case .mozilla(let mozilla) = source, mozilla.keepsSpaces {
            return "\(tabs)\(groups) — asleep, each in the space of its Zen space's name or else this one; its pinned tabs come with its spaces"
        }
        return "\(tabs)\(groups) — asleep at the end of this space, pinned tabs as pins"
    }

    /// Safari, and browsers on this Mac with nothing where their data should
    /// be: said by name rather than left out.
    @ViewBuilder
    private var notes: some View {
        if ImportSource.safari || !unreadable.isEmpty || folderError != nil {
            VStack(alignment: .leading, spacing: 4) {
                if ImportSource.safari {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Safari — macOS keeps its files from other apps, so it comes over from a file it exports.")
                        Spacer(minLength: 4)
                        Pill(safariSteps ? "Hide" : "How") { withAnimation(Motion.settle) { safariSteps.toggle() } }
                    }
                    if safariSteps {
                        Text("In Safari, choose File › Export Browsing Data to File…, keep Bookmarks, History and Passwords, and save. Then press File… below and choose the ZIP it made.")
                            .foregroundStyle(Palette.muted)
                            .transition(.opacity)
                    }
                }
                ForEach(unreadable.indices, id: \.self) { index in
                    let missing = unreadable[index]
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(missing.message)
                        Spacer(minLength: 4)
                        Pill("Choose folder…") { chooseFolder(for: missing.source) }
                    }
                }
                if let folderError {
                    Text(folderError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 2)
        }
    }

    /// macOS protects another app's data. Choosing its folder in the system
    /// panel grants this browser access without asking for Full Disk Access.
    private func chooseFolder(for source: Chromium.Source) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = source.root.deletingLastPathComponent()
        panel.message = "Choose \(source.name)'s browser data folder"
        panel.prompt = "Use Folder"
        panel.begin { answer in
            guard answer == .OK, let folder = panel.url else { return }
            looking = true
            DispatchQueue.global(qos: .userInitiated).async {
                var selected = source
                selected.rootOverride = folder.resolvingSymlinksInPath()
                let found = !selected.profiles.isEmpty
                DispatchQueue.main.async {
                    guard found else {
                        looking = false
                        folderError = "No browser profile was found in \(folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")). Choose the folder that contains Default or Profile 1."
                        return
                    }
                    Chromium.useForSession(folder, for: source)
                    folderError = nil
                    previews = [:]
                    profiles = [:]
                    usual = [:]
                    look()
                }
            }
        }
    }

    private func options(for source: ImportSource) -> some View {
        let preview = previews[key(source, profile(of: source))]
        let extensions = fresh(source)
        return Card {
            if case .chromium(let chromium) = source,
               let root = Chromium.chosenRoot(for: chromium.name), !Store.testing {
                Text("From \(root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .textSelection(.enabled)
                Rule()
            }
            if let record = ImportRecords.of(source.name) {
                Line("Brought before", broughtBefore(record)) { EmptyView() }
                Rule()
            }
            if let choices = profiles[source.id], choices.count > 1 {
                Line("Profile") {
                    Picker("", selection: Binding(
                        get: { chosen[source.id] ?? usual[source.id] ?? "" },
                        set: { value in
                            chosen[source.id] = value
                            brought = nil
                            picks = [:]
                            opened = nil
                            count(source)
                        }
                    )) {
                        ForEach(choices) { profile in
                            Text(profile.id == usual[source.id] ? "Most recent: \(profile.name)" : profile.name).tag(profile.id)
                        }
                        Divider()
                        Text("All profiles").tag("")
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                Rule()
            }
            // A kind the browser has none of is said so, and can't be picked.
            Line("Passwords", !source.importsPasswords ? (!source.passwordsInPasswordsApp ? "Not supported for \(source.name)"
                                                          : "\(source.name) keeps them in the Passwords app: export them from there and bring in the CSV file") : preview?.passwords == 0 ? "None in \(source.name)" : source.asksForKey
                 ? "macOS asks once for \(source.name)'s keychain key"
                 : "Read from \(source.name)'s own files, unless it has a primary password") {
                chooser(.passwords, of: source, on: wantsPasswords && source.importsPasswords && (preview?.passwords ?? 0) > 0)
                option($wantsPasswords, none: !source.importsPasswords || preview?.passwords == 0)
            }
            chosenList(.passwords, of: source)
            Rule()
            Line("Bookmarks", preview?.bookmarks == 0 ? "None in \(source.name)" : "In a “\(source.name)” folder, or at the top if you have none yet") {
                chooser(.bookmarks, of: source, on: wantsBookmarks && (preview?.bookmarks ?? 0) > 0)
                option($wantsBookmarks, none: preview?.bookmarks == 0)
            }
            chosenList(.bookmarks, of: source)
            // Brought before: only what is new comes, unless what came from
            // it last time is to go first. An import from before this was
            // kept has nothing recorded, and nothing is guessed at.
            if wantsBookmarks, preview?.bookmarks != 0, let record = ImportRecords.of(source.name) {
                Rule()
                let recorded = !record.bookmarkIDs.isEmpty
                Line("Replace what came from \(source.name) before",
                     recorded ? "Its bookmarks from \(record.date.formatted(.dateTime.day().month())) go, and these come fresh; passwords only ever add"
                              : "Nothing recorded from \(source.name) yet — only what is new comes") {
                    option($replaceBookmarks, none: !recorded)
                }
            }
            Rule()
            Line("History", preview?.places == 0 ? "None in \(source.name)" : "The last \((preview.map { $0.places } ?? 3000).formatted()) places") {
                chooser(.history, of: source, on: wantsHistory && (preview?.places ?? 0) > 0)
                option($wantsHistory, none: preview?.places == 0)
            }
            chosenList(.history, of: source)
            // Its open tabs and tab groups, asleep at the end of this space.
            if source.readsOpenTabs {
                Rule()
                Line("Open tabs & tab groups", tabsDetail(preview, source)) {
                    chooser(.tabs, of: source, on: wantsTabs && bringsTabs(source))
                    option($wantsTabs, none: !bringsTabs(source))
                }
                chosenList(.tabs, of: source)
            }
            // Arc's own, or Zen's: its spaces, what is pinned in them, its
            // favourites or Essentials.
            if let arc = arcCounts[key(source, profile(of: source))], arc.spaces + arc.pinned > 0 {
                Rule()
                Line("Spaces and pinned tabs", arcDetail(arc, source)) {
                    // Dia's are behind its key: chosen only after it is given.
                    chooser(.spaces, of: source, on: wantsArc && !source.sidebarAsksKey)
                    Switch(on: $wantsArc)
                }
                chosenList(.spaces, of: source)
                // Pinned pages only keep their shape as pinned rows, and
                // those are off until asked for. This is the moment someone
                // would ask, so the sheet offers the switch here, once, rather
                // than bringing them in as tabs and leaving the setting to be
                // found afterwards.
                if wantsArc, arc.pinned > 0, !browser.prefs.listsPins {
                    Rule()
                    Line("Keep them as pinned rows",
                         "As in \(source.name): each pinned page a row with its name, under your pins. Turned on, it stays in Settings › Tabs and windows › Pinned rows"
                         + (browser.prefs.sidebar ? "" : "; rows show with the tabs down the side")) {
                        Pill("Turn on pinned rows") {
                            withAnimation(Motion.glide) { browser.prefs.listsPins = true }
                        }
                    }
                }
                // Its folders, as folders of rows rather than tab groups:
                // offered here, the moment they would be wanted, as the rows are.
                if wantsArc, arc.pinned > 0, browser.prefs.listsPins, !browser.prefs.pinFolders {
                    Rule()
                    Line("Keep its folders as folders",
                         "As in \(source.name): each folder of pinned pages a folder of rows, nested as it was, rather than a tab group. Turned on, it stays in Settings › Tabs and windows › Folders in pinned rows") {
                        Pill("Turn on folders") {
                            withAnimation(Motion.glide) { browser.prefs.pinFolders = true }
                        }
                    }
                }
            }
            if !extensions.isEmpty {
                Rule()
                Line("Extensions", "\(extensions.count) found — installed fresh from the Chrome Web Store, you say yes to each one") {
                    chooser(.extensions, of: source, on: wantsExtensions)
                    Switch(on: $wantsExtensions)
                }
                chosenList(.extensions, of: source)
            }
        }
    }

    // MARK: - counting

    private func key(_ source: ImportSource, _ profile: String?) -> String {
        "\(source.id)/\(profile ?? "")"
    }

    /// The profile to read: the one chosen, or the one used most recently;
    /// nil for all of them.
    private func profile(of source: ImportSource) -> String? {
        let id = chosen[source.id] ?? usual[source.id] ?? ""
        return id.isEmpty ? nil : id
    }

    private func detail(of source: ImportSource) -> String {
        guard let preview = previews[key(source, profile(of: source))] else { return "Counting…" }
        func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(one)s" }
        var parts: [String] = []
        if let choices = profiles[source.id], choices.count > 1 { parts.append("\(choices.count) profiles") }
        // What it has; a kind it has none of isn't worth a word.
        for (n, one) in [(preview.bookmarks, "bookmark"), (preview.places, "place"), (preview.passwords, "password")] where n > 0 {
            parts.append(count(n, one))
        }
        if preview.session.found > 0 { parts.append(count(preview.session.found, "open tab")) }
        if let arc = arcCounts[key(source, profile(of: source))], arc.spaces > 0, !source.sidebarAsksKey {
            parts.append(count(arc.spaces, "space"))
        }
        if let record = ImportRecords.of(source.name) {
            parts.append("brought \(record.date.formatted(.dateTime.day().month()))")
        }
        return parts.isEmpty ? "Nothing to bring in" : parts.joined(separator: " · ")
    }

    /// What was brought from it before, in a line: "312 bookmarks, 1,204
    /// places and 58 passwords, 27 Sep".
    private func broughtBefore(_ record: ImportRecord) -> String {
        func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(one)s" }
        let parts = [(record.bookmarks, "bookmark"), (record.places, "place"), (record.passwords, "password"),
                     (record.spaces ?? 0, "space"), (record.pinned ?? 0, "pinned tab")]
            .filter { $0.0 > 0 }.map { count($0.0, $0.1) }
        let what = parts.isEmpty ? "Nothing new" : ListFormatter.localizedString(byJoining: parts)
        return "\(what), \(record.date.formatted(.dateTime.day().month()))"
    }

    /// A kind's switch; off and out of reach when there is none of it.
    @ViewBuilder
    private func option(_ on: Binding<Bool>, none: Bool) -> some View {
        if none {
            Switch(on: .constant(false)).disabled(true).opacity(0.4)
        } else {
            Switch(on: on)
        }
    }

    /// The store extensions it has that aren't here already.
    private func fresh(_ source: ImportSource) -> [String] {
        guard #available(macOS 15.4, *), let preview = previews[key(source, profile(of: source))] else { return [] }
        let have = Set(Extensions.shared.installed.map(\.id))
        return preview.extensions.filter { !have.contains($0) }
    }

    /// Every browser on this Mac, its profiles and what each holds, found
    /// off the main thread.
    private func look() {
        let wanted = browser.bringingIn ?? ""
        DispatchQueue.global(qos: .userInitiated).async {
            let found = ImportSource.installed()
            let missing = Chromium.unreadable()
            let lists = found.map { ($0.id, $0.profiles, $0.usual) }
            DispatchQueue.main.async {
                sources = found
                unreadable = missing
                for (id, list, most) in lists {
                    profiles[id] = list
                    usual[id] = most
                }
                pick = found.first { $0.name == wanted } ?? found.first
                looking = false
                found.forEach(count)
            }
        }
    }

    /// What a browser holds in the profile chosen for it, unless counted
    /// already.
    private func count(_ source: ImportSource) {
        let profile = profile(of: source)
        let key = key(source, profile)
        guard previews[key] == nil else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let preview = source.preview(profile: profile)
            let arc = source.arcCounts(profile: profile)
            DispatchQueue.main.async {
                if let arc { arcCounts[key] = arc }
                previews[key] = preview
            }
        }
    }

    // MARK: - bringing

    private func bring(from source: ImportSource) {
        // This import's own answer, not the one before it in the same sheet.
        marksLanded = false
        let profile = profile(of: source)
        let extensions = wantsExtensions ? ImportLists.pruned(extensions: fresh(source), picks[.extensions] ?? ImportPick()) : []
        // A kind it has none of isn't read at all: no keychain question for
        // a browser with no passwords.
        let preview = previews[key(source, profile)]
        let passwords = wantsPasswords && source.importsPasswords && preview?.passwords != 0 && gives(.passwords, source)
        let marks = wantsBookmarks && preview?.bookmarks != 0 && gives(.bookmarks, source)
        let places = wantsHistory && preview?.places != 0 && gives(.history, source)
        let picked = picks
        bringing = true
        var said: [Int: Said] = [:]
        let group = DispatchGroup()
        if passwords {
            group.enter()
            // The one moment macOS asks for the key, if the browser keeps one.
            DispatchQueue.global(qos: .userInitiated).async {
                let outcome = Result { try source.read(profile: profile) }
                DispatchQueue.main.async {
                    if case .failure(let error) = outcome { UsageReports.shared.problem("import", error) }
                    switch outcome {
                    case .success(let all):
                        let found = ImportLists.pruned(all, picked[.passwords] ?? ImportPick())
                        let kept = browser.keep(found)
                        ImportRecords.note(source.name, passwords: kept)
                        let skipped = found.skipped > 0 ? " (\(found.skipped.formatted()) skipped: no address)" : ""
                        // Ones that didn't decrypt: said, so an import that
                        // brought nothing says why rather than "0 passwords".
                        let locked = found.undecrypted > 0
                            ? " — \(found.undecrypted.formatted()) couldn't be decrypted with \(source.name)'s key" : ""
                        said[0] = Said(ok: kept > 0 || found.undecrypted == 0,
                                       text: (kept == 1 ? "1 password" : "\(kept.formatted()) passwords") + skipped + locked)
                    case .failure(Chromium.Trouble.noPassphrase):
                        said[0] = Said(ok: false, text: "macOS didn't hand over \(source.name)'s key — allow it and try again")
                    case .failure(Mozilla.Trouble.primaryPassword):
                        said[0] = Said(ok: false, text: "\(source.name) has a primary password: export your passwords from it and bring in the CSV file")
                    case .failure:
                        said[0] = Said(ok: false, text: "No passwords readable in \(source.name)")
                    }
                    group.leave()
                }
            }
        }
        if marks {
            let (added, already, kept) = browser.takeBookmarks(from: source, profile: profile, replacing: replaceBookmarks,
                                                               pick: picked[.bookmarks] ?? ImportPick())
            marksLanded = added + already > 0
            said[1] = kept
                ? Said(ok: false, text: "Couldn't read all of \(source.name)'s bookmarks: what came from it before was kept, \(added.formatted()) new")
                : Said(ok: true, text: added == 0 && already == 0 ? "No bookmarks in \(source.name)"
                           : already == 0 ? "\(added.formatted()) bookmarks"
                           : "\(added.formatted()) new bookmarks, \(already.formatted()) already here")
        }
        if places {
            group.enter()
            browser.takePlaces(from: source, profile: profile, pick: picked[.history] ?? ImportPick()) { count in
                said[2] = Said(ok: true, text: "\(count.formatted()) places")
                group.leave()
            }
        }
        if #available(macOS 15.4, *), !extensions.isEmpty {
            // Each from the store, fresh and checked, one question at a time.
            Task { for id in extensions { await Extensions.shared.install(id: id) } }
            said[3] = Said(ok: true, text: extensions.count == 1 ? "1 extension to confirm" : "\(extensions.count) extensions to confirm")
        }
        func land(_ whole: ArcSidebar) {
            let sidebar = ImportLists.pruned(whole, picked[.spaces] ?? ImportPick())
            let (spaces, pins, tabs) = browser.takeArc(sidebar, from: source, profile: profile)
            ImportRecords.note(source.name, spaces: spaces, pinned: pins + tabs)
            func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(one)s" }
            said[4] = Said(ok: true, text: spaces + pins + tabs == 0 ? "\(source.name)'s spaces and pins were all here already"
                           : "\(count(spaces, "new space")), \(count(pins, "pin")), \(count(tabs, "pinned tab"))")
        }
        if wantsArc, arcCounts[key(source, profile)] != nil, gives(.spaces, source) {
            if source.sidebarAsksKey {
                // Dia's spaces are behind its key: read off the main thread,
                // where macOS asks for it (once, with the passwords).
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    let sidebar = source.arcSidebar(profile: profile)
                    DispatchQueue.main.async {
                        if let sidebar { land(sidebar) } else {
                            said[4] = Said(ok: false, text: "\(source.name)'s spaces couldn't be read — allow macOS to hand over its key and try again")
                        }
                        group.leave()
                    }
                }
            } else if let sidebar = source.arcSidebar(profile: profile) {
                land(sidebar)
            }
        }
        // From what was read when the sheet counted, not read again here.
        if wantsTabs, bringsTabs(source), gives(.tabs, source), let whole = preview?.session {
            let session = ImportLists.pruned(whole, picked[.tabs] ?? ImportPick())
            let got = browser.takeSession(session, from: source, profile: profile)
            func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(one)s" }
            var parts = [count(got.tabs, "open tab")]
            if got.groups > 0 { parts.append(count(got.groups, "new group")) }
            if got.pins > 0 { parts.append(count(got.pins, "pin")) }
            said[5] = Said(ok: true, text: got.tabs + got.pins == 0 ? "\(source.name)'s open tabs were all here already"
                           : parts.joined(separator: ", "))
        }
        group.notify(queue: .main) {
            bringing = false
            brought = said.keys.sorted().compactMap { said[$0] }
        }
    }

    // MARK: - choosing

    private func listKey(_ source: ImportSource, _ kind: ImportKind) -> String {
        "\(key(source, profile(of: source)))#\(kind.rawValue)"
    }

    /// Whether a kind still brings anything once its list has had its say:
    /// a list never opened leaves all of it.
    private func gives(_ kind: ImportKind, _ source: ImportSource) -> Bool {
        guard let rows = lists[listKey(source, kind)] else { return true }
        return rows.isEmpty || rows.chosen(by: picks[kind] ?? ImportPick()) > 0
    }

    private func pickBinding(_ kind: ImportKind) -> Binding<ImportPick> {
        Binding(get: { picks[kind] ?? ImportPick() }, set: { picks[kind] = $0; brought = nil })
    }

    /// Choose, beside a kind's switch while it is on and has something.
    @ViewBuilder
    private func chooser(_ kind: ImportKind, of source: ImportSource, on: Bool) -> some View {
        if on {
            let rows = lists[listKey(source, kind)]
            ChooseButton(chosen: rows?.chosen(by: picks[kind] ?? ImportPick()), total: rows?.leaves.count, open: opened == kind) {
                opened = opened == kind ? nil : kind
                if lists[listKey(source, kind)] == nil { loadList(kind, of: source) }
            }
        }
    }

    /// A kind's list, under its line, while open.
    @ViewBuilder
    private func chosenList(_ kind: ImportKind, of source: ImportSource) -> some View {
        if opened == kind {
            if let rows = lists[listKey(source, kind)] {
                PickList(rows: rows, pick: pickBinding(kind))
                    .transition(.opacity)
            } else {
                HStack(spacing: 8) {
                    Ring(size: 10)
                    Text("Reading…").font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
    }

    /// Read off the main thread: bookmarks, history and the password sites
    /// from the browser's files, the rest from what counting it read.
    private func loadList(_ kind: ImportKind, of source: ImportSource) {
        let profile = profile(of: source)
        let listKey = listKey(source, kind)
        var preview = previews[key(source, profile)]
        preview?.extensions = fresh(source)
        DispatchQueue.global(qos: .userInitiated).async {
            let rows = ImportLists.load(kind, from: source, profile: profile, preview: preview)
            DispatchQueue.main.async { lists[listKey] = rows }
        }
    }

    // MARK: - a file

    private func fileRows(_ review: Browser.FileReview, _ kind: ImportKind) -> [PickRow] {
        switch kind {
        case .bookmarks: return review.bookmarks
        case .history: return review.sites
        default: return review.passwords
        }
    }

    private func gives(_ review: Browser.FileReview) -> Bool {
        [ImportKind.bookmarks, .history, .passwords].contains { kind in
            let rows = fileRows(review, kind)
            return fileWants.contains(kind) && !rows.isEmpty && rows.chosen(by: filePicks[kind] ?? ImportPick()) > 0
        }
    }

    /// What a file holds, each kind with its switch and its list.
    private func fileOptions(_ review: Browser.FileReview) -> some View {
        let kinds: [(ImportKind, String, String)] = [
            (.bookmarks, "Bookmarks", "In a “\(review.name)” folder, or at the top if you have none yet"),
            (.history, "History", "\(review.found.places.count.formatted()) places, by site"),
            (.passwords, "Passwords", "Into your keychain, by site"),
        ].filter { !fileRows(review, $0.0).isEmpty }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Caption("From \(review.url.lastPathComponent)")
                Spacer(minLength: 8)
                TextAction("Other browsers") { browser.fileReview = nil }
                    .disabled(bringing)
            }
            Card {
                ForEach(Array(kinds.enumerated()), id: \.element.0) { index, entry in
                    let (kind, title, detail) = entry
                    let rows = fileRows(review, kind)
                    if index > 0 { Rule() }
                    Line(title, detail) {
                        if fileWants.contains(kind) {
                            ChooseButton(chosen: rows.chosen(by: filePicks[kind] ?? ImportPick()), total: rows.leaves.count,
                                         open: fileOpened == kind) {
                                fileOpened = fileOpened == kind ? nil : kind
                            }
                        }
                        Switch(on: Binding(
                            get: { fileWants.contains(kind) },
                            set: { on in
                                if on { fileWants.insert(kind) } else { fileWants.remove(kind); if fileOpened == kind { fileOpened = nil } }
                            }))
                    }
                    if fileOpened == kind {
                        PickList(rows: rows, pick: Binding(get: { filePicks[kind] ?? ImportPick() }, set: { filePicks[kind] = $0 }))
                            .transition(.opacity)
                    }
                }
            }
            if review.found.fromSafari {
                Text("Safari's export holds your passwords in the clear: delete the file once they're in.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 2)
            }
        }
    }

    private func bring(_ review: Browser.FileReview) {
        marksLanded = false
        var found = review.found
        if !fileWants.contains(.bookmarks) { found.bookmarks = [] }
        if !fileWants.contains(.history) { found.places = [] }
        if !fileWants.contains(.passwords) { found.passwords = [] }
        let picked = filePicks
        bringing = true
        Task {
            let took = await browser.takeFile(review.url, found: found, picks: picked)
            bringing = false
            marksLanded = took.bookmarks + took.already > 0
            brought = [Said(ok: !took.cancelled && !took.said.hasPrefix("That file"), text: took.said)]
            browser.fileReview = nil
        }
    }

    /// One browser to choose, and what it holds.
    private struct Row: View {
        let name: String
        let detail: String
        /// What can come from it at all (ImportSource.canBringLine).
        let can: String
        let chosen: Bool
        let pick: () -> Void
        @State private var hovering = false

        var body: some View {
            HStack(spacing: 12) {
                if chosen {
                    ChosenEye(size: 14)
                } else {
                    Circle()
                        .strokeBorder(Palette.faint, lineWidth: 1.5)
                        .frame(width: 14, height: 14)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 13)).foregroundStyle(Palette.ink)
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(Palette.muted).monospacedDigit()
                    Text(can).font(.system(size: 11)).foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(hovering ? Palette.hover : .clear)
            .contentShape(Rectangle())
            .onTapGesture(perform: pick)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }
}
