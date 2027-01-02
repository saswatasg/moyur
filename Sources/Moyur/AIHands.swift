import Foundation

/// The steps of Moyur's chat, taken: in a tab of its own, as an agent's are
/// and through the same gates (AgentControl). One conversation's: what you
/// ask next goes on in the same tab.
@MainActor
final class AIHands {
    /// What a step came to.
    struct Done {
        var outcome: String
        var view = ""
        var keeps = false
        /// As the chat lists it; nil for a look, which is nothing done.
        var step: AIDo.Step?
        var failed = false
    }

    private weak var browser: Browser?
    private let control = AgentControl.shared
    private(set) var session: AgentSession?
    /// The one before, while its tabs may still be wanted.
    private var before: AgentSession?
    /// The pages it is in, the newest last: one a click opened is on top of
    /// the one it was clicked in.
    private var pages: [String] = []
    private var refs: [String: AIDo.Ref] = [:]

    /// What you asked, in your words: the sites they name need no asking.
    var asked = ""
    /// The page you included, if you did.
    var included: URL?
    /// How much of a page it is shown, in characters.
    var limit = 14_000
    /// Sites you let it go to.
    private var allowed: Set<String> = []

    init(_ browser: Browser) { self.browser = browser }

    var tab: Tab? {
        guard let page = pages.last, let session = session ?? before else { return nil }
        return control.tab(page, of: session)
    }

    /// Where its tab is, for what is asked next.
    var place: String? {
        guard let tab, let url = tab.address else { return nil }
        return "\(AIDo.short(tab.title, 80)) (\(AgentRules.url(url.absoluteString)))"
    }

    func begin() {
        guard session == nil, let browser else { return }
        session = control.enter(browser, from: before)
        before = nil
        if tab == nil { pages = []; refs = [:] }
    }

    /// Done, or stopped. The tab stays, and is taken up again if you ask for
    /// more in the same chat.
    func rest() {
        guard let session else { return }
        self.session = nil
        before = session
        control.leave(session)
    }

    func forget() {
        rest()
        before = nil
        pages = []
        refs = [:]
        allowed = []
        included = nil
        asked = ""
    }

    // MARK: - a step

    func take(_ act: AIDo.Act) async -> Done {
        guard session != nil else { return Done(outcome: "Stopped.", failed: true) }
        switch act {
        case .open(let text, let mine): return await open(text, mine: mine)
        case .openPage(let mine):
            guard let included else { return Done(outcome: "No page was included.", failed: true) }
            return await open(included.absoluteString, mine: mine)
        case .search(let words):
            guard let url = browser?.searchURL(for: words) else { return Done(outcome: "Searching isn't possible here.", failed: true) }
            var done = await go(to: url, mine: false)
            if !done.failed { done.step = .init(icon: "magnifyingglass", words: "Searched for “\(AIDo.short(words, 60))”") }
            return done
        case .click(let on):
            guard let ref = refs[on] else { return unknown(on) }
            if let href = ref.href, let url = URL(string: href), url.host() != nil, !(await may(url)) { return refused(url) }
            return await carry(["do": "click", "element": ref.element], "cursorarrow.click", "Pressed \(called(ref))")
        case .type(let on, let text, let send):
            guard let ref = refs[on] else { return unknown(on) }
            // Where a link or a redirect left it, asked about before
            // anything is written there.
            if let here = tab?.pageAddress ?? tab?.address, !(await may(here)) { return refused(here) }
            return await carry(["do": "type", "element": ref.element, "text": text, "submit": send], "keyboard",
                             "Typed “\(AIDo.short(text, 50))”" + (ref.name.isEmpty ? "" : " in \(AIDo.short(ref.name, 40))"))
        case .choose(let on, let option):
            guard let ref = refs[on] else { return unknown(on) }
            return await carry(["do": "select", "element": ref.element, "text": option], "list.bullet", "Chose “\(AIDo.short(option, 50))”")
        case .tick(let on, let to):
            guard let ref = refs[on] else { return unknown(on) }
            return await carry(["do": "check", "element": ref.element, "on": to], to ? "checkmark.square" : "square",
                             (to ? "Ticked " : "Unticked ") + called(ref))
        case .key(let key): return await carry(["do": "press", "key": key], "keyboard", "Pressed \(AIDo.short(key, 20))")
        case .scroll(let up):
            guard let page = pages.last else { return nowhere }
            let out = await say(["do": "scroll", "page": page, "dy": up ? -700.0 : 700.0])
            if let failed = failure(out) { return failed }
            return await seen("Scrolled \(up ? "up" : "down").")
        case .look:
            guard pages.last != nil else { return nowhere }
            return await seen("Your tab now.")
        case .read(let from):
            guard let page = pages.last else { return nowhere }
            let out = await say(["do": "markdown", "page": page, "mode": from > 0 ? "all" : "main"])
            if let failed = failure(out) { return failed }
            return Done(outcome: "Read.", view: header(out) + AIDo.words(out, from: from, limit: limit), keeps: true,
                        step: from > 0 ? nil : .init(icon: "text.alignleft", words: "Read \(site ?? "the page")"))
        case .back: return await back()
        case .answer(let ok, let text):
            var request: [String: Any] = ["do": "dialog", "answer": text != nil && ok ? "type" : ok ? "accept" : "dismiss"]
            if let text { request["text"] = text }
            return await carry(request, "bubble.left", ok ? "Said OK to the page" : "Said Cancel to the page")
        case .ask(let words):
            let out = await say(["do": "ask", "message": words])
            if let failed = failure(out) { return failed }
            let how = out["answer"] as? String
            let asked = AIDo.Step(icon: "person.wave.2", words: "Asked you: \(AIDo.short(words, 90))")
            guard pages.last != nil else { return Done(outcome: how == "done" ? "They did it." : "They couldn't.", step: asked) }
            var done = await seen(how == "done" ? "They pressed Done." : how == "cannot" ? "They said they can't do it." : "Nobody answered.")
            done.step = asked
            return done
        }
    }

    // MARK: going places

    private func open(_ text: String, mine: Bool) async -> Done {
        guard let url = AgentRules.address(text) else {
            return Done(outcome: "Only http and https addresses can be opened.", failed: true)
        }
        return await go(to: url, mine: mine)
    }

    private func go(to url: URL, mine: Bool) async -> Done {
        guard let session else { return Done(outcome: "Stopped.", failed: true) }
        if !(await may(url, mine: mine)) { return refused(url) }
        // Signed in from here on: a session keeps the one profile it began
        // with, so it is a new one, and the signed-out tab goes.
        if mine, let profile = session.profile, profile != .personal, let browser {
            for page in pages { _ = await say(["do": "close", "page": page]) }
            guard self.session != nil else { return Done(outcome: "Stopped.", failed: true) }
            pages = []
            refs = [:]
            control.leave(session)
            self.session = control.enter(browser)
        }
        let step = AIDo.Step(icon: "globe", words: "Opened \(Self.bare(url.host() ?? "a page"))")
        let out: [String: Any]
        if let page = pages.last, tab != nil {
            out = await say(["do": "go", "page": page, "url": url.absoluteString])
        } else {
            var request: [String: Any] = ["do": "open", "url": url.absoluteString]
            if mine { request["profile"] = AgentProfile.personal.rawValue }
            out = await say(request)
            if let page = out["page"] as? String { pages = [page] }
        }
        if let failed = failure(out, step) {
            guard mine, (out["error"] as? [String: Any])?["code"] as? String == "declined" else { return failed }
            return Done(outcome: "They chose not to use their sign-ins. You can go on signed out, without signed_in.",
                        step: .init(icon: "person.crop.circle", words: "You kept your sign-ins to yourself"), failed: true)
        }
        var done = await seen(note(out, "Opened."), words: true)
        done.step = step
        return done
    }

    private func back() async -> Done {
        guard let page = pages.last else { return nowhere }
        let step = AIDo.Step(icon: "arrow.uturn.backward", words: "Went back")
        if let tab, tab.built?.canGoBack != true, pages.count > 1 {
            _ = await say(["do": "close", "page": page])
            if pages.count > 1 { pages.removeLast() }
        } else {
            let out = await say(["do": "back", "page": page])
            if let failed = failure(out, step) { return failed }
        }
        var done = await seen("Went back.")
        done.step = step
        return done
    }

    /// Whether it may go there unasked. Signed out and shown nothing of
    /// yours, anywhere on the web. Once it is signed in as you, or has read
    /// a page you included, only where your words, or that page, point: an
    /// address made up by a page it read could carry off what it knows. A
    /// place on your own network is always asked about.
    private func may(_ url: URL, mine: Bool = false) async -> Bool {
        guard let session, let host = url.host()?.lowercased() else { return false }
        let site = Vault.registrable(host).isEmpty ? host : Vault.registrable(host)
        let guarded = mine || session.profile == .personal || included != nil || AIDo.nearby(host)
        guard guarded, !allowed.contains(site), !AIDo.named(host, in: asked, site: Vault.registrable) else { return true }
        if let own = included?.host()?.lowercased(), own == host || Vault.registrable(own) == site { return true }
        // A search, at its own address: not every page there, some of which
        // send on to anywhere.
        if let engine = browser?.searchURL(for: "x"), engine.host()?.lowercased() == host, engine.path == url.path { return true }
        // Called by name in your words, and somewhere you go.
        if AIDo.hinted(host, in: asked, site: Vault.registrable), let history = browser?.history,
           history.visits(to: [host, site, "www." + site]).values.contains(where: { $0 > 0 }) { return true }
        guard await control.mayVisit(site, in: session) else { return false }
        allowed.insert(site)
        return true
    }

    private func refused(_ url: URL) -> Done {
        let host = Self.bare(url.host() ?? "there")
        return Done(outcome: "The person said no to going to \(host). Don't try another way there.",
                    step: .init(icon: "hand.raised", words: "You said no to \(host)", failed: true), failed: true)
    }

    // MARK: doing and seeing

    private func say(_ request: [String: Any]) async -> [String: Any] {
        guard let session else { return AgentRefusal(code: "stopped", message: "Stopped in Moyur").said }
        return await control.perform(request, in: session)
    }

    private func carry(_ request: [String: Any], _ icon: String, _ words: String) async -> Done {
        guard let page = pages.last else { return nowhere }
        var request = request
        if request["element"] == nil { request["page"] = page }
        let step = AIDo.Step(icon: icon, words: words)
        let out = await say(request)
        if let failed = failure(out, step) { return failed }
        // A new tab it opened is where it goes on.
        if let opened = (out["opened"] as? [String])?.last { pages.append(opened) }
        let moved = out["navigated"] as? Bool == true || out["opened"] != nil
        var done = await seen(note(out, words + "."), words: moved)
        done.step = step
        return done
    }

    /// What happened, and the tab as it is after: its controls, and with a
    /// new page the start of its words.
    private func seen(_ outcome: String, words: Bool = false) async -> Done {
        guard let page = pages.last else { return Done(outcome: outcome) }
        let look = await say(["do": "look", "page": page, "max_nodes": 600])
        if let failed = failure(look) { return Done(outcome: outcome + " " + failed.outcome) }
        let (controls, found) = AIDo.controls(look, limit: words ? limit * 3 / 5 : limit)
        // Refs last as long as the document: the ones from before stay good
        // only on the same one, and Moyur says so if they aren't.
        refs.merge(found) { _, new in new }
        var view = header(look) + controls
        if words {
            let read = await say(["do": "markdown", "page": page, "mode": "main"])
            if read["error"] == nil { view += "\n\nIts words:\n" + AIDo.words(read, limit: limit * 2 / 5) }
        }
        return Done(outcome: outcome, view: view)
    }

    private func header(_ out: [String: Any]) -> String {
        "\(AIDo.short(tab?.title ?? "", 120)) · \(out["url"] as? String ?? "")\n\n"
    }

    /// What Moyur has to add: a pop-up up, a page still loading or not there.
    private func note(_ out: [String: Any], _ words: String) -> String {
        var words = words
        if out["approved"] as? String == "person" { words += " The person allowed it." }
        if let dialog = out["dialog"] as? String { words += " The page asks: \(dialog) Use answer." }
        if let failed = out["failure"] as? String { words += " It didn't load: \(failed)" }
        if out["timeout"] as? Bool == true { words += " It may still be loading." }
        return words
    }

    private func failure(_ out: [String: Any], _ step: AIDo.Step? = nil) -> Done? {
        guard let error = out["error"] as? [String: Any] else { return nil }
        let code = error["code"] as? String ?? "", message = error["message"] as? String ?? "It didn't work."
        var said = message.hasSuffix(".") ? message : message + "."
        var step = step
        switch code {
        case "declined":
            said = "The person said no\(message.hasPrefix("nobody") ? ", or didn't answer" : ""). Don't try another way round it."
            step = step.map { .init(icon: "hand.raised", words: "You said no: " + $0.words.prefix(1).lowercased() + $0.words.dropFirst(), failed: true) }
        case "secret_field":
            said = "That is a secret only the person may type: use ask."
            // Never what it would have typed there.
            step = step.map { _ in .init(icon: "lock", words: "Left a private field for you", failed: true) }
        case "stale_element", "detached": said = "The page has changed since: look again."
        case "dialog_open": said = "The page asks: \(message) Use answer."
        case "stale_page": said = "Your tab was closed. Open the page again."; pages = Array(pages.dropLast())
        default: break
        }
        // Said as tried, never as done.
        if let tried = step, !tried.failed { step = .init(icon: tried.icon, words: "Didn't work: " + tried.words, failed: true) }
        return Done(outcome: "That didn't work. " + said, step: step, failed: true)
    }

    private var nowhere: Done { Done(outcome: "Your tab has no page yet: search or open one.", failed: true) }
    private func unknown(_ on: String) -> Done { Done(outcome: "There is no \(on) on this page: look again.", failed: true) }
    private func called(_ ref: AIDo.Ref) -> String { ref.name.isEmpty ? "a button" : "“\(AIDo.short(ref.name, 60))”" }
    private var site: String? { tab?.address?.host().map(Self.bare) }
    private static func bare(_ host: String) -> String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
}
