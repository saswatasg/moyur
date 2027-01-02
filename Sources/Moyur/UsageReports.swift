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
// On unless turned off in Settings › Privacy and security. Nothing goes until
// Moyur has said so: on the welcome's last page for a new install, on the card
// after the update for everyone who had Moyur before (`told`). Turned off,
// what was counted is thrown away and nothing more is counted or sent.
//
// From 1.7.0 (schema 2) it also carries: the month Moyur was first set up
// on this Mac and the version it was updated from; the browser things were
// brought over from and how far the welcome went; how much Moyur was used in
// the week (hours open, launches, pages loaded, searches, downloads, items
// blocked, the most tabs at once: all in ranges); macOS's accessibility
// switches; failures by kind and code (updates, iCloud, imports, extensions);
// what agents did, by tool name; and the Chrome Web Store IDs of the
// extensions added from the store. The server adds the country Vercel says
// the report came from, never the address itself.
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
    private static let activityKey = "usage.activity"
    private static let peakKey = "usage.peakTabs"
    private static let secondsKey = "usage.seconds"
    private static let launchesKey = "usage.launches"
    private static let versionKey = "usage.version"
    private static let updatedFromKey = "usage.updatedFrom"
    private static let installedKey = "usage.installed"
    private static let movedFromKey = "usage.movedFrom"
    private static let welcomeKey = "usage.welcome"
    /// What's counted for one week, then thrown away once it has gone.
    private static let weekly = [countsKey, daysKey, agentsKey, metricsKey, activityKey, peakKey, secondsKey, launchesKey]

    /// The version reports came with: its card says so once, not twice.
    static let since = "1.6.0"
    /// How often the report goes.
    static let every: TimeInterval = 7 * 24 * 3600
    /// The newest version of the report's shape; the server reads by it.
    static let schema = 2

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
    private var sampler: Timer?
    /// Since when Moyur has been the app in front, while it is.
    private var frontSince: Date?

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
        markVersion()
        bump(Self.launchesKey)
        timer = Timer.scheduledTimer(withTimeInterval: 3 * 3600, repeats: true) { _ in
            Task { @MainActor in UsageReports.shared.sendIfDue() }
        }
        // The most tabs at once: looked at every ten minutes.
        sampler = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { _ in
            Task { @MainActor in UsageReports.shared.samplePeak() }
        }
        let centre = NotificationCenter.default
        centre.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { UsageReports.shared.frontSince = Date() }
        }
        centre.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { UsageReports.shared.addFrontTime() }
        }
        if NSApp.isActive { frontSince = Date() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.sendIfDue() }
    }

    private func begin() {
        if store.object(forKey: Self.periodKey) == nil { store.set(Date(), forKey: Self.periodKey) }
        markDay()
    }

    private func forget() {
        for key in Self.weekly + [Self.periodKey, Self.pendingKey] { store.removeObject(forKey: key) }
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

    // MARK: - the week's activity (1.7.0)

    enum Activity: String { case pages, searches, downloads }

    /// A page loaded, a search made, a download started: counted, nothing
    /// about which. Never for private or agent tabs (the callers check).
    func count(_ activity: Activity) {
        guard on else { return }
        var counts = store.dictionary(forKey: Self.activityKey) as? [String: Int] ?? [:]
        counts[activity.rawValue] = min((counts[activity.rawValue] ?? 0) + 1, 999_999)
        store.set(counts, forKey: Self.activityKey)
    }

    private func bump(_ key: String) {
        guard on else { return }
        store.set(min(store.integer(forKey: key) + 1, 99_999), forKey: key)
    }

    fileprivate func samplePeak() {
        guard on else { return }
        let open = Browsers.all.reduce(0) { $0 + $1.tabs.count }
        if open > store.integer(forKey: Self.peakKey) { store.set(open, forKey: Self.peakKey) }
    }

    fileprivate func addFrontTime() {
        guard let since = frontSince else { return }
        frontSince = nil
        guard on else { return }
        let seconds = min(Date().timeIntervalSince(since), 24 * 3600)
        store.set(store.double(forKey: Self.secondsKey) + max(0, seconds), forKey: Self.secondsKey)
    }

    /// The version now, and the one before it when it changed.
    private func markVersion() {
        let now = Updater.version
        let before = store.string(forKey: Self.versionKey)
        if let before, before != now { store.set(before, forKey: Self.updatedFromKey) }
        store.set(now, forKey: Self.versionKey)
    }

    /// The month Moyur was first set up here: its folder's, else the first
    /// time reports ran.
    private func installMonth() -> String {
        if let kept = store.string(forKey: Self.installedKey) { return kept }
        let made = (try? Store.folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
        let month = String(Self.day.string(from: made).prefix(7))
        store.set(month, forKey: Self.installedKey)
        return month
    }

    /// Things were brought over from another browser: which kind, by name.
    func movedFrom(_ browser: String) {
        let known: Set = ["safari", "chrome", "arc", "dia", "zen", "firefox", "brave", "edge", "vivaldi", "opera",
                          "orion", "comet", "helium", "chromium", "librewolf", "waterfox", "sidekick", "thorium", "floorp",
                          "mullvad", "island", "yandex", "whale", "atlas", "ardia", "yab", "ego"]
        let words = browser.lowercased().split { !$0.isLetter }.map(String.init)
        let kind = words.first { known.contains($0) } ?? "other"
        var kinds = store.stringArray(forKey: Self.movedFromKey) ?? []
        if !kinds.contains(kind) { kinds.append(kind) }
        store.set(Array(kinds.suffix(6)), forKey: Self.movedFromKey)
    }

    /// The welcome closed: on its last page, or which page it was left on.
    func welcomeLeft(page: Int, of pages: Int) {
        store.set(page >= pages - 1 ? "finished" : "left-\(page + 1)-of-\(pages)", forKey: Self.welcomeKey)
    }

    /// Something failed: counted by where and by the error's kind and code,
    /// never its message. "problem.update.Refused3", "problem.icloud.CKError9".
    func problem(_ area: String, _ error: Error) {
        let ns = error as NSError
        let domain = ns.domain.split(separator: ".").last.map(String.init) ?? "Error"
        let kind = String(domain.filter { $0.isLetter || $0.isNumber }.prefix(24))
        note("problem.\(area).\(kind)\(ns.code)")
    }

    nonisolated static func problem(_ area: String, _ error: Error) {
        let ns = error as NSError
        DispatchQueue.main.async { MainActor.assumeIsolated { shared.problem(area, ns) } }
    }

    /// An agent's step, by Moyur's own name for the tool.
    func agentTool(_ verb: String) {
        guard verb.range(of: "^[a-z_]{1,20}$", options: .regularExpression) != nil else { return }
        note("agent.tool.\(verb)")
    }

    /// A count as a range, for counts that run into the thousands.
    nonisolated static func wide(_ n: Int) -> String {
        switch n {
        case ..<1: return "0"
        case 1...9: return "1-9"
        case 10...49: return "10-49"
        case 50...99: return "50-99"
        case 100...249: return "100-249"
        case 250...499: return "250-499"
        case 500...999: return "500-999"
        case 1000...2499: return "1000-2499"
        case 2500...4999: return "2500-4999"
        default: return "5000+"
        }
    }

    nonisolated static func hours(_ seconds: Double) -> String {
        switch seconds / 3600 {
        case ..<0.01: return "0"
        case ..<1: return "under 1"
        case ..<5: return "1-5"
        case ..<10: return "5-10"
        case ..<20: return "10-20"
        case ..<40: return "20-40"
        default: return "40+"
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
                "address": prefs.addressLine,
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
        report["install"] = [
            "month": installMonth(),
            "updatedFrom": store.string(forKey: Self.updatedFromKey) ?? "none",
            "movedFrom": store.stringArray(forKey: Self.movedFromKey) ?? [],
            "welcome": store.string(forKey: Self.welcomeKey) ?? "unknown",
        ] as [String: Any]
        let activity = store.dictionary(forKey: Self.activityKey) as? [String: Int] ?? [:]
        var seconds = store.double(forKey: Self.secondsKey)
        if let since = frontSince { seconds += max(0, Date().timeIntervalSince(since)) }
        samplePeak()
        report["activity"] = [
            "hoursOpen": Self.hours(seconds),
            "launches": Self.range(store.integer(forKey: Self.launchesKey)),
            "pages": Self.wide(activity["pages"] ?? 0),
            "searches": Self.wide(activity["searches"] ?? 0),
            "downloads": Self.range(activity["downloads"] ?? 0),
            "blocked": Self.wide(BlockedTally.shared.week),
            "mostTabs": Self.range(store.integer(forKey: Self.peakKey)),
        ]
        let space = NSWorkspace.shared
        report["accessibility"] = [
            "reduceMotion": space.accessibilityDisplayShouldReduceMotion,
            "reduceTransparency": space.accessibilityDisplayShouldReduceTransparency,
            "increaseContrast": space.accessibilityDisplayShouldIncreaseContrast,
            "differentiateWithoutColor": space.accessibilityDisplayShouldDifferentiateWithoutColor,
            "invertColors": space.accessibilityDisplayShouldInvertColors,
            "voiceOver": space.isVoiceOverEnabled,
        ]
        report["extensions"] = Self.storeExtensions
        report["metrics"] = (store.array(forKey: Self.metricsKey) as? [Data] ?? [])
            .compactMap { try? JSONSerialization.jsonObject(with: $0) }
        return report
    }

    /// The Chrome Web Store IDs of extensions added from the store: public
    /// catalogue numbers, never one loaded from a folder or an app.
    private static var storeExtensions: [String] {
        if #available(macOS 15.4, *) {
            return Extensions.shared.installed
                .filter { $0.fromStore && $0.id.range(of: "^[a-p]{32}$", options: .regularExpression) != nil }
                .map(\.id).sorted()
        }
        return []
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
            for key in Self.weekly { self.store.removeObject(forKey: key) }
            if self.frontSince != nil { self.frontSince = Date() }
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

    /// By the proxy or VPN that pages go by (Proxy.swift): a report sent
    /// around it would say where you are to the one place you hid it from.
    private static var session: URLSession {
        ProxyNetwork.kept("usageReports") {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.urlCache = nil
            ProxyNetwork.stamp(configuration)
            return URLSession(configuration: configuration)
        }
    }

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
