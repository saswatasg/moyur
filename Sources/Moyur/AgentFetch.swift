import WebKit

// An agent's fast path to a page's words (spec: speed, `fetch`): the page
// asked for over HTTP, as a crawler would, with the agent profile's
// cookies, and read by the same Markdown reading `read` does — in a
// reader that runs none of the page's scripts and loads nothing else it
// names. A page that needs its scripts to say anything (an empty main, a
// <noscript> asking for JavaScript, an app's empty shell) is opened in a
// tab instead, by the bridge, and its site remembered for next time.
//
// It acts like a crawler, so it asks robots.txt first, as `open`, which
// acts like a person, doesn't. It goes through Moyur's proxy or VPN as
// everything Moyur fetches does. It never sends the person's own cookies:
// a session on the person's profile has its pages opened in tabs.

@MainActor
final class AgentFetch {
    static let shared = AgentFetch()

    /// The most of a page read: past this it is cut.
    nonisolated static let most = 4 << 20
    static let memoryKey = "agentNeedsJS"
    /// How long a site's "needs JavaScript" is remembered.
    static let remembered: TimeInterval = 30 * 86_400

    // MARK: - which way, by site

    /// Whether pages on `host` were found to need JavaScript: true, false,
    /// or nil when not known (or long ago).
    func needsJS(_ host: String, now: Date = Date()) -> Bool? {
        guard let mark = (Store.settings.dictionary(forKey: Self.memoryKey) as? [String: Double])?[host.lowercased()] else { return nil }
        guard now.timeIntervalSince1970 - abs(mark) < Self.remembered else { return nil }
        return mark > 0
    }

    func remember(_ host: String, needsJS: Bool, now: Date = Date()) {
        var all = Store.settings.dictionary(forKey: Self.memoryKey) as? [String: Double] ?? [:]
        all[host.lowercased()] = now.timeIntervalSince1970 * (needsJS ? 1 : -1)
        // The 500 most recent sites.
        if all.count > 500 {
            for (old, _) in all.sorted(by: { abs($0.value) < abs($1.value) }).prefix(all.count - 500) { all.removeValue(forKey: old) }
        }
        Store.settings.set(all, forKey: Self.memoryKey)
    }

    // MARK: - robots.txt

    private var robots: [String: (rules: Robots?, at: Date)] = [:]

    /// Whether robots.txt lets a crawler fetch `url`. Kept half an hour a
    /// site. Missing (4xx) lets everything; unreadable (5xx, no answer)
    /// lets nothing, as RFC 9309 says.
    func allows(_ url: URL) async -> Bool {
        guard let origin = Self.origin(url) else { return false }
        let rules: Robots?
        if let kept = robots[origin], Date().timeIntervalSince(kept.at) < 1800 {
            rules = kept.rules
        } else {
            rules = await Self.robots(at: origin, agent: Lanes.userAgent)
            robots[origin] = (rules, Date())
        }
        guard let rules else { return false }
        return rules.allows(Self.pathAndQuery(url))
    }

    nonisolated static func origin(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host()?.lowercased() else { return nil }
        return "\(scheme)://\(host)" + (url.port.map { ":\($0)" } ?? "")
    }

    nonisolated static func pathAndQuery(_ url: URL) -> String {
        let path = url.path(percentEncoded: true)
        return (path.isEmpty ? "/" : path) + (url.query(percentEncoded: true).map { "?" + $0 } ?? "")
    }

    /// The rules for Moyur at an origin, or nil when they couldn't be read.
    nonisolated static func robots(at origin: String, agent: String) async -> Robots? {
        guard let url = URL(string: origin + "/robots.txt") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return nil }
        switch http.statusCode {
        case 200..<300: return Robots(String(decoding: data.prefix(500 << 10), as: UTF8.self))
        case 400..<500: return Robots("")
        default: return nil
        }
    }

    // MARK: - the session

    /// One for every agent, through the proxy or VPN, keeping no cookies of
    /// its own, with an HTTP cache of its own in the Agent folder.
    nonisolated static var session: URLSession {
        ProxyNetwork.kept("agentFetch") {
            let configuration = URLSessionConfiguration.ephemeral
            ProxyNetwork.stamp(configuration)
            configuration.httpCookieAcceptPolicy = .never
            configuration.httpShouldSetCookies = false
            configuration.httpCookieStorage = nil
            configuration.timeoutIntervalForRequest = 10
            configuration.timeoutIntervalForResource = 20
            configuration.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 64 << 20,
                                              directory: Store.file("Agent").appendingPathComponent("FetchCache", isDirectory: true))
            configuration.requestCachePolicy = .useProtocolCachePolicy
            return URLSession(configuration: configuration)
        }
    }

    /// The profile's cookies that go with a request to `url`.
    nonisolated static func cookies(_ all: [HTTPCookie], for url: URL, now: Date = Date()) -> [HTTPCookie] {
        guard let host = url.host()?.lowercased() else { return [] }
        let path = url.path(percentEncoded: true).isEmpty ? "/" : url.path(percentEncoded: true)
        let secure = url.scheme?.lowercased() == "https"
        return all.filter { cookie in
            if let expires = cookie.expiresDate, expires < now { return false }
            if cookie.isSecure, !secure { return false }
            let domain = cookie.domain.lowercased()
            let fits = domain.hasPrefix(".")
                ? host == domain.dropFirst() || host.hasSuffix(domain)
                : host == domain
            guard fits else { return false }
            let within = cookie.path.isEmpty ? "/" : cookie.path
            return path == within || path.hasPrefix(within.hasSuffix("/") ? within : within + "/")
        }
    }

    // MARK: - fetching

    struct Got {
        let url: URL
        let status: Int
        let type: String
        let encoding: String?
        let data: Data
        let cut: Bool
    }

    /// The page at `url`, its redirects followed here (5 at most), each
    /// address asked of robots.txt and given its own cookies.
    func get(_ url: URL, cookies all: [HTTPCookie]) async throws -> Got {
        var address = url
        for _ in 0...5 {
            guard await allows(address) else {
                throw AgentRefusal(code: "robots", message: "\(address.host() ?? "The site")'s robots.txt asks crawlers not to fetch \(Self.pathAndQuery(address).prefix(80))",
                                   hint: "open reads it in a tab, as a person would.")
            }
            let got = try await Self.download(address, cookies: Self.cookies(all, for: address), agent: Lanes.userAgent)
            if let next = got.next {
                guard let fine = AgentRules.address(next.absoluteString) else {
                    throw AgentRefusal(code: "refused_address", message: "It sends you on to an address that isn't http(s)",
                                       hint: "open follows it in a tab, where Moyur decides.")
                }
                address = fine
                continue
            }
            guard let page = got.page else { throw AgentRefusal(code: "fetch_failed", message: "No answer from \(address.host() ?? "the site")") }
            return page
        }
        throw AgentRefusal(code: "redirects", message: "More than 5 redirects", hint: "open follows them in a tab.")
    }

    /// One request: a redirect's next address, or the page.
    nonisolated static func download(_ url: URL, cookies: [HTTPCookie], agent: String) async throws -> (next: URL?, page: Got?) {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let languages = Locale.preferredLanguages.prefix(3).enumerated()
            .map { $0.offset == 0 ? $0.element : "\($0.element);q=\(String(format: "%.1f", 1 - Double($0.offset) * 0.2))" }
        if !languages.isEmpty { request.setValue(languages.joined(separator: ","), forHTTPHeaderField: "Accept-Language") }
        for (field, value) in HTTPCookie.requestHeaderFields(with: cookies) { request.setValue(value, forHTTPHeaderField: field) }
        let (bytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (bytes, response) = try await session.bytes(for: request, delegate: NoRedirects.shared)
        } catch {
            throw AgentRefusal(code: "fetch_failed", message: "\(url.host() ?? "The site") didn't answer: \(error.localizedDescription)",
                               hint: "open tries it in a tab.")
        }
        guard let http = response as? HTTPURLResponse else { return (nil, nil) }
        if (300..<400).contains(http.statusCode), http.statusCode != 304,
           let location = http.value(forHTTPHeaderField: "Location"), let next = URL(string: location, relativeTo: url)?.absoluteURL {
            bytes.task.cancel()
            return (next, nil)
        }
        var data = Data(), chunk: [UInt8] = []
        chunk.reserveCapacity(1 << 16)
        var cut = false
        for try await byte in bytes {
            chunk.append(byte)
            if chunk.count == 1 << 16 {
                data.append(contentsOf: chunk)
                chunk.removeAll(keepingCapacity: true)
                if data.count >= most { cut = true; bytes.task.cancel(); break }
            }
        }
        data.append(contentsOf: chunk)
        return (nil, Got(url: http.url ?? url, status: http.statusCode, type: (http.mimeType ?? "").lowercased(),
                         encoding: http.textEncodingName, data: data, cut: cut))
    }

    /// What `fetch` answers: the page's words as `read` gives them (title,
    /// url, blocks) with the status; or `render` and why, when it's for a
    /// tab to open.
    func fetch(_ url: URL, cookies store: WKWebsiteDataStore?, mode: String, links: String) async throws -> [String: Any] {
        let host = url.host()?.lowercased() ?? ""
        let shown = AgentRules.url(url.absoluteString)
        if needsJS(host) == true { return ["render": "page needs JavaScript", "url": shown, "known": true] }
        let all = await store?.httpCookieStore.allCookies() ?? []
        let started = Date()
        let got = try await get(url, cookies: all)
        var out: [String: Any]
        if ["text/html", "application/xhtml+xml"].contains(got.type) || got.type.isEmpty {
            let read = try await AgentReader.shared.read(got.data, encoding: got.encoding, url: got.url, mode: mode, links: links)
            if let why = read.needs {
                if got.status < 400 { remember(got.url.host() ?? host, needsJS: true) }
                return ["render": why, "url": AgentRules.url(got.url.absoluteString)]
            }
            if got.status < 400 { remember(got.url.host() ?? host, needsJS: false) }
            out = read.page
        } else if got.type.hasPrefix("text/") || got.type.hasSuffix("json") || got.type.hasSuffix("+xml") || got.type == "application/xml" {
            let text = String(decoding: got.data.prefix(400 << 10), as: UTF8.self)
            let fenced = got.type.hasSuffix("json") ? "```json\n\(text)\n```" : got.type.hasPrefix("text/plain") || got.type == "text/markdown" ? text : "```\n\(text)\n```"
            out = ["title": got.url.lastPathComponent, "blocks": [[0, fenced]]]
        } else {
            throw AgentRefusal(code: "not_a_page", message: "That address is \(got.type.isEmpty ? "not a page" : got.type), not a page",
                               hint: "open shows it in a tab.")
        }
        out["url"] = AgentRules.url(got.url.absoluteString)
        out["status"] = got.status
        out["ms"] = Int(Date().timeIntervalSince(started) * 1000)
        if got.cut { out["cut"] = true }
        return out
    }
}

/// Redirects come back to `get`, which asks robots.txt and picks the
/// cookies for each address.
final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = NoRedirects()
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

/// robots.txt, for Moyur: the group that names Moyur, or else the one for
/// every crawler; the longest rule that matches wins, Allow on a tie.
struct Robots: Equatable {
    struct Rule: Equatable {
        let allow: Bool
        let path: String
    }
    let rules: [Rule]

    init(_ text: String, agent: String = "moyur") {
        var groups: [(agents: [String], rules: [Rule])] = []
        var agents: [String] = [], rules: [Rule] = [], inRules = false
        func close() {
            if !agents.isEmpty { groups.append((agents, rules)) }
            agents = []; rules = []; inRules = false
        }
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            guard let colon = line.firstIndex(of: ":") else { continue }
            let field = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch field {
            case "user-agent":
                if inRules { close() }
                agents.append(value.lowercased())
            case "allow", "disallow":
                guard !agents.isEmpty else { continue }
                inRules = true
                // An empty Disallow lets everything: no rule.
                if !value.isEmpty { rules.append(Rule(allow: field == "allow", path: value)) }
            default:
                continue
            }
        }
        close()
        let named = groups.filter { $0.agents.contains { !$0.isEmpty && $0 != "*" && agent.hasPrefix($0) || $0 == agent } }
        let chosen = named.isEmpty ? groups.filter { $0.agents.contains("*") } : named
        self.rules = chosen.flatMap(\.rules)
    }

    func allows(_ path: String) -> Bool {
        var best: (length: Int, allow: Bool)?
        for rule in rules where Self.matches(rule.path, path) {
            let length = rule.path.count
            if best == nil || length > best!.length || (length == best!.length && rule.allow) { best = (length, rule.allow) }
        }
        return best?.allow ?? true
    }

    /// A rule's path against a request's: from the start, * for anything,
    /// a closing $ for the end.
    static func matches(_ pattern: String, _ path: String) -> Bool {
        var body = pattern, anchored = false
        if body.hasSuffix("$") { body.removeLast(); anchored = true }
        let pieces = body.components(separatedBy: "*").map(NSRegularExpression.escapedPattern(for:))
        let regex = "^" + pieces.joined(separator: ".*") + (anchored ? "$" : "")
        return path.range(of: regex, options: .regularExpression) != nil
    }
}

/// Fetched HTML, read as `read` reads a tab: in a web view of its own that
/// runs none of the page's scripts, loads nothing the page names (but its
/// inline styles), goes nowhere, and keeps nothing.
@MainActor
final class AgentReader: NSObject, WKNavigationDelegate {
    static let shared = AgentReader()

    private static let store: WKWebsiteDataStore = {
        let store = WKWebsiteDataStore.nonPersistent()
        BrowserProxy.shared.attach(store)
        return store
    }()
    private static var rules: WKContentRuleList?
    private var idle: [WKWebView] = []
    /// The one load each view may make, and who waits for it.
    private var expecting: [ObjectIdentifier: URL] = [:]
    private var waiting: [ObjectIdentifier: CheckedContinuation<Void, Never>] = [:]
    /// Each load's number, so an earlier load's 5 s can't end a later one.
    private var loads: [ObjectIdentifier: Int] = [:]

    /// Everything a page names, blocked; its frames are turned away below.
    private static func ruleList() async -> WKContentRuleList? {
        if let rules { return rules }
        let encoded = #"[{"trigger":{"url-filter":".*","resource-type":["image","style-sheet","script","font","raw","svg-document","media","popup","ping","fetch","websocket","other"]},"action":{"type":"block"}}]"#
        guard let store = WKContentRuleListStore.default() else { return nil }
        let list = await withCheckedContinuation { (done: CheckedContinuation<WKContentRuleList?, Never>) in
            store.compileContentRuleList(forIdentifier: "moyur.agent.reader.\(AgentLoading.stable(encoded))", encodedContentRuleList: encoded) { list, _ in
                done.resume(returning: list)
            }
        }
        rules = list
        return list
    }

    private func view() async -> WKWebView {
        if let web = idle.popLast() { return web }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = Self.store
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.preferences.inactiveSchedulingPolicy = .none
        if let list = await Self.ruleList() { config.userContentController.add(list) }
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800), configuration: config)
        web.navigationDelegate = self
        web.customUserAgent = Lanes.userAgent
        PageRoom.shared.made().contentView?.addSubview(web)
        return web
    }

    private func done(with web: WKWebView) {
        let id = ObjectIdentifier(web)
        expecting.removeValue(forKey: id)
        if idle.count < 2 {
            idle.append(web)
        } else {
            web.removeFromSuperview()
        }
    }

    struct Read {
        /// Why it needs its scripts, if it does.
        let needs: String?
        let page: [String: Any]
    }

    func read(_ data: Data, encoding: String?, url: URL, mode: String, links: String) async throws -> Read {
        let web = await view()
        defer { done(with: web) }
        let id = ObjectIdentifier(web)
        expecting[id] = url
        let load = (loads[id] ?? 0) + 1
        loads[id] = load
        await withCheckedContinuation { (loaded: CheckedContinuation<Void, Never>) in
            waiting[id] = loaded
            web.load(data, mimeType: "text/html", characterEncodingName: encoding ?? "utf-8", baseURL: url)
            // Whatever has been parsed in 5 s is read.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, self.loads[id] == load else { return }
                self.finished(id)
            }
        }
        // Counted in the HTML: with scripts off, WebKit leaves them out
        // of the page altogether.
        let verdict = try await run(Self.needsScript + "(\(Self.scripts(in: data)))", in: web)
        if verdict["needs"] as? Bool == true { return Read(needs: "page needs JavaScript", page: [:]) }
        var page = try await run(AgentPage.markdown(key: "moyurReader", mode: mode, links: links), in: web)
        if links == "inline" { AgentControl.fixLinks(&page) }
        return Read(needs: nil, page: page)
    }

    private func finished(_ id: ObjectIdentifier) {
        waiting.removeValue(forKey: id)?.resume()
    }

    private func run(_ script: String, in web: WKWebView) async throws -> [String: Any] {
        let text: String? = await withCheckedContinuation { done in
            web.evaluateJavaScript(script, in: nil, in: Web.world) { result in
                done.resume(returning: (try? result.get()) as? String)
            }
        }
        guard let text, let out = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else {
            throw AgentRefusal(code: "page", message: "The page couldn't be read", hint: "open reads it in a tab.")
        }
        if let code = out["error"] as? String {
            throw AgentRefusal(code: code, message: out["message"] as? String ?? "", hint: "open reads it in a tab.")
        }
        return out
    }

    // MARK: - its only load

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let id = ObjectIdentifier(webView)
        // The page itself, once; no frame, refresh or link after it.
        if action.targetFrame?.isMainFrame == true, let wanted = expecting[id], action.request.url == wanted {
            expecting.removeValue(forKey: id)
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished(ObjectIdentifier(webView)) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finished(ObjectIdentifier(webView)) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finished(ObjectIdentifier(webView))
    }

    /// Whether a page, as its HTML has it, needs its scripts to be read: it
    /// has scripts, and little text without them, or a <noscript> asking
    /// for JavaScript, an empty main, or an app's empty root.
    static let needsScript = """
        ((scripts) => {
          const clean = (node) => {
            if (!node) return '';
            const copy = node.cloneNode(true);
            copy.querySelectorAll('script,style,template,noscript,svg').forEach(n => n.remove());
            return (copy.textContent || '').replace(/\\s+/g, ' ').trim();
          };
          const text = clean(document.body);
          const asks = Array.from(document.querySelectorAll('noscript')).map(n => n.textContent || '').join(' ') + ' ' + text.slice(0, 1500);
          const warns = /(enable|turn on|activate|allow)\\s+javascript|javascript\\s+(is\\s+)?(required|disabled|needed|not enabled|must be enabled|needs to be enabled|is off)|requires?\\s+javascript|without\\s+javascript/i.test(asks);
          const mains = Array.from(document.querySelectorAll('main,[role=main]'));
          const emptyMain = mains.length > 0 && mains.every(m => clean(m).length < 40);
          const shell = Array.from(document.querySelectorAll('#root,#app,#__next,#__nuxt,#svelte,#ember-app,app-root,[data-reactroot]'))
            .some(r => clean(r).length < 40);
          let why = '';
          if (scripts > 0) {
            if (text.length < 200) why = 'little text';
            else if (warns && text.length < 1000) why = 'asks for JavaScript';
            else if (emptyMain && text.length < 2000) why = 'empty main';
            else if (shell && text.length < 1000) why = 'app shell';
          }
          return JSON.stringify({ needs: !!why, why, length: text.length, scripts });
        })
        """

    /// The scripts a page's HTML runs: <script> tags but data and templates.
    nonisolated static func scripts(in data: Data) -> Int {
        let html = String(decoding: data.prefix(2 << 20), as: UTF8.self)
        guard let tag = try? NSRegularExpression(pattern: #"<script\b([^>]*)>"#, options: .caseInsensitive) else { return 0 }
        return tag.matches(in: html, range: NSRange(html.startIndex..., in: html)).filter { match in
            guard let range = Range(match.range(at: 1), in: html) else { return true }
            let attributes = html[range].lowercased()
            guard let type = attributes.range(of: #"type\s*=\s*["']?([^"'\s>]+)"#, options: .regularExpression) else { return true }
            let said = attributes[type]
            return !(said.contains("json") || said.contains("template") || said.contains("text/x-"))
        }.count
    }
}

