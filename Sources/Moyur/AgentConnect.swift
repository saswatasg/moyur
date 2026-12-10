import Foundation

// One click to let a coding agent use Moyur: Moyur adds itself to the agent's
// list of tools, pointing at the bridge inside the app (moyur-agent, beside
// Moyur in Contents/MacOS), and turns on "Let coding agents use Moyur". The
// agent still asks you in the window the first time it connects.
//
// Claude Code and Codex are told through their own command-line tool when
// it is installed (claude mcp add, codex mcp add), which keeps their files
// theirs; otherwise, and for Claude and Cursor, Moyur writes its one entry
// into the settings file each reads, after keeping a copy of it beside it
// (.moyur-backup). Remove takes the entry out the same way.
//
// Foundation only: the bridge (Sources/MoyurAgent, `moyur connect`) runs
// the very same code through a link to this file.

enum AgentConnect {
    enum App: String, CaseIterable, Identifiable {
        case claudeCode, codex, claudeDesktop, cursor
        var id: String { rawValue }

        var title: String {
            switch self {
            case .claudeCode: return "Claude Code"
            case .codex: return "Codex"
            case .claudeDesktop: return "Claude"
            case .cursor: return "Cursor"
            }
        }

        /// The command-line tool that adds a server, when there is one.
        var tool: String? {
            switch self {
            case .claudeCode: return "claude"
            case .codex: return "codex"
            default: return nil
            }
        }

        /// Restarting it is how it picks Moyur up.
        var restart: Bool { self == .claudeDesktop || self == .cursor }

        /// As `moyur connect` is told it: claude-code, codex, claude-desktop, cursor.
        var word: String {
            switch self {
            case .claudeCode: return "claude-code"
            case .codex: return "codex"
            case .claudeDesktop: return "claude-desktop"
            case .cursor: return "cursor"
            }
        }

        init?(word: String) {
            let said = word.lowercased()
            if said == "claude" { self = .claudeDesktop; return }
            guard let found = App.allCases.first(where: { $0.word == said }) else { return nil }
            self = found
        }
    }

    /// The entry for any other MCP client, as JSON.
    static func snippet(bridge: URL = AgentConnect.bridge) -> String {
        let entry: [String: Any] = ["mcpServers": ["moyur": ["command": bridge.path, "args": ["mcp"]]]]
        guard let data = try? JSONSerialization.data(withJSONObject: entry, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The bridge an agent runs: inside this app, so the path stays good
    /// wherever Moyur is. The bridge itself says where it is (`here`), as a
    /// link to it in /usr/local/bin is not where the app is.
    nonisolated(unsafe) static var here: URL?
    static var bridge: URL { here ?? Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/moyur-agent") }
    static var bridgeHere: Bool { FileManager.default.isExecutableFile(atPath: bridge.path) }

    /// The settings file each reads.
    static func file(_ app: App, home: URL) -> URL {
        switch app {
        case .claudeCode: return home.appendingPathComponent(".claude.json")
        case .codex: return home.appendingPathComponent(".codex/config.toml")
        case .claudeDesktop: return home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
        case .cursor: return home.appendingPathComponent(".cursor/mcp.json")
        }
    }

    /// Whether it seems to be on this Mac: its folder or its tool.
    static func present(_ app: App, home: URL) -> Bool {
        let folder = file(app, home: home).deletingLastPathComponent()
        switch app {
        case .claudeCode: return FileManager.default.fileExists(atPath: file(app, home: home).path) || tool(app, home: home) != nil
        case .codex: return FileManager.default.fileExists(atPath: folder.path) || tool(app, home: home) != nil
        default: return FileManager.default.fileExists(atPath: folder.path)
        }
    }

    /// Whether Moyur is on its list already, for this copy or another.
    static func connected(_ app: App, home: URL) -> Bool { linked(app, home: home) != nil }

    /// The bridge Moyur's entry on its list runs: "" where the entry names
    /// none Moyur can read, nil with no entry.
    static func linked(_ app: App, home: URL) -> String? {
        let url = file(app, home: home)
        guard let data = try? Data(contentsOf: url) else { return nil }
        if app == .codex {
            let text = String(decoding: data, as: UTF8.self)
            guard let table = text.range(of: "[mcp_servers.moyur]") else { return nil }
            let rest = text[table.upperBound...]
            let body = rest.range(of: "\n[").map { rest[..<$0.lowerBound] } ?? rest
            for line in body.split(separator: "\n") {
                let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2, parts[0] == "command" {
                    return parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                        .replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
                }
            }
            return ""
        }
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = (top["mcpServers"] as? [String: Any])?["moyur"] else { return nil }
        return (entry as? [String: Any])?["command"] as? String ?? ""
    }

    /// On its list, but for another copy of Moyur: one since moved or
    /// thrown away, or a build run from somewhere else. Its button reads as
    /// not connected, and a click links this copy in its place (6 Dec 2026:
    /// Claude was left pointing at a build folder's Moyur).
    static func elsewhere(_ app: App, home: URL, bridge: URL = AgentConnect.bridge) -> Bool {
        guard let path = linked(app, home: home), !path.isEmpty else { return false }
        return URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
            != bridge.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// Where its command-line tool is, looked for where installers put it.
    static func tool(_ app: App, home: URL) -> URL? {
        guard let name = app.tool else { return nil }
        let places = [home.appendingPathComponent(".local/bin"), home.appendingPathComponent(".claude/local"),
                      URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin"),
                      home.appendingPathComponent(".npm-global/bin"), home.appendingPathComponent(".bun/bin"),
                      home.appendingPathComponent(".volta/bin")]
        return places.map { $0.appendingPathComponent(name) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    enum Trouble: LocalizedError {
        case noBridge, unreadable(String), tool(String)
        var errorDescription: String? {
            switch self {
            case .noBridge: return "Moyur's bridge for agents isn't in this copy of the app"
            case .unreadable(let file): return "Couldn't read \(file): left as it was"
            case .tool(let said): return said
            }
        }
    }

    /// Put Moyur on its list. Off the main thread: a tool may take a moment.
    /// `tools`: false never runs an app's own command-line tool, only
    /// writes in `home` (the tests' own folder).
    static func connect(_ app: App, home: URL, bridge: URL = AgentConnect.bridge, tools: Bool = true) throws -> String {
        guard FileManager.default.isExecutableFile(atPath: bridge.path) else { throw Trouble.noBridge }
        if tools, let tool = tool(app, home: home) {
            let arguments = app == .claudeCode
                ? ["mcp", "add", "--scope", "user", "moyur", "--", bridge.path]
                : ["mcp", "add", "moyur", "--", bridge.path]
            if connected(app, home: home) { _ = try? run(tool, removeArguments(app)) }
            // The entry from when Moyur was called Pavo points at Pavo.app,
            // which is gone. Most people never had one: a failure is fine.
            _ = try? run(tool, removeArguments(app, name: "pavo"))
            try run(tool, arguments)
            return "\(app.title) can now use Moyur. Start a new session in it."
        }
        try write(app, home: home, bridge: bridge, add: true)
        return app.restart ? "\(app.title) can now use Moyur once you restart it." : "\(app.title) can now use Moyur. Start a new session in it."
    }

    /// Take Moyur off its list.
    static func remove(_ app: App, home: URL, tools: Bool = true) throws -> String {
        if tools, let tool = tool(app, home: home) {
            try run(tool, removeArguments(app))
        } else {
            try write(app, home: home, bridge: bridge, add: false)
        }
        return "\(app.title) no longer has Moyur."
    }

    private static func removeArguments(_ app: App, name: String = "moyur") -> [String] {
        app == .claudeCode ? ["mcp", "remove", "--scope", "user", name] : ["mcp", "remove", name]
    }

    /// The entry written into the file itself, the rest of it as it was, a
    /// copy kept first.
    private static func write(_ app: App, home: URL, bridge: URL, add: Bool) throws {
        let url = file(app, home: home)
        let fm = FileManager.default
        let had = fm.fileExists(atPath: url.path)
        let old = had ? try Data(contentsOf: url) : Data()
        if had {
            let backup = url.appendingPathExtension("moyur-backup")
            try? fm.removeItem(at: backup)
            try old.write(to: backup)
        } else {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        if app == .codex {
            var text = String(decoding: old, as: UTF8.self)
            text = strippedTOML(text)
            if add {
                let path = bridge.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
                text += "\n[mcp_servers.moyur]\ncommand = \"\(path)\"\nargs = []\n"
            }
            try Data(text.utf8).write(to: url, options: .atomic)
            return
        }
        var top: [String: Any] = [:]
        if had, !old.isEmpty {
            guard let parsed = try? JSONSerialization.jsonObject(with: old) as? [String: Any] else {
                throw Trouble.unreadable(url.lastPathComponent)
            }
            top = parsed
        }
        var servers = top["mcpServers"] as? [String: Any] ?? [:]
        // Moyur was called Pavo: its entry pointed at Pavo.app, which is gone.
        servers.removeValue(forKey: "pavo")
        if add {
            servers["moyur"] = ["command": bridge.path, "args": [String]()] as [String: Any]
        } else {
            servers.removeValue(forKey: "moyur")
        }
        top["mcpServers"] = servers
        let data = try JSONSerialization.data(withJSONObject: top, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
    }

    /// A TOML file without its [mcp_servers.moyur] table.
    static func strippedTOML(_ text: String) -> String {
        var out: [Substring] = []
        var skipping = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // [mcp_servers.pavo] too: Moyur's entry from when it was called Pavo.
            if trimmed.hasPrefix("[") {
                skipping = ["moyur", "pavo"].contains { trimmed == "[mcp_servers.\($0)]" || trimmed.hasPrefix("[mcp_servers.\($0).") }
            }
            if !skipping { out.append(line) }
        }
        var joined = out.joined(separator: "\n")
        while joined.hasSuffix("\n\n") { joined.removeLast() }
        return joined
    }

    /// A tool run with the places installers use on its PATH, for 20 s at
    /// most; what it said on failure.
    private static func run(_ tool: URL, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        environment["PATH"] = [tool.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin",
                               "\(home)/.local/bin", "/usr/bin", "/bin"].joined(separator: ":")
        process.environment = environment
        let said = Pipe()
        process.standardOutput = said
        process.standardError = said
        try process.run()
        let deadline = Date().addingTimeInterval(20)
        while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        if process.isRunning {
            process.terminate()
            throw Trouble.tool("\(tool.lastPathComponent) took too long")
        }
        guard process.terminationStatus == 0 else {
            let text = String(decoding: said.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw Trouble.tool(text.split(separator: "\n").first.map(String.init) ?? "\(tool.lastPathComponent) said no")
        }
    }
}
