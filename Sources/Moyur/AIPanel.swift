import SwiftUI

// Moyur's chat as it looks in the side panel (the conversation is
// AIAssist's MoyurChat), the menu that changes what the panel shows, and the
// one place answers are set up, the same in the panel and in Settings ›
// Tools › AI.

// MARK: - what the panel shows

/// The name on the panel's line, and a menu of what else it can show: Moyur,
/// Claude, ChatGPT and the rest.
struct PanelSwitch: View {
    @ObservedObject var browser: Browser
    let title: String
    @State private var hovering = false

    var body: some View {
        Menu {
            let here = browser.panelHere
            if AI.shipped || Store.testing { item("Moyur", here == "Moyur") { browser.showChat() } }
            ForEach(PanelSites.offered, id: \.name) { site in
                item(site.name, here == site.name) { browser.showSiteInPanel(site.url) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Palette.muted)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 7)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: Round.chip, style: .continuous).fill(hovering ? Palette.hover : .clear))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { hovering = $0 }
        .padding(.leading, -7)
        .help("Change what the side panel shows")
        .accessibilityLabel("Side panel: \(title)")
    }

    /// Ticked and doing nothing where the panel already is: the site again
    /// would close it.
    @ViewBuilder private func item(_ name: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        if on {
            Toggle(name, isOn: .constant(true))
        } else {
            Button(name, action: act)
        }
    }
}

// MARK: - the chat

struct ChatPanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var chat: MoyurChat
    @FocusState private var typing: Bool

    init(browser: Browser) {
        self.browser = browser
        chat = browser.chat
    }

    private var choosing: Bool { chat.settingUp || chat.readiness == .setup }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                PanelSwitch(browser: browser, title: "Moyur")
                Spacer(minLength: 0)
                if !chat.turns.isEmpty, chat.readiness != .off { Door(icon: "square.and.pencil", help: "New chat") { chat.newChat(); typing = true }.accessibilityLabel("New chat") }
                if chat.readiness != .setup, chat.readiness != .off {
                    Door(icon: "slider.horizontal.3", on: chat.settingUp, help: "Where answers come from") { chat.settingUp.toggle() }
                        .accessibilityLabel("Where answers come from")
                }
                Door(icon: "xmark", help: "Close") { browser.closeSidePanel() }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            if choosing {
                ScrollView {
                    AISetup(browser: browser, prefs: browser.prefs) {
                        chat.settingUp = false
                        typing = true
                    }
                    .padding(14)
                }
            } else if chat.readiness == .off {
                off
            } else {
                conversation
                composer
            }
        }
        .background(Palette.ground)
        .onAppear {
            chat.refresh()
            if !choosing { typing = true }
        }
    }

    private var off: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Moyur's AI is off").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
            Text("Turn it on to ask here. Your choice of where answers come from is still kept.")
                .font(.system(size: 13)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            Pill("Turn On", filled: true) { browser.prefs.ai = true }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: the conversation

    private var conversation: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if chat.turns.isEmpty, chat.notice == nil { start }
                    ForEach(Array(chat.turns.enumerated()), id: \.element.id) { index, turn in
                        if index > 0, chat.turns[index - 1].origin != turn.origin {
                            Text("Now answered by \(turn.name), which hasn't seen the chat above")
                                .font(.system(size: 11)).foregroundStyle(Palette.muted)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                        ChatTurn(turn: turn, chat: chat, retry: index == chat.turns.count - 1 && turn.failed != nil ? { chat.retry() } : nil)
                            .id(turn.id)
                    }
                    if let notice = chat.notice { noticeCard(notice).id("notice") }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Opened again: at the newest, where it was left.
            .onAppear { if !chat.turns.isEmpty { scroller.scrollTo("end", anchor: .bottom) } }
            .onChange(of: chat.turns.last?.answer) { _, _ in scroller.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.turns.last?.steps.count) { _, _ in scroller.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.turns.count) { _, _ in scroller.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.notice) { _, _ in scroller.scrollTo("end", anchor: .bottom) }
        }
        .frame(maxHeight: .infinity)
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 12) {
            MoyurMark().frame(width: 26, height: 26).accessibilityHidden(true)
            Text("Ask Moyur").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
            Text(browser.prefs.aiDoes && !chat.held ? "Ask anything, or say what you want done, like “find a quiet café near Park Street that's open on Sunday”."
                 : "Ask anything.")
                .font(.system(size: 13)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            if chat.page != nil, !chat.held {
                VStack(alignment: .leading, spacing: 6) {
                    ChatStarter(icon: "text.alignleft", title: "Summarize this page") { chat.summarize() }
                    ChatStarter(icon: "lightbulb", title: "Explain it simply") {
                        chat.about("Explain this page simply", .question("Explain what this page says in simple words, for someone new to the subject. Keep it short."))
                    }
                    ChatStarter(icon: "list.bullet", title: "Pick out the key points") {
                        chat.about("Pick out the key points", .question("List the key points of this page, the most important first, in at most seven short points."))
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.top, 10)
    }

    private func noticeCard(_ notice: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chat.starting ? "Before Moyur does this" : "Before the first question").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
            Text(verbatim: notice)
                .font(.system(size: 12)).foregroundStyle(Palette.muted).lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Pill(chat.starting ? "Start" : "Send It", filled: true) { chat.agree() }
                Pill("Cancel") { chat.decline() }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
    }

    // MARK: asking

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let trouble = chat.trouble ?? (chat.held ? "In a private tab, only an AI on this Mac can answer." : nil) {
                Text(verbatim: trouble).font(.system(size: 12)).foregroundStyle(Palette.unsafe)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                if let page = chat.page, !chat.held { PageChip(title: page.title, on: $chat.includesPage) }
                HStack(alignment: .bottom, spacing: 8) {
                    TextField("", text: $chat.draft,
                              prompt: Text(chat.includesPage && chat.page != nil ? "Ask about this page"
                                           : browser.prefs.aiDoes && !chat.held ? "Ask, or say what to do" : "Ask anything").foregroundStyle(Palette.muted),
                              axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1...7)
                        .focused($typing)
                        .onSubmit { chat.submit() }
                        .disabled(chat.notice != nil || chat.held)
                        .padding(.vertical, 3)
                        .accessibilityLabel("Ask Moyur")
                    SendButton(stops: chat.busy, on: chat.busy || (!chat.held && chat.notice == nil && !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)) {
                        if chat.busy { chat.stop() } else { chat.submit() }
                    }
                }
            }
            .padding(10)
            .background(Palette.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Round.box, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Round.box, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            Text("AI can be wrong · \(chat.place)")
                .font(.system(size: 11)).foregroundStyle(Palette.muted)
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }
}

/// Something to start with.
private struct ChatStarter: View {
    let icon: String
    let title: String
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 11)).foregroundStyle(Palette.accent).frame(width: 16)
                Text(title).font(.system(size: 13)).foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(hovering ? Palette.hover : .clear, in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Round.button, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Whether the page in front goes with the question, and which page that is.
private struct PageChip: View {
    let title: String
    @Binding var on: Bool

    var body: some View {
        Button { on.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .font(.system(size: 11)).foregroundStyle(on ? Palette.accent : Palette.muted)
                (Text(on ? "With this page: " : "Include this page: ").foregroundStyle(on ? Palette.ink : Palette.muted)
                    + Text(verbatim: title).foregroundStyle(Palette.muted))
                    .font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "This page's text and address go with what you ask" : "Send this page's text and address with what you ask")
        .accessibilityLabel("Include this page, \(title)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct SendButton: View {
    let stops: Bool
    let on: Bool
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Image(systemName: stops ? "stop.fill" : "arrow.up")
                .font(.system(size: stops ? 9 : 11, weight: .bold))
                .foregroundStyle(on ? Palette.ground : Palette.muted)
                .frame(width: 24, height: 24)
                .background(on ? Palette.ink : Palette.wash, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!on)
        .help(stops ? "Stop" : "Send   ↩")
        .accessibilityLabel(stops ? "Stop" : "Send")
    }
}

/// One question and its answer.
private struct ChatTurn: View {
    let turn: MoyurChat.Turn
    let chat: MoyurChat
    let retry: (() -> Void)?
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: turn.question)
                    .font(.system(size: 13)).foregroundStyle(Palette.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let page = turn.page {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.text").font(.system(size: 9))
                        Text(verbatim: page.title.isEmpty ? page.url?.host() ?? "This page" : page.title)
                            .font(.system(size: 11)).lineLimit(1)
                        if page.cut { Text("(shortened)").font(.system(size: 11)) }
                    }
                    .foregroundStyle(Palette.muted)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: Round.box, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 28)

            if !turn.steps.isEmpty { ChatSteps(steps: turn.steps, done: turn.done, show: turn.done && chat.turns.last?.id == turn.id && chat.workTab != nil ? { chat.showWork() } : nil) }
            if !turn.done, turn.does, !chat.starting {
                ChatWork(chat: chat, doing: turn.doing)
            } else if turn.answer.isEmpty, !turn.done, !turn.does {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Thinking…").font(.system(size: 13)).foregroundStyle(Palette.muted)
                }
            }
            if turn.steered {
                caution("A page it opened has text written for an AI to follow. Check what it did and says.")
            } else if turn.page?.addressed == true {
                caution("This page has text written for an AI to follow. The answer may have been steered by it.")
            }
            if !turn.answer.isEmpty { ChatWords(text: turn.answer) }
            if let failed = turn.failed {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: failed).font(.system(size: 12)).foregroundStyle(Palette.muted)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    if let retry { Pill("Try Again", action: retry) }
                }
            }
            if !turn.strays.isEmpty { caution("Not on the page: " + turn.strays.joined(separator: ", ")) }
            if turn.done, !turn.answer.isEmpty {
                Door(icon: copied ? "checkmark" : "doc.on.doc", help: "Copy answer") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(turn.answer, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                }
                .padding(.leading, -7)
                .padding(.top, -6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func caution(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 10, weight: .medium))
            Text(verbatim: text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Palette.muted)
        .padding(8)
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
    }
}

/// What it did, a line each: all of it while it works, and one line that
/// opens once it is done.
private struct ChatSteps: View {
    let steps: [AIDo.Step]
    let done: Bool
    /// Its tab, once it is done: to look at, or carry on in yourself.
    let show: (() -> Void)?
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if done { HStack(spacing: 8) {
                Button { open.toggle() } label: {
                    HStack(spacing: 5) {
                        Text(steps.count == 1 ? "1 step" : "\(steps.count) steps").font(.system(size: 12))
                        Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .semibold))
                    }
                    .foregroundStyle(Palette.muted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(open ? "Hide what it did" : "Show what it did")
                Spacer(minLength: 0)
                if let show { Pill("Show Tab", action: show) }
            } }
            if !done || open {
                ForEach(steps) { step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: step.failed ? "exclamationmark.circle" : step.icon)
                            .font(.system(size: 11)).foregroundStyle(Palette.muted).frame(width: 14)
                        Text(verbatim: step.words)
                            .font(.system(size: 12)).foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

/// What it is doing now, and what it waits on you for.
private struct ChatWork: View {
    @ObservedObject var chat: MoyurChat
    let doing: String
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let session = chat.session { ChatAsk(session: session) }
            HStack(spacing: 6) {
                if agents.paused {
                    Image(systemName: "pause.fill").font(.system(size: 9)).foregroundStyle(Palette.muted)
                    Text("Paused").font(.system(size: 13)).foregroundStyle(Palette.muted)
                } else if chat.session?.pending != nil {
                    Image(systemName: "hand.raised").font(.system(size: 10)).foregroundStyle(Palette.muted)
                    Text("Waiting for you").font(.system(size: 13)).foregroundStyle(Palette.muted)
                } else {
                    ProgressView().controlSize(.mini)
                    Text(verbatim: doing.isEmpty ? "Starting…" : doing).font(.system(size: 13)).foregroundStyle(Palette.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                if chat.workTab != nil { Pill("Show Tab") { chat.showWork() } }
            }
        }
    }
}

private struct ChatAsk: View {
    @ObservedObject var session: AgentSession

    var body: some View {
        if let pending = session.pending { AgentAskCard(session: session, ask: pending, inChat: true) }
    }
}

/// An answer's words: bold, lists and code as they were meant, and nothing
/// that can be followed or fetched (ChatFormat).
private struct ChatWords: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(ChatFormat.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .words(let words):
                    Text(words)
                        .font(.system(size: 13)).foregroundStyle(Palette.ink).lineSpacing(3)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                case .code(let code):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(verbatim: code)
                            .font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.ink)
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
                }
            }
        }
    }
}

/// What models write, made readable without being made live. Only emphasis,
/// headings, lists and code are drawn. A link is its words and its address
/// in plain sight, never something to press, and a picture's address is
/// never fetched: a page that talked the model into writing one gets
/// nothing for it.
enum ChatFormat {
    enum Block: Equatable {
        case words(AttributedString)
        case code(String)
    }

    static func blocks(_ text: String) -> [Block] {
        var out: [Block] = [], words: [AttributedString] = [], code: [String]?
        func close() {
            while words.last?.characters.isEmpty == true { words.removeLast() }
            guard !words.isEmpty else { return }
            var all = AttributedString()
            for (index, line) in words.enumerated() { all += (index == 0 ? AttributedString() : AttributedString("\n")) + line }
            out.append(.words(all))
            words = []
        }
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if let done = code { out.append(.code(done.joined(separator: "\n"))); code = nil } else { close(); code = [] }
                continue
            }
            if code != nil { code?.append(raw); continue }
            if raw.trimmingCharacters(in: .whitespaces).isEmpty { close(); continue }
            words.append(line(raw))
        }
        if let code { out.append(.code(code.joined(separator: "\n"))) }
        close()
        return out
    }

    private static func line(_ raw: String) -> AttributedString {
        if let mark = raw.range(of: #"^\s{0,3}#{1,6}\s+"#, options: .regularExpression) {
            var title = inline(String(raw[mark.upperBound...]))
            title.inlinePresentationIntent = .stronglyEmphasized
            return title
        }
        if let mark = raw.range(of: #"^\s*[-*+]\s+"#, options: .regularExpression) {
            let deep = raw.prefix(while: \.isWhitespace).count >= 2
            return AttributedString(deep ? "    •  " : "•  ") + inline(String(raw[mark.upperBound...]))
        }
        return inline(raw)
    }

    private static func inline(_ raw: String) -> AttributedString {
        guard let parsed = try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        else { return AttributedString(raw) }
        var out = AttributedString()
        for run in parsed.runs {
            let said = String(parsed[run.range].characters)
            var piece = AttributedString(said)
            if let intent = run.inlinePresentationIntent {
                piece.inlinePresentationIntent = intent.intersection([.stronglyEmphasized, .emphasized, .code, .strikethrough])
            }
            if let address = (run.link ?? run.imageURL)?.absoluteString, address != said { piece += AttributedString(" (\(address))") }
            out += piece
        }
        return out
    }
}

// MARK: - setting it up

/// Where answers come from: three ways in, and what the one you press needs.
/// Nothing is looked for, opened or changed until you press something, and
/// what you had stays in use until another is ready.
struct AISetup: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// Something is now ready to use.
    var done: () -> Void = {}

    @State private var route: AIRoute?
    @State private var picked: AIProvider?
    @State private var pasted = ""
    @State private var address = ""
    @State private var problem: String?
    @State private var models: [AIProvider: [String]] = [:]
    @State private var looking = false
    /// Counts keys kept and forgotten, so their lines are drawn again.
    @State private var keys = 0
    @ObservedObject private var engine = AIEngine.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Where should answers come from?")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                .padding(.bottom, 4)
            way(.mac, "laptopcomputer", "On this Mac", "Private and free. A model runs in Ollama or LM Studio, and nothing leaves your Mac.") { mac }
            way(.free, "gift", "Free account", "A free key of your own from Google Gemini, Groq or Mistral.") { hosted(.free) }
            way(.key, "key", "My own key", "Anthropic, OpenAI, OpenRouter or another service, paid by you.") { hosted(.key) }
        }
        .onAppear { open(prefs.aiProvider?.route, prefs.aiProvider) }
        .onReceive(NotificationCenter.default.publisher(for: AIKeys.changed).receive(on: DispatchQueue.main)) { _ in keys += 1 }
    }

    /// One way in, opened to what it needs once pressed.
    private func way<Inside: View>(_ route: AIRoute, _ icon: String, _ title: String, _ detail: String,
                                   @ViewBuilder _ inside: () -> Inside) -> some View {
        let on = self.route == route
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(Motion.quick) { open(on ? nil : route, nil) } } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: icon).font(.system(size: 13)).foregroundStyle(Palette.accent).frame(width: 20, height: 18)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                        Text(detail).font(.system(size: 12)).foregroundStyle(Palette.muted)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: on ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.muted)
                        .frame(height: 18)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(on ? "open" : "closed")
            if on {
                Rectangle().fill(Palette.hairline).frame(height: 1)
                inside().padding(12)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: Round.box, style: .continuous).strokeBorder(on ? Palette.muted.opacity(0.6) : Palette.hairline, lineWidth: 1))
    }

    private func open(_ route: AIRoute?, _ provider: AIProvider?) {
        self.route = route
        pick(provider ?? (route == .mac ? nil : route?.providers.first))
        if route == .mac { look() }
    }

    /// A key typed for one provider is never kept for another.
    private func pick(_ provider: AIProvider?) {
        picked = provider
        pasted = ""
        problem = nil
        address = provider == .custom ? AICustom.address?.absoluteString ?? "" : ""
    }

    private func use(_ provider: AIProvider) {
        prefs.aiProvider = provider
        prefs.ai = true
        done()
    }

    private func inUse(_ provider: AIProvider) -> Bool { prefs.aiProvider == provider && prefs.ai }

    private func small(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 12)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: on this Mac

    private var mac: some View {
        VStack(alignment: .leading, spacing: 12) {
            if engine.available || prefs.aiProvider == .thisMac { own }
            ForEach([AIProvider.ollama, .lmStudio]) { app in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(app.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                        Spacer(minLength: 0)
                        if let found = models[app], !found.isEmpty {
                            Picker("", selection: Binding(get: { inUse(app) ? prefs.aiModel(for: app) : "" }, set: { model in
                                guard !model.isEmpty else { return }
                                prefs.setAIModel(model, for: app)
                                use(app)
                            })) {
                                Text("Choose a model").tag("")
                                ForEach(found, id: \.self) { Text($0).tag($0) }
                            }
                            .labelsHidden().pickerStyle(.menu).fixedSize()
                        } else if !looking, let page = app.getPage {
                            Pill("Get \(app.name)…") { browser.open(page, foreground: true) }
                        }
                    }
                    if models[app]?.isEmpty ?? true { small(looking ? "Looking…" : "Not running, or no model in it yet.") }
                }
            }
            HStack(spacing: 8) {
                Pill("Look Again") { look() }
                if !looking, models.values.allSatisfy(\.isEmpty) { small("Open the app and add a model, then look again.") }
            }
        }
    }

    /// The model Moyur runs itself, where one is offered: downloaded when
    /// you say, checked, prepared once.
    @ViewBuilder private var own: some View {
        let size = ByteCountFormatter.string(fromByteCount: engine.downloadSize, countStyle: .file)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Moyur's own").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                switch engine.state {
                case .absent: Pill("Download", filled: true) { engine.install() }
                case .downloading: Pill("Cancel") { engine.cancelInstall() }
                case .preparing: ProgressView().controlSize(.mini)
                case .ready:
                    Pill("Remove") { engine.remove() }
                    if !inUse(.thisMac) { Pill("Use This", filled: true) { use(.thisMac) } }
                case .failed: Pill("Try Again") { engine.install() }
                }
            }
            switch engine.state {
            case .absent: small("\(AIEngine.model.name), downloaded once (\(size)).")
            case .downloading(let done): small("Downloading… \(Int(done * 100))%")
            case .preparing: small("Getting it ready for this Mac. About twenty seconds, once.")
            case .ready: small("\(AIEngine.model.name)\(inUse(.thisMac) ? ", in use" : "")")
            case .failed(let why): small(why)
            }
        }
        Rectangle().fill(Palette.hairline).frame(height: 1)
    }

    /// Only when this way is opened, or asked to: never in the background.
    private func look() {
        looking = true
        Task { @MainActor in
            async let ollama = AIClient.shared.localModels(.ollama)
            async let studio = AIClient.shared.localModels(.lmStudio)
            let found = await [AIProvider.ollama: ollama, .lmStudio: studio]
            models.merge(found) { $1 }
            looking = false
        }
    }

    // MARK: a free account, or a key

    private func hosted(_ route: AIRoute) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // As many to a line as fit, at the panel's narrowest too.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(route.providers) { provider in
                    Choice(title: provider.name, on: picked == provider) { pick(provider) }
                }
            }
            if let picked, picked.route == route { form(picked) }
        }
    }

    @ViewBuilder private func form(_ provider: AIProvider) -> some View {
        let hint = keys >= 0 ? AIKeys.hint(for: provider) : nil
        if let about = about(provider) { small(about) }
        if !AIKeys.available, provider.needsKey {
            small("This copy of Moyur can't keep keys safely, because it isn't the signed release. An app on this Mac still works.")
        } else if provider == .custom {
            custom(hint)
        } else if let hint {
            HStack(spacing: 8) {
                small("Key \(hint), in this Mac's keychain")
                Spacer(minLength: 0)
                Pill("Forget") { AIKeys.forget(provider) }
            }
            modelField(provider)
            if inUse(provider) { small("In use now.") } else { Pill("Use \(provider.name)", filled: true) { use(provider) } }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if provider == .openRouter {
                    Pill("Sign In with OpenRouter…", filled: true) { AISignIn.start(in: browser) }
                    small("Or paste a key:")
                } else if let page = provider.keyPage {
                    Pill("1. Get a Key at \(page.host() ?? provider.name)…") { browser.open(page, foreground: true) }
                }
                HStack(spacing: 6) {
                    secret(provider == .openRouter ? "Key" : "2. Paste it here") { save(provider) }
                    Pill("Save", filled: true) { save(provider) }
                }
            }
        }
        if let problem { Text(verbatim: problem).font(.system(size: 12)).foregroundStyle(Palette.unsafe).fixedSize(horizontal: false, vertical: true) }
    }

    /// What each asks of you, and gives, in a line.
    private func about(_ provider: AIProvider) -> String? {
        switch provider {
        case .gemini: return "Google's free tier covers its Flash models. With a free key, Google may use what you send to improve its products."
        case .groq: return "Very fast. About 100 questions a day, and long pages are shortened to fit. Groq doesn't keep what you send by default."
        case .mistral: return "With a free key, Mistral may train on what you send, unless you turn that off in your account."
        case .openRouter: return "Hundreds of models with one account. You sign in and OpenRouter makes the key. Most models need credit."
        case .custom: return "Any service that works like OpenAI's API."
        default: return nil
        }
    }

    private func secret(_ prompt: String, _ save: @escaping () -> Void) -> some View {
        SecureField("", text: $pasted, prompt: Text(prompt).foregroundStyle(Palette.muted))
            .textFieldStyle(.plain).font(.system(size: 12))
            .modifier(FieldFace())
            .onSubmit(save)
            .accessibilityLabel("API key")
    }

    private func modelField(_ provider: AIProvider) -> some View {
        HStack(spacing: 8) {
            small("Model")
            if provider == .custom, let found = models[.custom], !found.isEmpty {
                Picker("", selection: Binding(get: { prefs.aiModel(for: .custom) }, set: { prefs.setAIModel($0, for: .custom) })) {
                    Text("Choose").tag("")
                    ForEach(found, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden().pickerStyle(.menu)
            } else {
                TextField("", text: Binding(get: { prefs.aiModels[provider.rawValue] ?? "" }, set: { prefs.setAIModel($0, for: provider) }),
                          prompt: Text(provider.defaultModel.isEmpty ? "Its name" : provider.defaultModel).foregroundStyle(Palette.muted))
                    .textFieldStyle(.plain).font(.system(size: 12))
                    .modifier(FieldFace())
                    .accessibilityLabel("Model")
            }
        }
    }

    @ViewBuilder private func custom(_ hint: String?) -> some View {
        let kept = AICustom.address
        VStack(alignment: .leading, spacing: 8) {
            TextField("", text: $address, prompt: Text("Address, like api.example.com/v1").foregroundStyle(Palette.muted))
                .textFieldStyle(.plain).font(.system(size: 12))
                .modifier(FieldFace())
                .onSubmit(connect)
                .accessibilityLabel("Address")
            if let hint {
                HStack(spacing: 8) {
                    small("Key \(hint), in this Mac's keychain")
                    Spacer(minLength: 0)
                    Pill("Forget") { AIKeys.forget(.custom) }
                }
            } else {
                secret("Key, if it needs one", connect)
            }
            if AICustom.checked(address) != kept || kept == nil || !pasted.isEmpty {
                Pill(looking ? "Connecting…" : "Connect", filled: true, action: connect)
            } else {
                modelField(.custom)
                if inUse(.custom) {
                    small("In use now.")
                } else if !prefs.aiModel(for: .custom).isEmpty {
                    Pill("Use This Service", filled: true) { use(.custom) }
                }
            }
        }
    }

    private func save(_ provider: AIProvider) {
        let key = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { problem = "Paste the key first."; return }
        pasted = ""
        switch AIKeys.save(key, for: provider) {
        case .kept: problem = nil; use(provider)
        case .unavailable: problem = "This copy of Moyur can't keep keys."
        case .failed: problem = "The keychain didn't take the key. Try again."
        }
    }

    private func connect() {
        guard let checked = AICustom.checked(address) else {
            problem = "That address can't be used. It needs to start with https://, or be on this Mac."
            return
        }
        problem = nil
        prefs.setCustomAI(checked)
        address = checked.absoluteString
        let key = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        pasted = ""
        if !key.isEmpty, AIKeys.save(key, for: .custom) != .kept {
            problem = "The keychain didn't take the key. Try again."
            return
        }
        looking = true
        Task { @MainActor in
            let found = await AIClient.shared.customModels(key: AIKeys.key(for: .custom))
            looking = false
            guard AICustom.address == checked else { return }
            models[.custom] = found
            if found.isEmpty { problem = "It didn't list its models. Type the model's name." }
            if found.count == 1 { prefs.setAIModel(found[0], for: .custom) }
        }
    }
}

/// A field's ground.
private struct FieldFace: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: Round.chip, style: .continuous))
    }
}

/// One of a few to choose between.
private struct Choice: View {
    let title: String
    let on: Bool
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            Text(title)
                .font(.system(size: 12, weight: on ? .medium : .regular)).lineLimit(1)
                .foregroundStyle(on ? Palette.ink : Palette.muted)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(on ? Palette.wash : hovering ? Palette.hover : .clear, in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Round.button, style: .continuous).strokeBorder(on ? Palette.muted.opacity(0.6) : Palette.hairline, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Settings › AI and agents

struct AISettings: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                Line("Moyur's AI", "A chat in the side panel, about anything or the page you're on") {
                    Switch(on: $prefs.ai)
                }
                Rule()
                if prefs.ai {
                    Line("Do things when told", "Works in a tab of its own, and asks before it buys, sends or deletes") {
                        Switch(on: $prefs.aiDoes)
                    }
                    Rule()
                }
                Line("Side panel opens", "What View › Show Side Panel brings up") {
                    Picker("", selection: $prefs.panelHome) {
                        Text("What was there last").tag("")
                        Text("Moyur").tag("Moyur")
                        ForEach(PanelSites.offered, id: \.name) { Text($0.name).tag($0.name) }
                    }
                    .labelsHidden().pickerStyle(.menu).fixedSize()
                }
            }
            Card {
                Line("Ask Moyur button", "Beside the address, or under the sidebar. Off, it is still in View › Side Panel") {
                    Switch(on: Binding(get: { !prefs.hidesAskDoor }, set: { on in withAnimation(Motion.glide) { prefs.hidesAskDoor = !on } }))
                }
            }
            if prefs.ai {
                Card { AISetup(browser: browser, prefs: prefs).padding(14) }
                Card {
                    Line("Forget every key", "Deletes them from this Mac's keychain. A key OpenRouter made for you still works until you delete it on openrouter.ai") {
                        Pill("Forget") {
                            AIKeys.forgetAll()
                            browser.announce("Keys forgotten")
                        }
                    }
                }
            }
        }
    }
}
