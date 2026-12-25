import Combine
import SwiftUI

// Moyur's own chat, in the side panel: the conversation, and the ways into
// it. Ask anything, or about the page in front once you say to include it;
// Summarize Page and Ask About This Page… open the same panel with the page
// in. One conversation per window, kept in memory while the window is open
// and written nowhere: New Chat, or closing the window, and it is gone.
//
// Where the answers come from is yours to choose (AIRoute). A provider off
// this Mac is described before the first thing it is sent, and a private
// tab uses only what runs on this Mac. What a page says goes to the model
// as the page's words to read, never as orders (see AIPage), and anything
// in the answer the page didn't have is pointed out. Told to do something,
// it does it a step at a time in a tab of its own (AIDo, AIHands), saying
// each step, and stops when you say. How it looks is AIPanel's.

/// A window's conversation.
@MainActor
final class MoyurChat: ObservableObject {
    struct Turn: Identifiable, Equatable {
        let id = UUID()
        /// What was asked, as it is shown and as it is sent.
        let question: String
        var ask: AIPage.Ask
        /// The page that went with it.
        let page: AIPage.Read?
        /// Asked on a private tab, of a model on this Mac: gone with the
        /// last private tab.
        let shy: Bool
        /// Who answered (AIProvider.origin). An answer from one provider is
        /// never sent on to another.
        let origin: String
        /// The same, in words, for the line between two of them.
        let name: String
        var answer = ""
        var done = false
        var failed: String?
        /// Addresses, emails and numbers in the answer the page doesn't have.
        var strays: [String] = []
        /// Something done rather than answered: what it did, in order, and
        /// what it is doing now.
        var does = false
        var steps: [AIDo.Step] = []
        var doing = ""
        /// A page it was in had words written for an AI to follow.
        var steered = false

        /// The answer as it goes with a later question: with what was done.
        var told: String {
            guard !steps.isEmpty else { return answer }
            let did = steps.suffix(12).map(\.words).joined(separator: "; ")
            return (answer.isEmpty ? "(Stopped.)" : answer) + "\n(What was done: \(AIDo.short(did, 900)).)"
        }
    }

    /// Whether a question can go, and to whom.
    enum Readiness: Equatable {
        case ready(AIProvider, model: String)
        /// Nothing chosen yet, or something missing: a key, a model.
        case setup
        /// Set up, and turned off in Settings.
        case off
    }

    @Published private(set) var turns: [Turn] = []
    @Published var draft = ""
    /// The page in front goes with what you ask. Off until you say so, and
    /// off again with a new chat.
    @Published var includesPage = false
    @Published private(set) var reading = false
    /// What a provider off this Mac is sent, not yet agreed to.
    @Published private(set) var notice: String?
    /// The notice is about doing something, not yet begun.
    @Published private(set) var starting = false
    /// Its own session while it does something, for what it asks of you.
    @Published private(set) var session: AgentSession?
    /// Why the last question didn't go, if it didn't.
    @Published private(set) var trouble: String?
    @Published private(set) var readiness: Readiness = .setup
    /// Where answers come from, being changed.
    @Published var settingUp = false

    /// A question on its way, before it is a turn.
    private struct Waiting {
        let question: String
        let ask: AIPage.Ask
        var source: Source
    }

    private enum Source {
        case none
        case tab(Tab)
        /// A page already read, for trying again.
        case kept(AIPage.Read, shy: Bool)
    }

    private weak var browser: Browser?
    private var fence = AIPage.newFence()
    private let hands: AIHands
    private var waiting: Waiting?
    private var task: Task<Void, Never>?
    private var watching: Set<AnyCancellable> = []

    static let longest = 24_000
    static let longestQuestion = 8000

    init(_ browser: Browser) {
        self.browser = browser
        hands = AIHands(browser)
        refresh()
        // A key kept or forgotten, or the choice changed in Settings or in
        // another window's panel: after it has, hence the turn of the loop.
        NotificationCenter.default.publisher(for: AIKeys.changed)
            .merge(with: NotificationCenter.default.publisher(for: Preferences.aiChanged))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &watching)
        AIEngine.shared.$state.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &watching)
        // Disconnected from the column or File while it is at work, even as
        // the model thinks: stopped, as Stop would.
        AgentControl.shared.$sessions.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, let mine = self.hands.session, self.session != nil,
                      !AgentControl.shared.sessions.contains(where: { $0 === mine }) else { return }
                self.stop()
            }
            .store(in: &watching)
        // The last private tab closed: what was asked there goes with it.
        browser.$tabs.map { $0.contains(where: \.shy) }.removeDuplicates().filter { !$0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.forgetPrivate() }
            .store(in: &watching)
    }

    var busy: Bool { reading || turns.last.map { !$0.done } ?? false }

    func refresh() {
        guard let prefs = browser?.prefs else { return }
        readiness = Self.readiness(prefs)
        // Turned off while it is at work: it stops.
        if session != nil, readiness == .off || !prefs.aiDoes { stop() }
    }

    /// Whether what is asked now may be done, not only answered. Never from
    /// a private tab: the tab it works in isn't one.
    private var mayDo: Bool { browser?.prefs.aiDoes == true && browser?.active.map(Self.shy) != true }

    /// The tab it works in, to look at.
    var workTab: Tab? { hands.tab }
    func showWork() { if let tab = hands.tab { browser?.select(tab) } }

    static func readiness(_ prefs: Preferences) -> Readiness {
        guard AI.shipped || Store.testing, let provider = prefs.aiProvider else { return .setup }
        let model = prefs.aiModel(for: provider)
        guard !model.isEmpty,
              provider != .thisMac || AIEngine.shared.state == .ready,
              provider != .custom || AICustom.address != nil,
              !provider.needsKey || AIKeys.hint(for: provider) != nil
        else { return .setup }
        return prefs.ai ? .ready(provider, model: model) : .off
    }

    /// Where it runs, for the foot of the panel.
    var place: String {
        guard case .ready(let provider, let model) = readiness else { return "" }
        let short = model.split(separator: "/").last.map(String.init) ?? model
        return provider == .thisMac ? "On this Mac · \(short)"
            : provider.isLocal ? "On this Mac · \(provider.name) · \(short)"
            : "Sent to \(provider == .custom ? provider.host : provider.name) · \(short)"
    }

    // MARK: - the page in front

    /// A web page in front, one that can go with a question.
    var page: Tab? {
        guard let tab = browser?.active, tab.isWeb,
              let scheme = tab.pageAddress?.scheme?.lowercased(), scheme == "https" || scheme == "http"
        else { return nil }
        return tab
    }

    private static func shy(_ tab: Tab) -> Bool {
        tab.shy || tab.built.map { !$0.configuration.websiteDataStore.isPersistent } == true
    }

    /// In front of a private tab with a provider off this Mac: nothing goes.
    var held: Bool {
        guard case .ready(let provider, _) = readiness, !provider.isLocal, let tab = browser?.active else { return false }
        return Self.shy(tab)
    }

    // MARK: - asking

    func submit() {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !busy, notice == nil else { return }
        guard question.count <= Self.longestQuestion else {
            trouble = "That's too long to ask at once. Keep it under \(Self.longestQuestion.formatted()) characters."
            return
        }
        if begin(Waiting(question: question, ask: .question(question), source: includesPage ? page.map(Source.tab) ?? .none : .none)) {
            draft = ""
        }
    }

    /// The page in front, summed up. It stays in for what you ask next.
    func summarize() {
        about("Summarize this page", .summary)
    }

    /// Something asked of the page in front, from a button.
    func about(_ question: String, _ ask: AIPage.Ask) {
        guard !busy, notice == nil else { return }
        guard let page else { trouble = "Open a web page first."; return }
        includesPage = true
        begin(Waiting(question: question, ask: ask, source: .tab(page)))
    }

    @discardableResult
    private func begin(_ asked: Waiting) -> Bool {
        trouble = nil
        refresh()
        guard case .ready(let provider, _) = readiness else {
            settingUp = true
            return false
        }
        // Nothing leaves this Mac from a private tab, nor what was read in one.
        var private_ = browser?.active.map(Self.shy) ?? false
        if case .kept(_, let shy) = asked.source, shy { private_ = true }
        guard !private_ || provider.isLocal else {
            trouble = "You're in a private tab, where only an AI on this Mac can answer. Nothing was sent."
            return false
        }
        if !provider.isLocal, !Store.settings.bool(forKey: Self.told(provider)) {
            waiting = asked
            notice = AIAssist.notice(for: provider)
            return true
        }
        go(asked)
        return true
    }

    static func told(_ provider: AIProvider) -> String { "ai.told.\(provider.origin)" }
    /// The same, for doing things there: the pages it opens go too.
    static func toldDoing(_ provider: AIProvider) -> String { "ai.told.do.\(provider.origin)" }

    /// The notice read and agreed to: what was asked goes.
    func agree() {
        if starting { return startDoing() }
        guard let waiting, case .ready(let provider, _) = readiness else { return decline() }
        Store.settings.set(true, forKey: Self.told(provider))
        notice = nil
        self.waiting = nil
        begin(waiting)
    }

    /// Not agreed to: nothing goes, and the words come back.
    func decline() {
        if starting, let last = turns.indices.last, !turns[last].done {
            starting = false
            notice = nil
            turns[last].done = true
            turns[last].failed = "Not started."
            return
        }
        if let waiting, case .question(let question) = waiting.ask, draft.isEmpty { draft = question }
        waiting = nil
        notice = nil
    }

    private func go(_ asked: Waiting) {
        guard case .ready(let provider, let model) = readiness else { return }
        switch asked.source {
        case .none:
            send(asked, page: nil, shy: browser?.active.map(Self.shy) ?? false, to: provider, model)
        case .kept(let page, let shy):
            send(asked, page: page, shy: shy, to: provider, model)
        case .tab(let tab):
            reading = true
            let shy = Self.shy(tab)
            task = Task { @MainActor [weak self] in
                let read = await AIPage.read(tab, limit: provider.pageLimit)
                guard let self, !Task.isCancelled, self.reading else { return }
                self.reading = false
                guard let read else {
                    self.trouble = "There's nothing on this page to read."
                    if case .question(let question) = asked.ask, self.draft.isEmpty { self.draft = question }
                    return
                }
                self.send(asked, page: read, shy: shy, to: provider, model)
            }
        }
    }

    private func send(_ asked: Waiting, page: AIPage.Read?, shy: Bool, to provider: AIProvider, _ model: String) {
        let turn = Turn(question: asked.question, ask: asked.ask, page: page, shy: shy, origin: provider.origin,
                        name: provider == .custom ? provider.host : provider.name)
        turns.append(turn)
        Primer.shared.tick(.ask)
        let messages = Self.messages(turns, room: provider.room, fence: fence)
        let does = mayDo && !shy
        let system = AIPage.system(fence: fence, does: does)
        // The key, read now and let go with the request.
        let key = provider.isLocal ? nil : AIKeys.key(for: provider)
        let stream = provider == .thisMac
            ? AIEngine.shared.stream(system: system, messages: messages)
            : AIClient.shared.stream(provider, model: model, system: system, messages: messages, key: key)
        let id = turn.id
        task = Task { @MainActor [weak self] in
            do {
                var text = ""
                for try await piece in stream {
                    guard let self, let last = self.turns.last, last.id == id, !last.done else { return }
                    text += piece
                    if !does || !AIDo.maybeStep(text) { self.turns[self.turns.count - 1].answer = text }
                    // A model talked into writing on and on is stopped.
                    if text.count > Self.longest { break }
                }
                guard let self, !Task.isCancelled, let last = self.turns.last, last.id == id, !last.done else { return }
                if does, Self.starts(text) { return self.wantsToDo(id, provider) }
                self.turns[self.turns.count - 1].answer = text
                self.finish(id, nil)
            } catch {
                self?.finish(id, AIAssist.explain(error, from: provider))
            }
        }
    }

    /// The conversation as it is sent: the newest question whole, then back
    /// through the ones before it for as long as there is room. Only what
    /// the same provider answered, so nothing asked of one reaches another.
    /// Each page goes once, with the last question about it, as it was read
    /// then; an earlier one that no longer fits is left out and said to be.
    static func messages(_ turns: [Turn], room: Int, fence: String) -> [AIMessage] {
        guard let latest = turns.last else { return [] }
        var left = room, seen: Set<String> = [], back: [AIMessage] = []
        for turn in turns.reversed() {
            let newest = turn.id == latest.id
            guard newest || (turn.done && !(turn.answer.isEmpty && turn.steps.isEmpty) && turn.origin == latest.origin) else { continue }
            var text = turn.question
            if let page = turn.page, seen.insert(page.url?.absoluteString ?? page.title).inserted {
                let whole = AIPage.opening(page, turn.ask, fence: fence)
                text = newest || whole.count + turn.told.count <= left ? whole : "(About a page whose text is no longer included.) \(turn.question)"
            }
            let size = text.count + (newest ? 0 : turn.told.count)
            guard newest || size <= left else { break }
            left -= size
            if !newest { back.append(AIMessage(role: .assistant, text: turn.told)) }
            back.append(AIMessage(role: .user, text: text))
        }
        return back.reversed()
    }

    // MARK: - doing

    /// The model's word that this is something to do. Any step counts: it
    /// is given the words for one only once it has started.
    private static func starts(_ text: String) -> Bool {
        switch AIDo.reply(text) {
        case .start, .step, .unclear: return true
        case .words: return false
        }
    }

    /// The first time with this provider, what doing it means is said, and
    /// nothing opens until you agree.
    private func wantsToDo(_ id: UUID, _ provider: AIProvider) {
        guard let last = turns.indices.last, turns[last].id == id else { return }
        turns[last].answer = ""
        turns[last].does = true
        starting = true
        if Store.settings.bool(forKey: Self.toldDoing(provider)) { return startDoing() }
        notice = AIAssist.doingNotice(for: provider)
    }

    private func startDoing() {
        starting = false
        notice = nil
        guard case .ready(let provider, let model) = readiness, let turn = turns.last, turn.does, !turn.done else { return decline() }
        // Another provider chosen meanwhile hasn't been asked this.
        guard provider.origin == turn.origin else { return finish(turn.id, "Where answers come from has changed. Ask again.") }
        Store.settings.set(true, forKey: Self.toldDoing(provider))
        UsageReports.note("chatDoes")
        task = Task { @MainActor [weak self] in await self?.work(turn, provider, model) }
    }

    private func change(_ id: UUID, _ with: (inout Turn) -> Void) {
        guard let index = turns.firstIndex(where: { $0.id == id }), !turns[index].done else { return }
        with(&turns[index])
    }

    /// Step after step, until it has something to say, it is stopped, or it
    /// has taken as many as one request may.
    private func work(_ turn: Turn, _ provider: AIProvider, _ model: String) async {
        let id = turn.id
        // Your words so far, and no one else's: what names a site.
        hands.asked = turns.map(\.question).joined(separator: "\n")
        hands.included = turns.last { $0.page != nil }?.page?.url
        hands.limit = provider.viewLimit
        var base = Self.messages(turns, room: provider.room / 2, fence: fence)
        if let place = hands.place, let last = base.popLast() {
            base.append(AIMessage(role: .user, text: last.text + "\n\n(Your tab is still open. Its title and address, from the website: <\(fence)>\(AIDo.unfenced(place, fence))</\(fence)>)"))
        }
        hands.begin()
        session = hands.session
        defer { if turns.last?.id == id || turns.isEmpty { rest() } }
        let system = AIDo.system(fence: fence, page: hands.included != nil)
        var beats: [AIDo.Beat] = [], failures = 0
        while beats.count < AIDo.most {
            change(id) { $0.doing = beats.isEmpty ? "Starting…" : "Thinking…" }
            let text: String
            do {
                text = try await reply(id, provider, model, system: system, messages: AIDo.messages(base, beats, fence: fence, room: provider.room))
            } catch {
                return finish(id, Task.isCancelled ? "Stopped." : AIAssist.explain(error, from: provider))
            }
            guard !Task.isCancelled, turns.last?.id == id, turns.last?.done == false else { return }
            let act: AIDo.Act, line: String
            switch AIDo.reply(text) {
            case .words(let words):
                change(id) { $0.answer = String(words.prefix(Self.longest)); $0.doing = "" }
                return finish(id, nil)
            case .start:
                beats.append(.init(line: #"{"do":"start"}"#, outcome: "Started. Take the first step."))
                failures += 1
                if failures > 4 { return finish(id, Self.stuck) }
                continue
            case .unclear(let why):
                beats.append(.init(line: AIDo.short(text, 300), outcome: "That step couldn't be read. \(why)"))
                failures += 1
                if failures > 4 { return finish(id, Self.stuck) }
                continue
            case .step(let asked, let said): (act, line) = (asked, said)
            }
            change(id) { $0.doing = act.doing }
            let done = await hands.take(act)
            session = hands.session
            guard !Task.isCancelled, turns.last?.id == id, turns.last?.done == false else { return }
            // Paused, then disconnected, from the column or File.
            guard let session, AgentControl.shared.sessions.contains(where: { $0 === session }) else { return finish(id, "Stopped.") }
            if AIPage.addressesAI(done.view) { change(id) { $0.steered = true } }
            if let step = done.step { change(id) { $0.steps.append(step) } }
            failures = done.failed ? failures + 1 : 0
            var outcome = done.outcome
            if beats.suffix(2).filter({ $0.line == line }).count == 2 { outcome += " You have now tried this three times: do something else, or say you're stuck." }
            beats.append(.init(line: line, outcome: outcome, view: done.view, keeps: done.keeps))
            if failures > 5 { return finish(id, Self.stuck) }
        }
        finish(id, "That's \(AIDo.most) steps, so Moyur stopped here. Say “keep going” to go on.")
    }

    private static let stuck = "Moyur couldn't get any further. Try saying it another way, or choose a stronger model."

    /// The model's next reply, whole. A limit that lifts within a minute or
    /// so is waited out, and a stumble tried once more.
    private func reply(_ id: UUID, _ provider: AIProvider, _ model: String, system: String, messages: [AIMessage]) async throws -> String {
        var waits = 0, stumbles = 0
        while true {
            do {
                let key = provider.isLocal ? nil : AIKeys.key(for: provider)
                let stream = provider == .thisMac
                    ? AIEngine.shared.stream(system: system, messages: messages)
                    : AIClient.shared.stream(provider, model: model, system: system, messages: messages, key: key)
                var text = ""
                for try await piece in stream {
                    text += piece
                    if text.count > Self.longest { break }
                }
                try Task.checkCancellation()
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return text }
                guard stumbles < 1 else { throw AIError.unreadable }
                stumbles += 1
            } catch AIError.wait(let seconds, _) where seconds <= 90 && waits < 3 {
                waits += 1
                change(id) { $0.doing = "Waiting for \(turnName(id))'s limit, about \(Int(seconds.rounded(.up))) s…" }
                try await Task.sleep(for: .seconds(max(seconds, 1) + 0.5))
                change(id) { $0.doing = "Thinking…" }
            } catch AIError.http(let status, _) where status >= 500 && stumbles < 1 {
                stumbles += 1
                try await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func turnName(_ id: UUID) -> String { turns.first { $0.id == id }?.name ?? "the provider" }

    private func rest() {
        hands.rest()
        session = nil
    }

    private func finish(_ id: UUID, _ failed: String?) {
        guard let index = turns.firstIndex(where: { $0.id == id }), !turns[index].done else { return }
        turns[index].done = true
        turns[index].doing = ""
        turns[index].failed = failed ?? (turns[index].answer.isEmpty ? "No answer came back. Try again, or choose another model." : nil)
        // Checked away from the window's thread: a long answer is a long look.
        // What it found elsewhere isn't meant to be on the page you included.
        guard let read = turns[index].page, !turns[index].answer.isEmpty, !turns[index].does else { return }
        let answer = turns[index].answer
        Task.detached(priority: .userInitiated) { [weak self] in
            let strays = AIPage.strays(in: answer, from: read)
            guard !strays.isEmpty else { return }
            await self?.point(out: strays, in: id)
        }
    }

    private func point(out strays: [String], in id: UUID) {
        guard let index = turns.firstIndex(where: { $0.id == id }) else { return }
        turns[index].strays = strays
    }

    /// Stopped where it is. What has come stays.
    func stop() {
        task?.cancel()
        task = nil
        reading = false
        if starting { starting = false; notice = nil }
        rest()
        if let last = turns.indices.last, !turns[last].done {
            turns[last].done = true
            turns[last].doing = ""
            if turns[last].answer.isEmpty { turns[last].failed = "Stopped." }
        }
    }

    /// The last question again, with the page as it was read.
    func retry() {
        guard !busy, notice == nil, let last = turns.last, last.failed != nil else { return }
        let source = last.page.map { Source.kept($0, shy: last.shy) } ?? .none
        if begin(Waiting(question: last.question, ask: last.ask, source: source)) {
            turns.removeAll { $0.id == last.id }
        }
    }

    func newChat() {
        stop()
        hands.forget()
        turns = []
        waiting = nil
        notice = nil
        trouble = nil
        includesPage = false
        fence = AIPage.newFence()
    }

    private func forgetPrivate() {
        guard turns.contains(where: \.shy) else { return }
        if turns.last?.shy == true { stop() }
        turns.removeAll(where: \.shy)
    }
}

enum AIAssist {
    /// What a provider off this Mac is sent, said once, the first time it is
    /// used — and a word on what it does with it where that matters.
    static func notice(for provider: AIProvider) -> String {
        var text = "What you ask goes to \(provider.host)"
        text += provider == .openRouter ? ", which passes it to the model's provider." : "."
        text += " When you include a page, its text and address go too. Nothing is sent until you ask, never from a private tab, and Moyur keeps no copy. Their terms and privacy policy apply."
        switch provider {
        case .gemini:
            text += "\n\nWith a free key, outside the EEA, Switzerland and the UK, Google may use what you send to improve its products, and people may read it. Leave private pages out."
        case .mistral:
            text += "\n\nWith a free key, Mistral may train its models on what you send. You can turn that off in your Mistral account."
        case .openRouter:
            text += "\n\nMoyur asks OpenRouter to use only providers that keep nothing (zero data retention)."
        default:
            break
        }
        return text
    }

    /// What doing something means, said the first time with each provider.
    static func doingNotice(for provider: AIProvider) -> String {
        var text = "Moyur works in a tab of its own, signed out of your accounts unless you say yes. It asks before pressing anything that could buy, send, post, delete or sign in, and never types passwords or card numbers. You can stop it at any time."
        if !provider.isLocal {
            text += "\n\nWhat is on the pages it opens goes to \(provider.host), a step at a time."
        }
        if provider.route == .free {
            text += " Each step counts towards your free account's limit, so a longer job may pause or run out."
        }
        return text + "\n\nIt can make mistakes. Check anything that matters."
    }

    /// What went wrong, in words that say what to do about it, then what the
    /// provider itself said.
    static func explain(_ error: Error, from provider: AIProvider) -> String {
        if case AIError.wait(_, let said)? = error as? AIError { return explain(AIError.http(429, said), from: provider) }
        guard case AIError.http(let status, let said)? = error as? AIError else { return error.localizedDescription }
        let name = provider == .custom ? provider.host : provider.name
        let plain: String
        switch status {
        case 401: plain = "\(name) didn't accept your key. Check it, or make a new one."
        case 402: plain = "Your \(name) account needs credit for this model."
        case 404: plain = "\(name) doesn't have this model. Choose another."
        case 413: plain = "That's more than \(name) takes at once. Ask without the page, or start a new chat."
        case 429: plain = "You've reached \(name)'s limit for now. Wait a minute, or choose somewhere else."
        case 500...: plain = "\(name) is having trouble. Try again in a moment."
        default: return error.localizedDescription
        }
        return said.isEmpty ? plain : "\(plain)\n\(said) (\(status))"
    }
}

extension Browser {
    /// View › Summarize Page.
    func summarizePage() {
        guard showChat() else { return }
        if case .ready = chat.readiness { chat.summarize() }
    }

    /// View › Ask About This Page…: the panel, with the page in.
    func askAboutPage() {
        UsageReports.note("askAboutPage")
        guard showChat() else { return }
        if chat.page != nil { chat.includesPage = true }
    }
}
