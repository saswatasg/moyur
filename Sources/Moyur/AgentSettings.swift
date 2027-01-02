import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Settings › AI and agents (0.4): letting coding agents use Moyur, on a page of its
// own between Tools and Advanced. Three groups: letting them in (the switch,
// Connect, the command), while they work (where they sign in, the site
// allowance, folders they may upload from and save into, extra tools), and other programs
// (the HTTP door). The rows themselves are in SettingsIndex; this draws
// their controls and what goes under them.

/// The page's lists, kept in the app's settings, where the bridge reads the
/// tools too (moyur-agent's turnedOn).
@MainActor
final class AgentSettingsModel: ObservableObject {
    static let shared = AgentSettingsModel()

    /// Folders agents may upload files from (AgentControl.uploadable).
    @Published var folders: [String] = [] {
        didSet { if folders != oldValue { Store.settings.set(folders, forKey: "agentUploadFolders") } }
    }
    /// Optional tools turned on (AgentSettingsModel.optional).
    @Published var tools: [String] = [] {
        didSet { if tools != oldValue { Store.settings.set(tools, forKey: "agentTools") } }
    }
    /// Sites, besides this Mac's own, where eval may run (AgentRules.evalAllows).
    @Published var evalHosts: [String] = [] {
        didSet { if evalHosts != oldValue { Store.settings.set(evalHosts, forKey: "agentEvalHosts") } }
    }

    private init() { reload() }

    /// As the settings are now, written elsewhere too (a probe, the bench).
    func reload() {
        let folders = AgentRules.uploadFolders
        if folders != self.folders { self.folders = folders }
        let tools = Store.settings.stringArray(forKey: "agentTools") ?? []
        if tools != self.tools { self.tools = tools }
        let hosts = AgentRules.evalHosts
        if hosts != evalHosts { evalHosts = hosts }
    }

    /// The tools an agent only has once turned on here: each adds to what
    /// every agent reads before it starts.
    static let optional: [(id: String, title: String, detail: String)] = [
        ("session_resume", "Take back tabs after a restart",
         "session_resume: an agent that dropped gets its tabs again within 10 minutes"),
        ("network", "Show agents what their tabs fetch",
         "network: each call's address, status and the start of its answer, secrets masked. Only in tabs opened once it's on"),
        ("console", "Show agents their tabs' console",
         "console: messages and errors from an agent's own tabs. Only in tabs opened once it's on"),
        ("recipes", "Let agents keep recipes",
         "recipe_save and recipe_run: steps that worked on a site, kept by name and played again"),
        ("eval", "Let agents run JavaScript",
         "eval: on localhost, .test and sites you add, never with your sign-ins. What its scripts press doesn't wait for your Allow"),
    ]

    /// A site for eval's list, as typed; false when it isn't one.
    func addEvalHost(_ typed: String) -> Bool {
        guard let host = AgentRules.evalHost(typed) else { return false }
        if !evalHosts.contains(host) { evalHosts.append(host) }
        return true
    }

    func turn(_ tool: String, on: Bool) {
        if on { if !tools.contains(tool) { tools.append(tool) } } else { tools.removeAll { $0 == tool } }
    }

    /// Asks for folders, as Finder's open panel; each kept once.
    func addFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Allow"
        panel.message = "Agents may put files from these folders into pages, only when a page asks for a file, and save their downloads into them, never over a file. Never hidden files."
        guard panel.runModal() == .OK else { return }
        let picked = panel.urls.map { ($0.standardizedFileURL.path as NSString).abbreviatingWithTildeInPath }
        folders += picked.filter { !folders.contains($0) }
    }

    /// The line that makes `moyur` a command in Terminal: a link to the
    /// bridge in /usr/local/bin, which needs the person's password, so it is
    /// theirs to paste and run.
    static var linkCommand: String {
        let bridge = AgentConnect.bridge.path.replacingOccurrences(of: "'", with: "'\\''")
        return "sudo mkdir -p /usr/local/bin && sudo ln -sf '\(bridge)' /usr/local/bin/moyur"
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// A row's control on the Agents page.
struct AgentSettingControl: View {
    let id: String
    @ObservedObject var prefs: Preferences
    let browser: Browser
    @AppStorage("agentProfile", store: Store.settings) private var profile = AgentProfile.agent.rawValue
    @AppStorage("agentSiteAllowance", store: Store.settings) private var allowance = false
    @AppStorage("agentHTTP", store: Store.settings) private var http = false
    @AppStorage(AgentLoading.key, store: Store.settings) private var light = true

    var body: some View {
        switch id {
        case "agents": Switch(on: $prefs.agents)
        case "agents.command":
            Pill("Copy") {
                AgentSettingsModel.copy(AgentSettingsModel.linkCommand)
                browser.announce("Copied: paste it into Terminal")
            }
        case "agents.profile":
            Segmented(options: [(AgentProfile.agent.rawValue, "Shared"), (AgentProfile.ephemeral.rawValue, "Fresh each time")],
                      selection: $profile)
        case "agents.allowance": Switch(on: $allowance)
        case "agents.light": Switch(on: $light)
        case "agents.uploads": Pill("Add Folder…") { AgentSettingsModel.shared.addFolders() }
        case "agents.http": Switch(on: Binding(get: { http }, set: { AgentHTTP.shared.set(on: $0) }))
        case "agents.activity":
            HStack(spacing: 6) {
                Pill("Export…") { AgentActivityList.export(browser) }
                Pill("Clear") {
                    AgentActivity.shared.clear()
                    AgentActivityList.cleared += 1
                    browser.announce("The agents' activity is cleared")
                }
            }
        default: EmptyView()
        }
    }
}

/// What goes under a row of the Agents page: lists, and lines to copy.
struct AgentSettingUnder: View {
    let id: String
    let browser: Browser
    @ObservedObject private var model = AgentSettingsModel.shared
    @ObservedObject private var door = AgentHTTP.shared
    @AppStorage("agentProfile", store: Store.settings) private var profile = AgentProfile.agent.rawValue
    @State private var clearing = false

    var body: some View {
        switch id {
        case "agents.profile":
            if profile == AgentProfile.agent.rawValue {
                Rule()
                Line("The agents' sign-ins", "Cookies and site data in the shared profile; yours aren't touched") {
                    Pill(clearing ? "Clearing…" : "Clear") {
                        guard !clearing else { return }
                        clearing = true
                        AgentControl.clearAgentProfile {
                            clearing = false
                            browser.announce("The agents' profile is cleared")
                        }
                    }
                }
            }
        case "agents.uploads":
            ForEach(model.folders, id: \.self) { folder in
                Rule()
                Line(folder, nil) {
                    Pill("Remove") { model.folders.removeAll { $0 == folder } }
                }
            }
        case "agents.activity":
            AgentActivityList()
        case "agents.tools":
            ForEach(AgentSettingsModel.optional, id: \.id) { tool in
                Rule()
                Line(tool.title, tool.detail) {
                    Switch(on: Binding(get: { model.tools.contains(tool.id) }, set: { model.turn(tool.id, on: $0) }))
                }
                if tool.id == "eval", model.tools.contains("eval") { AgentEvalSites(browser: browser) }
            }
        case "agents.http":
            if door.listening || door.trouble != nil || AgentHTTP.on {
                Rule()
                Line(AgentHTTP.address, door.trouble ?? (door.listening ? "Listening on this Mac only" : "Not listening while agents are off")) {
                    Pill("Copy") {
                        AgentSettingsModel.copy(AgentHTTP.address)
                        browser.announce("Copied the address")
                    }
                }
                Rule()
                Line("Its key", "Sent with every request; a new one shuts out every program given the old") {
                    HStack(spacing: 6) {
                        Pill("Copy") {
                            guard let key = AgentHTTP.token() else { return }
                            AgentSettingsModel.copy(key)
                            browser.announce("Copied the key")
                        }
                        Pill("New") {
                            door.newToken()
                            browser.announce("A new key: programs given the old one need this one")
                        }
                    }
                }
            }
        default:
            EmptyView()
        }
    }
}

/// Under Let agents run JavaScript, while it's on: the sites besides this
/// Mac's own where eval may run, each with Remove, and a field to add one.
struct AgentEvalSites: View {
    let browser: Browser
    @ObservedObject private var model = AgentSettingsModel.shared
    @State private var typed = ""

    var body: some View {
        ForEach(model.evalHosts, id: \.self) { host in
            Rule()
            Line(host, "Agents may run JavaScript here") {
                Pill("Remove") { model.evalHosts.removeAll { $0 == host } }
            }
        }
        Rule()
        HStack(spacing: 8) {
            TextField("", text: $typed, prompt: Text("Add a site, such as staging.example.com"))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Palette.wash, in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
                .onSubmit(add)
            Pill("Add", action: add)
        }
        .padding(.vertical, 8)
    }

    private func add() {
        guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if model.addEvalHost(typed) {
            typed = ""
        } else {
            browser.announce("Not a site: type its name, such as staging.example.com")
        }
    }
}

/// The latest sessions in the activity log, each opened to its steps with
/// Show. Under Settings › AI and agents › What agents did.
struct AgentActivityList: View {
    /// Bumped by Clear, so the list reads the log again.
    @MainActor static var cleared = 0 { didSet { NotificationCenter.default.post(name: clearedNote, object: nil) } }
    static let clearedNote = Notification.Name("moyur.agent.activity.cleared")

    @State private var sessions: [AgentActivity.Session] = []
    @State private var open: String?
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        // A stack, not a Group: with nothing read yet, a Group has no view
        // to appear, and so never reads.
        VStack(alignment: .leading, spacing: 0) {
            ForEach(sessions.prefix(5)) { session in
                Rule()
                Line(Self.title(session), Self.detail(session)) {
                    Pill(open == session.id ? "Hide" : "Show") {
                        withAnimation(Motion.quick) { open = open == session.id ? nil : session.id }
                    }
                }
                if open == session.id {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(session.entries.suffix(60).enumerated()), id: \.offset) { _, entry in
                            Text(Self.line(entry))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(entry.result == "ok" ? Palette.ink.opacity(0.8) : Palette.muted)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 11)
                    .textSelection(.enabled)
                }
            }
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: Self.clearedNote)) { _ in reload() }
        // A session ending, or a new one, writes more.
        .onChange(of: agents.sessions.count) { _, _ in reload() }
    }

    private func reload() {
        DispatchQueue.global(qos: .userInitiated).async {
            let read = AgentActivity.shared.sessions()
            DispatchQueue.main.async { sessions = read }
        }
    }

    static func title(_ session: AgentActivity.Session) -> String {
        let steps = session.entries.filter { $0.tool != "connect" }.count
        return "\(session.header.client.isEmpty ? "An agent" : session.header.client) · \(steps) step\(steps == 1 ? "" : "s")"
    }

    static func detail(_ session: AgentActivity.Session) -> String {
        var bits = [session.header.started.formatted(.relative(presentation: .named))]
        let approved = session.entries.filter { $0.approved != nil && $0.tool != "connect" }.count
        let refused = session.entries.filter { $0.result != "ok" }.count
        if approved > 0 { bits.append("\(approved) let go by you") }
        if refused > 0 { bits.append("\(refused) refused") }
        if let profile = session.profile, profile != "agent" { bits.append(profile == "personal" ? "your profile" : "fresh profile") }
        return bits.joined(separator: " · ")
    }

    static func line(_ entry: AgentActivity.Entry) -> String {
        let time = entry.t.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
        let args = ["page", "element", "url", "text", "key", "query", "profile"].compactMap { key in entry.args[key].map { "\(key)=\($0)" } }
        var said = entry.result == "ok" ? (entry.summary ?? "ok") : "✗ \(entry.result)"
        if let approved = entry.approved { said += " (\(approved))" }
        return "\(time)  \(entry.tool)  \(args.joined(separator: " "))  → \(said)"
    }

    /// Every session kept, as JSON, where the person says.
    @MainActor static func export(_ browser: Browser) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Moyur agent activity.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try AgentActivity.shared.export().write(to: url, options: .atomic)
            browser.announce("Saved the agents' activity", file: url)
        } catch {
            browser.announce("Couldn't save it: \(error.localizedDescription)")
        }
    }
}
