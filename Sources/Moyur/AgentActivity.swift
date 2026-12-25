import Foundation

// What each agent did (spec: visibility): a file per session in the Agent
// folder, a line per request it made — when, the verb, its arguments with
// secrets masked, and how it went, nothing of the page's content — kept 7
// days. Settings › AI and agents › What agents did shows the latest and exports
// them all as JSON. The log is the person's: an agent never reads it.

final class AgentActivity: @unchecked Sendable {
    static let shared = AgentActivity()

    static var folder: URL { Store.file("Agent").appendingPathComponent("Activity", isDirectory: true) }
    static let kept: TimeInterval = 7 * 86_400

    struct Entry: Codable, Equatable {
        let t: Date
        let tool: String
        let args: [String: String]
        /// "ok", or the refusal's code.
        let result: String
        let summary: String?
        /// Who let a gated press go: "the person", or the site allowance.
        let approved: String?
    }

    struct Header: Codable, Equatable {
        let session: String
        let client: String
        let program: String
        let started: Date
    }

    struct Session: Codable, Equatable, Identifiable {
        var id: String { header.session + "@" + String(header.started.timeIntervalSince1970) }
        let header: Header
        var profile: String?
        var entries: [Entry]
    }

    private let q = DispatchQueue(label: "moyur.agent.activity")
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// A session's file: started, then its id, so they sort by time.
    private func file(_ header: Header) -> URL {
        let stamp = Int(header.started.timeIntervalSince1970)
        return Self.folder.appendingPathComponent("\(stamp)-\(header.session).jsonl")
    }

    /// One line, the header first the first time.
    func add(_ entry: Entry, to header: Header) {
        q.async { [self] in
            let url = file(header)
            let manager = FileManager.default
            var lines = Data()
            if !manager.fileExists(atPath: url.path) {
                try? manager.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                guard let head = try? encoder.encode(header) else { return }
                lines.append(head)
                lines.append(0x0A)
            }
            guard let line = try? encoder.encode(entry) else { return }
            lines.append(line)
            lines.append(0x0A)
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(lines)
                try? handle.close()
            } else {
                manager.createFile(atPath: url.path, contents: lines, attributes: [.posixPermissions: 0o600])
            }
        }
    }

    /// Every session kept, newest first; older than 7 days removed first.
    /// A header's time is kept to the second, so two sessions begun in the
    /// same second are told apart by when their files were made.
    func sessions(now: Date = Date()) -> [Session] {
        q.sync {
            let manager = FileManager.default
            let keys: [URLResourceKey] = [.contentModificationDateKey, .creationDateKey]
            let files = (try? manager.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: keys)) ?? []
            var out: [(session: Session, made: Date)] = []
            for url in files where url.pathExtension == "jsonl" {
                let values = try? url.resourceValues(forKeys: Set(keys))
                let changed = values?.contentModificationDate ?? .distantPast
                if now.timeIntervalSince(changed) > Self.kept {
                    try? manager.removeItem(at: url)
                    continue
                }
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                let lines = text.split(separator: "\n")
                guard let first = lines.first, let header = try? decoder.decode(Header.self, from: Data(first.utf8)) else { continue }
                let entries = lines.dropFirst().compactMap { try? decoder.decode(Entry.self, from: Data($0.utf8)) }
                let profile = entries.lazy.compactMap { $0.args["profile"] }.first
                out.append((Session(header: header, profile: profile, entries: entries), values?.creationDate ?? changed))
            }
            return out.sorted {
                $0.session.header.started != $1.session.header.started
                    ? $0.session.header.started > $1.session.header.started
                    : $0.made > $1.made
            }.map(\.session)
        }
    }

    /// Every session kept, as one JSON document.
    func export() -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(["sessions": sessions()])) ?? Data("{}".utf8)
    }

    /// Everything gone (Clear in Settings).
    func clear() {
        q.sync { try? FileManager.default.removeItem(at: Self.folder) }
    }

    // MARK: - what is written

    /// A request's arguments as text, secrets masked, each 200 characters
    /// at most. The verb and the request's number are said elsewhere.
    static func args(_ request: [String: Any]) -> [String: String] {
        var out: [String: String] = [:]
        for (key, value) in request where !["do", "n", "id"].contains(key) {
            let text: String
            if let string = value as? String {
                text = string
            } else if JSONSerialization.isValidJSONObject(value),
                      let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]) {
                text = String(decoding: data, as: UTF8.self)
            } else {
                text = "\(value)"
            }
            if key.range(of: #"^(password|passcode|token|secret|otp|cvv|cvc|pin|card.*)$"#, options: [.regularExpression, .caseInsensitive]) != nil {
                out[key] = "•••"
            } else if key == "url" || key == "address" {
                out[key] = String(maskedAddress(text).prefix(200))
            } else {
                out[key] = String(masked(text).prefix(200))
            }
        }
        return out
    }

    /// A card, account or Aadhaar number (12 or more digits, spaces and
    /// dashes between allowed) but its last four, and a whole value of 4 to
    /// 8 digits (a one-time code, a PIN) hidden.
    static func masked(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.range(of: #"^\d{4,8}$"#, options: .regularExpression) != nil { return "•••" }
        guard let long = try? NSRegularExpression(pattern: #"\d(?:[ -]?\d){11,}"#) else { return text }
        var out = text
        for match in long.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: out) else { continue }
            let digits = out[range].filter(\.isNumber)
            out.replaceSubrange(range, with: "•••• " + String(digits.suffix(4)))
        }
        return out
    }

    /// An address with what its query carries for sign-ins masked: tokens,
    /// codes, keys, sessions, signatures.
    static func maskedAddress(_ text: String) -> String {
        guard let query = try? NSRegularExpression(
            pattern: #"([?&#][^=&#]*(?:token|key|code|auth|session|sig|pass|secret|otp)[^=&#]*=)[^&#]*"#, options: .caseInsensitive)
        else { return masked(text) }
        let out = query.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1•••")
        return masked(out)
    }

    /// How a request went, in a few words: the refusal, or where it left
    /// the agent. Never the page's words.
    static func result(_ out: [String: Any]) -> (result: String, summary: String?, approved: String?) {
        let approved = (out["approved"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let error = out["error"] as? [String: Any] {
            return (error["code"] as? String ?? "error", (error["message"] as? String).map { String($0.prefix(120)) }, approved)
        }
        var bits: [String] = []
        if let page = out["page"] as? String { bits.append(page) }
        if out["navigated"] as? Bool == true { bits.append("navigated") }
        if let url = out["url"] as? String, let host = URL(string: url)?.host() { bits.append(host) }
        return ("ok", bits.isEmpty ? nil : bits.joined(separator: " · "), approved)
    }
}
