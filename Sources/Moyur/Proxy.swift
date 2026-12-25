import Network
import Security
import SwiftUI
import WebKit

// Settings › Privacy and security › Proxy, off unless turned on: an HTTP CONNECT or SOCKS5
// proxy that everything Moyur fetches goes through, pages and the browser's
// own requests alike. A proxy that only covered pages would be worse than
// none, since the address of every site you open would still be read by
// whoever you were avoiding, through a favicon or a search suggestion.
//
// So the configuration is kept in one place and stamped on both halves: each
// WKWebsiteDataStore as it is made (pages), and every URLSession Moyur makes
// itself (favicons, Copy Image, suggestions, extensions, the Web Store, the
// AI add-on, the updater). This Mac and .local names are left direct, or a
// proxy would cut you off from them. A router or NAS reached by its address
// (192.168.…) goes through the proxy like any other address.
//
// The password is the one secret here. It lives in the data-protection
// keychain under Moyur's own item, as AIKeys does, is read only when a proxy
// with a username is set, and is deleted when the proxy is turned off.

struct ProxySettingsValue: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        case system, http, socks5
        var id: String { rawValue }
        var title: String {
            switch self {
            case .system: return "Off, or the Mac's own"
            case .http: return "HTTP"
            case .socks5: return "SOCKS5"
            }
        }
    }

    var mode: Mode = .system
    var host = ""
    var port = ""
    var username = ""

    /// Kept direct whatever the proxy says: this Mac and .local (Bonjour)
    /// names. A proxy that swallowed these would leave a local server or a
    /// Bonjour name unreachable while it was on, which
    /// looks like the browser being broken rather than the proxy working.
    nonisolated static let direct = ["localhost", "127.0.0.1", "::1", "local"]

    /// The host as typed, in the form NWEndpoint wants. An IPv6 address is
    /// written in brackets in an address bar but bare here, and a port
    /// smuggled into this field ("localhost:8080") used to pass every check
    /// and then resolve to nothing at all, so a colon is refused unless what
    /// it is part of really is an IPv6 address.
    var bare: String? {
        var text = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("["), text.hasSuffix("]") { text = String(text.dropFirst().dropLast()) }
        guard !text.isEmpty, !text.contains(where: { $0.isWhitespace }),
              !text.contains("://"), !text.contains("/"), !text.contains("@")
        else { return nil }
        if text.contains(":"), IPv6Address(text) == nil { return nil }
        return text
    }

    /// What Settings says under the fields, or nil when it is ready to save.
    var validation: String? {
        guard mode != .system else { return nil }
        guard bare != nil else {
            return "Enter a host name or IP address on its own, without a scheme, a port or a path."
        }
        guard let number = UInt16(port), number > 0 else { return "Enter a port from 1 to 65535." }
        return nil
    }

    /// Nil when nothing should be proxied, which is also what a half-filled
    /// setting gives: a proxy is either whole and used, or absent.
    func configuration(password: String) -> ProxyConfiguration? {
        guard mode != .system, validation == nil,
              let host = bare, let number = UInt16(port), let port = NWEndpoint.Port(rawValue: number)
        else { return nil }
        let endpoint = NWEndpoint.hostPort(host: .init(host), port: port)
        var proxy = mode == .http
            ? ProxyConfiguration(httpCONNECTProxy: endpoint)
            : ProxyConfiguration(socksv5Proxy: endpoint)
        // A proxy that cannot be reached must fail, not quietly send the
        // request straight out: whoever turned it on did so to be sure.
        proxy.allowFailover = false
        // Honoured by WebKit's stores and by the sessions Moyur makes
        // itself: a local address is reached with a proxy on even when the
        // proxy itself is dead, and a host off the list is not. Measured,
        // because the setter never reads back (it answers [] whatever it is
        // given), so the list cannot be checked in a unit test.
        proxy.excludedDomains = Self.direct
        if !username.isEmpty { proxy.applyCredential(username: username, password: password) }
        return proxy
    }
}

/// The proxy password, in the data-protection keychain under Moyur's own
/// item, as `AIKeys.query` does: never in the settings file, a published
/// value, a log line or an error. A test run keeps it in memory and leaves
/// the real keychain alone.
enum ProxySecret {
    private static let service = "com.pavo.browser.proxy"
    private static let account = "global"
    /// A test run's, gone when it quits, as AIKeys keeps its own.
    nonisolated(unsafe) private static var rehearsal: String?

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecUseDataProtectionKeychain as String: true,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    /// Read only when a proxy with a username is set, so a browser with no
    /// proxy never touches the keychain at launch.
    static func read() -> String {
        if Store.testing { return rehearsal ?? "" }
        var asked = query
        asked[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(asked as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let text = String(data: data, encoding: .utf8)
        else { return "" }
        return text
    }

    static func write(_ password: String) throws {
        guard !password.isEmpty else { forget(); return }
        if Store.testing { rehearsal = password; return }
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(password.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrSynchronizable as String] = false
        item[kSecAttrLabel as String] = "Moyur — proxy password"
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: status == errSecMissingEntitlement
                    ? "This copy of Moyur can't keep a password in the keychain."
                    : "The proxy password couldn't be kept in the keychain (\(status)).",
            ])
        }
    }

    /// Gone when the proxy is turned off, so nothing is left behind for a
    /// setting that is no longer there.
    static func forget() {
        rehearsal = nil
        guard !Store.testing else { return }
        SecItemDelete(query as CFDictionary)
    }
}

/// What the proxy is, for the requests Moyur makes itself. Read from any
/// thread, so a favicon fetched off the main actor can be stamped without
/// hopping: the value is small, copied under a lock, and changes only when
/// Settings saves.
enum ProxyNetwork {
    nonisolated(unsafe) private static var current: ProxyConfiguration?
    private static let lock = NSLock()

    static var configuration: ProxyConfiguration? {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    /// Bumped whenever what a session would be made with changes. Sessions
    /// are kept against this rather than against the proxies themselves: a
    /// change of password alone leaves a ProxyConfiguration describing itself
    /// exactly as before, so the old session, with the old credential, would
    /// have been handed back.
    nonisolated(unsafe) private static var generation = 0

    fileprivate static func keep(_ proxy: ProxyConfiguration?) {
        lock.lock()
        current = proxy
        generation += 1
        lock.unlock()
    }

    /// A test's stand-in for the network. `URLSession.shared` consulted every
    /// class given to `URLProtocol.registerClass`; a session made from a
    /// configuration consults only the classes that configuration names, so
    /// a test that stands in for what Moyur fetches itself says so here
    /// (as AI.mock and AIEngine.testEngine do for theirs). Only a test world
    /// can set it, so a shipping run is left with nothing of this.
    nonisolated(unsafe) private static var stand: [AnyClass] = []

    static var testProtocols: [AnyClass] {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stand
        }
        set {
            guard Store.testing else { return }
            lock.lock()
            stand = newValue
            generation += 1
            lock.unlock()
        }
    }

    /// Stamped on a configuration before its session is made. WebKit's own
    /// requests go through the stores instead (see BrowserProxy.attach).
    static func stamp(_ configuration: URLSessionConfiguration) {
        configuration.proxyConfigurations = [Self.configuration].compactMap { $0 }
        let stand = Self.testProtocols
        if !stand.isEmpty {
            configuration.protocolClasses = stand + (configuration.protocolClasses ?? [])
        }
    }

    /// A session Moyur keeps for one purpose, by name. A URLSession holds
    /// the configuration it was born with, so one made once and kept as a
    /// `static let` would go on fetching directly for the rest of the run
    /// after a proxy was turned on. These are made again, once, the first
    /// time they are asked for after the proxy changed.
    nonisolated(unsafe) private static var kept: [String: (mark: Int, session: URLSession)] = [:]

    static func kept(_ purpose: String, make: () -> URLSession) -> URLSession {
        lock.lock()
        let mark = generation
        if let had = kept[purpose], had.mark == mark {
            lock.unlock()
            return had.session
        }
        lock.unlock()
        // Made outside the lock, so the call site may call stamp while it
        // builds its own session.
        let session = make()
        lock.lock()
        let older = kept[purpose]?.session
        kept[purpose] = (mark, session)
        lock.unlock()
        // Not at once: a caller may have been handed the old session a
        // moment ago and not yet made its task, and a task made in a session
        // already invalidated throws, which ends Moyur (an extension's
        // install from the Chrome Web Store, at launch, as the proxy setting
        // came in). Its tasks finish either way; it goes once nobody could
        // still be about to use it.
        if let older {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 120) {
                older.finishTasksAndInvalidate()
            }
        }
        return session
    }

    /// For the places that reached for `URLSession.shared`, which takes no
    /// configuration at all and so could never be proxied. One session, made
    /// again when the proxy changes.
    static var session: URLSession {
        kept("shared") {
            let configuration = URLSessionConfiguration.default
            stamp(configuration)
            return URLSession(configuration: configuration)
        }
    }

}

/// Settings' side of it, and what the stores are given.
@MainActor
final class BrowserProxy: ObservableObject {
    static let shared = BrowserProxy()

    @Published private(set) var value: ProxySettingsValue
    private var password: String
    private let defaults: UserDefaults
    private let keep: (String) throws -> Void
    private let forget: () -> Void
    /// Every store the proxy has been put on, weakly: a private tab's store
    /// is nobody else's and must not be kept alive past the tab, and a
    /// space's store is held by Spaces. Spaces.everyStore is not enough on
    /// its own, since a private tab's is left out of it on purpose.
    private let stores = NSHashTable<WKWebsiteDataStore>.weakObjects()
    private static let key = "network.proxy"
    /// The VPN's proxy while it's on (VPN.swift), in place of the one set
    /// here: the tunnel's port, or a closed one while the tunnel isn't
    /// there, so nothing goes out without it.
    private var tunnel: ProxyConfiguration?

    /// What everything is sent through now.
    private var effective: ProxyConfiguration? { tunnel ?? value.configuration(password: password) }

    func useTunnel(_ proxy: ProxyConfiguration?) {
        tunnel = proxy
        apply()
    }

    private func apply() {
        let proxy = effective
        ProxyNetwork.keep(proxy)
        let configurations = [proxy].compactMap { $0 }
        for store in stores.allObjects { store.proxyConfigurations = configurations }
    }

    init(defaults: UserDefaults = Store.settings,
         password: String? = nil,
         keep: @escaping (String) throws -> Void = { try ProxySecret.write($0) },
         forget: @escaping () -> Void = { ProxySecret.forget() }) {
        self.defaults = defaults
        self.keep = keep
        self.forget = forget
        let value = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(ProxySettingsValue.self, from: $0) } ?? .init()
        self.value = value
        // The keychain is asked only for a proxy that names a user.
        self.password = password ?? (value.mode != .system && !value.username.isEmpty ? ProxySecret.read() : "")
        // Opening with the VPN on: closed until the tunnel is there.
        if VPN.wantsOn, defaults === Store.settings { tunnel = VPN.closed }
        ProxyNetwork.keep(tunnel ?? value.configuration(password: self.password))
    }

    /// Called where a store is made, not where one is read: `Store.websites`
    /// hands out WebKit's default store on every read, and attaching there
    /// meant hopping to the main actor inside a getter that is read off it.
    ///
    /// With no proxy, a store is left as WebKit makes it, with none: setting
    /// even an empty list starts WebKit's network process, and Moyur at
    /// rest on a new tab ran it for nothing (5.7 MB). `save` still reaches
    /// every store attached here.
    func attach(_ store: WKWebsiteDataStore) {
        guard !stores.contains(store) else { return }
        stores.add(store)
        let configurations = [effective].compactMap { $0 }
        guard !configurations.isEmpty || !store.proxyConfigurations.isEmpty else { return }
        store.proxyConfigurations = configurations
    }

    func save(_ proposed: ProxySettingsValue, password: String) throws {
        if let message = proposed.validation {
            throw NSError(domain: "MoyurProxy", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        let secret = proposed.mode == .system || proposed.username.isEmpty ? "" : password
        // The secret first: a keychain that refuses leaves the proxy as it
        // was rather than running with a password it cannot keep.
        if proposed.mode == .system { forget() } else { try keep(secret) }
        defaults.set(try JSONEncoder().encode(proposed), forKey: Self.key)
        self.password = secret
        value = proposed
        apply()
    }

    var savedPassword: String { password }
}

/// Settings › Privacy and security › Proxy. Built on the pane in #510 (@standby2025),
/// with the review's two lines added: what actually goes through it, and
/// that a password reaches a proxy in the clear.
struct ProxySettings: View {
    @ObservedObject private var proxy = BrowserProxy.shared
    @State private var draft = BrowserProxy.shared.value
    @State private var password = BrowserProxy.shared.savedPassword
    @State private var message: String?

    private var note: String {
        """
        What Moyur fetches goes through it: pages, favicons, search \
        suggestions, copied pictures, extensions and the Web Store, the AI \
        add-on and Moyur's own updates. A video call is the exception: \
        WebRTC sends its own traffic over UDP, which a proxy tunnel doesn't \
        carry, so a call can still show a site your address. This Mac and \
        .local names stay direct, so a local server still opens; a router \
        or NAS reached by its address goes through the proxy. A proxy that \
        can't be reached fails \
        rather than going direct.
        """
    }

    /// Something to apply, or to say: off and left off, there is no button.
    private var pending: Bool { draft != proxy.value || draft.mode != .system || message != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Line("Send everything through a proxy", draft.mode == .system ? "Off: Moyur follows the Mac's own network settings." : nil) {
                Picker("Proxy", selection: $draft.mode) {
                    ForEach(ProxySettingsValue.Mode.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 180)
            }
            if pending || VPN.shared.on {
                VStack(alignment: .leading, spacing: 12) {
                    if VPN.shared.on {
                        small("While the VPN is on, everything goes through it instead of this proxy.")
                    }
                    if draft.mode != .system {
                        // In full here: under the title it was cut at three lines.
                        small(note)
                        TextField("Host, such as 127.0.0.1", text: $draft.host)
                        TextField("Port, such as 7890", text: $draft.port)
                        TextField("User name, if the proxy asks for one", text: $draft.username)
                        SecureField("Password, if the proxy asks for one", text: $password)
                        small(draft.mode == .http
                            ? "HTTP proxies are reached with CONNECT, so the proxy has to allow tunnelling."
                            : "SOCKS5, as an SSH tunnel or a local client offers.")
                        if !draft.username.isEmpty {
                            small("The user name and password are sent to the proxy as they are, which anyone between this Mac and the proxy can read. For a proxy that isn't on this Mac or your own network, prefer one that needs no password. The password itself is kept in the keychain, and removed when the proxy is turned off.")
                        }
                    }
                    if let validation = draft.validation { small(validation) }
                    if pending {
                        HStack(spacing: 10) {
                            Pill("Apply", filled: true) {
                                do {
                                    try proxy.save(draft, password: password)
                                    message = draft.mode == .system ? "Proxy turned off." : "Proxy applied. Reload a page to fetch it through the proxy."
                                } catch {
                                    message = error.localizedDescription
                                }
                            }
                            .disabled(draft.validation != nil)
                            if let message { small(message) }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 13)
            }
        }
        .textFieldStyle(.roundedBorder)
        .onChange(of: proxy.value) { _, saved in
            draft = saved
            password = proxy.savedPassword
        }
    }

    private func small(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
