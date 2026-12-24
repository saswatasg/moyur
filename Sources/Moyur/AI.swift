import Foundation
import Security

// Moyur's own AI: a chat in the side panel, a summary of the page you're on
// and questions about it, answered where you choose — an app on this Mac that
// runs a model (Ollama, LM Studio), a free account of yours, or a provider
// you have a key with. Off until you set it up, in the panel or in Settings ›
// Tools › AI; nothing is detected, downloaded or sent before that, and
// nothing afterwards until you ask.
//
// This file: where it runs, and the keys. The requests are AIClient's, the
// page's text AIPage's.

/// Whether Moyur's AI is in this build at all. Held back from 1.0.5 (8 Oct
/// 2026) until it had a place of its own, the side panel (24 Dec 2026). Off,
/// none of it shows or runs — no Settings page, no menu items or shortcuts,
/// no Moyur in the side panel — and a setting left on by a test build reads
/// as off.
enum AI {
    static let shipped = true
}

/// The three ways in, as setting it up asks: on this Mac, with a free
/// account, or with a key of your own.
enum AIRoute: String, CaseIterable, Identifiable {
    case mac, free, key
    var id: String { rawValue }

    var providers: [AIProvider] {
        switch self {
        case .mac: return [.thisMac, .ollama, .lmStudio]
        case .free: return [.gemini, .groq, .mistral]
        case .key: return [.anthropic, .openAI, .openRouter, .custom]
        }
    }
}

/// Where the answers come from.
enum AIProvider: String, CaseIterable, Identifiable {
    /// The model downloaded to this Mac, run by Moyur's own engine (AIEngine).
    case thisMac
    case anthropic, openAI, gemini, openRouter, groq, mistral
    /// Ollama, on this Mac.
    case ollama
    /// LM Studio, on this Mac.
    case lmStudio
    /// Any other service that speaks OpenAI's chat completions, at the
    /// address you give (AICustom).
    case custom

    var id: String { rawValue }

    var name: String {
        switch self {
        case .thisMac: return "On this Mac"
        case .anthropic: return "Anthropic"
        case .openAI: return "OpenAI"
        case .gemini: return "Google Gemini"
        case .openRouter: return "OpenRouter"
        case .ollama: return "Ollama"
        case .lmStudio: return "LM Studio"
        case .groq: return "Groq"
        case .mistral: return "Mistral"
        case .custom: return "Another service"
        }
    }

    var route: AIRoute { AIRoute.allCases.first { $0.providers.contains(self) } ?? .key }

    /// Runs on this Mac: nothing leaves it, and no key is needed.
    var isLocal: Bool { self == .thisMac || self == .ollama || self == .lmStudio }

    /// Asked for nothing without a key. A service at an address of your own
    /// may not want one.
    var needsKey: Bool { !isLocal && self != .custom }

    /// Where its keys are made, opened in a tab when you ask.
    var keyPage: URL? {
        switch self {
        case .anthropic: return URL(string: "https://platform.claude.com/settings/keys")
        case .openAI: return URL(string: "https://platform.openai.com/api-keys")
        case .gemini: return URL(string: "https://aistudio.google.com/apikey")
        case .openRouter: return URL(string: "https://openrouter.ai/settings/keys")
        case .groq: return URL(string: "https://console.groq.com/keys")
        case .mistral: return URL(string: "https://console.mistral.ai/api-keys")
        case .thisMac, .ollama, .lmStudio, .custom: return nil
        }
    }

    /// Where an app that runs models on this Mac is had from.
    var getPage: URL? {
        switch self {
        case .ollama: return URL(string: "https://ollama.com/download")
        case .lmStudio: return URL(string: "https://lmstudio.ai/download")
        default: return nil
        }
    }

    /// How much of a page goes with a question, and how much of the whole
    /// conversation, in characters (about four to a token). Groq's free
    /// accounts take 8,000 tokens a minute, answer included; an app on this
    /// Mac often keeps no more than 4,000 and drops the rest unsaid.
    var pageLimit: Int {
        switch self {
        case .groq: return 10_000
        case .ollama, .lmStudio: return 12_000
        case .thisMac: return 20_000
        default: return AIPage.limit
        }
    }
    var room: Int {
        switch self {
        case .groq, .ollama, .lmStudio: return 16_000
        case .thisMac: return 24_000
        default: return 60_000
        }
    }

    /// How much of a page it is shown at each step of something it does, in
    /// characters (AIHands).
    var viewLimit: Int {
        switch self {
        case .groq, .ollama, .lmStudio: return 6000
        case .thisMac: return 9000
        default: return 14_000
        }
    }

    /// The most an answer may run to, in tokens. A model that thinks first
    /// spends some of it on that.
    var answerLimit: Int { self == .groq ? 2048 : 4096 }

    /// The one address requests go to. A key is kept for this host and is
    /// never sent to any other (see AIClient.request).
    var base: URL {
        if Store.testing, let mock = AIProvider.mock { return mock.appendingPathComponent(rawValue + "/") }
        switch self {
        // Never asked over the network: the engine is a program of its own.
        case .thisMac: return URL(string: "http://127.0.0.1:1/")!
        case .anthropic: return URL(string: "https://api.anthropic.com/v1/")!
        case .openAI: return URL(string: "https://api.openai.com/v1/")!
        case .gemini: return URL(string: "https://generativelanguage.googleapis.com/v1beta/")!
        case .openRouter: return URL(string: "https://openrouter.ai/api/v1/")!
        case .ollama: return URL(string: "http://127.0.0.1:11434/v1/")!
        case .lmStudio: return URL(string: "http://127.0.0.1:1234/v1/")!
        case .groq: return URL(string: "https://api.groq.com/openai/v1/")!
        case .mistral: return URL(string: "https://api.mistral.ai/v1/")!
        // Nowhere until an address is given: .invalid is no one's.
        case .custom: return AICustom.address ?? URL(string: "https://none.invalid/")!
        }
    }

    var host: String { self == .thisMac ? "this Mac" : base.host() ?? "" }

    /// What a key, an agreement and a conversation belong to: the provider at
    /// its host, and for an address of your own its port as well, so one
    /// service's key is never sent to another on the same machine.
    var origin: String {
        let port = self == .custom ? base.port.map { ":\($0)" } ?? "" : ""
        return "\(rawValue)@\(host)\(port)"
    }

    /// A test run's stand-in for every provider: a server on this Mac that
    /// answers the way they do (bench ai-mock). Never outside a test run,
    /// and only ever on the loopback address.
    nonisolated(unsafe) static var mock: URL?

    /// Cheap and quick, for a summary; each can be changed in Settings.
    /// The local apps have no default: the list comes from the app.
    var defaultModel: String {
        switch self {
        case .thisMac: return AIEngine.model.name
        case .anthropic: return "claude-haiku-5-5"
        case .openAI: return "gpt-6-luna"
        case .gemini: return "gemini-3.8-flash"
        case .openRouter: return "google/gemini-3.8-flash"
        case .groq: return "openai/gpt-oss-120b"
        case .mistral: return "mistral-small-latest"
        case .ollama, .lmStudio, .custom: return ""
        }
    }

    /// How requests are written.
    enum Wire { case openAI, anthropic, gemini }

    var wire: Wire {
        switch self {
        case .anthropic: return .anthropic
        case .gemini: return .gemini
        default: return .openAI
        }
    }
}

/// A service of your own choosing: its address, checked before it is kept.
/// Over https, or on this Mac alone over plain http: a key and what you ask
/// never cross a network anyone could read.
enum AICustom {
    static let setting = "ai.custom"

    /// The address kept, checked again each time it is read.
    static var address: URL? { Store.settings.string(forKey: setting).flatMap(checked) }

    /// What was typed, as the address requests are made from; nil when it
    /// can't be one. The part most services' pages show in full
    /// (/chat/completions) is taken off.
    static func checked(_ typed: String) -> URL? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count < 300, !text.contains(where: \.isWhitespace) else { return nil }
        if !text.contains("://") {
            let host = text.lowercased().split(whereSeparator: { "/:".contains($0) }).first.map(String.init) ?? ""
            text = (host == "localhost" || host == "127.0.0.1" ? "http://" : "https://") + text
        }
        guard var parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { return nil }
        guard scheme == "https" || (scheme == "http" && loopback(host)) else { return nil }
        var path = parts.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/chat/completions") { path.removeLast("/chat/completions".count) }
        parts.scheme = scheme
        parts.host = host
        parts.path = path + "/"
        return parts.url
    }

    static func loopback(_ host: String) -> Bool { ["127.0.0.1", "::1", "[::1]", "localhost"].contains(host) }
}

/// The keys, in the keychain and nowhere else.
///
/// The data protection keychain, under Moyur's own access group: only apps
/// signed as Moyur, with its provisioning profile, can read or write them.
/// This Mac only, readable while it is unlocked, never synced, and each kept
/// for its provider's host (account "provider@host"). A copy of Moyur built
/// without that profile — from source, or for testing — has no access group,
/// and keeps no key at all rather than one somewhere weaker. Test runs keep
/// theirs in memory, for the run.
///
/// A key is read the moment a request needs it and let go with the request:
/// never in the settings file, a published value, a log line or an error.
@MainActor
enum AIKeys {
    enum Saved { case kept, unavailable, failed }

    private static let service = "com.pavo.browser.ai"
    /// A test run's, by account, gone when it quits.
    private static var rehearsal: [String: String] = [:]

    private static func account(_ provider: AIProvider) -> String { provider.origin }

    /// Posted when a key is kept or forgotten, for the panels and Settings.
    static let changed = Notification.Name("MoyurAIKeysChanged")

    private static func query(_ provider: AIProvider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecUseDataProtectionKeychain as String: true,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account(provider)]
    }

    /// Whether a key can be kept at all by this copy of Moyur.
    static var available: Bool {
        if Store.testing { return true }
        var asked = query(.anthropic)
        asked[kSecReturnAttributes as String] = true
        return SecItemCopyMatching(asked as CFDictionary, nil) != errSecMissingEntitlement
    }

    static func save(_ key: String, for provider: AIProvider) -> Saved {
        defer { NotificationCenter.default.post(name: changed, object: nil) }
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !provider.isLocal else { return .failed }
        if Store.testing {
            rehearsal[account(provider)] = key
            return .kept
        }
        SecItemDelete(query(provider) as CFDictionary)
        var item = query(provider)
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrSynchronizable as String] = false
        item[kSecAttrLabel as String] = "Moyur — \(provider.name) key"
        // The last four, to tell keys apart in Settings without reading one.
        item[kSecAttrComment as String] = String(key.suffix(4))
        switch SecItemAdd(item as CFDictionary, nil) {
        case errSecSuccess: return .kept
        case errSecMissingEntitlement: return .unavailable
        default: return .failed
        }
    }

    /// The key, for the request about to go out. Nil when there is none.
    static func key(for provider: AIProvider) -> String? {
        if Store.testing { return rehearsal[account(provider)] }
        var asked = query(provider)
        asked[kSecReturnData as String] = true
        asked[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(asked as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// "••••1a2b" for one that is kept, without reading the key itself.
    static func hint(for provider: AIProvider) -> String? {
        if Store.testing { return rehearsal[account(provider)].map { "••••" + $0.suffix(4) } }
        var asked = query(provider)
        asked[kSecReturnAttributes as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(asked as CFDictionary, &found) == errSecSuccess,
              let attributes = found as? [String: Any]
        else { return nil }
        return "••••" + (attributes[kSecAttrComment as String] as? String ?? "")
    }

    static func forget(_ provider: AIProvider) {
        defer { NotificationCenter.default.post(name: changed, object: nil) }
        if Store.testing { rehearsal[account(provider)] = nil; return }
        SecItemDelete(query(provider) as CFDictionary)
    }

    /// Every key of Moyur's AI, one kept for an address no longer in use
    /// included.
    static func forgetAll() {
        defer { NotificationCenter.default.post(name: changed, object: nil) }
        if Store.testing { rehearsal = [:]; return }
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecUseDataProtectionKeychain as String: true,
                       kSecAttrService as String: service] as CFDictionary)
    }
}
