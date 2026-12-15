import AppKit
import MetricKit

// Anonymous usage and crash reports (1.6.0).
//
// Once a week Moyur sends moyur.saswatasg.com/api/usage one small report:
// its version, macOS's, what kind of Mac it is (rounded: 16 GB, 512 GB), how
// many tabs, windows and spaces there are (in ranges, "20-49"), how the
// window is laid out, which settings were changed from how Moyur came, which
// features were used that week and how often, which coding agents connected
// (by kind: "claude", "codex", "other") and which devices Device Preview
// showed. Crash, hang and other reports macOS's MetricKit hands Moyur go as
// they come, with any text that could carry a page's words taken out.
//
// Never: an address, a page, a title, a search, anything typed, a file's name,
// a name or an email, an account. The report carries no lasting identifier:
// a random one, made again each month, so a week's reports can be told apart
// from one Mac sending twice, and nothing links one month to the next. The
// server keeps no internet address.
//
// On unless turned off in Settings › Privacy and passwords. Nothing goes until
// Moyur has said so: on the welcome's last page for a new install, on the card
// after the update for everyone who had Moyur before (`told`). Turned off,
// what was counted is thrown away and nothing more is counted or sent.
//
// A test world never sends, unless MOYUR_USAGE_URL names where to (a probe's
// own server); `report()` is what Settings' "See what's sent" shows.

@MainActor
final class UsageReports: ObservableObject {
    static let shared = UsageReports()

    static let key = "usage.reports"
    static let toldKey = "usage.told"
    private static let periodKey = "usage.period"
    private static let idKey = "usage.id"
    private static let idMonthKey = "usage.id.month"
    private static let countsKey = "usage.counts"
    private static let daysKey = "usage.days"
    private static let agentsKey = "usage.agents"
    private static let metricsKey = "usage.metrics"
    private static let pendingKey = "usage.pending"

    /// The version reports came with: its card says so once, not twice.
    static let since = "1.6.0"
    /// How often the report goes.
    static let every: TimeInterval = 7 * 24 * 3600
    /// The newest version of the report's shape; the server reads by it.
    static let schema = 1

    static var endpoint: URL? {
        if let named = getenv("MOYUR_USAGE_URL").map({ String(cString: $0) }), let url = URL(string: named) { return url }
        return Store.testing ? nil : URL(string: "https://moyur.saswatasg.com/api/usage")
    }

    /// The setting: on unless turned off.
    @Published var on: Bool {
        didSet {
            guard on != oldValue else { return }
            Store.settings.set(on, forKey: Self.key)
            if on { begin() } else { forget() }
        }
    }

    private let store = Store.settings
    private var started = false
    private var timer: Timer?
    private var sending = false
    private let listener = DiagnosticsListener()

    private init() {
        on = Store.settings.object(forKey: Self.key) as? Bool ?? true
    }

    // MARK: - told

    /// Whether Moyur has said it sends reports. Nothing goes before.
    var told: Bool { store.bool(forKey: Self.toldKey) }

    /// Someone who had Moyur before reports came, and hasn't been told: the
    /// card after the update says so. A new install is told by the welcome.
    func needsTelling(welcoming: Bool) -> Bool {
        !told && !welcoming && !Store.testing && WhatsNew.current != nil
    }

    /// Said, on the welcome's last page or the card: the week starts now.
    func markTold() {
        guard !told else { return }
        store.set(true, forKey: Self.toldKey)
        begin()
    }

    // MARK: - running

    /// At launch, once: listens for MetricKit's reports, and looks every few
    /// hours whether the week is up.
    func start() {
        guard !started else { return }
        started = true
        MXMetricManager.shared.add(listener)
        markDay()
        timer = Timer.scheduledTimer(withTimeInterval: 3 * 3600, repeats: true) { _ in
            Task { @MainActor in UsageReports.shared.sendIfDue() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.sendIfDue() }
    }

    private func begin() {
        if store.object(forKey: Self.periodKey) == nil { store.set(Date(), forKey: Self.periodKey) }
        markDay()
    }

    private func forget() {
        for key in [Self.periodKey, Self.countsKey, Self.daysKey, Self.agentsKey, Self.metricsKey, Self.pendingKey] {
            store.removeObject(forKey: key)
        }
    }

    private var sends: Bool { on && told && Self.endpoint != nil }

    // MARK: - counting

    /// One use of a feature: `note("reader")`. Counted only while reports are
    /// on; names are Moyur's own, never anything from a page.
    func note(_ name: String) {
        guard on else { return }
        var counts = store.dictionary(forKey: Self.countsKey) as? [String: Int] ?? [:]
        counts[name] = min((counts[name] ?? 0) + 1, 99_999)
        store.set(counts, forKey: Self.countsKey)
        markDay()
    }

    /// `note` from anywhere: counted on the main thread.
    nonisolated static func note(_ name: String) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { shared.note(name) }
        } else {
            DispatchQueue.main.async { shared.note(name) }
        }
    }

    /// A coding agent said hello: counted by kind, never by the name it gave.
    func agent(_ client: String) {
        guard on else { return }
        var agents = store.dictionary(forKey: Self.agentsKey) as? [String: Int] ?? [:]
        let kind = Self.agentKind(client)
        agents[kind] = min((agents[kind] ?? 0) + 1, 99_999)
        store.set(agents, forKey: Self.agentsKey)
    }

    nonisolated static func agentKind(_ client: String) -> String {
        let name = client.lowercased()
        let kinds: [(String, String)] = [
            ("claude", "claude"), ("codex", "codex"), ("cursor", "cursor"), ("gemini", "gemini"),
            ("copilot", "copilot"), ("windsurf", "windsurf"), ("cline", "cline"), ("goose", "goose"),
            ("opencode", "opencode"), ("aider", "aider"), ("zed", "zed"), ("kiro", "kiro"), ("moyur", "moyur"),
        ]
        return kinds.first { name.contains($0.0) }?.1 ?? "other"
    }

    /// The days of the week Moyur was open, as a number of days.
    private func markDay() {
        guard on else { return }
        let today = Self.day.string(from: Date())
        var days = store.stringArray(forKey: Self.daysKey) ?? []
        guard !days.contains(today) else { return }
        days.append(today)
        store.set(Array(days.suffix(31)), forKey: Self.daysKey)
    }

    private static let day: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "yyyy-MM-dd"
        return format
    }()

    /// A random identifier, made again each month (UTC), and never anything else.
    private func monthID() -> String {
        let month = String(Self.day.string(from: Date()).prefix(7))
        if store.string(forKey: Self.idMonthKey) == month, let id = store.string(forKey: Self.idKey) { return id }
        let id = UUID().uuidString.lowercased()
        store.set(id, forKey: Self.idKey)
        store.set(month, forKey: Self.idMonthKey)
        return id
    }

    // MARK: - MetricKit

    /// A crash, hang, CPU or disk-writes report from macOS: kept to send.
    fileprivate func received(diagnostic json: [String: Any]) {
        guard on else { return }
        var pending = store.array(forKey: Self.pendingKey) as? [Data] ?? []
        if let data = try? JSONSerialization.data(withJSONObject: json), data.count < 400_000 {
            pending.append(data)
            store.set(Array(pending.suffix(20)), forKey: Self.pendingKey)
        }
        sendDiagnostics()
    }

    /// The day's launch, hang, memory and exit figures: kept for the week's report.
    fileprivate func received(metrics json: [String: Any]) {
        guard on else { return }
        var kept = store.array(forKey: Self.metricsKey) as? [Data] ?? []
        if let data = try? JSONSerialization.data(withJSONObject: json), data.count < 100_000 {
            kept.append(data)
            store.set(Array(kept.suffix(7)), forKey: Self.metricsKey)
        }
    }

    // MARK: - the report

    /// The week's report as it would go now.
    func report() -> [String: Any] {
        let browsers = Browsers.all
        let prefs = browsers.first?.prefs
        let tabs = browsers.flatMap(\.tabs)
        var report: [String: Any] = [
            "kind": "usage",
            "schema": Self.schema,
            "id": monthID(),
            "moyur": [
                "version": Updater.version,
                "build": Updater.build,
                "arch": Self.arch,
                "language": DockStore.shared.language,
            ] as [String: Any],
            "macos": Self.macOS,
            "mac": Self.mac(),
        ]
        report["tabs"] = [
            "open": Self.range(tabs.count),
            "pinned": Self.range(tabs.filter { $0.pin != nil }.count),
            "groups": Self.range(Set(tabs.compactMap(\.groupID)).count),
            "windows": Self.range(browsers.count),
            "spaces": Self.range(browsers.first?.spaces.count ?? 0),
        ]
        if let prefs {
            report["layout"] = [
                "dial": DockStore.shared.stop?.rawValue ?? "none",
                "tabs": prefs.tabsLayout.rawValue,
                "look": prefs.look.rawValue,
                "theme": MoyurTheme.named(ThemeStore.shared.chosenID) != nil ? ThemeStore.shared.chosenID : "custom",
                "engine": prefs.engine.rawValue,
                "spaces": prefs.usesSpaces,
            ] as [String: Any]
            report["features"] = [
                "blocking": prefs.shielded,
                "icloud": ICloudSync.shared.on,
                "handoff": prefs.handoff,
                "lock": AppLock.shared.enabled,
                "vpn": VPN.shared.on,
                "ai": prefs.ai,
                "aiProvider": prefs.aiProvider?.rawValue ?? "none",
                "agents": prefs.agents,
                "passkeys": prefs.passkeys,
                "applePasswords": prefs.applePasswords,
                "savesPasswords": prefs.savesPasswords,
                "commandBar": prefs.commandBar,
                "launcher": prefs.launcher,
                "autoUpdates": prefs.installsUpdates,
                "defaultBrowser": Links.isDefault,
                "extensions": Self.extensionCount.map(Self.range) ?? "unavailable",
                "profiles": Self.range(Profiles.shared.list.count),
            ] as [String: Any]
        }
        report["settings"] = Self.changedSettings()
        report["devices"] = [
            "mode": DevicePreview.shared.mode.rawValue,
            "last": (store.stringArray(forKey: DevicePreview.lastKey) ?? []).map { id in
                DeviceSpec.presets.contains { $0.id == id } ? id : "custom"
            },
        ] as [String: Any]
        report["use"] = store.dictionary(forKey: Self.countsKey) as? [String: Int] ?? [:]
        report["agents"] = store.dictionary(forKey: Self.agentsKey) as? [String: Int] ?? [:]
        report["days"] = (store.stringArray(forKey: Self.daysKey) ?? []).count
        report["metrics"] = (store.array(forKey: Self.metricsKey) as? [Data] ?? [])
            .compactMap { try? JSONSerialization.jsonObject(with: $0) }
        return report
    }

    /// Extensions need macOS 15.4.
    private static var extensionCount: Int? {
        if #available(macOS 15.4, *) { return Extensions.shared.installed.count }
        return nil
    }

    /// The settings changed from how Moyur came: switches, and choices whose
    /// value is one of Moyur's own short names. Never text someone typed.
    private static func changedSettings() -> [String: Any] {
        var changed: [String: Any] = [:]
        let keys = Set(SettingsIndex.items.flatMap(\.keys))
        for key in keys {
            guard let value = Store.settings.object(forKey: key) else { continue }
            if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
                changed[key] = number.boolValue
            } else if let text = value as? String, text.count <= 16,
                      text.range(of: "^[a-z][a-zA-Z0-9-]*$", options: .regularExpression) != nil {
                changed[key] = text
            }
        }
        return changed
    }

    // MARK: - the Mac

    nonisolated static var arch: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    nonisolated static var macOS: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion)"
    }

    /// The kind of Mac, its chip, memory and disk, rounded to what's sold,
    /// and its screens.
    static func mac() -> [String: Any] {
        let name = productName() ?? sysctl("hw.model") ?? "unknown"
        let gb = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        var disk = "unknown"
        if let capacity = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey]).volumeTotalCapacity {
            disk = storage(Double(capacity) / 1_000_000_000)
        }
        let main = NSScreen.main ?? NSScreen.screens.first
        return [
            "family": family(name),
            "model": name,
            "chip": sysctl("machdep.cpu.brand_string") ?? "unknown",
            "memoryGB": Int(gb.rounded()),
            "storage": disk,
            "displays": NSScreen.screens.count,
            "screen": main.map { "\(Int($0.frame.width))x\(Int($0.frame.height))@\(Int($0.backingScaleFactor))x" } ?? "none",
        ]
    }

    /// "MacBook Air (M2, 2022)": the name Apple sells it by (Apple silicon).
    private static func productName() -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Data else { return nil }
        let name = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .controlCharacters.union(.whitespaces))
        return name.isEmpty ? nil : name
    }

    static func family(_ name: String) -> String {
        let flat = name.replacingOccurrences(of: " ", with: "").lowercased()
        for (needle, family) in [("macbookair", "MacBook Air"), ("macbookpro", "MacBook Pro"), ("macbook", "MacBook"),
                                 ("macmini", "Mac mini"), ("macstudio", "Mac Studio"), ("macpro", "Mac Pro"),
                                 ("imac", "iMac"), ("virtual", "Virtual Mac")] where flat.hasPrefix(needle) {
            return family
        }
        return "Mac"
    }

    static func storage(_ gigabytes: Double) -> String {
        switch gigabytes {
        case ..<200: return "128 GB"
        case ..<400: return "256 GB"
        case ..<800: return "512 GB"
        case ..<1600: return "1 TB"
        case ..<3200: return "2 TB"
        case ..<6400: return "4 TB"
        default: return "8 TB+"
        }
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let text = String(cString: buffer).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    /// A count as a range, so no number is exact enough to tell one Mac.
    nonisolated static func range(_ n: Int) -> String {
        switch n {
        case ..<1: return "0"
        case 1: return "1"
        case 2...4: return "2-4"
        case 5...9: return "5-9"
        case 10...19: return "10-19"
        case 20...49: return "20-49"
        case 50...99: return "50-99"
        case 100...249: return "100-249"
        default: return "250+"
        }
    }

    // MARK: - sending

    /// The week is up: send its report, then start the next week afresh.
    func sendIfDue(force: Bool = false) {
        sendDiagnostics()
        guard sends, !sending else { return }
        let began = store.object(forKey: Self.periodKey) as? Date ?? Date()
        if store.object(forKey: Self.periodKey) == nil { store.set(began, forKey: Self.periodKey) }
        guard force || Date().timeIntervalSince(began) >= Self.every else { return }
        sending = true
        post(report()) { [weak self] ok in
            guard let self else { return }
            self.sending = false
            guard ok else { return }
            for key in [Self.countsKey, Self.daysKey, Self.agentsKey, Self.metricsKey] { self.store.removeObject(forKey: key) }
            self.store.set(Date(), forKey: Self.periodKey)
            self.markDay()
        }
    }

    private func sendDiagnostics() {
        guard sends, var pending = store.array(forKey: Self.pendingKey) as? [Data], let first = pending.first,
              let json = try? JSONSerialization.jsonObject(with: first) as? [String: Any] else { return }
        let body: [String: Any] = [
            "kind": "diagnostic", "schema": Self.schema, "id": monthID(),
            "moyur": ["version": Updater.version, "build": Updater.build, "arch": Self.arch] as [String: Any],
            "macos": Self.macOS, "report": json,
        ]
        post(body) { [weak self] ok in
            guard let self, ok else { return }
            pending = self.store.array(forKey: Self.pendingKey) as? [Data] ?? []
            if pending.first == first { pending.removeFirst() }
            self.store.set(pending, forKey: Self.pendingKey)
            if !pending.isEmpty { self.sendDiagnostics() }
        }
    }

    /// One report, in a session of its own: no cookies, no cache, nothing kept.
    private func post(_ body: [String: Any], done: @escaping @MainActor (Bool) -> Void) {
        guard let url = Self.endpoint, let data = try? JSONSerialization.data(withJSONObject: body) else { done(false); return }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        Self.session.dataTask(with: request) { _, response, _ in
            let ok = ((response as? HTTPURLResponse)?.statusCode ?? 0) / 100 == 2
            Task { @MainActor in done(ok) }
        }.resume()
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    // MARK: - Settings

    /// Settings' "See what's sent": this week's report, as it would go.
    func showReport() {
        let data = (try? JSONSerialization.data(withJSONObject: report(), options: [.prettyPrinted, .sortedKeys])) ?? Data()
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 520, height: 360))
        text.string = String(decoding: data, as: UTF8.self)
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.isEditable = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 360))
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        let alert = NSAlert()
        alert.messageText = "This week's usage report"
        alert.informativeText = "Sent once a week to moyur.saswatasg.com. Crash and hang reports from macOS go as they come."
        alert.accessoryView = scroll
        alert.addButton(withTitle: "Close")
        alert.runModal()
    }
}

/// MetricKit's reports, as macOS hands them over (on a queue of its own).
/// Text that could hold a page's words — an exception's message and its
/// arguments — is taken out before anything is kept; the region format too.
private final class DiagnosticsListener: NSObject, MXMetricManagerSubscriber {
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let reports = payloads.compactMap { Self.cleaned($0.jsonRepresentation()) }
        DispatchQueue.main.async { for report in reports { UsageReports.shared.received(diagnostic: report) } }
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        let reports = payloads.compactMap { Self.cleaned($0.jsonRepresentation()) }
        DispatchQueue.main.async { for report in reports { UsageReports.shared.received(metrics: report) } }
    }

    static let dropped: Set<String> = ["regionFormat", "composedMessage", "arguments", "exceptionReason.arguments"]

    static func cleaned(_ data: Data) -> [String: Any]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return clean(json) as? [String: Any]
    }

    static func clean(_ value: Any) -> Any {
        if let object = value as? [String: Any] {
            var kept: [String: Any] = [:]
            for (key, inner) in object where !dropped.contains(key) { kept[key] = clean(inner) }
            return kept
        }
        if let list = value as? [Any] { return list.map(clean) }
        return value
    }
}
