import Foundation
import Network
import OSLog
import Security

// Moyur's local HTTP door for agents: MCP over Streamable HTTP at
// http://127.0.0.1:9333/mcp, and a plain JSON API, POST /v1/<tool> with a
// tool's arguments. Off unless turned on in Settings › AI and agents, and only while
// "Let agents use Moyur" is on.
//
// It holds no tool code. Each session is the bridge an agent's own config
// runs (Contents/MacOS/moyur-agent), started here with --via http, and this
// only forwards: a request's JSON-RPC message in, its answer out. So the
// tools, their names, arguments and answers are the same over stdio and
// HTTP, and every session still asks the person in Moyur's window first,
// works in tabs of its own, and meets every gate.
//
// Who may: loopback only, never another interface. Every request needs the
// install's token (Authorization: Bearer …), kept 0600 in the Agent folder
// and shown in Settings › AI and agents, where it can be made afresh. A request
// whose Host isn't loopback (a DNS rebinding) or that carries a web page's
// Origin is refused, and no CORS is ever answered: no website reaches it.

final class AgentHTTP: ObservableObject, @unchecked Sendable {
    static let shared = AgentHTTP()
    static let log = Logger(subsystem: "com.pavo.browser", category: "Agent")

    static let defaultPort: UInt16 = 9333
    /// Turned on in Settings › AI and agents (off unless).
    static var on: Bool { Store.settings.bool(forKey: "agentHTTP") }
    static var port: UInt16 {
        let asked = Store.settings.integer(forKey: "agentHTTPPort")
        return (1024...65535).contains(asked) ? UInt16(asked) : defaultPort
    }
    static var address: String { "http://127.0.0.1:\(port)/mcp" }
    static var tokenFile: URL { Store.file("Agent").appendingPathComponent("http-token") }
    /// Sessions at once, and how long one asked nothing is kept for a
    /// client that comes back (its tabs and refs with it).
    static let mostSessions = 4
    static let forgetAfter: TimeInterval = 600
    static let mostBody = 1 << 20

    /// Listening, and what went wrong if it couldn't: for Settings.
    @Published private(set) var listening = false
    @Published private(set) var trouble: String?

    private let q = DispatchQueue(label: "moyur.agent-http")
    private var listener: NWListener?
    private var sessions: [String: Session] = [:]
    /// The JSON API's session when a script names none.
    private var scriptSession: String?
    private var token = ""
    private var boundPort: UInt16 = 0
    private var sweep: DispatchSourceTimer?
    private var quitting: NSObjectProtocol?

    // MARK: on and off

    /// From AgentControl.start(), when the setting is on.
    func start() {
        let port = Self.port
        guard let token = Self.token() else {
            Self.log.error("http: no token could be made; not listening")
            return
        }
        q.async { [self] in
            guard listener == nil else { return }
            self.token = token
            let parameters = NWParameters.tcp
            parameters.requiredInterfaceType = .loopback
            parameters.allowLocalEndpointReuse = true
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
            let made: NWListener
            do { made = try NWListener(using: parameters) } catch {
                say(false, "Couldn't listen on 127.0.0.1:\(port): \(error.localizedDescription)")
                return
            }
            made.stateUpdateHandler = { [weak self, weak made] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.boundPort = port
                    self.say(true, nil)
                    Self.log.notice("http: listening on 127.0.0.1:\(port, privacy: .public)")
                case .failed(let error):
                    made?.cancel()
                    self.q.async { if self.listener === made { self.listener = nil } }
                    let busy = "\(error)".contains("48") || "\(error)".lowercased().contains("in use")
                    self.say(false, busy ? "Port \(port) is in use by another program" : "Stopped: \(error.localizedDescription)")
                default: break
                }
            }
            made.newConnectionHandler = { [weak self] connection in self?.take(connection) }
            listener = made
            made.start(queue: q)
            let timer = DispatchSource.makeTimerSource(queue: q)
            timer.schedule(deadline: .now() + 60, repeating: 60)
            timer.setEventHandler { [weak self] in self?.forgetIdle() }
            timer.resume()
            sweep = timer
        }
        if quitting == nil {
            quitting = NotificationCenter.default.addObserver(forName: NSNotification.Name("NSApplicationWillTerminateNotification"),
                                                              object: nil, queue: nil) { [weak self] _ in self?.stop(wait: true) }
        }
    }

    /// From AgentControl.stop(), the setting turned off, or Moyur quitting:
    /// every session's bridge ends, and with it its connection.
    func stop(wait: Bool = false) {
        let work = { [self] in
            listener?.cancel()
            listener = nil
            sweep?.cancel()
            sweep = nil
            sessions.values.forEach { $0.end() }
            sessions = [:]
            scriptSession = nil
            say(false, nil)
        }
        if wait { q.sync(execute: work) } else { q.async(execute: work) }
    }

    /// Settings › AI and agents' switch.
    @MainActor func set(on: Bool) {
        Store.settings.set(on, forKey: "agentHTTP")
        if on, AgentControl.shared.running { start() } else if !on { stop() }
    }

    /// A new token: every client has to be given it again.
    @MainActor func newToken() {
        guard let fresh = Self.token(fresh: true) else { return }
        q.async { [self] in
            token = fresh
            // Sessions begun with the old one go with it.
            sessions.values.forEach { $0.end() }
            sessions = [:]
            scriptSession = nil
        }
    }

    private func say(_ listening: Bool, _ trouble: String?) {
        DispatchQueue.main.async {
            self.listening = listening
            self.trouble = trouble
        }
    }

    /// The install's token, made the first time: 32 random bytes, in a file
    /// only this user reads, in the Agent folder only this user opens.
    static func token(fresh: Bool = false) -> String? {
        let url = tokenFile
        if !fresh, let data = try? Data(contentsOf: url),
           let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), text.count >= 40 {
            return text
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        let text = "moyur_" + Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let dir = url.deletingLastPathComponent().path
        if mkdir(dir, 0o700) != 0, errno != EEXIST { return nil }
        var room = stat()
        guard lstat(dir, &room) == 0, room.st_mode & S_IFMT == S_IFDIR, room.st_uid == getuid() else { return nil }
        let temporary = url.path + ".new"
        unlink(temporary)
        let fd = Darwin.open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return nil }
        let data = Data((text + "\n").utf8)
        let wrote = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        Darwin.close(fd)
        guard wrote == data.count, rename(temporary, url.path) == 0 else { unlink(temporary); return nil }
        return text
    }

    // MARK: a request

    private struct Request {
        var method = ""
        var path = ""
        var headers: [String: String] = [:]
        var body = Data()
        func header(_ name: String) -> String? { headers[name.lowercased()] }
    }

    private func take(_ connection: NWConnection) {
        connection.start(queue: q)
        var answered = false
        // A request that never finishes doesn't keep its connection.
        q.asyncAfter(deadline: .now() + 30) { if !answered { connection.cancel() } }
        func more(_ received: Data) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, error in
                guard let self else { return }
                var buffer = received
                if let data { buffer.append(data) }
                switch Self.parse(buffer) {
                case .some(.success(let request)):
                    answered = true
                    self.handle(request, connection)
                case .some(.failure(let status)):
                    answered = true
                    self.respond(connection, status.rawValue, json: ["error": status.text])
                case .none:
                    if done || error != nil { connection.cancel() } else { more(buffer) }
                }
            }
        }
        more(Data())
    }

    private enum Bad: Int, Error {
        case badRequest = 400, tooLarge = 413, headersTooLarge = 431
        var text: String {
            switch self {
            case .badRequest: return "Not an HTTP request Moyur understands"
            case .tooLarge: return "Too large"
            case .headersTooLarge: return "Headers too large"
            }
        }
    }

    /// A whole request from what has come so far; nil until it has all come.
    private static func parse(_ data: Data) -> Result<Request, Bad>? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > 32 * 1024 ? .failure(.headersTooLarge) : nil
        }
        let head = String(decoding: data[data.startIndex..<end.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ")
        guard first.count >= 2 else { return .failure(.badRequest) }
        var request = Request(method: String(first[0]).uppercased(), path: String(first[1]))
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            request.headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] =
                line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if request.header("transfer-encoding") != nil { return .failure(.badRequest) }
        let length = Int(request.header("content-length") ?? "0") ?? -1
        guard length >= 0 else { return .failure(.badRequest) }
        guard length <= mostBody else { return .failure(.tooLarge) }
        let body = data[end.upperBound...]
        guard body.count >= length else { return nil }
        request.body = Data(body.prefix(length))
        return .success(request)
    }

    /// Loopback, by name or number, on this port.
    private func loopbackHost(_ host: String) -> Bool {
        ["127.0.0.1", "localhost", "[::1]"].contains { host == "\($0):\(boundPort)" }
    }

    private func loopbackOrigin(_ origin: String) -> Bool {
        guard let url = URL(string: origin), let host = url.host?.lowercased(), url.scheme == "http" || url.scheme == "https" else { return false }
        return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        var differ = UInt8(x.count == y.count ? 0 : 1)
        for i in 0..<min(x.count, y.count) { differ |= x[i] ^ y[i] }
        return differ == 0 && !b.isEmpty
    }

    private func handle(_ request: Request, _ connection: NWConnection) {
        // Asked for by name: never a name some other site resolves here.
        guard let host = request.header("host"), loopbackHost(host.lowercased()) else {
            respond(connection, 421, json: ["error": "Moyur answers only to 127.0.0.1"])
            return
        }
        // A web page's fetch says where it comes from; no page may.
        if let origin = request.header("origin"), !loopbackOrigin(origin) {
            respond(connection, 403, json: ["error": "Web pages can't use Moyur's agent door"])
            return
        }
        // No CORS, ever: a page's preflight is turned away.
        if request.method == "OPTIONS" {
            respond(connection, 403, json: ["error": "No cross-origin use"])
            return
        }
        let auth = request.header("authorization") ?? ""
        guard auth.lowercased().hasPrefix("bearer "), Self.same(String(auth.dropFirst(7)).trimmingCharacters(in: .whitespaces), token) else {
            respond(connection, 401, ["WWW-Authenticate": "Bearer"],
                    json: ["error": "Needs Moyur's token: Authorization: Bearer <token>, from Settings › AI and agents"])
            return
        }
        let path = request.path.split(separator: "?").first.map(String.init) ?? request.path
        switch (request.method, path) {
        case ("POST", "/mcp"): mcp(request, connection)
        case ("DELETE", "/mcp"):
            guard let id = request.header("mcp-session-id"), let session = sessions.removeValue(forKey: id) else {
                respond(connection, 404, json: ["error": "No such session"])
                return
            }
            session.end()
            respond(connection, 204)
        case ("GET", "/mcp"): respond(connection, 405, ["Allow": "POST, DELETE"], json: ["error": "No stream here: POST each message"])
        case ("GET", "/v1/tools"): script(nil, request, connection)
        case ("POST", _) where path.hasPrefix("/v1/"): script(String(path.dropFirst(4)), request, connection)
        default: respond(connection, 404, json: ["error": "Nothing at \(path)"])
        }
    }

    // MARK: MCP over Streamable HTTP

    private func mcp(_ request: Request, _ connection: NWConnection) {
        guard let body = try? JSONSerialization.jsonObject(with: request.body) else {
            respond(connection, 400, json: ["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "parse error"]])
            return
        }
        let batch = body is [Any]
        let messages = (body as? [[String: Any]]) ?? (body as? [String: Any]).map { [$0] } ?? []
        guard !messages.isEmpty else {
            respond(connection, 400, json: ["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32600, "message": "invalid request"]])
            return
        }
        var session: Session
        var made = false
        if messages.contains(where: { $0["method"] as? String == "initialize" }) {
            guard messages.count == 1 else {
                respond(connection, 400, json: ["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32600, "message": "initialize goes alone"]])
                return
            }
            guard let fresh = open(.mcp) else {
                respond(connection, 503, json: ["jsonrpc": "2.0", "id": messages[0]["id"] ?? NSNull(),
                                               "error": ["code": -32000, "message": "\(Self.mostSessions) agents are already connected over HTTP"]])
                return
            }
            session = fresh
            made = true
        } else {
            guard let id = request.header("mcp-session-id") else {
                respond(connection, 400, json: ["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32000, "message": "Mcp-Session-Id missing"]])
                return
            }
            guard let known = sessions[id], known.alive else {
                sessions[id]?.end()
                sessions[id] = nil
                respond(connection, 404, json: ["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32001, "message": "Session not found: initialize again"]])
                return
            }
            session = known
        }
        let asks = messages.contains { $0["id"] != nil && $0["method"] != nil }
        session.queue.async { [weak self] in
            guard let self else { return }
            var answers: [[String: Any]] = []
            for message in messages {
                if let answer = session.exchange(message) { answers.append(answer) }
            }
            self.q.async {
                if made { self.sessions[session.id] = session }
                guard asks else {
                    self.respond(connection, 202)
                    return
                }
                var headers = ["Mcp-Session-Id": session.id]
                if let version = request.header("mcp-protocol-version") { headers["MCP-Protocol-Version"] = version }
                self.respond(connection, 200, headers, json: batch ? answers : answers.first ?? [:])
            }
        }
    }

    // MARK: the JSON API

    /// POST /v1/<tool> with its arguments; GET /v1/tools for the list. A
    /// script names its session with Moyur-Session (from an earlier answer),
    /// or uses the one there is for scripts.
    private func script(_ tool: String?, _ request: Request, _ connection: NWConnection) {
        var arguments: [String: Any] = [:]
        if tool != nil, !request.body.isEmpty {
            guard let parsed = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] else {
                respond(connection, 400, json: ["ok": false, "error": "The body is a JSON object of the tool's arguments"])
                return
            }
            arguments = parsed
        }
        var session: Session
        if let id = request.header("moyur-session") {
            guard let known = sessions[id], known.alive, known.kind == .script else {
                respond(connection, 404, json: ["ok": false, "error": "No such session: leave Moyur-Session out to start one"])
                return
            }
            session = known
        } else if let id = scriptSession, let known = sessions[id], known.alive {
            session = known
        } else {
            let name = request.header("moyur-client").map { String($0.prefix(40)) } ?? "A script"
            guard let fresh = open(.script, name: name) else {
                respond(connection, 503, json: ["ok": false, "error": "\(Self.mostSessions) agents are already connected over HTTP"])
                return
            }
            sessions[fresh.id] = fresh
            scriptSession = fresh.id
            session = fresh
        }
        session.queue.async { [weak self] in
            guard let self else { return }
            let answer: [String: Any]?
            if let tool {
                answer = session.call(tool, arguments)
            } else {
                answer = session.exchange(["jsonrpc": "2.0", "id": session.next(), "method": "tools/list"])
            }
            self.q.async {
                guard let answer, let result = answer["result"] as? [String: Any] else {
                    self.respond(connection, 502, ["Moyur-Session": session.id],
                                 json: ["ok": false, "error": ((answer?["error"] as? [String: Any])?["message"] as? String) ?? "The session ended"])
                    return
                }
                if tool == nil {
                    self.respond(connection, 200, ["Moyur-Session": session.id], json: ["ok": true, "tools": result["tools"] ?? []])
                    return
                }
                let content = result["content"] as? [[String: Any]] ?? []
                let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
                self.respond(connection, 200, ["Moyur-Session": session.id],
                             json: ["ok": result["isError"] as? Bool != true, "text": text, "content": content, "session": session.id])
            }
        }
    }

    // MARK: sessions

    private func open(_ kind: Session.Kind, name: String = "") -> Session? {
        forgetIdle()
        guard sessions.count < Self.mostSessions else { return nil }
        do {
            let session = try Session(kind: kind)
            if kind == .script, !session.begin(as: name) {
                session.end()
                return nil
            }
            return session
        } catch {
            Self.log.error("http: the bridge didn't start: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func forgetIdle() {
        let now = Date()
        for (id, session) in sessions where !session.alive || (!session.working && now.timeIntervalSince(session.used) > Self.forgetAfter) {
            session.end()
            sessions[id] = nil
            if scriptSession == id { scriptSession = nil }
        }
    }

    // MARK: answering

    private func respond(_ connection: NWConnection, _ status: Int, _ headers: [String: String] = [:], json: Any? = nil) {
        var body = Data()
        var headers = headers
        if let json, let data = try? JSONSerialization.data(withJSONObject: json, options: [.withoutEscapingSlashes]) {
            body = data
            headers["Content-Type"] = "application/json"
        }
        headers["Content-Length"] = "\(body.count)"
        headers["Connection"] = "close"
        headers["Cache-Control"] = "no-store"
        let reason = [200: "OK", 202: "Accepted", 204: "No Content", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
                      404: "Not Found", 405: "Method Not Allowed", 413: "Payload Too Large", 421: "Misdirected Request",
                      431: "Request Header Fields Too Large", 502: "Bad Gateway", 503: "Service Unavailable"][status] ?? "Error"
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        for (key, value) in headers.sorted(by: { $0.key < $1.key }) { head += "\(key): \(value)\r\n" }
        head += "\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// One agent over HTTP: its own bridge, spoken to a line at a time.
    final class Session: @unchecked Sendable {
        enum Kind { case mcp, script }
        let id = UUID().uuidString.lowercased()
        let kind: Kind
        let queue = DispatchQueue(label: "moyur.agent-http.session")
        private let process = Process()
        private let input = Pipe()
        private let output = Pipe()
        private var buffer = Data()
        private var counter = 0
        private(set) var used = Date()
        private(set) var working = false

        init(kind: Kind) throws {
            self.kind = kind
            process.executableURL = AgentConnect.bridge
            var arguments = ["mcp", "--via", "http"]
            if let world = Store.world { arguments += ["--world", world] }
            process.arguments = arguments
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try process.run()
        }

        var alive: Bool { process.isRunning }

        func next() -> Int {
            counter += 1
            return counter
        }

        /// A script's session says who it is, as an MCP client would.
        func begin(as name: String) -> Bool {
            let said = exchange(["jsonrpc": "2.0", "id": next(), "method": "initialize",
                                 "params": ["protocolVersion": "2025-06-18", "capabilities": [:] as [String: Any],
                                            "clientInfo": ["name": name.isEmpty ? "A script" : name]]])
            _ = exchange(["jsonrpc": "2.0", "method": "notifications/initialized"])
            return said?["result"] != nil
        }

        func call(_ tool: String, _ arguments: [String: Any]) -> [String: Any]? {
            exchange(["jsonrpc": "2.0", "id": next(), "method": "tools/call", "params": ["name": tool, "arguments": arguments]])
        }

        /// One message to the bridge, and its answer if it is a request; on
        /// the session's own queue, as the bridge answers in turn.
        func exchange(_ message: [String: Any]) -> [String: Any]? {
            used = Date()
            working = true
            defer { working = false; used = Date() }
            guard var line = try? JSONSerialization.data(withJSONObject: message) else { return nil }
            line.append(0x0A)
            do { try input.fileHandleForWriting.write(contentsOf: line) } catch { return gone(message) }
            guard let id = message["id"], message["method"] != nil else { return nil }
            let wanted = Self.key(id)
            while true {
                guard let answer = readLine() else { return gone(message) }
                guard let parsed = try? JSONSerialization.jsonObject(with: answer) as? [String: Any] else { continue }
                if let got = parsed["id"], Self.key(got) == wanted { return parsed }
            }
        }

        private func gone(_ message: [String: Any]) -> [String: Any]? {
            guard let id = message["id"] else { return nil }
            return ["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": "The session ended"]]
        }

        private static func key(_ id: Any) -> String {
            (try? JSONSerialization.data(withJSONObject: [id], options: [.fragmentsAllowed])).map { String(decoding: $0, as: UTF8.self) } ?? "\(id)"
        }

        private func readLine() -> Data? {
            while true {
                if let newline = buffer.firstIndex(of: 0x0A) {
                    let line = buffer[buffer.startIndex..<newline]
                    buffer = Data(buffer[buffer.index(after: newline)...])
                    return Data(line)
                }
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { return nil }
                buffer.append(chunk)
            }
        }

        /// Its bridge told to finish (its input closed), and stopped if it
        /// hasn't within a second.
        func end() {
            try? input.fileHandleForWriting.close()
            let process = self.process
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) { if process.isRunning { process.terminate() } }
        }
    }
}
