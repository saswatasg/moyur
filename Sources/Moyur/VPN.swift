import Network
import Security
import SwiftUI
import WebKit

// Moyur's VPN (Moyur 0.3.0): a WireGuard tunnel for Moyur alone, with a
// configuration the person brings — a .conf file from Proton VPN, Mullvad,
// IVPN or their own server. Moyur runs no VPN service of its own and sends
// nobody's traffic anywhere it wasn't told to.
//
// The tunnel runs in a helper beside the app (Contents/MacOS/moyur-tunnel,
// Tunnel/): WireGuard on its own network stack, no network interface, no
// administrator password, nothing for the rest of the Mac. It offers a
// SOCKS5 proxy on 127.0.0.1 with a user name and password made new at each
// start, and Moyur uses it exactly as it uses a proxy set in Settings
// (Proxy.swift): every page, and every request Moyur makes itself. Names
// are looked up inside the tunnel.
//
// Fails closed: from the moment the VPN is turned on — or Moyur opens with
// it on — until it is turned off, Moyur's proxy is the tunnel's, and while
// the tunnel isn't there that proxy is a closed port: a page fails and says
// the VPN isn't connected, with Reconnect and Turn VPN Off. Nothing goes out
// direct.
//
// Video calls (WebRTC) are off while it's on: a call sends its own traffic
// beside any proxy and would show a site the Mac's own address. Pages are
// also kept from asking the Mac to look names up ahead of time (dns-prefetch,
// preconnect), which would go to the Mac's own resolver.
//
// The configuration holds a private key: it lives in the data-protection
// keychain, this Mac only, never in the settings file, a log or an error.
// Settings keeps only its name and server, to show. Remove deletes both.

/// A WireGuard configuration, as wg-quick and every WireGuard app write it.
struct WireGuardConf: Codable, Equatable {
    struct Peer: Codable, Equatable {
        var publicKey = ""
        var presharedKey = ""
        var endpoint = ""
        var allowedIPs: [String] = []
        var keepalive = 0
    }

    var privateKey = ""
    var addresses: [String] = []
    var dns: [String] = []
    var mtu = 0
    var peers: [Peer] = []

    enum Problem: Error, Equatable {
        case notWireGuard, key, noServer

        @MainActor var text: String {
            switch self {
            case .notWireGuard: return L.t("vpn.error.notConf")
            case .key: return L.t("vpn.error.key")
            case .noServer: return L.t("vpn.error.noPeer")
            }
        }
    }

    static func isKey(_ text: String) -> Bool {
        Data(base64Encoded: text)?.count == 32
    }

    /// Reads a .conf. What wg-quick would run (PostUp and the like) is
    /// never run, and never kept.
    static func parse(_ text: String) throws -> WireGuardConf {
        var conf = WireGuardConf()
        var section = ""
        var sawInterface = false
        for raw in text.components(separatedBy: .newlines) {
            var line = raw
            if let hash = line.firstIndex(of: "#") { line = String(line[..<hash]) }
            line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") {
                section = line.lowercased()
                if section == "[interface]" { sawInterface = true }
                if section == "[peer]" { conf.peers.append(Peer()) }
                continue
            }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            let list = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if section == "[interface]" {
                switch key {
                case "privatekey": conf.privateKey = value
                case "address": conf.addresses += list
                // A search domain can share the line with the servers.
                case "dns": conf.dns += list.filter { IPv4Address($0) != nil || IPv6Address($0) != nil }
                case "mtu": conf.mtu = Int(value) ?? 0
                default: break
                }
            } else if section == "[peer]", !conf.peers.isEmpty {
                let i = conf.peers.count - 1
                switch key {
                case "publickey": conf.peers[i].publicKey = value
                case "presharedkey": conf.peers[i].presharedKey = value
                case "endpoint": conf.peers[i].endpoint = value
                case "allowedips": conf.peers[i].allowedIPs += list
                case "persistentkeepalive": conf.peers[i].keepalive = Int(value) ?? 0
                default: break
                }
            }
        }
        guard sawInterface, !conf.privateKey.isEmpty, !conf.addresses.isEmpty else { throw Problem.notWireGuard }
        guard isKey(conf.privateKey),
              conf.peers.allSatisfy({ isKey($0.publicKey) && ($0.presharedKey.isEmpty || isKey($0.presharedKey)) })
        else { throw Problem.key }
        guard conf.peers.contains(where: { !$0.endpoint.isEmpty && !$0.allowedIPs.isEmpty }) else { throw Problem.noServer }
        return conf
    }

    /// The server, as a person would know it: the endpoint's host.
    var server: String {
        let endpoint = peers.first { !$0.endpoint.isEmpty }?.endpoint ?? ""
        if endpoint.hasPrefix("["), let close = endpoint.firstIndex(of: "]") {
            return String(endpoint[endpoint.index(after: endpoint.startIndex)..<close])
        }
        return endpoint.split(separator: ":").first.map(String.init) ?? endpoint
    }
}

/// The configuration, in the keychain (this Mac only). A test run keeps it
/// in its own world's settings, wiped with the world, and leaves the
/// keychain alone.
enum VPNSecret {
    private static let service = "com.pavo.browser.vpn"
    private static let rehearsalKey = "test.vpnConf"
    private static var rehearsal: Data? {
        get { Store.settings.data(forKey: rehearsalKey) }
        set { Store.settings.set(newValue, forKey: rehearsalKey) }
    }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecUseDataProtectionKeychain as String: true,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "wireguard"]
    }

    static func read() -> WireGuardConf? {
        let data: Data?
        if Store.testing {
            data = rehearsal
        } else {
            var asked = query
            asked[kSecReturnData as String] = true
            var result: CFTypeRef?
            data = SecItemCopyMatching(asked as CFDictionary, &result) == errSecSuccess ? result as? Data : nil
        }
        return data.flatMap { try? JSONDecoder().decode(WireGuardConf.self, from: $0) }
    }

    static func write(_ conf: WireGuardConf) throws {
        let data = try JSONEncoder().encode(conf)
        if Store.testing { rehearsal = data; return }
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrSynchronizable as String] = false
        item[kSecAttrLabel as String] = "Moyur — VPN configuration"
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: status == errSecMissingEntitlement
                    ? "This copy of Moyur can't keep the configuration in the keychain."
                    : "The configuration couldn't be kept in the keychain (\(status)).",
            ])
        }
    }

    static func forget() {
        guard !Store.testing else { rehearsal = nil; return }
        SecItemDelete(query as CFDictionary)
    }
}

@MainActor
final class VPN: ObservableObject {
    static let shared = VPN()

    struct Profile: Codable, Equatable {
        let name: String
        let server: String
    }

    enum Phase: Equatable {
        case off, connecting, connected, trouble(String)
    }

    nonisolated static let onKey = "vpn.on"
    nonisolated static let profileKey = "vpn.profile"
    nonisolated static let bypassKey = "vpn.bypass"

    /// Sites that go direct while the VPN is on, by a person's choice in
    /// the site card: a bank that refuses VPN addresses, a streaming site
    /// that needs where you really are. Kept by site; Settings lists them.
    @Published private(set) var bypass: Set<String> = Set(Store.settings.stringArray(forKey: VPN.bypassKey) ?? [])
    private var credentials: (port: Int, user: String, pass: String)?

    func bypasses(_ host: String?) -> Bool {
        guard let host else { return false }
        return bypass.contains(Shield.site(of: host))
    }

    /// The site card's switch: this site through the VPN, or direct.
    func setBypass(_ host: String, _ direct: Bool) {
        let site = Shield.site(of: host)
        if direct { bypass.insert(site) } else { bypass.remove(site) }
        Store.settings.set(bypass.sorted(), forKey: VPN.bypassKey)
        guard on else { return }
        BrowserProxy.shared.useTunnel(credentials.map { VPN.configuration(port: $0.port, user: $0.user, pass: $0.pass) } ?? VPN.closed)
    }

    @Published private(set) var profile: Profile?
    @Published private(set) var on: Bool
    @Published private(set) var phase: Phase = .off
    /// CONNECTs through it to a name, and to a bare address (the probe's).
    private(set) var names = 0
    private(set) var addresses = 0
    private(set) var port = 0

    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var generation = 0
    private var retries = 0

    /// Read before any store is made (BrowserProxy.init): with the VPN on
    /// at launch, the first page already goes through it, or nowhere.
    nonisolated static var wantsOn: Bool {
        Store.settings.bool(forKey: onKey) && Store.settings.data(forKey: profileKey) != nil
    }

    private init() {
        profile = Store.settings.data(forKey: Self.profileKey).flatMap { try? JSONDecoder().decode(Profile.self, from: $0) }
        on = Self.wantsOn
    }

    /// At launch, after the stores exist.
    func start() {
        guard on, process == nil else { return }
        launch()
    }

    // MARK: - the configuration

    /// Choose File… in Settings and the VPN card: a .conf, read, kept, and
    /// turned on.
    func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = L.t("vpn.choose")
        panel.allowedContentTypes = [.init(filenameExtension: "conf") ?? .plainText, .plainText]
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try take(url)
        } catch let problem as WireGuardConf.Problem {
            phase = .trouble(problem.text)
        } catch {
            phase = .trouble(error.localizedDescription)
        }
    }

    func take(_ url: URL) throws {
        let data = try Data(contentsOf: url)
        guard data.count < 64 * 1024, let text = String(data: data, encoding: .utf8) else { throw WireGuardConf.Problem.notWireGuard }
        try use(text, name: url.deletingPathExtension().lastPathComponent)
    }

    func use(_ text: String, name: String) throws {
        let conf = try WireGuardConf.parse(text)
        try VPNSecret.write(conf)
        let profile = Profile(name: name.isEmpty ? conf.server : name, server: conf.server)
        Store.settings.set(try JSONEncoder().encode(profile), forKey: Self.profileKey)
        self.profile = profile
        DockStore.shared.include(.vpn)
        if on { stop() }
        turnOn()
    }

    /// Settings' Remove: off, and the configuration gone from the keychain.
    func remove() {
        turnOff()
        VPNSecret.forget()
        Store.settings.removeObject(forKey: Self.profileKey)
        profile = nil
        phase = .off
    }

    // MARK: - on and off

    func turnOn() {
        guard profile != nil else { return }
        on = true
        Store.settings.set(true, forKey: Self.onKey)
        retries = 0
        // Closed until the tunnel is there: nothing goes out meanwhile.
        BrowserProxy.shared.useTunnel(VPN.closed)
        launch()
        Browsers.all.forEach { $0.vpnChanged() }
    }

    func turnOff() {
        on = false
        Store.settings.set(false, forKey: Self.onKey)
        stop()
        phase = .off
        BrowserProxy.shared.useTunnel(nil)
        Browsers.all.forEach { $0.vpnChanged() }
    }

    func toggle() { on ? turnOff() : turnOn() }

    /// The disconnected page's Reconnect.
    func reconnect() {
        guard on else { return }
        retries = 0
        stop()
        launch()
    }

    /// A port nothing listens on: the proxy while the tunnel isn't there.
    static var closed: ProxyConfiguration { configuration(port: 9, user: "", pass: "") }

    /// Read off the main actor's settings, as BrowserProxy is made.
    nonisolated static var bypassed: [String] { Store.settings.stringArray(forKey: bypassKey) ?? [] }

    nonisolated static func configuration(port: Int, user: String, pass: String) -> ProxyConfiguration {
        var proxy = ProxyConfiguration(socksv5Proxy: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(port)) ?? 9))
        proxy.allowFailover = false
        proxy.excludedDomains = ProxySettingsValue.direct + bypassed
        if !user.isEmpty { proxy.applyCredential(username: user, password: pass) }
        return proxy
    }

    // MARK: - the helper

    /// Contents/MacOS/moyur-tunnel; a test run can name another.
    static var helper: URL? {
        if Store.testing, let path = Store.settings.string(forKey: "test.tunnelPath") { return URL(fileURLWithPath: path) }
        return Bundle.main.url(forAuxiliaryExecutable: "moyur-tunnel")
    }

    private static func secret() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
    }

    private func launch() {
        guard on else { return }
        guard let helper = VPN.helper, FileManager.default.isExecutableFile(atPath: helper.path) else {
            phase = .trouble(L.t("vpn.error.helper"))
            return
        }
        guard let conf = VPNSecret.read() else {
            phase = .trouble(L.t("vpn.error.lost"))
            return
        }
        generation += 1
        let mine = generation
        let user = "moyur", pass = VPN.secret()
        var message: [String: Any] = [
            "privateKey": conf.privateKey, "addresses": conf.addresses, "dns": conf.dns, "mtu": conf.mtu,
            "user": user, "pass": pass,
        ]
        message["peers"] = conf.peers.map {
            ["publicKey": $0.publicKey, "presharedKey": $0.presharedKey, "endpoint": $0.endpoint,
             "allowedIPs": $0.allowedIPs, "keepalive": $0.keepalive] as [String: Any]
        }
        guard var line = try? JSONSerialization.data(withJSONObject: message) else { return }
        line.append(UInt8(ascii: "\n"))

        let process = Process()
        process.executableURL = helper
        process.arguments = []
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(mine) } }
        }
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.read(data, user: user, pass: pass, generation: mine) } }
        }
        do {
            try process.run()
        } catch {
            phase = .trouble(L.t("vpn.error.helper"))
            return
        }
        self.process = process
        input = stdin.fileHandleForWriting
        input?.write(line)
        buffer = Data()
        phase = .connecting
        // Not answering: said, while it goes on trying.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == mine, self.phase == .connecting else { return }
                self.phase = .trouble(L.t("vpn.noAnswer", self.profile?.server ?? ""))
            }
        }
    }

    private func read(_ data: Data, user: String, pass: String, generation mine: Int) {
        guard mine == generation else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if let port = object["port"] as? Int {
                self.port = port
                credentials = (port, user, pass)
                BrowserProxy.shared.useTunnel(VPN.configuration(port: port, user: user, pass: pass))
            }
            if let error = object["error"] as? String {
                phase = .trouble(error)
            }
            if let handshake = object["handshake"] as? Int {
                names = object["names"] as? Int ?? names
                addresses = object["addresses"] as? Int ?? addresses
                if handshake > 0, phase != .connected {
                    let was = phase
                    phase = .connected
                    retries = 0
                    release()
                    if was != .connected { Browsers.all.forEach { $0.vpnConnected() } }
                }
            }
        }
    }

    private func ended(_ mine: Int) {
        guard mine == generation else { return }
        credentials = nil
        process = nil
        input = nil
        guard on else { return }
        // Still closed: the proxy stays the tunnel's dead port.
        BrowserProxy.shared.useTunnel(VPN.closed)
        if case .trouble = phase {} else { phase = .trouble(L.t("vpn.stopped")) }
        // Tried again by itself a few times, then left to Reconnect.
        if retries < 3 {
            retries += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(retries) * 2) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.on, self.process == nil, self.generation == mine else { return }
                    self.launch()
                }
            }
        }
    }

    private func stop() {
        generation += 1
        try? input?.close()
        input = nil
        let process = self.process
        self.process = nil
        port = 0
        credentials = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if process?.isRunning == true { process?.terminate() }
        }
    }

    /// A test's crash: the helper ends without the VPN being turned off.
    func endForTest() {
        guard Store.testing else { return }
        process?.terminate()
    }

    // MARK: - the first pages

    /// Opening with the VPN on, the first pages wait for the tunnel, at
    /// most four seconds, once per launch, rather than each failing and
    /// coming back.
    private var held: [() -> Void] = []
    private var settled = false

    func whenReady(_ load: @escaping () -> Void) {
        guard on, !settled, phase != .connected else { return load() }
        if held.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                MainActor.assumeIsolated { self?.release() }
            }
        }
        held.append(load)
    }

    private func release() {
        settled = true
        let loads = held
        held = []
        loads.forEach { $0() }
    }

    // MARK: - what a page sees

    var connected: Bool { phase == .connected }

    /// What a page that failed while the VPN wasn't connected says (two
    /// lines, as Trouble shows them).
    var failure: String { L.t("vpn.failed") }

    func isFailure(_ message: String) -> Bool { on && message == failure }

    /// For every frame while it's on: calls (WebRTC, WebTransport) are off,
    /// and a page can't have names looked up ahead of time.
    static let calls = """
    (function () {
      'use strict';
      var names = ['RTCPeerConnection', 'webkitRTCPeerConnection', 'RTCDataChannel', 'RTCIceGatherer', 'WebTransport'];
      function off(w) {
        try {
          names.forEach(function (name) {
            if (!(name in w)) return;
            var stub = function () { throw new w.DOMException('Calls are off while the VPN is on', 'NotAllowedError'); };
            Object.defineProperty(w, name, { value: stub, writable: false, configurable: false });
          });
        } catch (e) {}
      }
      off(window);
      // A frame made by script, with no page of its own, gets no scripts of
      // its own: it is reached through here.
      try {
        var get = Object.getOwnPropertyDescriptor(HTMLIFrameElement.prototype, 'contentWindow').get;
        Object.defineProperty(HTMLIFrameElement.prototype, 'contentWindow', {
          get: function () { var w = get.call(this); if (w) off(w); return w; }, configurable: false
        });
      } catch (e) {}
      // Looked up ahead of time, a name goes to the Mac's own resolver.
      function strip(node) {
        if (node && node.tagName === 'LINK' && /(^|\\s)(dns-prefetch|preconnect)(\\s|$)/i.test(node.rel || '')) node.remove();
      }
      new MutationObserver(function (list) {
        list.forEach(function (m) { m.addedNodes.forEach(strip); });
      }).observe(document, { childList: true, subtree: true });
    })();
    """

    func scripts() -> [WKUserScript] {
        guard on else { return [] }
        return [WKUserScript(source: VPN.calls, injectionTime: .atDocumentStart, forMainFrameOnly: false)]
    }
}

// MARK: - the browser's side

extension Browser {
    /// Turned on or off: the page in front is fetched again through the
    /// tunnel (or without it), and pages that failed for want of it.
    func vpnChanged() {
        for tab in tabs where tab.failure.map(VPN.shared.isFailure) == true || tab.failure != nil && VPN.shared.on == false {
            tab.failure = nil
            tab.reload()
        }
        if let tab = active, tab.failure == nil, tab.pageAddress != nil { tab.reload() }
    }

    /// Connected after it wasn't: the pages that failed for want of it.
    func vpnConnected() {
        for tab in tabs where tab.failure.map(VPN.shared.isFailure) == true {
            tab.failure = nil
            tab.reload()
        }
    }
}

// MARK: - the tool

extension VPN {
    /// The tool's few words: off, on through which server, connecting, or
    /// not connected.
    var detail: String {
        switch phase {
        case .off: return L.t("vpn.off")
        case .connecting: return L.t("vpn.connecting")
        case .connected: return L.t("vpn.onThrough", profile?.server ?? "")
        case .trouble: return L.t("vpn.notConnected")
        }
    }

    /// What the tool says it will do, for VoiceOver and its tooltip.
    var help: String {
        "\(L.t("tool.vpn")) · \(detail) — \(L.t(on ? "vpn.turnOffVPN" : "vpn.turnOnVPN"))"
    }
}

/// The VPN as a door: filled while it's on.
struct VPNDoor: View {
    @ObservedObject private var vpn = VPN.shared

    var body: some View {
        Door(icon: vpn.on ? "lock.shield.fill" : "lock.shield", on: vpn.on, help: vpn.help) { vpn.toggle() }
    }
}

/// Settings › Privacy and security › VPN and proxy, above the proxy: the configuration a
/// person brought, on or off, another file, Remove.
struct VPNSettings: View {
    @ObservedObject private var vpn = VPN.shared

    private var status: String {
        switch vpn.phase {
        case .trouble(let why): return "\(L.t("vpn.notConnected")): \(why)"
        default: return vpn.detail
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let profile = vpn.profile {
                Line(L.t("vpn.settings.has", profile.name), status) {
                    Switch(on: Binding(get: { vpn.on }, set: { $0 ? vpn.turnOn() : vpn.turnOff() }))
                        .accessibilityLabel(L.t("tool.vpn"))
                }
                Line(L.t("vpn.settings.another"), nil) {
                    Pill(L.t("vpn.choose")) { vpn.chooseFile() }
                }
                Line(L.t("vpn.settings.remove"), L.t("vpn.settings.removeDetail")) {
                    Pill(L.t("vpn.remove")) { vpn.remove() }
                }
            } else {
                Line(L.t("tool.vpn"), L.t("vpn.settings.none")) {
                    Pill(L.t("vpn.choose"), filled: true) { vpn.chooseFile() }
                }
                if case .trouble(let why) = vpn.phase { small(why) }
            }
            // The sites sent direct from the site card, each with Remove.
            ForEach(vpn.bypass.sorted(), id: \.self) { site in
                Line(site, L.t("vpn.settings.directSite")) {
                    Pill(L.t("shield.settings.remove")) { vpn.setBypass(site, false) }
                }
            }
            small(L.t("vpn.settings.only") + " " + L.t("vpn.calls"))
        }
    }

    private func small(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.bottom, 11)
    }
}
