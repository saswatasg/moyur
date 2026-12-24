import SwiftUI
import AppKit
import UniformTypeIdentifiers

// Settings › Look › Theme: every theme as a small picture of the
// window wearing it, and the maker for your own. A theme is four colours
// for each look — the window, the page, the text and the accent — and the
// whole browser wears it while it is being made, so what you see is what
// you get. Yours can be shared as a small .moyurtheme file or as text.

/// The theme grid, or the maker while a theme is being made.
struct ThemeGallery: View {
    @State private var editing: ThemeRecipe?
    @State private var isNew = false
    @State private var deleting: ThemeRecipe?
    @State private var said: String?

    /// Settings, open at Appearance › Theme.
    @MainActor static func open() {
        SettingsTabs.shared.choose("moyurtheme", on: .appearance)
        guard let browser = Browsers.front else { return }
        browser.settingsPage = .appearance
        browser.show(InternalPage(.settings, SettingsPanel.Page.appearance.rawValue))
    }

    /// The same, with a new theme started.
    @MainActor static func makeNew() {
        ThemeStore.shared.wantsNew = true
        open()
    }

    var body: some View {
        let store = ThemeStore.shared
        Group {
            if let editing {
                ThemeMaker(recipe: editing, isNew: isNew) { saved in
                    if let saved {
                        store.save(saved)
                        store.select(saved.id)
                    } else {
                        store.preview(nil)
                    }
                    withAnimation(Motion.settle) { self.editing = nil }
                }
                .transition(.opacity)
            } else {
                grid(store).transition(.opacity)
            }
        }
        .onAppear { startIfAsked() }
        .onChange(of: store.wantsNew) { _, _ in startIfAsked() }
        .confirmationDialog("Delete “\(deleting?.shownName ?? "")”?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        )) {
            Button("Delete Theme", role: .destructive) {
                if let deleting { store.delete(deleting.id) }
                deleting = nil
            }
        } message: {
            Text("It can't be brought back, unless you shared it as a file.")
        }
    }

    private func startIfAsked() {
        guard ThemeStore.shared.wantsNew else { return }
        ThemeStore.shared.wantsNew = false
        start(from: ThemeStore.shared.current)
    }

    /// A new theme, starting from the colours of `base`.
    private func start(from base: MoyurTheme) {
        let name = base.group == MoyurTheme.yours ? "\(base.name) copy" : "My \(base.name)"
        isNew = true
        withAnimation(Motion.settle) { editing = base.recipe(id: ThemeRecipe.newID(), name: name) }
    }

    private func edit(_ recipe: ThemeRecipe) {
        isNew = false
        withAnimation(Motion.settle) { editing = recipe }
    }

    // MARK: The grid

    private static let columns = [GridItem(.adaptive(minimum: 116, maximum: 160), spacing: 12, alignment: .top)]

    private func grid(_ store: ThemeStore) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                Pill("New Theme", filled: true) { start(from: store.current) }
                Pill("Open a Theme File…") { importFile() }
                Pill("Paste Theme") { paste() }
                Spacer(minLength: 0)
                if let said {
                    Text(said)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }
            ForEach(store.groups, id: \.self) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .padding(.leading, 2)
                    LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 14) {
                        ForEach(store.themes.filter { $0.group == group }) { theme in
                            ThemeCard(theme: theme, chosen: store.chosenID == theme.id) { store.select(theme.id) }
                                .contextMenu { menu(for: theme, store) }
                                .overlay(alignment: .topTrailing) {
                                    Menu { menu(for: theme, store) } label: {
                                        Image(systemName: "ellipsis")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(Palette.muted)
                                            .frame(width: 22, height: 18)
                                            .contentShape(Rectangle())
                                    }
                                    .menuStyle(.button)
                                    .buttonStyle(.plain)
                                    .menuIndicator(.hidden)
                                    .fixedSize()
                                    // Beside the name, under the picture.
                                    .padding(.top, 76)
                                    .padding(.trailing, 4)
                                    .help("Copy, edit or share \(theme.name)")
                                    .accessibilityLabel("More for \(theme.name)")
                                }
                        }
                    }
                }
            }
            Text("The ••• on a theme makes a copy to edit, or shares one of yours.")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.muted)
        }
        .animation(Motion.settle, value: said)
    }

    @ViewBuilder
    private func menu(for theme: MoyurTheme, _ store: ThemeStore) -> some View {
        Button("Use") { store.select(theme.id) }
        if let mine = store.recipe(theme.id) {
            Button("Edit…") { edit(mine) }
            Button("Duplicate") { start(from: theme) }
            Divider()
            Button("Save as File…") { export(mine) }
            Button("Copy as Text") { copy(mine) }
            Divider()
            Button("Delete…", role: .destructive) { deleting = mine }
        } else {
            Button("Make a Copy to Edit…") { start(from: theme) }
        }
    }

    // MARK: Sharing

    private func tell(_ words: String) {
        said = words
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if said == words { said = nil } }
    }

    private static var fileType: UTType { UTType(filenameExtension: "moyurtheme", conformingTo: .json) ?? .json }

    private func export(_ recipe: ThemeRecipe) {
        guard let data = recipe.file() else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(recipe.shownName).moyurtheme"
        panel.allowedContentTypes = [Self.fileType]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            tell("Saved \(url.lastPathComponent)")
        } catch {
            tell("Couldn't save it there")
        }
    }

    private func copy(_ recipe: ThemeRecipe) {
        guard let data = recipe.file(), let text = String(data: data, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        tell("Copied “\(recipe.shownName)”. Paste it to anyone with Moyur")
    }

    private func importFile() {
        let panel = NSOpenPanel()
        // .pavotheme: a theme saved while Moyur was still called Pavo.
        panel.allowedContentTypes = [Self.fileType, UTType(filenameExtension: "pavotheme", conformingTo: .json), .json].compactMap { $0 }
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var added = 0
        for url in panel.urls {
            if let data = try? Data(contentsOf: url), let recipe = ThemeRecipe.from(data) {
                ThemeStore.shared.save(recipe)
                added += 1
            }
        }
        tell(added == 0 ? "That isn't a Moyur theme" : added == 1 ? "Added to Yours" : "Added \(added) themes to Yours")
    }

    private func paste() {
        guard let text = NSPasteboard.general.string(forType: .string),
              let recipe = ThemeRecipe.from(Data(text.utf8)) else {
            return tell("Nothing to paste: copy a theme's text first")
        }
        ThemeStore.shared.save(recipe)
        ThemeStore.shared.select(recipe.id)
        tell("Added “\(recipe.shownName)” to Yours")
    }
}

/// One theme as a small picture of the window wearing it, light and dark
/// side by side for a theme with both, and its name under it.
struct ThemeCard: View {
    let theme: MoyurTheme
    let chosen: Bool
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 8) {
                // Both looks: one window, light on the left and dark on the
                // right, as macOS draws its own Auto.
                ZStack {
                    MiniWindow(tones: theme.light ?? theme.dark ?? ThemeMaker.fallbackLight.tones)
                    if theme.light != nil, let dark = theme.dark {
                        MiniWindow(tones: dark)
                            .mask(HStack(spacing: 0) { Color.clear; Color.black })
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(chosen ? Palette.accent : Palette.hairline, lineWidth: chosen ? 2 : 1)
                )
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(theme.name)
                            .font(.system(size: 12, weight: chosen ? .medium : .regular))
                            .foregroundStyle(Palette.ink)
                        if chosen { ChosenEye(size: 10) }
                    }
                    Text(theme.note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                .padding(.leading, 2)
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Palette.hover : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(theme.name): \(theme.note) · \(theme.looks)")
        .accessibilityLabel("\(theme.name) theme\(chosen ? ", in use" : "")")
    }
}

/// A window in a theme's tones: a column of tabs on its ground, the page
/// beside it with a few lines of text, and the accent.
struct MiniWindow: View {
    let tones: MoyurTheme.Tones
    var big = false

    var body: some View {
        let s: CGFloat = big ? 2 : 1
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3 * s) {
                HStack(spacing: 2 * s) {
                    ForEach(0..<3, id: \.self) { _ in Circle().fill(Color(nsColor: tones.faint)).frame(width: 3 * s, height: 3 * s) }
                }
                .padding(.bottom, 2 * s)
                RoundedRectangle(cornerRadius: 2 * s).fill(Color(nsColor: tones.page)).frame(height: 5 * s)
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2 * s).fill(Color(nsColor: tones.resting).opacity(0.5)).frame(width: 18 * s, height: 3 * s)
                }
                Spacer(minLength: 0)
            }
            .padding(5 * s)
            .frame(width: 34 * s)
            .frame(maxHeight: .infinity, alignment: .top)
            VStack(alignment: .leading, spacing: 4 * s) {
                RoundedRectangle(cornerRadius: 1.5 * s).fill(Color(nsColor: tones.ink)).frame(width: 30 * s, height: 4 * s)
                RoundedRectangle(cornerRadius: 1.5 * s).fill(Color(nsColor: tones.muted)).frame(height: 2.5 * s)
                RoundedRectangle(cornerRadius: 1.5 * s).fill(Color(nsColor: tones.muted)).frame(width: 34 * s, height: 2.5 * s)
                Spacer(minLength: 0)
                Capsule().fill(Color(nsColor: tones.accent)).frame(width: 20 * s, height: 6 * s)
            }
            .padding(6 * s)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: tones.page), in: RoundedRectangle(cornerRadius: 4 * s, style: .continuous))
            .padding([.top, .trailing, .bottom], 4 * s)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: tones.window))
    }
}

// MARK: - The maker

/// A theme being made: its name, its looks, four colours for each with how
/// readable they are together, and the whole window wearing it meanwhile.
struct ThemeMaker: View {
    @State var recipe: ThemeRecipe
    let isNew: Bool
    /// The theme to keep, or nil to let it go.
    let done: (ThemeRecipe?) -> Void

    enum Looks: String, CaseIterable { case light, dark, both }

    @State private var pending: DispatchWorkItem?
    @State private var finished = false
    @FocusState private var naming: Bool

    private var looks: Looks { recipe.light != nil && recipe.dark != nil ? .both : recipe.light != nil ? .light : .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Button { finish(nil) } label: {
                    Label("Themes", systemImage: "chevron.left")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(isNew ? "New theme" : "Edit theme")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
            }

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Text("Name").font(.system(size: 13)).foregroundStyle(Palette.ink).frame(width: 70, alignment: .leading)
                        TextField("My theme", text: Binding(
                            get: { recipe.name },
                            set: { recipe.name = String($0.prefix(ThemeRecipe.maxName)) }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .focused($naming)
                    }
                    HStack(spacing: 12) {
                        Text("Looks").font(.system(size: 13)).foregroundStyle(Palette.ink).frame(width: 70, alignment: .leading)
                        Segmented(options: [(Looks.light, "Light"), (.dark, "Dark"), (.both, "Light and dark")],
                                  selection: Binding(get: { looks }, set: { set(looks: $0) }))
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 12) {
                        Text("Start from").font(.system(size: 13)).foregroundStyle(Palette.ink).frame(width: 70, alignment: .leading)
                        Menu("Another theme's colours") {
                            ForEach(ThemeStore.shared.themes) { theme in
                                Button("\(theme.name) · \(theme.note)") { borrow(theme) }
                            }
                        }
                        .fixedSize()
                        Spacer(minLength: 0)
                    }
                }
                .padding(14)
            }

            if recipe.light != nil {
                LookEditor(title: "Light look", four: Binding(get: { recipe.light ?? Self.fallbackLight }, set: { recipe.light = $0; tryOn() }))
            }
            if recipe.dark != nil {
                LookEditor(title: "Dark look", four: Binding(get: { recipe.dark ?? Self.fallbackDark }, set: { recipe.dark = $0; tryOn() }))
            }

            HStack(spacing: 8) {
                Text("The whole window wears it while you make it")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                Spacer()
                Pill("Cancel") { finish(nil) }
                Pill(isNew ? "Save Theme" : "Save Changes", filled: true) { finish(recipe) }
                    .disabled(!recipe.valid)
            }
        }
        .onAppear {
            ThemeStore.shared.preview(recipe)
            if isNew { DispatchQueue.main.async { naming = true } }
        }
        // Left another way (another section, the tab closed): nothing kept,
        // and the chosen theme back on.
        .onDisappear { if !finished { ThemeStore.shared.preview(nil) } }
    }

    private func finish(_ kept: ThemeRecipe?) {
        finished = true
        pending?.cancel()
        done(kept)
    }

    private func set(looks: Looks) {
        let light = recipe.light ?? recipe.dark.map(Self.lighten) ?? Self.fallbackLight
        let dark = recipe.dark ?? recipe.light.map(Self.darken) ?? Self.fallbackDark
        recipe.light = looks == .dark ? nil : light
        recipe.dark = looks == .light ? nil : dark
        tryOn()
    }

    private func borrow(_ theme: MoyurTheme) {
        let colours = theme.recipe(id: recipe.id, name: recipe.name)
        recipe.light = colours.light
        recipe.dark = colours.dark
        tryOn()
    }

    /// The window in the new colours, a moment after the last change: a
    /// colour dragged in the picker changes many times a second.
    private func tryOn() {
        pending?.cancel()
        let draft = recipe
        let work = DispatchWorkItem { ThemeStore.shared.preview(draft) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
    }

    static let fallbackLight = ThemeRecipe.Four(window: "#eef0f2", page: "#fbfcfd", ink: "#15191d", accent: "#2f6fd6")
    static let fallbackDark = ThemeRecipe.Four(window: "#101316", page: "#181c20", ink: "#e8ecef", accent: "#6ea1f2")

    /// A light look made from a dark one: ground and ink swapped, the
    /// accent kept.
    static func lighten(_ dark: ThemeRecipe.Four) -> ThemeRecipe.Four {
        .init(window: Hex.string(Hex.mix(Hex.color(dark.ink), Hex.color(dark.window), 0.08)),
              page: Hex.string(Hex.mix(Hex.color(dark.ink), .white, 0.7)),
              ink: Hex.string(Hex.mix(Hex.color(dark.window), .black, 0.3)),
              accent: Hex.string(Hex.mix(Hex.color(dark.accent), .black, 0.25)))
    }

    static func darken(_ light: ThemeRecipe.Four) -> ThemeRecipe.Four {
        .init(window: Hex.string(Hex.mix(Hex.color(light.ink), .black, 0.35)),
              page: Hex.string(Hex.mix(Hex.color(light.ink), .black, 0.15)),
              ink: Hex.string(Hex.mix(Hex.color(light.page), Hex.color(light.window), 0.3)),
              accent: Hex.string(Hex.mix(Hex.color(light.accent), .white, 0.3)))
    }
}

/// One look of a theme: its four colours, a picture of the window in them,
/// and how readable the text and the accent are on the page.
private struct LookEditor: View {
    let title: String
    @Binding var four: ThemeRecipe.Four

    var body: some View {
        GroupBlock(title: title, icon: title.hasPrefix("Light") ? "sun.max" : "moon") {
            Card {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        well("Window", "Behind the tabs", \.window)
                        Rule()
                        well("Page", "Cards and fields", \.page)
                        Rule()
                        well("Text", "Words and icons", \.ink)
                        Rule()
                        well("Accent", "What's chosen", \.accent)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 10) {
                        MiniWindow(tones: four.tones, big: true)
                            .frame(width: 176, height: 112)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                        readout("Text on the page", Hex.color(four.ink), Hex.color(four.page), small: true)
                        readout("Accent on the page", Hex.color(four.accent), Hex.color(four.page), small: false)
                    }
                    .frame(width: 176)
                    .padding(.vertical, 12)
                    .padding(.trailing, 14)
                }
            }
        }
    }

    private func well(_ name: String, _ line: String, _ key: WritableKeyPath<ThemeRecipe.Four, String>) -> some View {
        HStack(spacing: 10) {
            ColorPicker("", selection: Binding(
                get: { Color(nsColor: Hex.color(four[keyPath: key])) },
                set: { four[keyPath: key] = Hex.string(NSColor($0)) }
            ), supportsOpacity: false)
            .labelsHidden()
            .frame(width: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 13)).foregroundStyle(Palette.ink)
                Text(line).font(.system(size: 11)).foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            TextField("", text: Binding(
                get: { four[keyPath: key] },
                set: { typed in
                    let hex = typed.hasPrefix("#") ? typed : "#" + typed
                    if Hex.valid(hex) { four[keyPath: key] = hex.lowercased() }
                }
            ))
            .font(.system(size: 11.5, design: .monospaced))
            .textFieldStyle(.plain)
            .frame(width: 64)
            .foregroundStyle(Palette.muted)
            .accessibilityLabel("\(name) colour, as hex")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    /// WCAG's ratio and what it means: 4.5 for text, 3 for a large mark.
    private func readout(_ what: String, _ front: NSColor, _ back: NSColor, small: Bool) -> some View {
        let ratio = Hex.contrast(front, back)
        let good = small ? 4.5 : 3.0
        let (word, symbol): (String, String) = ratio >= 7 ? ("Easy to read", "checkmark.circle.fill")
            : ratio >= good ? ("Readable", "checkmark.circle")
            : ratio >= 2.2 ? ("Hard to read", "exclamationmark.triangle")
            : ("Too faint", "xmark.octagon")
        return HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(ratio >= good ? Palette.ink : Color.orange)
            VStack(alignment: .leading, spacing: 0) {
                Text(what).font(.system(size: 11)).foregroundStyle(Palette.muted)
                Text("\(word) · \(String(format: "%.1f", ratio)):1")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Palette.ink)
            }
        }
        .help("Contrast \(String(format: "%.1f", ratio)) to 1. \(small ? "Text wants at least 4.5" : "An accent wants at least 3") to 1 to be read easily.")
    }
}
