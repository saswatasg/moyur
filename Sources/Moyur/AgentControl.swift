import AppKit
import OSLog
import WebKit

// A coding agent on this Mac — Claude Code, Codex — using the window you
// already have open, when you let it.
//
// Off unless switched on in Settings › AI and agents, and the switch
// leaves a mark in the keychain as the bench's does (SwitchMark): a setting
// some other program wrote is put back to off at launch. On, Moyur listens
// on a Unix socket, Agent/agent.sock in its own folder: the folder 0700 and
// this user's, the socket 0600, and the other end checked for the same uid
// before a byte is read. Never on the network. `moyur-mcp` at the root of
// the repository is the client an agent runs.
//
// Each connection asks first. Its first line says who it is, and the window
// shows "<name> wants to use Moyur" with Allow and Don't Allow; nothing
// else it sends is looked at until you answer, and only a mouse click in
// that window answers. Allowed, it lasts as long as that connection does,
// or until Disconnect (Pause, then Disconnect, in the column's foot or the
// strip and in File — never over the page, AgentBanner),
// or its window closes, or it asks nothing for five minutes. The next connection asks again, unless
// you ticked "Always allow" for it: then it is let in without asking while
// the program that started it still passes the code signature remembered,
// and it gives the same name (AgentTrust) — still with Stop, "allowed
// automatically". One agent at a time; after Don't Allow, Stop, or
// a question left unanswered, nobody asks again for a few seconds, so a
// client can't bury you in questions.
//
// It works in tabs of its own: opened at the end of your row, never
// selected for you, never in your session, never a script's (the bench's).
// Your own tabs it can list and read only if you ticked "Let it see my open
// tabs", and it never clicks, types or goes anywhere in them, and waits on
// nothing in them but their address and title. Private tabs it never sees.
//
// What it can do is the list of verbs below, each checked here, not in the
// client: no script or CSS of its own runs in a page, only Moyur's
// (PageScripts), in Moyur's own world — but for eval, when you turn it on,
// on this Mac's own addresses and sites you add. Values of password, card and
// one-time-code fields never leave the page — those it fills itself, and
// any box seen as a password, stay secret for good — and pictures black out
// those, every frame, and whatever can't be read. Secret-looking values are
// taken out of the addresses it is given. No cookies, no storage, nothing
// from the keychain, no camera, microphone, screen, location or
// notifications, and no offer to save a password it signed in with. No
// files chosen but from folders you allowed; downloads only into Moyur
// Agent in your downloads folder, never opened (AgentDownloads); and no
// address but http and https: not
// Moyur's own pages, Settings, extensions or file://, and no link handed
// to another app. Keys and clicks go to its page's view, never through the
// app, so none of Moyur's shortcuts hears them, and ⌘ and ctrl-letters
// are refused. Requests are paced to something like a person's speed, each
// step checks it is still allowed, and each is written to the unified log,
// category "Agent", without what the page says.
//
// Out of scope: another process this user trusted with Accessibility and
// input control can make up mouse events that look like a hand's.

// MARK: - consent

/// Where one connection stands with you. Plain, so its rules can be tested
/// without a socket or a window.
struct AgentConsent: Equatable {
    enum State: Equatable {
        /// Connected, and not yet said who it is.
        case connected
        /// The question is up.
        case asking
        case allowed
        case refused
        /// Stopped, gone, or the setting turned off. Nothing comes back from here.
        case ended
    }

    enum Verdict: Equatable {
        case go
        /// Held until you answer.
        case wait
        case refuse(String)
    }

    enum Use { case read, drive }

    private(set) var state: State = .connected
    /// "Let it see my open tabs", ticked when it was allowed.
    private(set) var seesTabs = false

    /// It said who it is: the question goes up. Once.
    @discardableResult
    mutating func hello() -> Bool {
        guard state == .connected else { return false }
        state = .asking
        return true
    }

    /// Your answer. Only to a question that is up.
    mutating func answer(allow: Bool, seesTabs: Bool) {
        guard state == .asking else { return }
        state = allow ? .allowed : .refused
        self.seesTabs = allow && seesTabs
    }

    mutating func end() {
        state = .ended
        seesTabs = false
    }

    /// What a request may do now.
    func verdict(for verb: String) -> Verdict {
        switch state {
        case .connected: return verb == "hello" ? .go : .refuse("hello_first")
        case .asking: return .wait
        case .allowed: return verb == "hello" ? .refuse("said_hello") : .go
        case .refused: return .refuse("not_allowed")
        case .ended: return .refuse("stopped")
        }
    }

    /// A tab of its own it may read and drive; one of yours only read, and
    /// only if you said so.
    func may(_ use: Use, own: Bool) -> Bool {
        guard state == .allowed else { return false }
        return own || (use == .read && seesTabs)
    }
}

// MARK: - rules

/// What an agent may be given, and where it may go: plain functions, tested
/// on their own (AgentControlTests).
@MainActor
enum AgentRules {
    /// An address to open or go to: http or https, with a host, and no
    /// name or password in it. A bare host is taken as https.
    static func address(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: { $0.isWhitespace }) else { return nil }
        var url = URL(string: trimmed)
        if url?.scheme == nil || url?.host == nil, !trimmed.contains(":") {
            url = URL(string: "https://" + trimmed)
        }
        guard let url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url
    }

    /// Whether a page in an agent's tab may go somewhere by itself — a link,
    /// a redirect, a script. The web, and the blank and generated pages the
    /// web makes; never Moyur's own pages, an extension's, a file, or a
    /// scheme some other app would be handed.
    static func mayLoad(_ url: URL) -> Bool {
        ["http", "https", "about", "blob", "data"].contains(url.scheme?.lowercased() ?? "")
    }

    /// A key to press: "Enter", "Tab", "Escape", "Backspace", "Delete", the
    /// arrows, "Home", "End", "PageUp", "PageDown", "Space", or one
    /// character, after "shift+" or "alt+"; "ctrl+" only before a named key.
    /// Never ⌘: with it, a key is a command — copy, paste, close — and those
    /// are yours. Never ctrl and a character: Cocoa's Emacs keys (ctrl+k,
    /// ctrl+y) cut and yank text, which could carry a password's into a
    /// field that can be read.
    static func key(_ spec: String) -> (code: UInt16, characters: String, flags: NSEvent.ModifierFlags)? {
        var parts = spec.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        // "shift++" is shift and the plus key.
        if spec.hasSuffix("++") { parts = Array(parts.dropLast(2)) + ["+"] }
        guard let last = parts.popLast(), !last.isEmpty else { return nil }
        var flags: NSEvent.ModifierFlags = []
        for part in parts {
            switch part.lowercased() {
            case "shift": flags.insert(.shift)
            case "alt", "opt", "option": flags.insert(.option)
            case "ctrl", "control": flags.insert(.control)
            default: return nil
            }
        }
        func function(_ code: Int) -> String { String(Character(UnicodeScalar(UInt32(code))!)) }
        let named: [String: (UInt16, String)] = [
            "enter": (36, "\r"), "return": (36, "\r"), "tab": (48, "\t"), "escape": (53, "\u{1b}"),
            "esc": (53, "\u{1b}"), "backspace": (51, "\u{7f}"), "delete": (117, function(NSDeleteFunctionKey)),
            "arrowup": (126, function(NSUpArrowFunctionKey)), "arrowdown": (125, function(NSDownArrowFunctionKey)),
            "arrowleft": (123, function(NSLeftArrowFunctionKey)), "arrowright": (124, function(NSRightArrowFunctionKey)),
            "home": (115, function(NSHomeFunctionKey)), "end": (119, function(NSEndFunctionKey)),
            "pageup": (116, function(NSPageUpFunctionKey)), "pagedown": (121, function(NSPageDownFunctionKey)),
            "space": (49, " "),
        ]
        if let (code, characters) = named[last.lowercased()] {
            if [123, 124, 125, 126, 115, 119, 116, 121, 117].contains(code) { flags.insert(.function) }
            return (code, characters, flags)
        }
        guard last.count == 1, let character = last.first, !character.isNewline, !flags.contains(.control),
              typeable(last) else { return nil }
        return (Bench.keyCode(for: character), last, flags)
    }

    /// What wait_for waits on: text in the page, a control by role and
    /// name, the address or the title. Never a CSS selector: attribute
    /// selectors (escaped any way CSS allows), :placeholder-shown, :invalid
    /// or :autofill can each be made to answer what a field holds, a letter
    /// at a time. On one of your tabs, only its address and title. The
    /// address and title are checked here, against the address as the agent
    /// is given it (`url`, with secrets taken out of it), never in the page.
    struct Condition {
        /// For PageScripts.check: text, role, name.
        var page: [String: Any] = [:]
        var url: String?
        var title: String?
        var gone = false
        var none: Bool { page.isEmpty && url == nil && title == nil }

        func met(page ok: Bool, url address: String, title said: String) -> Bool {
            var all = ok
            if let url { all = all && AgentRules.url(address).contains(url) }
            if let title { all = all && said.contains(title) }
            return gone ? !all : all
        }
    }

    static func condition(_ request: [String: Any], own: Bool) -> Result<Condition, AgentRefusal> {
        if request["selector"] != nil {
            return .failure(AgentRefusal(code: "bad_condition", message: "wait_for takes no selector",
                                         hint: "Wait for text, a role and name, the url or the title."))
        }
        var out = Condition()
        for key in ["text", "role", "name"] {
            guard let value = request[key] as? String else { continue }
            guard own else {
                return .failure(AgentRefusal(code: "bad_condition", message: "On the person's tab, only url and title",
                                             hint: "Open the address in a tab of your own to wait on its content."))
            }
            out.page[key] = value
        }
        out.url = request["url"] as? String
        out.title = request["title"] as? String
        out.gone = request["gone"] as? Bool ?? false
        return .success(out)
    }

    /// An address as an agent is given it: the values of anything in its
    /// query or fragment named like a password, a code or a token taken out.
    /// A sign-in sent by GET, or a link back from one, carries them there.
    nonisolated static func url(_ text: String) -> String {
        guard var parts = URLComponents(string: text) else { return text }
        let named = #"pass|pwd|^pw\d*$|^p$|^pwd?\d*$|mdp|kennwort|contrase|senha|parol|wachtwoord|losen|salasana|haslo|otp|code|token|secret|auth|key|session|sig|cvc|cvv|card|pin$"#
        func hidden(_ items: [URLQueryItem]) -> [URLQueryItem] {
            items.map { item in
                guard item.value?.isEmpty == false,
                      item.name.range(of: named, options: [.regularExpression, .caseInsensitive]) != nil else { return item }
                return URLQueryItem(name: item.name, value: "redacted")
            }
        }
        var changed = false
        if let items = parts.queryItems {
            let kept = hidden(items)
            if kept != items { parts.queryItems = kept; changed = true }
        }
        // access_token=… after the #, as OAuth hands it back.
        if let fragment = parts.fragment, fragment.contains("=") {
            var inner = URLComponents()
            inner.query = fragment
            if let items = inner.queryItems {
                let kept = hidden(items)
                if kept != items, let query = { var c = URLComponents(); c.queryItems = kept; return c.query }() {
                    parts.fragment = query
                    changed = true
                }
            }
        }
        return changed ? (parts.string ?? text) : text
    }

    /// A click on Allow, Don't Allow or Stop that came from a person: the
    /// mouse, in that window. A press through Accessibility arrives with no
    /// mouse event at all, and is refused. Events made up by another trusted
    /// process (CGEventPost, a tool with Accessibility and input access) look
    /// like a hand's, and are out of what this can tell.
    ///
    /// `NSApp.currentEvent` can be an earlier click still current when a
    /// press through Accessibility comes, so the click must also be newer
    /// than `after` (the question's first half second past), and land on
    /// the very control pressed (`on`), in the window it is in.
    static func isClick(_ event: NSEvent?, on view: NSView?, in window: NSWindow?, after: TimeInterval) -> Bool {
        guard let event, let view, let window, view.window === window,
              [.leftMouseDown, .leftMouseUp].contains(event.type),
              event.windowNumber == window.windowNumber, event.timestamp > after else { return false }
        return view.bounds.contains(view.convert(event.locationInWindow, from: nil))
    }

    /// Text an agent may type: no control characters but tab and newline.
    /// ctrl+k is "\u{0b}" and ctrl+y "\u{19}" by another name.
    static func typeable(_ text: String) -> Bool {
        !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) && !"\t\n\r".unicodeScalars.contains($0) }
    }

    /// A page's question asking for a password, a card's number or code,
    /// or a one-time code: the person's to answer.
    static func asksSecret(_ message: String) -> Bool {
        message.range(of: #"pass ?word|passcode|\bpin\b|one.?time|\botp\b|2fa|verification code|security code|\bcvv\b|\bcvc\b|card number"#,
                      options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Folders the person lets agents upload files from (Settings ›
    /// Agents): none unless they add one.
    static var uploadFolders: [String] { Store.settings.stringArray(forKey: "agentUploadFolders") ?? [] }

    /// A file an agent may upload: a plain file, not hidden nor in a hidden
    /// folder, inside a folder the person allowed, links followed first.
    static func uploadable(_ path: String) throws -> URL {
        let folders = uploadFolders.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL.path }
        guard !folders.isEmpty else {
            throw AgentRefusal(code: "uploads_off", message: "uploads are off", hint: "the person can allow a folder in Settings › AI and agents")
        }
        let given = (path.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        guard given.hasPrefix("/") else { throw AgentRefusal(code: "bad_path", message: "not a full path", hint: "such as ~/Downloads/cv.pdf") }
        let file = URL(fileURLWithPath: given).resolvingSymlinksInPath().standardizedFileURL
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder), !isFolder.boolValue else {
            throw AgentRefusal(code: "no_file", message: "no such file")
        }
        guard let folder = folders.first(where: { file.path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }),
              !file.path.dropFirst(folder.count).split(separator: "/").contains(where: { $0.hasPrefix(".") }) else {
            throw AgentRefusal(code: "not_allowed_folder", message: "not in a folder the person allowed",
                               hint: "allowed: " + folders.map { ($0 as NSString).abbreviatingWithTildeInPath }.joined(separator: ", "))
        }
        return file
    }

    /// Sites the person added in Settings › AI and agents where `eval` may run,
    /// besides this Mac's own addresses.
    static var evalHosts: [String] { Store.settings.stringArray(forKey: "agentEvalHosts") ?? [] }

    /// Where `eval` may run (spec section 10): an http or https page on this
    /// Mac's own addresses (localhost, 127.x.x.x, ::1, a name ending
    /// .localhost or .test) or on a host the person added, that host
    /// exactly: a site's other names and its subdomains aren't added with it.
    static func evalAllows(_ url: URL?, added: [String]) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              var host = url.host(percentEncoded: false)?.lowercased() else { return false }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty else { return false }
        if host == "localhost" || host == "::1" || host.hasSuffix(".localhost") || host.hasSuffix(".test") { return true }
        if host.wholeMatch(of: #/127\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}/#) != nil { return true }
        return added.contains { evalHost($0) == host }
    }

    /// A site as the person typed it, as eval's list keeps it: its host
    /// alone, lowercased. Nil for what isn't one, and for a bare name
    /// without a dot, which would read as a whole top-level domain.
    static func evalHost(_ typed: String) -> String? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty, !text.contains(where: { $0.isWhitespace }) else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), url.user == nil, var host = url.host(percentEncoded: false)?.lowercased() else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        guard host.wholeMatch(of: #/[a-z0-9-]+(\.[a-z0-9-]+)+/#) != nil else { return nil }
        return host
    }

    /// Secret-looking values taken out of every address in a piece of text,
    /// as a page's failure says where it failed.
    nonisolated static func scrubbed(_ text: String) -> String {
        guard let found = try? NSRegularExpression(pattern: #"[a-zA-Z][a-zA-Z0-9+.\-]*://[^\s"'<>]+"#) else { return text }
        var out = text
        for match in found.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard var range = Range(match.range, in: out) else { continue }
            // Not the sentence's own full stop or colon after it.
            while range.lowerBound < range.upperBound, ".,;:!?)".contains(out[out.index(before: range.upperBound)]) {
                range = range.lowerBound..<out.index(before: range.upperBound)
            }
            out.replaceSubrange(range, with: url(String(out[range])))
        }
        return out
    }

    /// Why an agent can't use a tab this way, or nil if it can. A private
    /// tab is never there at all: not listed, not found, not said to exist.
    static func refusal(for tab: Tab, own: Bool, consent: AgentConsent, use: AgentConsent.Use) -> String? {
        if tab.shy { return "stale_page" }
        // Another agent's tab is never there for this one, as a private one isn't.
        if tab.agent, !own { return "stale_page" }
        return consent.may(use, own: own) ? nil : "not_yours"
    }

    /// The name a client gives itself, as it may be shown: printable, short,
    /// and never empty. It is the client's word, and the question says whose
    /// program asked beside it.
    /// An element whose press could buy, pay, send, post, publish, delete
    /// or sign in, by its name: such a press waits on your yes.
    static func risky(_ label: String) -> Bool { deed(label) != nil }

    /// The gate's lists, from AgentGate.json in the app's resources: words
    /// by what a press would do (in every language Moyur speaks), payment
    /// sites, and what unnamed buttons' icons say. Without the file (a
    /// unit test's bundle), the English words alone.
    struct GateRules: Decodable {
        var words: [[GatePart]]
        var paymentHosts: [String]
        var icons: [[GatePart]]
        enum GatePart: Decodable {
            case deed(String), list([String])
            init(from decoder: Decoder) throws {
                let one = try decoder.singleValueContainer()
                if let text = try? one.decode(String.self) { self = .deed(text) } else { self = .list(try one.decode([String].self)) }
            }
        }
        /// [(deed, words)], in the file's order.
        static func pairs(_ parts: [[GatePart]]) -> [(String, [String])] {
            parts.compactMap { pair in
                guard pair.count == 2, case .deed(let deed) = pair[0], case .list(let words) = pair[1] else { return nil }
                return (deed, words.map { $0.lowercased() })
            }
        }
    }
    static let gateWords: [(String, [String])] = {
        if let url = Bundle.main.url(forResource: "AgentGate", withExtension: "json"), let data = try? Data(contentsOf: url),
           let rules = try? JSONDecoder().decode(GateRules.self, from: data) { return GateRules.pairs(rules.words) }
        return [("buy", ["buy", "purchase", "order now", "place order", "place your order", "confirm order", "checkout", "check out"]),
                ("pay", ["pay", "payment", "donate", "transfer", "withdraw"]),
                ("send", ["send", "submit", "post", "publish", "tweet", "reply"]),
                ("delete", ["delete", "remove", "unsubscribe"]),
                ("sign in", ["sign in", "signin", "log in", "login", "sign up", "signup", "register"]),
                ("agree", ["accept terms", "i agree", "subscribe", "book now", "reserve", "confirm"])]
    }()
    static let gateRules: GateRules? = {
        guard let url = Bundle.main.url(forResource: "AgentGate", withExtension: "json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(GateRules.self, from: data)
    }()
    static var paymentHosts: [String] { gateRules?.paymentHosts ?? ["razorpay.com", "paytm.com", "paypal.com", "stripe.com", "billdesk.com"] }
    static var iconWords: [(String, [String])] {
        gateRules.map { GateRules.pairs($0.icons) } ?? [("delete", ["trash", "delete", "bin"]), ("send", ["send", "paper-plane"])]
    }

    /// What a press would do by these words ("buy", "pay", "send",
    /// "delete", "sign in", "agree"), or nil: Latin words whole, others
    /// anywhere in them, and one written "=word" only as all there is.
    static func deed(_ text: String) -> String? { deed(text, by: gateWords) }

    static func deed(_ text: String, by rules: [(String, [String])]) -> String? {
        let words = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        // Turkish has an I with no dot, and one with: "SATIN AL", "SİL".
        let turkish = text.contains(where: { "Iİ".contains($0) })
            ? text.lowercased(with: Locale(identifier: "tr")).trimmingCharacters(in: .whitespacesAndNewlines) : words
        for words in turkish == words ? [words] : [words, turkish] {
            for (deed, list) in rules {
                for word in list where word.hasPrefix("=") ? words == word.dropFirst()
                    : word.unicodeScalars.allSatisfy(\.isASCII)
                    ? words.range(of: #"(?<![a-z0-9])"# + NSRegularExpression.escapedPattern(for: word) + #"(?![a-z0-9])"#, options: .regularExpression) != nil
                    : words.contains(word) {
                    return deed
                }
            }
        }
        return nil
    }

    /// Whether Enter in a box for writing sends it, as the page's script
    /// says: yes, or the names of the buttons beside it, in any language.
    static func composes(_ said: Any?) -> Bool {
        if let names = said as? [String] {
            return names.contains { !$0.lowercased().contains("submit") && deed($0) == "send" }
        }
        return said as? Bool == true
    }

    /// A button's name without the clock some count down in it ("Pay
    /// (04:31)", "Confirm (28)"), so that one yes is enough. An amount is
    /// kept: a price that changed is asked about again.
    static func steady(_ name: String) -> String {
        name.replacingOccurrences(of: #"\(?\b\d{1,2}:\d{2}(:\d{2})?\b\)?|\(\s*\d{1,2}\s*(s|sec)?\s*\)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// An address's words (its path and query, by their letters) for deed.
    static func addressWords(_ text: String) -> String {
        guard let url = URL(string: text) else { return "" }
        return ((url.path) + " " + (url.query ?? "")).replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
    }

    static func paymentSite(_ host: String?) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty else { return false }
        return paymentHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Why a press must wait for the person's yes, if it must: what it
    /// would do, and whether it is a payment (never let through for a
    /// site for ten minutes).
    struct Gate {
        let why: String
        let payment: Bool
    }

    /// A click on a control called `label`; `info` is the page's word on
    /// where it goes (PageScripts gateInfo).
    static func gate(label: String, info: [String: Any], on page: URL?) -> Gate? {
        let onPayment = paymentSite(page?.host())
        if let deed = deed(label) { return Gate(why: "It could \(deed)", payment: deed == "pay" || deed == "buy" || onPayment) }
        if let href = info["href"] as? String {
            if paymentSite(URL(string: href)?.host()) { return Gate(why: "It goes to a payment site", payment: true) }
            if let deed = deed(addressWords(href)) { return Gate(why: "Its link could \(deed)", payment: deed == "pay" || deed == "buy" || onPayment) }
        }
        if let form = info["form"] as? [String: Any], let gate = gate(form: form, composer: false, on: page) { return gate }
        if onPayment, ["button", "link"].contains(info["role"] as? String ?? "") {
            return Gate(why: "It is on a payment site", payment: true)
        }
        if label.isEmpty, let icon = info["icon"] as? String, !icon.isEmpty {
            for (deed, words) in iconWords where words.contains(where: { icon.range(of: #"(?<![a-z])"# + NSRegularExpression.escapedPattern(for: $0) + #"(?![a-z])"#,
                                                                                     options: .regularExpression) != nil }) {
                return Gate(why: "An unnamed button that looks like \(deed)", payment: deed == "buy" || onPayment)
            }
        }
        // An unnamed button whose icon says nothing readable waits where a
        // press could send or sign in: in a form, in a dialog, on a page
        // that asks for a password or whose address says sign-in. Elsewhere
        // (a player's controls, a carousel's arrows) it doesn't.
        if label.isEmpty, (info["role"] as? String) == "button" {
            if info["inForm"] as? Bool == true { return Gate(why: "An unnamed button in a form", payment: false) }
            if info["inDialog"] as? Bool == true { return Gate(why: "An unnamed button in a dialog", payment: false) }
            if info["signIn"] as? Bool == true || deed(addressWords(page?.absoluteString ?? "")) == "sign in" {
                return Gate(why: "An unnamed button on a sign-in page", payment: false)
            }
        }
        return nil
    }

    /// Whether a key writes a character: not Tab, Escape, Backspace, an
    /// arrow or a ctrl key.
    static func writes(_ key: (code: UInt16, characters: String, flags: NSEvent.ModifierFlags)) -> Bool {
        guard !key.flags.contains(.control), let first = key.characters.unicodeScalars.first else { return false }
        return first.value >= 0x20 && first.value != 0x7f && !(0xF700...0xF8FF).contains(first.value)
    }

    /// Enter or Space on what has the focus (`PageScripts.focused`), with
    /// what to call it in the question. In a field Enter sends its form,
    /// ⇧Enter too; in a box for writing ⇧Enter is a new line. On a button
    /// or a link either key is a click.
    static func gate(focused about: [String: Any], enter: Bool, shift: Bool, on page: URL?) -> (Gate, String)? {
        if let info = about["gate"] as? [String: Any] {
            let name = info["name"] as? String ?? ""
            if let gate = gate(label: name, info: info, on: page) { return (gate, name) }
        } else if !enter { return nil }
        guard enter else { return nil }
        let form = about["field"] as? Bool == true ? about["form"] as? [String: Any] : nil
        let composer = composes(about["composer"]) && !shift
        guard let gate = gate(form: form, composer: composer, on: page) else { return nil }
        let button = form?["button"] as? String ?? ""
        return (gate, button.isEmpty ? (composer ? "Send" : "Enter") : button)
    }

    /// A form sent (a submit, Enter in one of its fields), or Enter in a box
    /// with a send button near it (`composer`).
    static func gate(form: [String: Any]?, composer: Bool, on page: URL?) -> Gate? {
        let onPayment = paymentSite(page?.host())
        if let form {
            let action = form["action"] as? String ?? ""
            if paymentSite(URL(string: action)?.host()) { return Gate(why: "It goes to a payment site", payment: true) }
            let secrets = form["secrets"] as? [String] ?? []
            if !secrets.isEmpty {
                let said = secrets.map { ["password": "a password", "card": "a card number", "cvv": "a card's security code", "otp": "a one-time code",
                                          "pin": "a PIN", "iban": "an IBAN", "upi": "a UPI ID"][$0] ?? $0 }
                return Gate(why: "The form has \(said.joined(separator: ", ")) in it",
                            payment: onPayment || secrets.contains { ["card", "cvv", "upi", "iban", "pin"].contains($0) })
            }
            if let deed = deed(form["button"] as? String ?? "") ?? deed(addressWords(action)) {
                return Gate(why: "It could \(deed)", payment: deed == "pay" || deed == "buy" || onPayment)
            }
            if onPayment { return Gate(why: "It is on a payment site", payment: true) }
        }
        if composer { return Gate(why: "It could send", payment: onPayment) }
        return nil
    }

    static func clientName(_ raw: Any?) -> String {
        let text = (raw as? String ?? "").unicodeScalars
            .filter { !CharacterSet.controlCharacters.contains($0) && !"“”\"".unicodeScalars.contains($0) }
        let name = String(String.UnicodeScalarView(text)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "A program" : String(name.prefix(40))
    }
}

/// How fast an agent's requests are taken: a few at once, then about five
/// a second — a quick person's speed. Too fast and they wait their turn.
struct AgentPace {
    var burst = 8.0
    var perSecond = 5.0
    private var tokens: Double?
    private var last: TimeInterval?

    /// How long the next request waits, asked at `now`.
    mutating func delay(at now: TimeInterval) -> TimeInterval {
        var have = tokens ?? burst
        if let last { have = min(burst, have + max(0, now - last) * perSecond) }
        last = now
        have -= 1
        tokens = have
        return have >= 0 ? 0 : -have / perSecond
    }
}

/// A refusal: a code an agent can branch on, what happened, what to do.
struct AgentRefusal: Error {
    let code: String
    let message: String
    var hint = ""

    var said: [String: Any] {
        var out: [String: Any] = ["code": code, "message": message]
        if !hint.isEmpty { out["hint"] = hint }
        return ["error": out]
    }
}

// MARK: - one connection

@MainActor
/// Something an agent waits on you for, in the window: a thing only you can
/// do (a sign-in, a puzzle, a choice), or a press it wants to make that
/// could buy, send, post, delete or sign in. Answered only by your click.
struct AgentAsk: Identifiable {
    enum Kind: Equatable {
        /// Its own words to you: "Please sign in to your bank, then press Done".
        case person(String)
        /// A press it wants to make, by the element's name, and the site.
        case press(label: String, site: String)
        /// Your own profile for its tabs: your sign-ins and cookies.
        case personal
        /// A site you didn't name, for Moyur's own chat (AIHands), once it
        /// has read something of yours: an address can carry words away.
        case visit(site: String)
    }
    let id = UUID()
    let kind: Kind
    /// When it went up, on the clock events are stamped with.
    let asked: TimeInterval
    let reply: (_ yes: Bool, _ timedOut: Bool) -> Void
    /// Why a press waits: "It could buy", "The form has a password in it".
    var why = ""
    /// Whether "Allow on this site for 10 minutes" is offered: only when
    /// you turned it on in Settings, and never for a payment.
    var siteOffer = false
}

/// A page's alert, confirm or prompt in an agent's own tab, held for the
/// agent's `dialog` step instead of shown. Answered exactly once: let go
/// unanswered, it answers as dismissed.
@MainActor
final class AgentDialog {
    enum Kind: String { case alert, confirm, prompt }
    let kind: Kind
    let message: String
    /// A prompt's own text in its field.
    let preset: String
    /// The site asking: the frame's own origin.
    let host: String
    private var reply: ((Bool, String?) -> Void)?

    init(kind: Kind, message: String, preset: String, host: String, reply: @escaping (Bool, String?) -> Void) {
        self.kind = kind
        self.message = message
        self.preset = preset
        self.host = host
        self.reply = reply
    }

    func answer(ok: Bool, text: String?) {
        let reply = reply
        self.reply = nil
        reply?(ok, text)
    }

    /// As the agent is told of it: confirm “Delete this item?”.
    var said: String { kind.rawValue + " “" + AgentRules.scrubbed(String(message.prefix(160))) + "”" }

    deinit { reply?(false, nil) }
}

/// Whose cookies and sign-ins an agent's tabs have, chosen with its first
/// tab: the agent asks, or Settings › AI and agents says.
enum AgentProfile: String {
    /// Moyur's agent profile: apart from yours, and shared by every agent,
    /// so a sign-in done once is there for the next.
    case agent
    /// A store of its own, gone with the session.
    case ephemeral
    /// Yours: your sign-ins and cookies. Only with your yes, each session,
    /// and its tabs wear a border in its colour while it lasts.
    case personal
}

final class AgentSession: ObservableObject, Identifiable {
    let id = UUID()
    /// What it is taken back by after its client restarts (resume), for
    /// ten minutes after its connection went.
    let resumeID = "s-" + UUID().uuidString.prefix(6).lowercased()
    /// When it connected: its activity log's file is named for it.
    let startedAt = Date()
    /// Its colour, one of the space colours (Spaces.colours, 1…5): its tab
    /// group's, and the mark on each of its tabs.
    @Published fileprivate(set) var colour = 1
    /// Its tab group in its window, made with its first tab.
    fileprivate var group: UUID?
    /// Whose cookies and sign-ins its tabs have; set with its first tab.
    @Published fileprivate(set) var profile: AgentProfile?
    /// An ephemeral session's own store, gone with it.
    fileprivate var ownStore: WKWebsiteDataStore?
    /// When its connection went, while it can still be resumed.
    fileprivate var endedAt: Date?
    /// What it waits on you for now (AgentAsk), if anything.
    @Published fileprivate(set) var pending: AgentAsk?
    /// What each element of the last read of each page is called, by its
    /// index: for a press that needs your yes.
    fileprivate var labels: [String: [Int: String]] = [:]
    /// The refs of looks that are landmarks, per page: for looking within,
    /// never for a click or a key.
    fileprivate var folds: [String: Set<Int>] = [:]
    /// Each page's looks at its current document: the first and the last
    /// (a look's refs are good from the first to the end of the document),
    /// and what every ref of them is called, for the gate.
    fileprivate var looks: [String: (from: Int, last: Int, doc: String)] = [:]
    fileprivate var lookLabels: [String: [Int: String]] = [:]
    fileprivate let fd: Int32
    /// Moyur's own chat (AIHands), asking from inside the app: no socket, no
    /// program and no question at the start; every other rule the same.
    fileprivate(set) var inside = false
    /// Its requests still to be answered, by number.
    fileprivate var waiting: [Int: ([String: Any]) -> Void] = [:]
    fileprivate var asks = 0
    /// Its card's buttons, as drawn: in the window, or in the chat.
    weak var yesSpot: NSView?
    weak var noSpot: NSView?
    weak var siteSpot: NSView?
    /// Which program connected, as macOS says: "python3, started by claude".
    fileprivate(set) var program: String
    /// Came through Moyur's HTTP door (AgentHTTP): its bridge is Moyur's own child.
    fileprivate(set) var overHTTP = false
    /// What it calls itself.
    @Published fileprivate(set) var client = ""
    @Published fileprivate(set) var consent = AgentConsent()
    /// The window it asked in, and works in.
    weak var browser: Browser?
    /// When the question went up: a click in its first half second is taken
    /// as one meant for whatever was there before.
    fileprivate(set) var asked = Date()
    /// The same moment on the clock events are stamped with.
    fileprivate(set) var askedUptime: TimeInterval = 0
    /// "Let it see my open tabs", as ticked in the question so far.
    @Published fileprivate(set) var wantsTabs = false
    /// "Always allow", as ticked in the question so far.
    @Published fileprivate(set) var wantsAlways = false
    /// Let in without asking: remembered (AgentTrust).
    @Published fileprivate(set) var auto = false
    /// The entry that let it in, suspended if you press Stop.
    fileprivate var admittedBy: RememberedAgent.ID?
    /// Just let in without asking: the column's line says so out loud for a
    /// few seconds.
    @Published fileprivate(set) var justAdmitted = false
    /// The program that started it, as its signature says, once checked at
    /// hello; nil if it couldn't be.
    @Published fileprivate(set) var launcher: AgentLauncher?
    /// The process that connected, as the kernel names it.
    fileprivate var token: audit_token_t?
    /// It said hello: no longer a silent connection.
    fileprivate var greeted = false
    /// The bench ticked "Always" for a launcher that can't be (test runs).
    fileprivate var simulated = false
    /// Working now: a request in hand, or one a moment ago. Connected and
    /// quiet, the line says so (an agent that finished its turn without
    /// disconnecting keeps its connection until it goes idle for good).
    @Published fileprivate(set) var busy = true
    /// When it last asked for something, or was last answered.
    fileprivate var stirred = Date()
    /// The tab it is working in now, wearing the dot (Tab.agentWorking).
    fileprivate weak var workingOn: Tab?

    /// Why "Always allow" isn't offered, or nil when it is.
    var noAlways: String? {
        guard AgentTrust.shared.usable else { return "this copy of Moyur has nowhere safe to keep it" }
        guard let launcher else { return "Moyur couldn't tell which program started it" }
        return launcher.unrememberable
    }

    fileprivate var source: DispatchSourceRead?
    /// What is still to be sent, and the source that sends it once the
    /// client reads again: a client that stops reading never holds the app.
    fileprivate var outbox = Data()
    fileprivate var writer: DispatchSourceWrite?
    /// Its window closing ends it, asked or allowed.
    fileprivate var closing: NSObjectProtocol?
    fileprivate var bytes = Data()
    fileprivate var inbox: [[String: Any]] = []
    /// While agents are paused: since when its first request has waited.
    fileprivate var heldSince: Date?
    /// What it is doing, for the card: "typing in e2c on wikipedia.org".
    @Published fileprivate(set) var doing = ""
    /// The lanes of the requests running now (AgentControl.lane), and how
    /// many of them are taking a tab somewhere.
    fileprivate var running: [String] = []
    fileprivate var navigations = 0
    fileprivate var working: Bool { !running.isEmpty }
    fileprivate var hello: (([String: Any]) -> Void)?
    fileprivate var pace = AgentPace()

    /// p1 → the tab it names. Its own tabs, and yours once listed.
    fileprivate var pages: [String: Tab.ID] = [:]
    /// The tabs it opened, and the ones those opened.
    fileprivate(set) var own: Set<Tab.ID> = []
    /// What each of its tabs fetched and logged, while network or console
    /// is turned on (AgentTrace).
    fileprivate var traces: [Tab.ID: AgentTrace] = [:]
    /// p1 → the number of its last read.
    fileprivate var snaps: [String: Int] = [:]
    /// Each of its tabs' alert, confirm or prompt, waiting on a `dialog` step.
    fileprivate var dialogs: [Tab.ID: AgentDialog] = [:]
    /// Tabs its tabs opened since it was last told (a popup, a new window).
    fileprivate var opened: [Tab.ID] = []
    /// The file a step of its is choosing, for that tab's file chooser.
    fileprivate var upload: (tab: Tab.ID, files: [URL])?
    /// Sites you let its presses through on for ten minutes, until when.
    fileprivate var allowances: [String: Date] = [:]
    /// "Allow on this site for 10 minutes", as ticked on the card so far.
    @Published fileprivate(set) var siteTicked = false
    fileprivate var counter = 0

    /// Another session's tabs, refs and looks, taken over (resume).
    fileprivate func take(_ other: AgentSession) {
        pages = other.pages
        own = other.own
        snaps = other.snaps
        looks = other.looks
        lookLabels = other.lookLabels
        labels = other.labels
        folds = other.folds
        counter = other.counter
        colour = other.colour
        group = other.group
        profile = other.profile
        ownStore = other.ownStore
        allowances = other.allowances
    }

    fileprivate init(fd: Int32, program: String) {
        self.fd = fd
        self.program = program
    }

    fileprivate func handle(for tab: Tab) -> String {
        if let found = pages.first(where: { $0.value == tab.id }) { return found.key }
        counter += 1
        let handle = "p\(counter)"
        pages[handle] = tab.id
        return handle
    }

    fileprivate func forget(_ handle: String) {
        pages[handle] = nil
        snaps[handle] = nil
        looks[handle] = nil
        lookLabels[handle] = nil
        folds[handle] = nil
    }
}

// MARK: - the listener

@MainActor
final class AgentControl: ObservableObject {
    static let shared = AgentControl()
    static let log = Logger(subsystem: "com.pavo.browser", category: "Agent")

    /// In a folder of its own beside the session file, 0700 and this
    /// user's: a test world's is its own.
    static var folder: URL { Store.file("Agent") }
    static var socket: URL { folder.appendingPathComponent("agent.sock") }
    /// Past this much unsent, a client isn't reading, and is let go.
    static let most = 64 << 20
    /// After Don't Allow or Stop, no new question for this long.
    static let quiet: TimeInterval = 10
    /// Asked nothing for this long, an allowed agent is shown as idle, and
    /// its tab's dot goes…
    static let idle: TimeInterval = 8
    /// …and for this long, let go: a client still running asks again (or is
    /// let in again, if remembered) on its next request.
    static let letGo: TimeInterval = 300
    /// Where the element lists live in each page, apart from the bench's.
    private static let key = "__searchAgent"
    /// Where a look keeps its refs in the page, apart from read_page's.
    private static let lookKey = "__moyurLook"

    /// Every connection there is, asking or allowed, oldest first: several
    /// agents at once, each in tabs of its own.
    @Published private(set) var sessions: [AgentSession] = []
    /// The one the window speaks of: the oldest still waiting on you (its
    /// question, or something it asks), else the one that asked last.
    var session: AgentSession? {
        // The chat's own card can be in the panel: any other's comes first here.
        sessions.first { !$0.inside && ($0.consent.state == .connected || $0.consent.state == .asking || $0.pending != nil) }
            ?? sessions.first { $0.pending != nil }
            ?? sessions.filter { $0.consent.state == .allowed }.max { $0.stirred < $1.stirred }
            ?? sessions.last
    }
    /// Agents at once, and tabs each at once.
    static let mostAgents = 4
    static let mostTabs = 8
    /// Sessions whose connection went, kept to be resumed for this long.
    static let resumable: TimeInterval = 600
    private var resting: [AgentSession] = []

    private func known(_ session: AgentSession) -> Bool { sessions.contains { $0 === session } }

    /// A session's question, card or state changed: the window looks again
    /// at which one it shows.
    private func changed() { objectWillChange.send() }
    private(set) var running = false
    private var listener: Int32 = -1
    private var accepting: DispatchSourceRead?
    private var quietUntil = Date.distantPast
    /// Looks at an allowed agent every few seconds: busy, idle, gone idle.
    private var watch: Timer?
    /// The window showing its Stop, for the column to make room for it.
    @Published private(set) var shownIn: ObjectIdentifier?

    // MARK: starting and stopping

    func start() {
        guard !running, let fd = Self.listen() else { return }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.accept() } }
        source.resume()
        accepting = source
        listener = fd
        running = true
        Self.log.notice("listening")
        if AgentHTTP.on { AgentHTTP.shared.start() }
        // Activity older than 7 days goes.
        DispatchQueue.global(qos: .utility).async { _ = AgentActivity.shared.sessions() }
        // The agent tabs' rule lists, made before the first tab needs them.
        AgentLoading.ready {}
    }

    /// The listening socket, made where nobody else can reach it: in a
    /// folder this user owns, 0700, that is no link to somewhere else. The
    /// process's umask is left alone; the folder is what keeps others out
    /// between the socket being made and its mode set, and the mode is set
    /// on the socket itself, never through a link.
    static func listen() -> Int32? {
        let dir = folder.path, name = socket.lastPathComponent, path = socket.path
        try? FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        if mkdir(dir, 0o700) != 0, errno != EEXIST { return nil }
        // The folder opened once, never through a link, and checked as
        // opened; what can be is done relative to it. bind itself can't be:
        // macOS's bindat isn't in the SDK, and changing directory is the
        // whole process's, as the umask is. So the socket is bound by its
        // path, and the folder at that path checked afterwards to be the
        // very one opened — still this user's, 0700, never a link.
        let folderFD = open(dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard folderFD >= 0 else {
            log.error("the agent folder isn't a folder of this user's; not listening")
            return nil
        }
        defer { close(folderFD) }
        var info = stat()
        guard fstat(folderFD, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid(),
              fchmod(folderFD, 0o700) == 0 else {
            log.error("the agent folder isn't a folder of this user's; not listening")
            return nil
        }
        unlinkat(folderFD, name, 0)
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let room = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < room else { close(fd); return nil }
        withUnsafeMutablePointer(to: &address.sun_path) { sun in
            sun.withMemoryRebound(to: CChar.self, capacity: room) { _ = strlcpy($0, path, room) }
        }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) }
        }
        var there = stat()
        guard bound == 0, lstat(dir, &there) == 0, there.st_dev == info.st_dev, there.st_ino == info.st_ino,
              fchmodat(folderFD, name, 0o600, AT_SYMLINK_NOFOLLOW) == 0, Darwin.listen(fd, 4) == 0 else {
            close(fd)
            unlinkat(folderFD, name, 0)
            return nil
        }
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        return fd
    }

    func stop() {
        AgentHTTP.shared.stop()
        for session in sessions where !session.inside { end(session, "the setting was turned off") }
        resting = []
        guard running else { return }
        accepting?.cancel()
        accepting = nil
        close(listener)
        listener = -1
        unlink(Self.socket.path)
        running = false
        Self.log.notice("closed")
    }

    private func accept() {
        let fd = Darwin.accept(listener, nil, nil)
        guard fd >= 0 else { return }
        // Only this user. The file's mode already says so; this says it
        // again, for the day the folder's permissions are not what they were.
        var uid = uid_t(0)
        var gid = gid_t(0)
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            close(fd)
            Self.log.notice("refused a connection from another user")
            return
        }
        var quietly = Int32(1)
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &quietly, socklen_t(MemoryLayout<Int32>.size))
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        let here = sessions.filter { !$0.inside }.count
        if here >= Self.mostAgents || Date() < quietUntil {
            let busy = here >= Self.mostAgents
            let refusal = AgentRefusal(
                code: busy ? "busy" : "not_now",
                message: busy ? "\(Self.mostAgents) agents are using Moyur already" : "Moyur was just told no, or stopped",
                hint: busy ? "Wait for one to finish." : "Ask again in a few seconds, once."
            )
            Self.write(refusal.said, to: fd)
            close(fd)
            Self.log.notice("refused a connection: \(busy ? "busy" : "too soon", privacy: .public)")
            return
        }
        let session = AgentSession(fd: fd, program: Self.program(of: fd))
        session.token = AgentIdentity.token(of: fd)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self, weak session] in
            MainActor.assumeIsolated { if let self, let session { self.read(session) } }
        }
        // The socket goes with the source, and only then: nothing reads or
        // writes a number that may already be someone else's.
        source.setCancelHandler { close(fd) }
        session.source = source
        sessions.append(session)
        source.resume()
        // A client that connects and says nothing doesn't keep the only
        // place: hello within a few seconds, or it is let go.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self, weak session] in
            guard let self, let session, self.known(session), !session.greeted else { return }
            end(session, "it said nothing")
        }
        Self.log.notice("connected: \(session.program, privacy: .public)")
    }

    /// The program at the other end, and the one that started it — what the
    /// question says beside the name the client gives itself.
    static func program(of fd: Int32) -> String {
        var pid = pid_t(0)
        var size = socklen_t(MemoryLayout<pid_t>.size)
        // SOL_LOCAL, LOCAL_PEERPID.
        guard getsockopt(fd, 0, 0x002, &pid, &size) == 0, pid > 0 else { return "" }
        let (name, parent) = process(pid)
        let parentName = parent > 1 ? process(parent).name : ""
        return parentName.isEmpty || parentName == name ? name : "\(name), started by \(parentName)"
    }

    private static func process(_ pid: pid_t) -> (name: String, parent: pid_t) {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return ("", 0) }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return (name, info.kp_eproc.e_ppid)
    }

    // MARK: reading and writing

    private func read(_ session: AgentSession) {
        var chunk = [UInt8](repeating: 0, count: 65536)
        let count = Darwin.read(session.fd, &chunk, chunk.count)
        if count <= 0 {
            if count == 0 || errno != EAGAIN { end(session, "the connection closed") }
            return
        }
        session.bytes.append(contentsOf: chunk[0..<count])
        // A line that never ends is not a request, and a pile of them is
        // not something a person's pace explains.
        if session.bytes.count > 1_000_000 || session.inbox.count > 32 {
            say(AgentRefusal(code: "too_much", message: "Too much at once").said, to: session)
            end(session, "it sent too much")
            return
        }
        while let newline = session.bytes.firstIndex(of: 0x0A) {
            let line = session.bytes[session.bytes.startIndex..<newline]
            session.bytes = Data(session.bytes[session.bytes.index(after: newline)...])
            guard !line.isEmpty else { continue }
            guard let request = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
                say(AgentRefusal(code: "bad_request", message: "Not a JSON object").said, to: session)
                continue
            }
            session.inbox.append(request)
        }
        pump(session)
    }

    private func say(_ answer: [String: Any], to session: AgentSession) {
        guard known(session) else { return }
        if session.inside {
            if let n = answer["n"] as? Int { session.waiting.removeValue(forKey: n)?(answer) }
            return
        }
        var out = (try? JSONSerialization.data(withJSONObject: answer)) ?? Data(#"{"error":{"code":"internal","message":"unwritable answer"}}"#.utf8)
        out.append(0x0A)
        session.outbox.append(out)
        guard session.outbox.count <= Self.most else {
            session.outbox = Data()
            end(session, "it stopped reading")
            return
        }
        flush(session)
    }

    /// As much as the socket takes now; the rest when it takes more.
    private func flush(_ session: AgentSession) {
        guard !session.inside else { return }
        while !session.outbox.isEmpty {
            let sent = session.outbox.withUnsafeBytes { Darwin.write(session.fd, $0.baseAddress!, $0.count) }
            if sent > 0 { session.outbox.removeFirst(sent); continue }
            if sent < 0, errno == EAGAIN { break }
            session.outbox = Data()
            if known(session), session.consent.state != .ended { end(session, "the connection closed") }
            return
        }
        if session.outbox.isEmpty {
            session.writer?.cancel()
            session.writer = nil
        } else if session.writer == nil {
            let writer = DispatchSource.makeWriteSource(fileDescriptor: session.fd, queue: .main)
            writer.setEventHandler { [weak self, weak session] in
                MainActor.assumeIsolated { if let self, let session { self.flush(session) } }
            }
            session.writer = writer
            writer.resume()
        }
    }

    /// One small answer to a connection that never becomes a session.
    private static func write(_ answer: [String: Any], to fd: Int32) {
        guard var out = try? JSONSerialization.data(withJSONObject: answer) else { return }
        out.append(0x0A)
        _ = out.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!, $0.count) }
    }

    /// The next request, once the one before has its answer, at the pace.
    /// Which requests may run side by side (spec: parallelism): those on
    /// different tabs; those on one tab one after another, in order. "*"
    /// runs alone: hello, goodbye, resuming, and the first open, which
    /// fixes the session's profile. "" has no tab of its own to wait for.
    static func lane(_ verb: String, _ request: [String: Any], profileChosen: Bool) -> String {
        switch verb {
        case "hello", "bye", "resume": return "*"
        case "open": return profileChosen ? "" : "*"
        case "fetch", "tabs", "status", "files": return ""
        case "ask": return "ask"
        default:
            if let page = request["page"] as? String, !page.isEmpty { return "p:" + page }
            if let element = request["element"] as? String, element.contains("."), let page = element.split(separator: ".").first {
                return "p:" + page
            }
            return "*"
        }
    }

    /// Taking a tab somewhere: three at a time a session at most.
    static let navigating: Set<String> = ["open", "go", "back", "forward", "reload"]
    static let mostNavigating = 3

    /// Starts every request in the inbox that may run now: in order on each
    /// lane, nothing past one that runs alone.
    private func pump(_ session: AgentSession) {
        guard known(session) else { return }
        var blocked = Set<String>()
        var index = 0
        while index < session.inbox.count {
            let request = session.inbox[index]
            let verb = request["do"] as? String ?? ""
            // Paused: nothing runs until you resume; a request held long is
            // answered "paused" (look(at:)). Saying hello and goodbye still go.
            if paused, verb != "hello", verb != "bye", session.consent.state == .allowed {
                if session.heldSince == nil { session.heldSince = Date() }
                return
            }
            session.heldSince = nil
            switch session.consent.verdict(for: verb) {
            case .wait:
                return
            case .refuse(let code):
                session.inbox.remove(at: index)
                let said = AgentRefusal(code: code, message: refusalText(code)).said
                record(verb, request, said, in: session)
                say(reply(said, to: request), to: session)
                Self.log.notice("\(verb, privacy: .public) refused: \(code, privacy: .public)")
                continue
            case .go:
                break
            }
            let lane = Self.lane(verb, request, profileChosen: session.profile != nil)
            let navigates = Self.navigating.contains(verb)
            let free = !session.running.contains("*") && !blocked.contains(lane)
                && (lane == "*" ? session.running.isEmpty && index == 0 : lane.isEmpty || !session.running.contains(lane))
                && (!navigates || session.navigations < Self.mostNavigating)
            guard free else {
                if lane == "*" { return }
                if !lane.isEmpty { blocked.insert(lane) }
                index += 1
                continue
            }
            session.inbox.remove(at: index)
            start(request, verb: verb, lane: lane, navigates: navigates, in: session)
        }
    }

    private func start(_ request: [String: Any], verb: String, lane: String, navigates: Bool, in session: AgentSession) {
        session.running.append(lane)
        if navigates { session.navigations += 1 }
        if verb != "hello" {
            session.stirred = Date()
            if !session.busy { session.busy = true }
            if let doing = phrase(verb, request, in: session), doing != session.doing { session.doing = doing }
        }
        let delay = verb == "hello" ? 0 : session.pace.delay(at: ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak session] in
            guard let self, let session, self.known(session) else { return }
            var answered = false
            let answer: ([String: Any]) -> Void = { [weak self, weak session] out in
                guard !answered, let self, let session else { return }
                answered = true
                let code = ((out["error"] as? [String: Any])?["code"] as? String) ?? "ok"
                Self.log.notice("\(verb, privacy: .public) \(request["page"] as? String ?? request["element"] as? String ?? "", privacy: .public) \(code, privacy: .public)")
                self.record(verb, request, out, in: session)
                self.say(self.reply(out, to: request), to: session)
                if let at = session.running.firstIndex(of: lane) { session.running.remove(at: at) }
                if navigates { session.navigations -= 1 }
                session.stirred = Date()
                self.pump(session)
            }
            // One answer, always: a page that never replies doesn't hold the
            // agent, or the next request, for ever. You, answering the
            // question, are not on a clock.
            if verb != "hello" {
                let patience = min(60, (request["timeout"] as? Double ?? 20) + 15)
                func late(in wait: Double) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak session] in
                        guard !answered else { return }
                        // Waiting on you, not on the page: your answer has a
                        // clock of its own (ask).
                        if session?.pending != nil { return late(in: 5) }
                        answer(AgentRefusal(code: "no_answer", message: "No answer within \(Int(patience)) s").said)
                    }
                }
                late(in: patience)
            }
            self.run(verb, request, in: session, answer)
        }
    }

    /// What a request is doing, said on the card in a few words; nil keeps
    /// what was said before (a look at its tabs changes nothing).
    private func phrase(_ verb: String, _ request: [String: Any], in session: AgentSession) -> String? {
        var host: String?
        if let url = request["url"] as? String {
            host = URL(string: url)?.host()
        } else if let page = request["page"] as? String, let id = session.pages[page],
                  let tab = session.browser?.tabs.first(where: { $0.id == id }) {
            host = tab.address?.host()
        }
        host = host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
        let on = host.map { " on " + $0 } ?? ""
        let element = (request["element"] as? String).map { String($0.split(separator: ".").last ?? Substring($0)) }
        switch verb {
        case "open": return "opening " + (host ?? "a page")
        case "go": return "going to " + (host ?? "a page")
        case "back", "forward": return "going \(verb)\(on)"
        case "reload": return "reloading\(on)"
        case "click": return "clicking \(element ?? "")\(on)"
        case "type": return "typing in \(element ?? "a field")\(on)"
        case "press": return "pressing \(request["key"] as? String ?? "a key")\(on)"
        case "select", "check": return "choosing in \(element ?? "a list")\(on)"
        case "scroll": return "scrolling\(on)"
        case "upload": return "uploading a file\(on)"
        case "dialog": return "answering a dialog\(on)"
        case "look", "status", "lists", "markdown", "read", "extract", "shot": return "reading\(on)"
        case "fetch": return "reading " + (host ?? "a page")
        case "network", "console": return "reading\(on)"
        case "eval": return "running a script\(on)"
        case "files": return request["action"] as? String == "save" ? "saving a download" : "listing its downloads"
        case "wait_for": return "waiting\(on)"
        case "ask": return "waiting for you"
        default: return nil
        }
    }

    /// A line of the session's activity log (AgentActivity): every request
    /// but hello, once the agent has a name.
    private func record(_ verb: String, _ request: [String: Any], _ out: [String: Any], in session: AgentSession) {
        guard verb != "hello", !session.client.isEmpty else { return }
        let how = AgentActivity.result(out)
        AgentActivity.shared.add(.init(t: Date(), tool: verb, args: AgentActivity.args(request), result: how.result,
                                       summary: how.summary, approved: how.approved),
                                 to: .init(session: session.resumeID, client: session.client, program: session.program,
                                           started: session.startedAt))
    }

    private func reply(_ out: [String: Any], to request: [String: Any]) -> [String: Any] {
        var out = out
        if let n = request["n"] { out["n"] = n }
        return out
    }

    private func refusalText(_ code: String) -> String {
        switch code {
        case "hello_first": return "Say hello first"
        case "said_hello": return "Already said"
        case "not_allowed": return "You were not allowed to use Moyur"
        default: return "Stopped in Moyur"
        }
    }

    // MARK: Moyur's own chat

    /// A session for the chat of a window, which you started by asking
    /// (AIHands): in its own tabs and through every gate, as any agent's.
    /// `before` gives back the tabs it had for the same conversation.
    func enter(_ browser: Browser, from before: AgentSession? = nil) -> AgentSession {
        let session = AgentSession(fd: -1, program: "Moyur's chat")
        session.inside = true
        session.greeted = true
        session.client = "Moyur"
        session.browser = browser
        session.closing = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: browser.window, queue: .main
        ) { [weak self, weak session] _ in
            MainActor.assumeIsolated { if let self, let session { self.end(session, "the window closed") } }
        }
        session.consent.hello()
        session.consent.answer(allow: true, seesTabs: false)
        sessions.append(session)
        began(session)
        if let before, before.browser === browser {
            session.take(before)
            session.own.formIntersection(Set(browser.tabs.map(\.id)))
            for tab in browser.tabs where session.own.contains(tab.id) { join(tab, session, browser) }
        }
        return session
    }

    /// One request of the chat's, answered as an agent's would be.
    func perform(_ request: [String: Any], in session: AgentSession) async -> [String: Any] {
        guard session.inside, known(session) else { return AgentRefusal(code: "stopped", message: "Stopped in Moyur").said }
        return await withCheckedContinuation { done in
            session.asks += 1
            var request = request
            request["n"] = session.asks
            session.waiting[session.asks] = { done.resume(returning: $0) }
            session.inbox.append(request)
            pump(session)
        }
    }

    /// Whether you let the chat go to a site you didn't name.
    func mayVisit(_ site: String, in session: AgentSession) async -> Bool {
        guard session.inside, live(session), session.pending == nil else { return false }
        return await withCheckedContinuation { done in
            var over = false
            func finish(_ yes: Bool) { if !over { over = true; done.resume(returning: yes) } }
            session.asks += 1
            let n = session.asks
            // Stopped while it waits: a no.
            session.waiting[n] = { _ in finish(false) }
            ask(session, .visit(site: site), timeout: 300) { [weak session] yes, _ in
                session?.waiting[n] = nil
                finish(yes)
            }
        }
    }

    /// Done, or stopped: its tabs stay where they are.
    func leave(_ session: AgentSession) {
        if session.inside { end(session, "done") }
    }

    /// The tab a page's handle names, while it is there.
    func tab(_ handle: String, of session: AgentSession) -> Tab? {
        session.pages[handle].flatMap { id in session.browser?.tabs.first { $0.id == id } }
    }

    // MARK: ending

    /// Disconnect: the card's button pressed twice, File's item, the bench.
    /// Every agent.
    func stopSession() {
        paused = false
        for session in sessions { end(session, "stopped from the window") }
    }

    /// Every agent held: what each asks waits until you resume, or a while
    /// and then hears it is paused. The card's button, and File's item with
    /// its key, then disconnect them all.
    @Published private(set) var paused = false

    /// The card's one button and File › Pause All Agents (⌃⌥⌘.): a first
    /// press pauses them all, a second disconnects them all.
    func pauseOrDisconnect() {
        if paused { stopSession() } else { pause() }
    }

    func pause() {
        guard !paused, sessions.contains(where: { $0.consent.state == .allowed }) else { return }
        paused = true
        Self.log.notice("paused")
        for session in sessions where session.consent.state == .allowed {
            record("pause", [:], ["approved": "the person"], in: session)
        }
        changed()
    }

    /// Back to work: what waited goes on.
    func resumeAll() {
        guard paused else { return }
        paused = false
        Self.log.notice("resumed")
        for session in sessions where session.consent.state == .allowed {
            session.stirred = Date()
            record("resume", [:], ["approved": "the person"], in: session)
            pump(session)
        }
        changed()
    }

    private func end(_ session: AgentSession, _ why: String) {
        guard known(session) else { return }
        // Whatever it was waiting on you for goes with it, unanswered; a
        // page's question it held, answered as dismissed.
        session.pending = nil
        session.dialogs.values.forEach { $0.answer(ok: false, text: nil) }
        session.dialogs = [:]
        session.upload = nil
        let was = session.consent.state
        // Stopped, let in without asking or not: never let in again without
        // asking, until you tick "Always allow" for it again in the question.
        if why.hasPrefix("stopped"), was == .allowed, !session.inside {
            AgentTrust.shared.suspend(client: session.client, also: session.admittedBy)
            Self.log.notice("stopped: \(session.client, privacy: .public) is asked about again from now on")
        }
        session.hello?(AgentRefusal(code: "stopped", message: "Stopped in Moyur").said)
        session.hello = nil
        session.consent.end()
        // What was said last goes if the socket takes it now; nothing waits.
        flush(session)
        if let closing = session.closing { NotificationCenter.default.removeObserver(closing) }
        session.closing = nil
        session.writer?.cancel()
        session.writer = nil
        session.inbox = []
        session.source?.cancel()
        session.source = nil
        work(on: nil, session)
        sessions.removeAll { $0 === session }
        let unanswered = session.waiting.values
        session.waiting = [:]
        unanswered.forEach { $0(AgentRefusal(code: "stopped", message: "Stopped in Moyur").said) }
        // Its client gone without Stop or a no (restarted, or quiet a long
        // while): kept a while, for it to take back (resume).
        if was == .allowed, !session.inside, ["the connection closed", "idle", "it said goodbye"].contains(why), !session.own.isEmpty {
            session.endedAt = Date()
            resting.append(session)
        }
        let now = Date()
        resting.removeAll { now.timeIntervalSince($0.endedAt ?? now) > Self.resumable }
        if !sessions.contains(where: { $0.consent.state == .allowed }) {
            watch?.invalidate()
            watch = nil
            shownIn = nil
        } else {
            shownIn = session.browser.map(ObjectIdentifier.init)
        }
        changed()
        // A question you said no to, walked away from, or an agent you
        // stopped, doesn't come straight back.
        if !session.inside, was == .refused || was == .asking || (was == .allowed && why.hasPrefix("stopped")) {
            quietUntil = Date().addingTimeInterval(Self.quiet)
        }
        Self.log.notice("ended: \(why, privacy: .public)")
    }

    /// Whether a session may still act: the one there is, and allowed.
    /// Asked again before every step that touches a page, so nothing it
    /// asked for runs after Stop.
    private func live(_ session: AgentSession) -> Bool {
        known(session) && session.consent.state == .allowed
    }

    // MARK: answering the question

    /// The question's controls as drawn (AgentBanner), so a click can be
    /// told to have landed on the one it presses.
    weak var allowButton: NSView?
    weak var refuseButton: NSView?
    weak var tabsBox: NSView?
    weak var alwaysBox: NSView?
    /// Stop, as drawn: in the column's foot or the strip.
    weak var stopButton: NSView?

    /// Put something to you in the window and wait for your click on it;
    /// after `timeout` seconds it goes, unanswered.
    fileprivate func ask(_ session: AgentSession, _ kind: AgentAsk.Kind, timeout: Double, why: String = "", siteOffer: Bool = false,
                         _ reply: @escaping (_ yes: Bool, _ timedOut: Bool) -> Void) {
        switch kind {
        case .person: UsageReports.shared.note("agent.ask.person")
        case .press: UsageReports.shared.note("agent.ask.press")
        case .personal: UsageReports.shared.note("agent.ask.personal")
        case .visit: break
        }
        var asked = AgentAsk(kind: kind, asked: ProcessInfo.processInfo.systemUptime, reply: reply)
        asked.why = why
        asked.siteOffer = siteOffer
        session.siteTicked = false
        session.pending = asked
        changed()
        NSApp.requestUserAttention(.informationalRequest)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self, weak session] in
            guard let session, session.pending?.id == asked.id else { return }
            session.pending = nil
            self?.changed()
            UsageReports.shared.note("agent.answer.timedOut")
            reply(false, true)
        }
    }

    /// Done or Can't, Allow or Don't, from the card in the window: only a
    /// fresh mouse click on that button.
    func answerAsk(_ session: AgentSession, yes: Bool, event: NSEvent?) {
        guard known(session), let pending = session.pending,
              AgentRules.isClick(event, on: yes ? session.yesSpot : session.noSpot, in: session.browser?.window,
                                 after: pending.asked + 0.5) else { return }
        session.pending = nil
        changed()
        allowSite(yes, pending, session)
        UsageReports.shared.note(yes ? "agent.answer.yes" : "agent.answer.no")
        pending.reply(yes, false)
    }

    /// "Allow on this site for 10 minutes" ticked, by a fresh click on it.
    func tickSite(_ session: AgentSession, event: NSEvent?) {
        guard known(session), let pending = session.pending, pending.siteOffer,
              AgentRules.isClick(event, on: session.siteSpot, in: session.browser?.window, after: pending.asked + 0.5) else { return }
        session.siteTicked.toggle()
    }

    /// A yes with the tick: that site's presses go through for ten minutes,
    /// payments aside.
    private func allowSite(_ yes: Bool, _ pending: AgentAsk, _ session: AgentSession) {
        guard yes, pending.siteOffer, session.siteTicked, case .press(_, let site) = pending.kind, !site.isEmpty else { return }
        session.allowances[site] = Date().addingTimeInterval(600)
    }

    /// The bench's: the card answered as its buttons would. Test runs only.
    func answerAskForTest(yes: Bool, site: Bool = false) {
        guard Store.testing, let session = sessions.first(where: { $0.pending != nil }), let pending = session.pending else { return }
        session.pending = nil
        changed()
        if site, pending.siteOffer { session.siteTicked = true }
        allowSite(yes, pending, session)
        UsageReports.shared.note(yes ? "agent.answer.yes" : "agent.answer.no")
        pending.reply(yes, false)
    }

    /// Whether a press needing your yes may go without asking: a site you
    /// allowed for ten minutes, and not a payment.
    private func allowed(_ gate: AgentRules.Gate, on site: String, _ session: AgentSession) -> Bool {
        guard !gate.payment, let until = session.allowances[site] else { return false }
        if until > Date() { return true }
        session.allowances[site] = nil
        return false
    }

    /// Ask for your yes for a press the gate stopped, unless already given
    /// for the site; then `go`, or the refusal.
    /// `go` hears who let it: "person" (a yes now) or "site" (the ten
    /// minutes).
    private func gated(_ gate: AgentRules.Gate, label: String, tab: Tab, _ session: AgentSession,
                       _ answer: @escaping ([String: Any]) -> Void, go: @escaping (String) -> Void) {
        // The page on screen, never one it says it is going to.
        let site = tab.pageAddress?.host() ?? ""
        if allowed(gate, on: site, session) { return go("site") }
        let shown = label.isEmpty ? "an unnamed button" : AgentRules.scrubbed(String(label.prefix(80)))
        let offer = !gate.payment && Store.settings.bool(forKey: "agentSiteAllowance")
        ask(session, .press(label: shown, site: site), timeout: 300, why: gate.why, siteOffer: offer) { yes, timedOut in
            guard yes else {
                return answer(AgentRefusal(code: "declined", message: timedOut ? "nobody answered in 5 minutes" : "denied by the person",
                                           hint: "don't try another way round; ask_person if it matters").said)
            }
            go("person")
        }
    }

    /// What is waiting on you, for the bench. Test runs only.
    var pendingForTest: [String: Any]? {
        guard Store.testing, let pending = sessions.first(where: { $0.pending != nil })?.pending else { return nil }
        switch pending.kind {
        case .personal: return ["kind": "personal"]
        case .visit(let site): return ["kind": "visit", "site": site]
        case .person(let text): return ["kind": "person", "message": text]
        case .press(let label, let site): return ["kind": "press", "label": label, "site": site, "why": pending.why, "siteOffer": pending.siteOffer]
        }
    }

    private func clicked(_ event: NSEvent?, on view: NSView?, _ session: AgentSession) -> Bool {
        let ok = AgentRules.isClick(event, on: view, in: session.browser?.window, after: session.askedUptime + 0.5)
        if !ok { Self.log.notice("a press that was no fresh click on the question was ignored") }
        return ok
    }

    /// Allow or Don't Allow, from the question in the window: only a fresh
    /// mouse click on that button (AgentRules.isClick).
    func answer(allow: Bool, event: NSEvent?) {
        guard let session, session.consent.state == .asking,
              clicked(event, on: allow ? allowButton : refuseButton, session) else { return }
        decide(allow: allow, seesTabs: session.wantsTabs, now: Date())
    }

    /// "Let it see my open tabs", ticked or unticked: the same click, on
    /// the box.
    func toggleTabs(event: NSEvent?) {
        guard let session, session.consent.state == .asking, clicked(event, on: tabsBox, session) else { return }
        session.wantsTabs.toggle()
    }

    /// "Always allow", ticked or unticked: the same click, on that box, and
    /// only where it is offered.
    func toggleAlways(event: NSEvent?) {
        guard let session, session.consent.state == .asking, session.noAlways == nil,
              clicked(event, on: alwaysBox, session) else { return }
        session.wantsAlways.toggle()
    }

    /// For the bench's `agents click`: a mouse-up made as a hand's would
    /// be, on one of the question's controls or beside it, now or before
    /// the question was up.
    func madeClick(on which: String, inside: Bool, stale: Bool) -> NSEvent? {
        let view: NSView? = switch which {
        case "allow": allowButton
        case "tabs": tabsBox
        case "always": alwaysBox
        case "ask-yes": session?.yesSpot
        case "ask-no": session?.noSpot
        default: refuseButton
        }
        guard let session, let view, let window = view.window else { return nil }
        let middle = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let spot = inside ? middle : NSPoint(x: middle.x, y: middle.y + view.bounds.height + 40)
        let when = stale ? (session.pending?.asked ?? session.askedUptime) + 0.2 : ProcessInfo.processInfo.systemUptime
        return NSEvent.mouseEvent(with: .leftMouseUp, location: spot, modifierFlags: [], timestamp: when,
                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
    }

    /// An allowed agent drawn in a window with nothing connected, for the
    /// offscreen pictures (AgentCardTests); nil puts it away. Test runs only.
    func showForTest(_ client: String?, in browser: Browser? = nil, busy: Bool = true,
                     auto: Bool = false, justAdmitted: Bool = false, doing: String = "",
                     others: [(String, String)] = [], paused: Bool = false) {
        guard Store.testing else { return }
        self.paused = false
        guard let client, let browser else { sessions = []; shownIn = nil; return }
        func made(_ client: String, _ doing: String, colour: Int) -> AgentSession {
            let session = AgentSession(fd: -1, program: "test")
            session.client = client
            session.browser = browser
            session.consent.hello()
            session.consent.answer(allow: true, seesTabs: false)
            session.busy = busy
            session.doing = doing
            session.colour = colour
            return session
        }
        let session = made(client, doing, colour: 1)
        session.auto = auto
        session.justAdmitted = justAdmitted
        sessions = [session] + others.enumerated().map { made($1.0, $1.1, colour: $0 + 2) }
        shownIn = ObjectIdentifier(browser)
        self.paused = paused
    }

    /// The bench's answer, in a test run (Bench `agents`).
    func answerForTest(allow: Bool, seesTabs: Bool, always: Bool = false, simulate: Bool = false) {
        guard Store.testing else { return }
        let session = sessions.first { $0.consent.state == .asking }
        if always, let session, session.noAlways == nil { session.wantsAlways = true }
        // "Always" ticked for the launcher a harness can't sign (see decide).
        if simulate, let session { session.wantsAlways = true; session.simulated = true }
        decide(allow: allow, seesTabs: seesTabs, now: .distantFuture)
    }

    private func decide(allow: Bool, seesTabs: Bool, now: Date) {
        guard let session = sessions.first(where: { $0.consent.state == .asking }),
              now.timeIntervalSince(session.asked) > 0.5 else { return }
        session.consent.answer(allow: allow, seesTabs: seesTabs)
        changed()
        Self.log.notice("\(allow ? "allowed" : "not allowed", privacy: .public)\(allow && seesTabs ? ", with your tabs" : "", privacy: .public)")
        record("connect", ["seesTabs": seesTabs], allow ? ["approved": "the person"] : AgentRefusal(code: "declined", message: "Not allowed").said,
               in: session)
        // Remembered only as ticked, and only a program that can be: the
        // box isn't there otherwise, and this says so again.
        // "Always allow" ticked again: whatever Stop suspended under its
        // name may let it in again. A one-off Allow leaves it suspended.
        if allow, session.wantsAlways { AgentTrust.shared.resume(client: session.client) }
        // The bench's stand-in, in a test run, for a launcher a harness
        // can't have signed: remembered by its own requirement.
        if allow, session.simulated, Store.testing, session.noAlways != nil, let launcher = session.launcher,
           !launcher.requirement.isEmpty {
            AgentTrust.shared.rememberSimulated(client: session.client, requirement: launcher.requirement)
        }
        if allow, session.wantsAlways, session.noAlways == nil, let launcher = session.launcher,
           AgentTrust.shared.remember(client: session.client, launcher: launcher) {
            Self.log.notice("always allowed from now on: \(session.client, privacy: .public), started by \(launcher.identifier, privacy: .public) of team \(launcher.team, privacy: .public)")
        }
        let hello = session.hello
        session.hello = nil
        if allow {
            hello?(["allowed": true, "seesTabs": session.consent.seesTabs])
            began(session)
            pump(session)
        } else {
            hello?(AgentRefusal(code: "not_allowed", message: "You were not allowed to use Moyur").said)
            // Said, then gone.
            DispatchQueue.main.async { [weak self, weak session] in
                if let self, let session { self.end(session, "not allowed") }
            }
        }
    }

    /// After hello, once the program that started it is known: let in at
    /// once if you said to always allow it and it still is what you said
    /// that to (AgentTrust.match, checked afresh on every connection), or
    /// the question goes up.
    private func greet(_ session: AgentSession, passed: Set<String>) {
        let trust = AgentTrust.shared
        session.consent.hello()
        changed()
        session.asked = Date()
        session.askedUptime = ProcessInfo.processInfo.systemUptime
        guard let entry = AgentTrust.match(client: session.client, launcher: session.launcher, passed: passed,
                                           among: trust.remembered) else {
            if !trust.requirements(for: session.client).isEmpty {
                Self.log.notice("\(session.client, privacy: .public) is remembered, but what started it didn't pass: asking")
            }
            return
        }
        session.auto = true
        session.admittedBy = entry.id
        // Your tabs never without a click of yours in the question.
        session.consent.answer(allow: true, seesTabs: false)
        var seen = entry
        seen.path = session.launcher?.path ?? entry.path
        trust.used(seen)
        Self.log.notice("allowed automatically: \(session.client, privacy: .public), started by \(session.launcher?.identifier ?? "", privacy: .public) of team \(session.launcher?.team ?? "", privacy: .public)")
        admitted(session)
        record("connect", ["seesTabs": false], ["approved": "always allowed"], in: session)
        let hello = session.hello
        session.hello = nil
        hello?(["allowed": true, "seesTabs": session.consent.seesTabs, "remembered": true])
        began(session)
        pump(session)
    }

    /// Let in without asking, said where you'll see it: the column's line
    /// (or the strip's) says so for a few seconds; with neither there — the
    /// column folded away, a page full screen — a line at the window's foot,
    /// gone in a moment.
    private func admitted(_ session: AgentSession) {
        admissions += 1
        session.justAdmitted = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak session] in session?.justAdmitted = false }
        guard let browser = session.browser else { return }
        // Folded away, icons only (no room for the line), or a page full screen.
        let bare = browser.folded || browser.prefs.iconColumn || browser.active.map { browser.fillsHere($0) } == true
        if bare {
            browser.announce("\(session.client) was let in automatically — ⌃⌥⌘. pauses it, twice disconnects it")
        }
    }

    /// How many agents were let in without asking: for the bench.
    private(set) var admissions = 0

    /// Allowed: Stop goes up in its window's chrome, kept honest about
    /// whether it is working.
    private func began(_ session: AgentSession) {
        session.stirred = Date()
        session.busy = true
        // The first colour no other agent wears.
        let worn = Set(sessions.filter { $0 !== session && $0.consent.state == .allowed }.map(\.colour))
        session.colour = (1...5).first { !worn.contains($0) } ?? (sessions.count - 1) % 5 + 1
        shownIn = session.browser.map(ObjectIdentifier.init)
        changed()
        guard watch == nil else { return }
        watch = Timer.scheduledTimer(withTimeInterval: Store.testing ? 0.5 : 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for session in self.sessions where session.consent.state == .allowed { self.look(at: session, now: Date()) }
            }
        }
    }

    private func look(at session: AgentSession, now: Date) {
        if paused {
            // The chat's own waits as long as you like: it has no client to
            // leave hanging.
            if session.inside { if session.busy, !session.working { session.busy = false }; return }
            // None let go for being idle while you hold them; a request held
            // a while is answered, so the agent isn't left hanging.
            session.stirred = now
            if session.busy, !session.working { session.busy = false }
            if !session.working { work(on: nil, session) }
            if let since = session.heldSince, now.timeIntervalSince(since) >= (Store.testing ? 3 : 20), !session.working,
               let request = session.inbox.first {
                session.inbox.removeFirst()
                let said = AgentRefusal(code: "paused", message: "The person paused agents",
                                        hint: "Wait a minute and try again: they resume agents in Moyur's window.").said
                record(request["do"] as? String ?? "", request, said, in: session)
                say(reply(said, to: request), to: session)
                session.heldSince = session.inbox.isEmpty ? nil : now
            }
            return
        }
        let quiet = session.working ? 0 : now.timeIntervalSince(session.stirred)
        let busy = quiet < (idleForTest ?? Self.idle)
        if session.busy != busy { session.busy = busy }
        if !busy { work(on: nil, session) }
        // The chat ends its own session, when what you asked is done.
        if !session.inside, quiet >= (letGoForTest ?? Self.letGo) {
            // Said first, so the client knows to ask again when it next
            // needs Moyur, rather than taking it for Stop.
            say(["error": ["code": "idle", "message": "Let go after a while with nothing asked",
                           "hint": "Connect again when you next need Moyur."]], to: session)
            end(session, "idle")
        }
    }

    /// The dot goes to the tab it is working in now, and off the one before.
    private func work(on tab: Tab?, _ session: AgentSession) {
        if let before = session.workingOn, before !== tab { before.agentWorking = false }
        session.workingOn = tab
        if let tab, !tab.agentWorking { tab.agentWorking = true }
    }

    /// The bench's, in a test run: shorter waits for idle and letting go.
    var idleForTest: TimeInterval?
    var letGoForTest: TimeInterval?

    /// Whether the drawn Stop sits over the page you are looking at: never.
    private var stopOverPage: Bool {
        guard let stop = stopButton, let window = stop.window,
              let page = session?.browser?.active?.built, page.window === window else { return false }
        let spot = stop.convert(stop.bounds, to: nil)
        return page.convert(page.bounds, to: nil).intersects(spot)
    }

    /// For the bench's `agents`.
    var state: [String: Any] {
        // Every tab wearing the dot, in every window.
        let marked = Browsers.all.flatMap(\.tabs).filter(\.agentWorking).map { Bench.short($0) }
        guard let session else { return ["running": running, "connected": false, "pillDrawn": stopButton?.window != nil, "marked": marked] }
        let state: String = switch session.consent.state {
        case .connected: "connected"
        case .asking: "asking"
        case .allowed: "allowed"
        case .refused: "refused"
        case .ended: "ended"
        }
        return ["running": running, "connected": true, "state": state, "client": session.client,
                "program": session.program, "overHTTP": session.overHTTP, "seesTabs": session.consent.seesTabs, "wantsTabs": session.wantsTabs,
                "drawn": allowButton?.window != nil && tabsBox?.window != nil,
                "own": session.own.count, "auto": session.auto, "justAdmitted": session.justAdmitted, "admissions": admissions, "wantsAlways": session.wantsAlways,
                "offersAlways": session.noAlways == nil, "noAlways": session.noAlways ?? "",
                "alwaysDrawn": alwaysBox?.window != nil, "busy": session.busy,
                "pillDrawn": stopButton?.window != nil, "overPage": stopOverPage,
                "workingOn": session.workingOn.map { Bench.short($0) } ?? "", "marked": marked,
                "launcher": session.launcher.map { ["path": $0.path, "identifier": $0.identifier, "team": $0.team,
                                                     "adhoc": $0.adhoc, "signed": $0.signed] } ?? [:],
                "colour": session.colour, "profile": session.profile?.rawValue ?? "", "resumeID": session.resumeID,
                "sessions": sessions.map { one -> [String: Any] in
                    ["client": one.client, "state": "\(one.consent.state)", "colour": one.colour, "own": one.own.count,
                     "profile": one.profile?.rawValue ?? "", "group": one.group?.uuidString ?? "", "program": one.program,
                     "doing": one.doing, "said": AgentWords.doing(one), "held": one.inbox.count]
                },
                "paused": paused, "buttonSays": AgentWords.button(several: sessions.filter { $0.consent.state == .allowed }.count > 1,
                                                                  paused: paused),
                "resting": resting.map(\.resumeID)]
    }

    /// The session whose tab this is, while it's connected.
    func session(owning tab: Tab.ID) -> AgentSession? {
        sessions.first { $0.own.contains(tab) && live($0) }
    }

    /// A download of an agent's that ended or was refused (AgentDownloads):
    /// a line in its session's activity log.
    func downloaded(_ item: AgentDownloads.Item) {
        guard item.state != .downloading, let session = sessions.first(where: { $0.id == item.session }), !session.client.isEmpty else { return }
        let size = ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file)
        AgentActivity.shared.add(.init(t: Date(), tool: "download", args: ["file": item.name, "from": item.from],
                                       result: item.state == .done ? "ok" : item.state.rawValue,
                                       summary: item.state == .done ? "\(item.id) · \(size) in \(AgentDownloads.folderName)" : item.why,
                                       approved: nil),
                                 to: .init(session: session.resumeID, client: session.client, program: session.program,
                                           started: session.startedAt))
    }

    /// A tab an agent's tab opened (Browser's createWebViewWith): its own too.
    func adopted(_ tab: Tab, from opener: Tab) {
        guard let session = sessions.first(where: { $0.own.contains(opener.id) }) else { return }
        session.own.insert(tab.id)
        session.opened.append(tab.id)
        tab.agentColour = session.colour
        tab.agentPersonal = session.profile == .personal
    }

    /// An alert, confirm or prompt from a page of an agent's own, held for
    /// its `dialog` step: the step that brought it up says so, and the page
    /// waits. Not on the tab in front of you, nor once the agent has gone:
    /// then it is yours, as any page's is.
    func holds(_ tab: Tab, _ kind: AgentDialog.Kind, message: String, preset: String = "", host: String,
               reply: @escaping (Bool, String?) -> Void) -> Bool {
        guard let session = sessions.first(where: { $0.own.contains(tab.id) }), live(session), session.dialogs[tab.id] == nil,
              session.browser?.activeID != tab.id else { return false }
        session.dialogs[tab.id] = AgentDialog(kind: kind, message: message, preset: preset, host: host, reply: reply)
        return true
    }

    /// The file a step chose for this tab's file chooser, once.
    func takeUpload(for tab: Tab) -> [URL]? {
        guard let session = sessions.first(where: { $0.upload?.tab == tab.id }), live(session), let upload = session.upload else { return nil }
        session.upload = nil
        return upload.files
    }

    private static func dialogOpen(_ held: AgentDialog) -> AgentRefusal {
        AgentRefusal(code: "dialog_open", message: held.said, hint: "dialog accept, dialog dismiss, or dialog type …")
    }

    // MARK: - the verbs

    private func run(_ verb: String, _ request: [String: Any], in session: AgentSession, _ answer: @escaping ([String: Any]) -> Void) {
        func refuse(_ refusal: AgentRefusal) { answer(refusal.said) }
        if verb == "hello" {
            session.greeted = true
            session.client = AgentRules.clientName(request["client"])
            UsageReports.shared.agent(session.client)
            // A bridge AgentHTTP started says so; believed only of Moyur's own child.
            if request["via"] as? String == "http", let token = session.token,
               AgentIdentity.process(AgentIdentity.pid(token))?.parent == getpid() {
                session.overHTTP = true
                session.program = "a program connecting over HTTP"
            }
            session.browser = Browsers.all.first { $0.window?.isKeyWindow == true && !$0.isPrivate } ?? Browsers.primary
            guard session.browser != nil else {
                refuse(AgentRefusal(code: "no_window", message: "Moyur has no window open"))
                end(session, "no window")
                return
            }
            session.closing = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: session.browser?.window, queue: .main
            ) { [weak self, weak session] _ in
                MainActor.assumeIsolated { if let self, let session { self.end(session, "the window closed") } }
            }
            // Answered when you answer, or when it is found remembered.
            session.hello = answer
            // Who started it, by its signature, away from the main thread
            // (the signature is checked on disk); then let in if remembered,
            // or asked.
            let token = session.token
            let requirements = AgentTrust.shared.requirements(for: session.client)
            DispatchQueue.global(qos: .userInitiated).async { [weak self, weak session] in
                let seen = token.flatMap { AgentIdentity.examine($0, against: requirements) }
                DispatchQueue.main.async {
                    guard let self, let session, self.known(session), session.consent.state == .connected else { return }
                    session.launcher = seen?.launcher
                    self.greet(session, passed: seen?.passed ?? [])
                }
            }
            return
        }
        guard let browser = session.browser, Browsers.all.contains(where: { $0 === browser }) else {
            refuse(AgentRefusal(code: "stopped", message: "Its window was closed"))
            end(session, "the window closed")
            return
        }
        UsageReports.shared.agentTool(verb)
        do {
            switch verb {
            case "status":
                answer(["allowed": true, "seesTabs": session.consent.seesTabs, "client": session.client])
            case "tabs":
                tabs(session, browser, answer)
            case "open":
                guard let url = AgentRules.address(request["url"] as? String ?? "") else { throw Self.badAddress }
                let live = Set(browser.tabs.map(\.id))
                session.own.formIntersection(live)
                guard session.own.count < Self.mostTabs else {
                    throw AgentRefusal(code: "too_many_tabs", message: "\(Self.mostTabs) tabs at once at most",
                                       hint: "Close one of yours first: tabs close: p1")
                }
                let asked = (request["profile"] as? String).flatMap(AgentProfile.init(rawValue:))
                if let chosen = session.profile, let asked, asked != chosen {
                    throw AgentRefusal(code: "profile_fixed", message: "This session's tabs use the \(chosen.rawValue) profile",
                                       hint: "One profile a session: connect again for another.")
                }
                let opening = { [weak self, weak session] in
                    guard let self, let session, self.live(session) else { return }
                    // Only what an agent needs loads (AgentLoading), from
                    // the first request on.
                    let config = Web.configuration(store: self.store(for: session))
                    let trace = AgentTrace.prepare(config)
                    AgentLoading.prepare(config, images: request["images"] as? Bool == true) { [weak self, weak session] in
                        guard let self, let session, self.live(session) else { return }
                        let tab = browser.benchOpen(url, agent: true, configuration: config)
                        session.own.insert(tab.id)
                        if let trace { session.traces[tab.id] = trace }
                        self.join(tab, session, browser)
                        self.work(on: tab, session)
                        PageRoom.shared.house(tab)
                        self.settle(tab, session, timeout: request["timeout"] as? Double ?? 20, answer)
                    }
                }
                if session.profile == nil {
                    let profile = asked ?? AgentProfile(rawValue: Store.settings.string(forKey: "agentProfile") ?? "") ?? .agent
                    // Yours only with your yes, each session.
                    if profile == .personal {
                        ask(session, .personal, timeout: 300) { [weak self, weak session] yes, timedOut in
                            guard let self, let session, self.live(session) else { return }
                            guard yes else {
                                return answer(AgentRefusal(code: "declined", message: timedOut ? "nobody answered in 5 minutes" : "the person kept their own profile",
                                                           hint: "Leave profile out: your tabs use the agent profile.").said)
                            }
                            session.profile = .personal
                            opening()
                        }
                        return
                    }
                    session.profile = profile
                }
                opening()
            case "resume":
                try resume(request, session, browser, answer)
            case "go":
                let tab = try self.tab(request, session, browser, .drive)
                guard let url = AgentRules.address(request["url"] as? String ?? "") else { throw Self.badAddress }
                let since = Date()
                tab.go(to: url)
                settle(tab, session, timeout: request["timeout"] as? Double ?? 20, since: since, answer)
            case "back", "forward", "reload":
                let tab = try self.tab(request, session, browser, .drive)
                PageRoom.shared.house(tab)
                let since = Date()
                if verb == "back" { tab.web.goBack() } else if verb == "forward" { tab.web.goForward() } else { tab.web.reload() }
                settle(tab, session, timeout: request["timeout"] as? Double ?? 20, since: since, answer)
            case "dialog":
                let tab = try self.tab(request, session, browser, .drive)
                try dialog(tab, request, session, answer)
            case "select":
                try select(request, session, browser, answer)
            case "check":
                try check(request, session, browser, answer)
            case "upload":
                try upload(request, session, browser, answer)
            case "close":
                let tab = try self.tab(request, session, browser, .drive)
                let handle = request["page"] as? String ?? ""
                session.dialogs.removeValue(forKey: tab.id)?.answer(ok: false, text: nil)
                browser.close(tab)
                session.own.remove(tab.id)
                session.traces.removeValue(forKey: tab.id)
                session.forget(handle)
                answer(["closed": handle])
            case "read":
                try read(request, session, browser, answer)
            case "look":
                try look(request, session, browser, answer)
            case "markdown":
                try markdown(request, session, browser, answer)
            case "fetch":
                try fetch(request, session, answer)
            case "network", "console":
                let tab = try self.tab(request, session, browser, .drive)
                guard AgentTrace.tools.contains(verb) else {
                    throw AgentRefusal(code: "turned_off", message: "\(verb) is off", hint: "The person turns it on in Settings › AI and agents.")
                }
                let limit = min(max(request["limit"] as? Int ?? 30, 1), AgentTrace.most)
                guard let trace = session.traces[tab.id] else {
                    return answer(["page": session.handle(for: tab), "none": "Opened before \(verb) was on: open the page again", verb: []])
                }
                let found = verb == "network"
                    ? trace.network(filter: request["filter"] as? String ?? "", limit: limit)
                    : trace.console(pattern: request["pattern"] as? String ?? "", level: request["level"] as? String ?? "", limit: limit)
                answer(["page": session.handle(for: tab), "url": AgentRules.url(tab.address?.absoluteString ?? ""), verb: found,
                        "kept": verb == "network" ? trace.calls.count : trace.said.count])
            case "files":
                switch request["action"] as? String ?? "downloads" {
                case "downloads":
                    answer(["downloads": AgentDownloads.shared.list(for: session.id),
                            "folder": (AgentDownloads.folder.path as NSString).abbreviatingWithTildeInPath])
                case "save":
                    let saved = try AgentDownloads.shared.save(request["id"] as? String ?? "", to: request["path"] as? String ?? "",
                                                               for: session.id)
                    answer(["saved": (saved as NSString).abbreviatingWithTildeInPath])
                default:
                    throw AgentRefusal(code: "bad_action", message: "files: downloads, save or upload")
                }
            case "eval":
                let tab = try self.tab(request, session, browser, .drive)
                guard AgentTrace.tools.contains("eval") else {
                    throw AgentRefusal(code: "turned_off", message: "eval is off", hint: "The person turns it on in Settings › AI and agents.")
                }
                guard !tab.agentPersonal, session.profile != .personal else {
                    throw AgentRefusal(code: "personal_profile", message: "eval never runs in a tab with the person's own sign-ins",
                                       hint: "Connect again and open pages with profile=agent or ephemeral.")
                }
                let code = request["code"] as? String ?? ""
                guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, code.count <= Self.mostCode else {
                    throw AgentRefusal(code: "bad_code", message: "code: JavaScript, 20,000 characters at most", hint: "code=\"document.title\"")
                }
                let timeout = min(max(request["timeout"] as? Double ?? 10, 1), 60)
                try evaluate(code, in: tab, session, timeout: timeout, answer)
            case "lists":
                try lists(request, session, browser, answer)
            case "extract":
                try extract(request, session, browser, answer)
            case "click":
                try click(request, session, browser, answer)
            case "type":
                try type(request, session, browser, answer)
            case "press":
                let tab = try self.tab(request, session, browser, .drive)
                guard let key = AgentRules.key(request["key"] as? String ?? "") else {
                    throw AgentRefusal(code: "bad_key", message: "Not a key this can press",
                                       hint: "Enter, Tab, Escape, Backspace, an arrow, or one character, after shift+, alt+ or ctrl+. Never cmd.")
                }
                guard live(session) else { throw AgentRefusal(code: "stopped", message: "Stopped in Moyur") }
                if let held = session.dialogs[tab.id] { throw Self.dialogOpen(held) }
                PageRoom.shared.house(tab)
                func pressed(_ approved: String) {
                    let since = Date()
                    PageHands.key(tab.web, code: key.code, characters: key.characters, flags: key.flags)
                    settle(tab, session, timeout: request["timeout"] as? Double ?? 10, since: since) { out in
                        answer(approved.isEmpty ? out : out.merging(["approved": approved]) { _, new in new })
                    }
                }
                // A key that could press what has the focus (Enter, Space)
                // or write in it goes through the same gate as a click and
                // a type: Tab to Buy and then Space is a press of Buy.
                let enter = key.code == 36 || key.code == 76, space = key.code == 49
                guard enter || space || AgentRules.writes(key) else { return pressed("") }
                func look(_ agreed: String, _ approved: String) {
                    page(tab, session, PageScripts.focused) { [weak self] result in
                        guard let self else { return }
                        guard case .success(let about) = result else {
                            if case .failure(let refusal) = result { answer(refusal.said) }
                            return
                        }
                        if about["foreign"] as? Bool == true {
                            return answer(AgentRefusal(code: "cross_origin", message: "the focus is in another site’s frame").said)
                        }
                        if let kind = about["secret"] as? String, !kind.isEmpty, !enter {
                            return answer(AgentRefusal(code: "secret_field", message: "sensitive field (\(kind))",
                                                       hint: "ask_person to type it in Moyur").said)
                        }
                        guard enter || space, let (gate, label) = AgentRules.gate(focused: about, enter: enter, shift: key.flags.contains(.shift),
                                                                                  on: tab.pageAddress) else { return pressed(approved) }
                        // What you said yes to is what is pressed: the focus
                        // moved to something else meanwhile is asked anew.
                        let what = "\(AgentRules.steady(label))\n\(gate.why)"
                        guard what != agreed else { return pressed(approved) }
                        self.gated(gate, label: label, tab: tab, session, answer) { look(what, $0) }
                    }
                }
                look("", "")
            case "scroll":
                try scroll(request, session, browser, answer)
            case "wait_for":
                try waitFor(request, session, browser, answer)
            case "shot":
                try shot(request, session, browser, answer)
            case "ask":
                // ask_person: something only you can do, in your words to
                // it once you press Done or Can't.
                let text = AgentRules.scrubbed(String((request["message"] as? String ?? "").prefix(300)))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else {
                    throw AgentRefusal(code: "bad_message", message: "Say what the person should do")
                }
                guard session.pending == nil else {
                    throw AgentRefusal(code: "already_asking", message: "The person is already being asked something")
                }
                let timeout = min(max(request["timeout"] as? Double ?? 600, 10), 1800)
                ask(session, .person(text), timeout: timeout) { yes, timedOut in
                    answer(["answer": timedOut ? "no_answer" : yes ? "done" : "cannot"])
                }
            case "bye":
                answer(["bye": true])
                DispatchQueue.main.async { [weak self] in self?.end(session, "it said goodbye") }
            default:
                throw AgentRefusal(code: "no_verb", message: "Moyur doesn't do “\(verb)” for an agent")
            }
        } catch let refusal as AgentRefusal {
            refuse(refusal)
        } catch {
            refuse(AgentRefusal(code: "internal", message: error.localizedDescription))
        }
    }

    /// The agent profile's store: one for every agent and session, apart
    /// from yours. A test world's is its own.
    private static var agentStore: WKWebsiteDataStore?
    private static var agentStoreID: UUID {
        Store.testing ? Store.probeStore(0xA6E) : UUID(uuidString: "A6E47000-0000-4000-8000-4D4F59555241")!
    }

    /// Settings › AI and agents › Clear: every cookie, sign-in and stored thing of
    /// the agent profile, for every agent. Yours aren't touched.
    static func clearAgentProfile(_ done: @escaping @MainActor () -> Void) {
        let store = agentStore ?? WKWebsiteDataStore(forIdentifier: agentStoreID)
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {
            MainActor.assumeIsolated { done() }
        }
    }

    /// Where a session's tabs keep their cookies and sign-ins.
    private func store(for session: AgentSession) -> WKWebsiteDataStore {
        switch session.profile ?? .agent {
        case .personal:
            return Spaces.store(for: Spaces.current)
        case .ephemeral:
            if let own = session.ownStore { return own }
            let made = WKWebsiteDataStore.nonPersistent()
            BrowserProxy.shared.attach(made)
            session.ownStore = made
            return made
        case .agent:
            if let made = Self.agentStore { return made }
            let made = WKWebsiteDataStore(forIdentifier: Self.agentStoreID)
            if Store.keepsSignIns { Store.followSignIns(made) } else { Store.followCookies(made) }
            BrowserProxy.shared.attach(made)
            Self.agentStore = made
            return made
        }
    }

    /// A tab of a session's into its tab group, in its colour, made with
    /// its first tab and named for it.
    private func join(_ tab: Tab, _ session: AgentSession, _ browser: Browser) {
        tab.agentColour = session.colour
        tab.agentPersonal = session.profile == .personal
        guard browser.prefs.usesTabGroups else { return }
        if session.group == nil || !browser.tabGroups.contains(where: { $0.id == session.group }) {
            let id = UUID()
            browser.tabGroups.append(TabGroup(id: id, name: session.client, collapsed: false, colour: session.colour))
            session.group = id
        }
        if let group = session.group { browser.joinAgentGroup(tab, group) }
    }

    /// Its client restarted: an allowed session takes back the tabs, refs
    /// and looks of the one it was, by the id `tabs` gave it, within ten
    /// minutes, under the same name. Only with the optional tool turned on.
    private func resume(_ request: [String: Any], _ session: AgentSession, _ browser: Browser,
                        _ answer: @escaping ([String: Any]) -> Void) throws {
        guard (Store.settings.stringArray(forKey: "agentTools") ?? []).contains("session_resume") else {
            throw AgentRefusal(code: "tool_off", message: "Resuming is off", hint: "The person turns it on in Settings › AI and agents.")
        }
        guard session.own.isEmpty else {
            throw AgentRefusal(code: "resume_first", message: "Resume before opening tabs of your own")
        }
        let id = request["id"] as? String ?? ""
        let now = Date()
        resting.removeAll { now.timeIntervalSince($0.endedAt ?? now) > Self.resumable }
        guard let index = resting.firstIndex(where: { $0.resumeID == id }) else {
            throw AgentRefusal(code: "no_session", message: "No session \(id) to resume", hint: "Sessions are kept for 10 minutes after the connection goes.")
        }
        let old = resting[index]
        guard old.client.lowercased() == session.client.lowercased(), old.browser === browser else {
            throw AgentRefusal(code: "not_yours", message: "Session \(id) was another agent's")
        }
        resting.remove(at: index)
        let live = Set(browser.tabs.map(\.id))
        session.take(old)
        session.own.formIntersection(live)
        for (handle, tab) in session.pages where !live.contains(tab) { session.forget(handle) }
        for tab in browser.tabs where session.own.contains(tab.id) { join(tab, session, browser) }
        changed()
        tabs(session, browser, answer)
    }

    private static let badAddress = AgentRefusal(
        code: "refused_address", message: "Only http and https addresses",
        hint: "Moyur's own pages, Settings, extensions and files are not for agents."
    )

    /// The tab a request's page handle names, if it may be used that way.
    /// A private tab is never found, and a tab of yours is read at most.
    private func tab(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ use: AgentConsent.Use) throws -> Tab {
        let handle = request["page"] as? String ?? ""
        let found = session.pages[handle].flatMap { id in browser.tabs.first { $0.id == id } }
        let refusal = found.map { AgentRules.refusal(for: $0, own: session.own.contains($0.id), consent: session.consent, use: use) }
            ?? "stale_page"
        switch refusal {
        case nil:
            work(on: found, session)
            return found!
        case "not_yours":
            throw AgentRefusal(code: "not_yours", message: "That tab is the person's own: it can be read, never used",
                               hint: "Open the address in a tab of your own with open (open_tab in older bridges).")
        default:
            if session.pages[handle] != nil { session.forget(handle) }
            throw AgentRefusal(code: "stale_page", message: "No page \(handle.isEmpty ? "given" : "“\(handle)”")", hint: "Use list_tabs or open_tab.")
        }
    }

    /// The element a handle names: a look's (p1.l3.e1k, good for as long as
    /// the document lasts) or a read_page's (p1.s3.e12, good until the next
    /// read). Its tab, page, look, number, and where the page keeps it.
    private func element(_ request: [String: Any], _ session: AgentSession, _ browser: Browser) throws -> (Tab, String, Int, Int, String) {
        let text = request["element"] as? String ?? ""
        let parts = text.split(separator: ".")
        let lasting = parts.count == 3 && parts[1].hasPrefix("l")
        guard parts.count == 3, parts[1].hasPrefix("s") || lasting, parts[2].hasPrefix("e"),
              let snap = Int(parts[1].dropFirst()), let index = Int(String(parts[2].dropFirst()), radix: lasting ? 36 : 10) else {
            throw AgentRefusal(code: "bad_handle", message: "An element handle looks like p1.l3.e1k, from a look")
        }
        let page = String(parts[0])
        let tab = try self.tab(["page": page], session, browser, .drive)
        if lasting {
            guard let look = session.looks[page], snap >= look.from, snap <= look.last else {
                throw AgentRefusal(code: "stale_element", message: "That ref is from before the page changed", hint: "Look again.")
            }
            if session.folds[page]?.contains(index) == true, request["do"] as? String != "scroll" {
                throw AgentRefusal(code: "landmark", message: "That ref is a folded part of the page, not a control",
                                   hint: "Look within it for its links and buttons.")
            }
            return (tab, page, snap, index, Self.lookKey)
        }
        guard session.snaps[page] == snap else {
            throw AgentRefusal(code: "stale_element", message: "That handle is from an earlier read_page", hint: "Call read_page again.")
        }
        return (tab, page, snap, index, Self.key)
    }

    static let mostCode = 20_000
    static let mostValue = 20_000

    /// `eval`: an agent's code run in its page's own world, where the page's
    /// scripts are, first as an expression and, if that doesn't parse, as a
    /// function's body (`return` gives the value; `await` works in both).
    /// The value comes back as JSON, at most 20,000 characters, with
    /// secrets masked. The page's address is checked again just before it
    /// runs: a page that went elsewhere since is refused.
    private func evaluate(_ code: String, in tab: Tab, _ session: AgentSession, timeout: Double,
                          _ answer: @escaping ([String: Any]) -> Void) throws {
        let web: WKWebView
        if tab.bench {
            PageRoom.shared.house(tab)
            web = tab.web
        } else if let built = tab.built, !tab.asleep {
            web = built
        } else {
            throw AgentRefusal(code: "asleep", message: "That tab is asleep, and isn't woken for an agent")
        }
        if let held = session.dialogs[tab.id] { throw Self.dialogOpen(held) }
        func here() throws {
            guard AgentRules.evalAllows(web.url, added: AgentRules.evalHosts) else {
                throw AgentRefusal(code: "eval_host", message: "eval runs only on this Mac's own addresses and sites the person added",
                                   hint: "localhost, 127.0.0.1, names ending .localhost or .test; the person adds others in Settings › AI and agents.")
            }
        }
        try here()
        let handle = session.handle(for: tab), started = Date()
        var finished = false
        func finish(_ out: [String: Any]) {
            guard !finished else { return }
            finished = true
            answer(out)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
            finish(AgentRefusal(code: "timeout", message: "No answer in \(Int(timeout))s", hint: "The script may still be running; a longer timeout, up to 60.").said)
        }
        func watch() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak session] in
                guard !finished, let session else { return }
                if let held = session.dialogs[tab.id] { finish(Self.dialogOpen(held).said) } else { watch() }
            }
        }
        watch()
        func run(asExpression: Bool) {
            guard live(session) else { return finish(AgentRefusal(code: "stopped", message: "Stopped in Moyur").said) }
            do { try here() } catch let refusal as AgentRefusal { return finish(refusal.said) } catch { return }
            web.callAsyncJavaScript(Self.evalScript(code, expression: asExpression), arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .failure(let error):
                    let message = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription
                    if asExpression, message.contains("SyntaxError") { return run(asExpression: false) }
                    finish(AgentRefusal(code: "js_error", message: String(AgentTrace.masked(message).prefix(500))).said)
                case .success(let value):
                    let out = value as? [String: Any] ?? [:]
                    var text = out["value"] as? String ?? ""
                    let cut = text.count > Self.mostValue
                    if cut { text = String(text.prefix(Self.mostValue)) }
                    finish(["page": handle, "url": AgentRules.url(web.url?.absoluteString ?? ""), "type": out["type"] as? String ?? "",
                            "value": AgentTrace.masked(text), "cut": cut, "ms": Int(Date().timeIntervalSince(started) * 1000)])
                }
            }
        }
        run(asExpression: true)
    }

    /// The code as a function's body, and its value described in the page:
    /// a DOM node by its HTML's start, anything else as JSON (cycles,
    /// functions and big integers said in words).
    nonisolated static func evalScript(_ code: String, expression: Bool) -> String {
        let body = expression ? "return (\n\(code)\n);" : code
        return """
            const __moyurValue = await (async () => {
            \(body)
            })();
            const __moyurSeen = new WeakSet();
            let __moyurText, __moyurType = __moyurValue === null ? 'null' : Array.isArray(__moyurValue) ? 'array' : typeof __moyurValue;
            if (__moyurValue === undefined) __moyurText = 'undefined';
            else if (typeof __moyurValue === 'function') __moyurText = 'function ' + (__moyurValue.name || '');
            else if (typeof Node !== 'undefined' && __moyurValue instanceof Node) {
              __moyurType = 'node';
              __moyurText = String(__moyurValue.outerHTML || __moyurValue.textContent || __moyurValue.nodeName).slice(0, \(mostValue + 1));
            } else {
              try {
                __moyurText = JSON.stringify(__moyurValue, function (key, x) {
                  if (typeof x === 'bigint') return String(x);
                  if (typeof x === 'function') return 'function';
                  if (typeof x === 'object' && x !== null) {
                    if (typeof Node !== 'undefined' && x instanceof Node) return '<' + x.nodeName.toLowerCase() + '>';
                    if (__moyurSeen.has(x)) return '[circular]';
                    __moyurSeen.add(x);
                  }
                  return x;
                });
              } catch (e) { __moyurText = String(__moyurValue); }
              if (__moyurText === undefined) __moyurText = String(__moyurValue);
            }
            return { type: __moyurType, value: String(__moyurText).slice(0, \(mostValue + 1)) };
            """
    }

    /// A script of Moyur's, in Moyur's world, on the tab's page: its own
    /// tab housed off screen first; one of yours read as it is, and never
    /// woken for it.
    private func page(_ tab: Tab, _ session: AgentSession, _ script: String,
                      _ done: @escaping (Result<[String: Any], AgentRefusal>) -> Void) {
        guard live(session) else {
            done(.failure(AgentRefusal(code: "stopped", message: "Stopped in Moyur")))
            return
        }
        let web: WKWebView
        if tab.bench {
            PageRoom.shared.house(tab)
            web = tab.web
        } else if let built = tab.built, !tab.asleep {
            web = built
        } else {
            done(.failure(AgentRefusal(code: "asleep", message: "That tab is asleep, and isn't woken for an agent")))
            return
        }
        // A page held by its own alert, confirm or prompt runs no script
        // until it's answered.
        if let held = session.dialogs[tab.id] {
            done(.failure(Self.dialogOpen(held)))
            return
        }
        var finished = false
        func finish(_ result: Result<[String: Any], AgentRefusal>) {
            guard !finished else { return }
            finished = true
            done(result)
        }
        // One the script itself brought up (a form's confirm on submit)
        // holds the script too: said as soon as it's seen, and what the
        // script says once it's answered goes unheard.
        func watch() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak session] in
                guard !finished, let session else { return }
                if let held = session.dialogs[tab.id] { finish(.failure(Self.dialogOpen(held))) } else { watch() }
            }
        }
        watch()
        web.evaluateJavaScript(script, in: nil, in: Web.world) { [weak self] result in
            guard let self, live(session) else {
                finish(.failure(AgentRefusal(code: "stopped", message: "Stopped in Moyur")))
                return
            }
            switch result {
            case .failure(let error):
                finish(.failure(AgentRefusal(code: "page", message: error.localizedDescription)))
            case .success(let value):
                guard let text = value as? String, let data = text.data(using: .utf8),
                      let out = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    finish(.failure(AgentRefusal(code: "page", message: "The page gave nothing back")))
                    return
                }
                // Refs the script gave out (a dialog's close button), named
                // for the gate as a look's are.
                if let names = out["names"] as? [[Any]] {
                    let handle = session.handle(for: tab)
                    for pair in names where pair.count == 2 {
                        if let index = pair[0] as? Int { session.lookLabels[handle, default: [:]][index] = pair[1] as? String ?? "" }
                    }
                }
                if let code = out["error"] as? String {
                    let stale = ["stale_element", "detached"].contains(code)
                    finish(.failure(AgentRefusal(code: code, message: out["message"] as? String ?? "",
                                                 hint: out["hint"] as? String ?? (stale ? "Look again." : ""))))
                } else {
                    finish(.success(out))
                }
            }
        }
    }

    private func describe(_ tab: Tab, _ session: AgentSession) -> [String: Any] {
        var out: [String: Any] = ["page": session.handle(for: tab), "url": AgentRules.url(tab.address?.absoluteString ?? ""),
                                  "title": tab.title, "loading": tab.loading]
        if let failure = tab.failure { out["failure"] = AgentRules.scrubbed(failure) }
        return out
    }

    /// Once the page has settled after something done to it at `since`:
    /// loaded, and quiet (PageScripts.quiet), or held by a dialog of its
    /// own, or the time is up. Says how long that took, and the tabs it
    /// opened meanwhile.
    private func settle(_ tab: Tab, _ session: AgentSession, timeout: Double, since: Date = Date(),
                        _ answer: @escaping ([String: Any]) -> Void) {
        let limit = since.addingTimeInterval(min(max(timeout, 0), 30))
        func done(timedOut: Bool) {
            var out = describe(tab, session)
            out["settled"] = (Date().timeIntervalSince(since) * 10).rounded() / 10
            if timedOut { out["timeout"] = true }
            if let held = session.dialogs[tab.id] { out["dialog"] = held.said }
            if let browser = session.browser {
                let opened = session.opened.compactMap { id in browser.tabs.first { $0.id == id } }.map { session.handle(for: $0) }
                if !opened.isEmpty { out["opened"] = opened }
            }
            session.opened = []
            answer(out)
        }
        func again() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { poll() } }
        func poll() {
            guard live(session) else { return answer(AgentRefusal(code: "stopped", message: "Stopped in Moyur").said) }
            if session.dialogs[tab.id] != nil { return done(timedOut: false) }
            guard Date() < limit else { return done(timedOut: true) }
            guard !tab.loading, tab.address != nil else { return again() }
            page(tab, session, PageScripts.quiet(elapsed: Date().timeIntervalSince(since) * 1000)) { result in
                // A document between pages answers nothing: asked again.
                if case .success(let quiet) = result, quiet["settled"] as? Bool == true { return done(timedOut: false) }
                again()
            }
        }
        poll()
    }

    private func tabs(_ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) {
        let live = Set(browser.tabs.map(\.id))
        for (handle, id) in session.pages where !live.contains(id) { session.forget(handle) }
        session.own.formIntersection(live)
        let shown = browser.tabs.filter { tab in
            AgentRules.refusal(for: tab, own: session.own.contains(tab.id), consent: session.consent, use: .read) == nil
        }
        answer(["tabs": shown.map { tab -> [String: Any] in
            var out = describe(tab, session)
            out["mine"] = session.own.contains(tab.id)
            return out
        }, "session": session.resumeID])
    }

    private func read(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let tab = try self.tab(request, session, browser, .read)
        let handle = session.handle(for: tab)
        let snap = (session.snaps[handle] ?? 0) + 1
        let most = min(max(request["max_nodes"] as? Int ?? 300, 1), 2000)
        let longest = min(max(request["max_text"] as? Int ?? 20000, 0), 200_000)
        page(tab, session, PageScripts.read(key: Self.key, snap: snap, most: most, longest: longest, text: request["text"] as? Bool ?? true)) { result in
            switch result {
            case .failure(let refusal): answer(refusal.said)
            case .success(var out):
                session.snaps[handle] = snap
                var labels: [Int: String] = [:]
                for node in out["nodes"] as? [[String: Any]] ?? [] {
                    if let index = node["e"] as? Int { labels[index] = node["name"] as? String ?? "" }
                }
                session.labels[handle] = labels
                let own = session.own.contains(tab.id)
                out["nodes"] = (out["nodes"] as? [[String: Any]] ?? []).map { node in
                    var node = node
                    let index = node.removeValue(forKey: "e") as? Int ?? -1
                    // Your tabs are read, never touched: no handles to touch them by.
                    if own { node["element"] = "\(handle).s\(snap).e\(index)" }
                    if let href = node["href"] as? String { node["href"] = AgentRules.url(href) }
                    // A frame named by its address, when it has no title.
                    if node["role"] as? String == "iframe", let named = node["name"] as? String { node["name"] = AgentRules.scrubbed(named) }
                    return node
                }
                out["page"] = handle
                out["url"] = AgentRules.url(out["url"] as? String ?? "")
                answer(out)
            }
        }
    }

    /// `look`: the page's controls as `read` gives them (the same refs, the
    /// same names for the gate) with the landmarks the bridge folds, or the
    /// controls within one element of the last look.
    private func look(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let tab = try self.tab(request, session, browser, .read)
        let handle = session.handle(for: tab)
        let snap = (session.snaps[handle] ?? 0) + 1
        let most = min(max(request["max_nodes"] as? Int ?? 400, 1), 2000)
        let (within, withinSnap) = try lookWithin(request, session, handle)
        let script = AgentPage.look(key: Self.lookKey, snap: snap, most: most, within: within, withinSnap: withinSnap,
                                    outline: request["outline"] as? Bool ?? false, lists: request["lists"] as? String ?? "")
        page(tab, session, script) { result in
            switch result {
            case .failure(let refusal): answer(refusal.said)
            case .success(var out):
                Self.numbered(&out, snap: snap, handle: handle, session: session)
                let landmarks = out["landmarks"] as? [[String: Any]] ?? []
                session.folds[handle, default: []].formUnion(landmarks.compactMap { $0["e"] as? Int })
                let own = session.own.contains(tab.id)
                out["nodes"] = (out["nodes"] as? [[String: Any]] ?? []).map { node in
                    var node = node
                    let index = node.removeValue(forKey: "e") as? Int ?? -1
                    // Your tabs are read, never touched: no handles to touch them by.
                    if own { node["element"] = "\(handle).l\(snap).e\(String(index, radix: 36))" }
                    if let href = node["href"] as? String { node["href"] = AgentRules.url(href) }
                    if node["role"] as? String == "iframe", let named = node["name"] as? String { node["name"] = AgentRules.scrubbed(named) }
                    return node
                }
                // A landmark's handle is only for looking within, so yours
                // have them too.
                out["landmarks"] = landmarks.map { landmark in
                    var landmark = landmark
                    let index = landmark.removeValue(forKey: "e") as? Int ?? -1
                    landmark["element"] = "\(handle).l\(snap).e\(String(index, radix: 36))"
                    return landmark
                }
                out["page"] = handle
                out["url"] = AgentRules.url(out["url"] as? String ?? "")
                // The cookie banner answered on this document, and how.
                if let consent = tab.consent {
                    out["banner"] = (consent.refused ? "rejected" : "hidden") + " (\(consent.tool))"
                }
                // The session's latest downloads, said once each by the
                // bridge as they start and end.
                let recent = AgentDownloads.shared.list(for: session.id).suffix(3)
                if !recent.isEmpty {
                    out["downloads"] = recent.map { ["id": $0["id"] ?? "", "name": $0["name"] ?? "", "state": $0["state"] ?? ""] }
                }
                answer(out)
            }
        }
    }

    /// A ref of a look at this page to look within, and the look it came from.
    private func lookWithin(_ request: [String: Any], _ session: AgentSession, _ handle: String) throws -> (Int?, Int) {
        guard let text = request["within"] as? String else { return (nil, 0) }
        let parts = text.split(separator: ".")
        guard parts.count == 3, String(parts[0]) == handle, parts[1].hasPrefix("l"), parts[2].hasPrefix("e"),
              let s = Int(parts[1].dropFirst()), let index = Int(String(parts[2].dropFirst()), radix: 36) else {
            throw AgentRefusal(code: "bad_handle", message: "Look within a ref of a look at this page")
        }
        guard let look = session.looks[handle], s >= look.from, s <= look.last else {
            throw AgentRefusal(code: "stale_element", message: "That ref is from before the page changed", hint: "Look again.")
        }
        return (index, s)
    }

    /// What a look (or a list) that numbered the page's elements leaves:
    /// its snap, the document's range of looks, and the gate's name for
    /// every element it numbered, shown or not, since any of their refs can
    /// be pressed. A new document starts its refs, and their names, again.
    private static func numbered(_ out: inout [String: Any], snap: Int, handle: String, session: AgentSession) {
        session.snaps[handle] = snap
        let doc = out["doc"] as? String ?? ""
        if let look = session.looks[handle], look.doc == doc {
            session.looks[handle] = (look.from, snap, doc)
        } else {
            session.looks[handle] = (snap, snap, doc)
            session.lookLabels[handle] = [:]
            session.folds[handle] = []
        }
        for pair in out.removeValue(forKey: "names") as? [[Any]] ?? [] {
            if pair.count == 2, let index = pair[0] as? Int { session.lookLabels[handle, default: [:]][index] = pair[1] as? String ?? "" }
        }
    }

    /// `extract_list`: the page's largest list as a table, a row an item
    /// with a ref that lasts as a look's do (none on your own tabs, which
    /// are read and never touched), and the next lists by name, each with
    /// a ref to pick it by.
    private func lists(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let tab = try self.tab(request, session, browser, .read)
        let handle = session.handle(for: tab)
        let snap = (session.snaps[handle] ?? 0) + 1
        let (within, withinSnap) = try lookWithin(request, session, handle)
        let fields = (request["fields"] as? [Any] ?? []).compactMap { $0 as? String }
        let script = AgentPage.lists(key: Self.lookKey, snap: snap, within: within, withinSnap: withinSnap,
                                     offset: request["offset"] as? Int ?? 0, limit: request["limit"] as? Int ?? 50, fields: fields)
        page(tab, session, script) { result in
            switch result {
            case .failure(let refusal): answer(refusal.said)
            case .success(var out):
                Self.numbered(&out, snap: snap, handle: handle, session: session)
                let own = session.own.contains(tab.id)
                func ref(_ index: Int) -> String { "\(handle).l\(snap).e\(String(index, radix: 36))" }
                if let refs = out["refs"] as? [Int] { out["refs"] = refs.map { $0 >= 0 && own ? ref($0) : "" } }
                if let e = out.removeValue(forKey: "e") as? Int { out["element"] = ref(e) }
                out["lists"] = (out["lists"] as? [[String: Any]] ?? []).map { list in
                    var list = list
                    if let e = list.removeValue(forKey: "e") as? Int { list["element"] = ref(e) }
                    return list
                }
                out["page"] = handle
                if let url = out["url"] as? String { out["url"] = AgentRules.url(url) }
                answer(out)
            }
        }
    }

    /// `extract`: a schema filled from the page. Addresses in what it found
    /// go through the same scrubbing as any address an agent sees.
    private func extract(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let tab = try self.tab(request, session, browser, .read)
        let handle = session.handle(for: tab)
        guard let schema = request["schema"] as? [String: Any], !schema.isEmpty else {
            throw AgentRefusal(code: "no_schema", message: "Extract what?", hint: "A schema: {\"title\": \"string\", \"price\": \"number\"}, or JSON Schema properties.")
        }
        let (within, withinSnap) = try lookWithin(request, session, handle)
        page(tab, session, AgentPage.extract(key: Self.lookKey, schema: schema, within: within, withinSnap: withinSnap)) { result in
            switch result {
            case .failure(let refusal): answer(refusal.said)
            case .success(var out):
                func scrub(_ value: Any) -> Any {
                    if let text = value as? String, text.hasPrefix("http://") || text.hasPrefix("https://") { return AgentRules.url(text) }
                    if let list = value as? [Any] { return list.map(scrub) }
                    if let object = value as? [String: Any] { return object.mapValues(scrub) }
                    return value
                }
                if let data = out["data"] { out["data"] = scrub(data) }
                out["page"] = handle
                if let url = out["url"] as? String { out["url"] = AgentRules.url(url) }
                answer(out)
            }
        }
    }

    /// `read`: the page's main content as Markdown blocks (AgentPage). Every
    /// address in a link written out goes through the same scrubbing as any
    /// address an agent sees.
    private func markdown(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let tab = try self.tab(request, session, browser, .read)
        let handle = session.handle(for: tab)
        let links = request["links"] as? String ?? "none"
        let script = AgentPage.markdown(key: Self.lookKey, mode: request["mode"] as? String ?? "main", links: links)
        page(tab, session, script) { result in
            switch result {
            case .failure(let refusal): answer(refusal.said)
            case .success(var out):
                if links == "inline" { Self.fixLinks(&out) }
                out["page"] = handle
                out["url"] = AgentRules.url(out["url"] as? String ?? "")
                answer(out)
            }
        }
    }

    /// Inline links' addresses as agents are given them (AgentRules.url).
    static func fixLinks(_ out: inout [String: Any]) {
        guard let found = try? NSRegularExpression(pattern: AgentPage.inlineLink) else { return }
        out["blocks"] = (out["blocks"] as? [[Any]] ?? []).map { block -> [Any] in
            guard block.count == 2, let text = block[1] as? String else { return block }
            var fixed = text
            for match in found.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                guard let range = Range(match.range(at: 1), in: fixed) else { continue }
                fixed.replaceSubrange(range, with: AgentRules.url(String(fixed[range])))
            }
            return [block[0], fixed]
        }
    }

    /// `fetch`: a page's words without a tab (AgentFetch), with the
    /// cookies of the profile the session's tabs use, or would. A session
    /// on the person's own profile has the page opened in a tab instead:
    /// their cookies never leave WebKit for this.
    private func fetch(_ request: [String: Any], _ session: AgentSession, _ answer: @escaping ([String: Any]) -> Void) throws {
        guard let url = AgentRules.address(request["url"] as? String ?? "") else { throw Self.badAddress }
        let profile = session.profile ?? AgentProfile(rawValue: Store.settings.string(forKey: "agentProfile") ?? "") ?? .agent
        let store: WKWebsiteDataStore?
        switch profile {
        case .personal: return answer(["render": "the person's profile", "url": AgentRules.url(url.absoluteString)])
        case .ephemeral: store = session.ownStore
        case .agent: store = self.store(for: session)
        }
        let mode = request["mode"] as? String == "all" ? "all" : "main"
        let links = ["inline", "refs"].contains(request["links"] as? String ?? "") ? request["links"] as! String : "none"
        Task { @MainActor [weak self, weak session] in
            let out: [String: Any]
            do {
                out = try await AgentFetch.shared.fetch(url, cookies: store, mode: mode, links: links)
            } catch let refusal as AgentRefusal {
                out = refusal.said
            } catch {
                out = AgentRefusal(code: "fetch_failed", message: error.localizedDescription, hint: "open reads it in a tab.").said
            }
            guard let self, let session, self.live(session) else { return }
            answer(out)
        }
    }

    /// A click (`how`: "click", or "double"), a pointer over it ("hover"),
    /// or a right click ("menu", the page's own context menu only).
    private func click(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let (tab, page, snap, index, key) = try element(request, session, browser)
        let how = request["how"] as? String ?? "click"
        guard ["click", "double", "hover", "menu"].contains(how) else {
            throw AgentRefusal(code: "bad_step", message: "No click “\(how)”", hint: "click, double, hover or menu")
        }
        let label = (key == Self.lookKey ? session.lookLabels[page]?[index] : session.labels[page]?[index]) ?? ""
        press(tab, page, snap, index, key, request, session, label: label, answer)
    }

    /// The press itself: where it lands, asked of the page, then the gate
    /// (Gate: buying, paying, sending, posting, deleting or signing in, a
    /// form with a secret in it, a payment site, an unnamed button that
    /// looks like one of those) — yours to say yes to, each time, in the
    /// window — then the hand's click and the page settling. Once you have
    /// said yes, asked of the page again: it may have moved meanwhile, or
    /// be called something else by now — asked about by the name it has as
    /// it is pressed, and again if that changed (`agreed`).
    private func press(_ tab: Tab, _ page: String, _ snap: Int, _ index: Int, _ key: String, _ request: [String: Any],
                       _ session: AgentSession, label: String, approved: String = "", agreed: String = "", _ answer: @escaping ([String: Any]) -> Void) {
        let before = tab.address
        let how = request["how"] as? String ?? "click"
        let script = PageScripts.touch(key: key, snap: snap, index: index, how: how == "double" ? "click" : how, text: nil, replace: true,
                                       strict: request["strict"] as? Bool ?? true)
        self.page(tab, session, script) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let refusal): answer(refusal.said)
            case .success(let seen):
                guard self.live(session) else { return answer(AgentRefusal(code: "stopped", message: "Stopped in Moyur").said) }
                let clicks = how == "click" || how == "double"
                let info = seen["gate"] as? [String: Any] ?? [:], name = info["name"] as? String ?? label
                if clicks, let gate = AgentRules.gate(label: name, info: info, on: tab.pageAddress)
                    ?? (name == label ? nil : AgentRules.gate(label: label, info: info, on: tab.pageAddress)) {
                    let what = [AgentRules.steady(name), gate.why, info["href"] as? String ?? ""].joined(separator: "\n")
                    if what != agreed {
                        return self.gated(gate, label: name.isEmpty ? label : name, tab: tab, session, answer) { by in
                            self.press(tab, page, snap, index, key, request, session, label: label, approved: by, agreed: what, answer)
                        }
                    }
                }
                let since = Date()
                // The page's own context menu, and a pointer over, were the
                // script's to tell the page; a click is the hand's.
                if clicks {
                    guard let at = seen["at"] as? [Double], PageHands.click(tab.web, at: at, count: how == "double" ? 2 : 1) else {
                        answer(AgentRefusal(code: "not_clicked", message: "The page had nowhere to click").said)
                        return
                    }
                }
                self.settle(tab, session, timeout: request["timeout"] as? Double ?? 10, since: since) { out in
                    var out = out
                    out["page"] = page
                    out["navigated"] = tab.address != before
                    if !approved.isEmpty { out["approved"] = approved }
                    answer(out)
                }
            }
        }
    }

    /// The page's alert, confirm or prompt answered: OK, Cancel, or a
    /// prompt's text and OK. OK on one that would buy, send, post, delete
    /// or sign in is a press like any other, yours to say yes to; a
    /// prompt for a password or a code is yours to answer.
    private func dialog(_ tab: Tab, _ request: [String: Any], _ session: AgentSession, _ answer: @escaping ([String: Any]) -> Void) throws {
        guard let held = session.dialogs[tab.id] else {
            throw AgentRefusal(code: "no_dialog", message: "no dialog open", hint: "a step that brings one up says “dialog shown”")
        }
        let how = request["answer"] as? String ?? "accept"
        guard ["accept", "dismiss", "type"].contains(how) else {
            throw AgentRefusal(code: "bad_step", message: "No dialog answer “\(how)”", hint: "accept, dismiss, or type and the text")
        }
        var text: String?
        if how == "type" {
            guard held.kind == .prompt else {
                throw AgentRefusal(code: "not_prompt", message: "this dialog takes no text", hint: "dialog accept or dialog dismiss")
            }
            let typed = String((request["text"] as? String ?? "").prefix(1000))
            guard AgentRules.typeable(typed) else {
                throw AgentRefusal(code: "bad_text", message: "No control characters but tab and newline")
            }
            guard !AgentRules.asksSecret(held.message) else {
                throw AgentRefusal(code: "secret_field", message: "it asks for a secret", hint: "ask_person to answer it")
            }
            text = typed
        } else if how == "accept", held.kind == .prompt {
            text = held.preset
        }
        let since = Date()
        func finish() {
            guard session.dialogs[tab.id] === held else {
                return answer(AgentRefusal(code: "no_dialog", message: "the dialog went").said)
            }
            session.dialogs[tab.id] = nil
            held.answer(ok: how != "dismiss", text: text)
            settle(tab, session, timeout: request["timeout"] as? Double ?? 10, since: since) { out in
                var out = out
                out["answered"] = held.said
                answer(out)
            }
        }
        guard how != "dismiss", held.kind != .alert, let deed = AgentRules.deed(held.message) else { return finish() }
        let gate = AgentRules.Gate(why: "OK could \(deed)", payment: deed == "pay" || deed == "buy" || AgentRules.paymentSite(tab.pageAddress?.host()))
        gated(gate, label: held.message, tab: tab, session, answer) { _ in finish() }
    }

    /// An option of a list chosen by its words or value.
    private func select(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let (tab, page, snap, index, key) = try element(request, session, browser)
        let text = String((request["text"] as? String ?? "").prefix(200))
        let since = Date()
        self.page(tab, session, PageScripts.touch(key: key, snap: snap, index: index, how: "select", text: text, replace: true, strict: true)) { [weak self] result in
            switch result {
            case .failure(let refusal): answer(refusal.said)
            case .success(let out):
                self?.settle(tab, session, timeout: request["timeout"] as? Double ?? 10, since: since) { state in
                    var state = state
                    state["page"] = page
                    state["chose"] = out["chose"]
                    answer(state)
                }
            }
        }
    }

    /// A checkbox, radio button or switch put on (`on`) or off: clicked
    /// only if it isn't already, and checked afterwards.
    private func check(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let (tab, page, snap, index, key) = try element(request, session, browser)
        let on = request["on"] as? Bool ?? true
        let state = PageScripts.touch(key: key, snap: snap, index: index, how: "state", text: nil, replace: true, strict: true)
        self.page(tab, session, state) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let refusal): return answer(refusal.said)
            case .success(let was):
                if was["on"] as? Bool == on { return answer(["page": page, "already": true]) }
                if !on, was["radio"] as? Bool == true {
                    return answer(AgentRefusal(code: "radio", message: "a radio button can't be unchecked", hint: "check another of its group").said)
                }
                do {
                    try self.click(request.merging(["how": "click"]) { _, new in new }, session, browser) { out in
                        guard out["error"] == nil else { return answer(out) }
                        self.page(tab, session, state) { after in
                            if case .success(let now) = after, now["on"] as? Bool != on {
                                return answer(AgentRefusal(code: "unchanged", message: "clicked, but it is still \(on ? "off" : "on")",
                                                           hint: "click its label").said)
                            }
                            answer(out)
                        }
                    }
                } catch let refusal as AgentRefusal {
                    answer(refusal.said)
                } catch {
                    answer(AgentRefusal(code: "internal", message: error.localizedDescription).said)
                }
            }
        }
    }

    /// A file from a folder the person allowed, for the file chooser the
    /// element opens: given to that chooser only, once.
    private func upload(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let (tab, page, snap, index, key) = try element(request, session, browser)
        let file = try AgentRules.uploadable(request["path"] as? String ?? "")
        session.upload = (tab.id, [file])
        press(tab, page, snap, index, key, request.merging(["how": "click", "strict": false]) { _, new in new }, session, label: "") { [weak session] out in
            guard let session else { return }
            let taken = session.upload == nil
            session.upload = nil
            guard out["error"] == nil else { return answer(out) }
            guard taken else {
                return answer(AgentRefusal(code: "no_chooser", message: "no file chooser opened", hint: "click the page's own button for choosing a file").said)
            }
            var out = out
            out["uploaded"] = file.lastPathComponent
            answer(out)
        }
    }

    private func type(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let (tab, _, snap, index, key) = try element(request, session, browser)
        let text = String((request["text"] as? String ?? "").prefix(10000))
        guard AgentRules.typeable(text) else {
            throw AgentRefusal(code: "bad_text", message: "No control characters but tab and newline",
                               hint: "Use press for Enter, Tab or Escape.")
        }
        // Typed as keys, a tab goes on to the next field or button: what
        // followed it would be written, or pressed, there unasked.
        if request["keys"] as? Bool == true, let tab = text.firstIndex(of: "\t"), text.index(after: tab) != text.endIndex {
            throw AgentRefusal(code: "bad_text", message: "A tab typed as keys leaves the field", hint: "Type each field by itself.")
        }
        let replace = request["replace"] as? Bool ?? true
        func touch(_ how: String, _ text: String?, _ then: @escaping ([String: Any]) -> Void) {
            page(tab, session, PageScripts.touch(key: key, snap: snap, index: index, how: how, text: text, replace: replace, strict: true)) { result in
                switch result {
                case .failure(let refusal): answer(refusal.said)
                case .success(let out): then(out)
                }
            }
        }
        func finish(_ out: [String: Any], _ approved: String) {
            var out = out
            if !approved.isEmpty { out["approved"] = approved }
            guard request["submit"] as? Bool == true else { return answer(out) }
            let since = Date()
            touch("submit", "") { [weak self] _ in
                self?.settle(tab, session, timeout: request["timeout"] as? Double ?? 10, since: since) { state in
                    answer(out.merging(state) { mine, _ in mine })
                }
            }
        }
        // Sending its form (a submit, or a new line typed as keys into a
        // field of it, or into a box with a send button near it) goes
        // through the gate first.
        let sends = request["submit"] as? Bool == true || (request["keys"] as? Bool == true && text.contains(where: \.isNewline))
        guard sends else { return typing("") }
        touch("about", nil) { [weak self] about in
            guard let self else { return }
            let form = request["submit"] as? Bool == true || about["field"] as? Bool == true ? about["form"] as? [String: Any] : nil
            let composer = request["submit"] as? Bool != true && AgentRules.composes(about["composer"])
            guard let gate = AgentRules.gate(form: form, composer: composer, on: tab.pageAddress) else { return typing("") }
            let label = (form?["button"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (composer ? "Send" : "Submit the form")
            self.gated(gate, label: label, tab: tab, session, answer) { typing($0) }
        }
        func typing(_ approved: String) {
            if request["keys"] as? Bool == true { keyed(approved) } else { touch("set", text) { finish($0, approved) } }
        }
        func keyed(_ approved: String) {
            // Real key events, into the field once focused. A field in the
            // room off screen may take the focus; one in your window you
            // are looking at never takes it from you.
            touch("focus", text) { focused in
                let web = tab.web
                if web.window === PageRoom.shared.window { web.window?.makeFirstResponder(web) }
                guard self.live(session) else { return answer(AgentRefusal(code: "stopped", message: "Stopped in Moyur").said) }
                PageHands.type(text, into: web)
                // What the keys did reaches the page's scripts in turn; a
                // slow one is given a moment more before it's said to differ.
                DispatchQueue.main.async {
                    touch("verify", focused["want"] as? String) { out in
                        guard out["verified"] as? Bool == false else { return finish(out, approved) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            touch("verify", focused["want"] as? String) { finish($0, approved) }
                        }
                    }
                }
            }
        }
    }

    private func scroll(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        if request["element"] != nil {
            let (tab, _, snap, index, key) = try element(request, session, browser)
            page(tab, session, PageScripts.touch(key: key, snap: snap, index: index, how: "scroll", text: nil, replace: true, strict: true)) { result in
                switch result {
                case .failure(let refusal): answer(refusal.said)
                case .success(let out): answer(out)
                }
            }
            return
        }
        let tab = try self.tab(request, session, browser, .drive)
        let dy = request["dy"] as? Double ?? 0
        let dx = request["dx"] as? Double ?? 0
        guard request["to"] as? String == "more" else {
            page(tab, session, PageScripts.scroll(dx: dx, dy: dy, to: request["to"] as? String)) { result in
                switch result {
                case .failure(let refusal): answer(refusal.said)
                case .success(let out): answer(out)
                }
            }
            return
        }
        // To the end of a feed, and until more of it has come (the page
        // grew) and settled, or it's clear none is coming.
        let began = Date()
        let timeout = min(max(request["timeout"] as? Double ?? 10, 1), 30)
        page(tab, session, PageScripts.scroll(dx: 0, dy: 0, to: "bottom")) { [weak self] result in
            guard let self else { return }
            guard case .success(let first) = result else {
                if case .failure(let refusal) = result { answer(refusal.said) }
                return
            }
            let height = first["scrollHeight"] as? Double ?? 0
            @MainActor func poll() {
                self.page(tab, session, PageScripts.scroll(dx: 0, dy: 0, to: nil)) { now in
                    if case .success(let seen) = now, seen["scrollHeight"] as? Double ?? 0 > height {
                        return self.settle(tab, session, timeout: timeout, since: began) { state in
                            answer(state.merging(["more": true, "scrollHeight": seen["scrollHeight"] ?? 0]) { _, new in new })
                        }
                    }
                    if case .failure(let refusal) = now, refusal.code == "dialog_open" { return answer(refusal.said) }
                    guard Date().timeIntervalSince(began) < min(timeout, 8) else {
                        var out = self.describe(tab, session)
                        out["more"] = false
                        return answer(out)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { poll() }
                }
            }
            poll()
        }
    }

    private func waitFor(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let tab = try self.tab(request, session, browser, .read)
        let timeout = min(max(request["timeout"] as? Double ?? 10, 0), 30)
        var condition: AgentRules.Condition
        switch AgentRules.condition(request, own: session.own.contains(tab.id)) {
        case .failure(let refusal): throw refusal
        case .success(let made): condition = made
        }
        // An element of a look of its own tab: shown, or (gone) not.
        if request["element"] != nil {
            let (_, _, _, index, key) = try element(request, session, browser)
            condition.page["ref"] = [key, index]
        }
        if condition.none {
            settle(tab, session, timeout: timeout) { out in
                if out["timeout"] as? Bool == true {
                    answer(AgentRefusal(code: "timeout", message: "Still loading after \(Int(timeout)) s").said)
                } else {
                    answer(out)
                }
            }
            return
        }
        let began = Date()
        func look() {
            guard live(session) else { return }
            // On your tab nothing is asked of the page: its address and title
            // are Moyur's to know.
            let asked: (@escaping (Result<[String: Any], AgentRefusal>) -> Void) -> Void = condition.page.isEmpty
                ? { done in done(.success(["met": true, "url": tab.address?.absoluteString ?? "", "title": tab.title])) }
                : { done in self.page(tab, session, PageScripts.check(condition.page), done) }
            asked { result in
                if case .success(let out) = result,
                   condition.met(page: out["met"] as? Bool == true, url: out["url"] as? String ?? "", title: out["title"] as? String ?? "") {
                    answer(["met": true, "page": session.handle(for: tab), "url": AgentRules.url(out["url"] as? String ?? ""),
                            "title": out["title"] ?? "", "waitedMs": Int(Date().timeIntervalSince(began) * 1000)])
                    return
                }
                if case .failure(let refusal) = result, ["bad_condition", "stopped"].contains(refusal.code) {
                    answer(refusal.said)
                    return
                }
                guard Date().timeIntervalSince(began) < timeout else {
                    // What the page says instead, if it says anything.
                    let said = (try? result.get())?["shows"] as? String ?? ""
                    answer(AgentRefusal(code: "timeout", message: "\(Int(timeout))s timeout",
                                        hint: said.isEmpty ? "nothing was repeated" : "page shows: “\(AgentRules.scrubbed(said))”").said)
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { look() }
            }
        }
        look()
    }

    /// A picture of its own tab only, with every secret field and card
    /// form blacked out before it leaves.
    private func shot(_ request: [String: Any], _ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) throws {
        let tab = try self.tab(request, session, browser, .drive)
        // A picture with its pictures: held back till now (AgentLoading).
        guard !AgentLoading.holdsImages(tab.web) else {
            AgentLoading.showImages(tab.web) { [weak self, weak session] in
                guard let self, let session, self.live(session) else { return }
                do { try self.shot(request, session, browser, answer) } catch let refusal as AgentRefusal { answer(refusal.said) } catch {
                    answer(AgentRefusal(code: "no_picture", message: "\(error)").said)
                }
            }
            return
        }
        let width = (request["width"] as? Double).map { min(max($0, 200), 2560) }
        let key = Self.key + "Hidden"
        // Put back whatever happens, alive or not: the page is yours too.
        func putBack() {
            tab.web.evaluateJavaScript(PageScripts.shown(key: key), in: nil, in: Web.world) { _ in }
        }
        // Hidden in the page for the time of the picture, so a scroll
        // between measuring and taking it can't uncover anything; the
        // boxes are painted over as well.
        page(tab, session, PageScripts.hidden(key: key)) { result in
            guard case .success(let found) = result else {
                putBack()
                if case .failure(let refusal) = result { answer(refusal.said) }
                return
            }
            guard self.live(session) else {
                putBack()
                return answer(AgentRefusal(code: "stopped", message: "Stopped in Moyur").said)
            }
            PageHands.snapshot(tab.web, width: width) { taken in
                putBack()
                switch taken {
                case .failure(let error):
                    answer(AgentRefusal(code: "no_picture", message: error.localizedDescription).said)
                case .success(let rep):
                    let across = found["width"] as? Double ?? Double(rep.pixelsWide)
                    let scale = across > 0 ? Double(rep.pixelsWide) / across : 1
                    let boxes = (found["boxes"] as? [[Double]] ?? []).filter { $0.count == 4 }
                    guard let png = Self.blackedOut(rep, boxes: boxes, scale: scale) else {
                        answer(AgentRefusal(code: "no_picture", message: "No picture").said)
                        return
                    }
                    answer(["png": png.base64EncodedString(), "width": rep.pixelsWide, "height": rep.pixelsHigh,
                            "blackedOut": boxes.count, "page": session.handle(for: tab)])
                }
            }
        }
    }

    /// The picture as a PNG, with each box (top-left CSS pixels) painted
    /// over.
    static func blackedOut(_ rep: NSBitmapImageRep, boxes: [[Double]], scale: Double) -> Data? {
        guard !boxes.isEmpty else { return rep.representation(using: .png, properties: [:]) }
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.black.setFill()
        let height = Double(rep.pixelsHigh)
        // The context draws in points of the image's size; the boxes are in
        // pixels of the page.
        let points = rep.size.width > 0 ? rep.size.width / CGFloat(rep.pixelsWide) : 1
        for box in boxes {
            let x = box[0] * scale, y = box[1] * scale, w = box[2] * scale, h = box[3] * scale
            NSRect(x: x * points, y: (height - y - h) * points, width: w * points, height: h * points).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
