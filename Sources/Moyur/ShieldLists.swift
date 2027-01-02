import CryptoKit
import WebKit

// Shield's community lists and its feed (Moyur 0.3.0).
//
// The lists: EasyList and EasyPrivacy, converted for WebKit when the app is
// built (scripts/shield_lists.py), checked by WebKit there
// (scripts/shield_check.swift) and shipped as chunks of at most 30,000 rules
// in Contents/Resources/ShieldLists, beside a manifest with each one's
// SHA-256. Shield's own list goes on first and is what the first pages wait
// for; these are compiled after it, in the background, once per version
// (WebKit keeps them compiled between launches, under an identifier made
// from their hash), and then added to every tab at once. One that won't
// compile, or whose bytes aren't the manifest's, is left out and the others
// still go on: never the whole of Shield.
//
// An exception in a rule list reaches only the rules before it in that same
// list, so each chunk gets Moyur's own few at its end (`Shield.tail`): the
// payment pages Shield leaves alone, and YouTube's one-line blocker test.
//
// The feed: a small signed JSON beside the app's update feed, read once a
// day, that can add to the sites Shield leaves alone and change what
// YouTubeAds looks for, so a change at YouTube is answered without a
// release. Signed with Ed25519 (the key stays on the developer's Mac,
// scripts/shield_feed.swift); one that isn't signed by it, or is older than
// the one Moyur has, is ignored, quietly, as is a missing one.

@MainActor
final class ShieldLists {
    static let shared = ShieldLists()

    struct Chunk: Codable, Equatable {
        let file: String
        let rules: Int
        let sha256: String
    }

    struct Source: Codable {
        let name: String
        let version: String
    }

    struct Manifest: Codable {
        let format: Int
        let chunks: [Chunk]
        let sources: [Source]
    }

    /// Where the chunks are: inside the app, or a test's folder.
    nonisolated(unsafe) static var folder: URL? = Bundle.main.resourceURL?.appendingPathComponent("ShieldLists", isDirectory: true)

    static let prefix = "moyur-lists-"

    private(set) var lists: [WKContentRuleList] = []
    private(set) var rules = 0
    private(set) var failed: [String] = []
    private(set) var manifest: Manifest?
    private(set) var seconds: Double = 0
    private var running = false

    /// The manifest, if the app has the lists.
    static func readManifest(in folder: URL?) -> Manifest? {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")) else { return nil }
        return try? JSONDecoder().decode(Manifest.self, from: data)
    }

    /// A chunk's rules with Moyur's own after them, as WebKit will read
    /// them; nil when the file isn't the one the manifest names.
    nonisolated static func source(of chunk: Chunk, in folder: URL, tail: Data) -> (json: String, identifier: String)? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(chunk.file)),
              hex(SHA256.hash(data: data)) == chunk.sha256,
              data.last == UInt8(ascii: "]")
        else { return nil }
        var joined = data.dropLast()
        if tail.count > 2 {
            if joined.count > 1 { joined.append(UInt8(ascii: ",")) }
            joined.append(tail.dropFirst())
        } else {
            joined.append(UInt8(ascii: "]"))
        }
        let whole = Data(joined)
        let identifier = prefix + String(hex(SHA256.hash(data: whole)).prefix(32))
        return (String(decoding: whole, as: UTF8.self), identifier)
    }

    nonisolated static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Compiles (or finds, already compiled) every chunk, then hands the
    /// ones that worked to `done`. Again with a new tail when the feed
    /// changes what goes last.
    func prepare(store: WKContentRuleListStore, tail: [[String: Any]], done: @escaping ([WKContentRuleList]) -> Void) {
        guard !running, let folder = ShieldLists.folder, let manifest = ShieldLists.readManifest(in: folder) else { return }
        guard let tailData = try? JSONSerialization.data(withJSONObject: tail, options: [.sortedKeys]) else { return }
        running = true
        self.manifest = manifest
        let started = Date()
        var compiled: [Int: WKContentRuleList] = [:]
        var failures: [String] = []
        var left = manifest.chunks.count
        var keep: Set<String> = []

        func finished() {
            left -= 1
            guard left == 0 else { return }
            running = false
            let ordered = manifest.chunks.indices.compactMap { compiled[$0] }
            lists = ordered
            rules = manifest.chunks.indices.filter { compiled[$0] != nil }.reduce(0) { $0 + manifest.chunks[$1].rules }
            failed = failures
            seconds = Date().timeIntervalSince(started)
            done(ordered)
            // Earlier versions' compiled lists, and nothing of anyone else's.
            store.getAvailableContentRuleListIdentifiers { identifiers in
                for old in identifiers ?? [] where old.hasPrefix(ShieldLists.prefix) && !keep.contains(old) {
                    store.removeContentRuleList(forIdentifier: old) { _ in }
                }
            }
        }

        guard left > 0 else {
            left = 1
            finished()
            return
        }
        for (index, chunk) in manifest.chunks.enumerated() {
            DispatchQueue.global(qos: .utility).async {
                let source = ShieldLists.source(of: chunk, in: folder, tail: tailData)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let source else {
                            failures.append(chunk.file)
                            return finished()
                        }
                        keep.insert(source.identifier)
                        store.lookUpContentRuleList(forIdentifier: source.identifier) { found, _ in
                            MainActor.assumeIsolated {
                                if let found {
                                    compiled[index] = found
                                    return finished()
                                }
                                store.compileContentRuleList(forIdentifier: source.identifier, encodedContentRuleList: source.json) { list, _ in
                                    MainActor.assumeIsolated {
                                        if let list { compiled[index] = list } else { failures.append(chunk.file) }
                                        finished()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - the feed

struct ShieldFeed: Codable, Equatable {
    /// When it was signed; an older one than Moyur has is never taken.
    let issued: Date
    /// Sites where blocking breaks the page (checkouts first), added to
    /// Shield's own.
    var breaks: [String]?
    /// What YouTubeAds takes out of the player's data, and where.
    var youtubeKeys: [String]?
    var youtubeHosts: [String]?

    /// The key the feed is signed with (its public half).
    static let publicKey = "lWs3XJ9VeM7c7rt2aBgM0IwWpY19VYFcbThxUopGYc8="

    static var address: URL? {
        if Store.testing {
            return Store.settings.string(forKey: "test.shieldFeed").flatMap(URL.init(string:))
        }
        return URL(string: "https://moyur.saswatasg.com/shield/feed.json")
    }

    static var saved: URL { Store.folder.appendingPathComponent("shield-feed.json") }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// The feed in `data`, if `signature` (base64) is the feed key's.
    static func verified(_ data: Data, signature: String, key: String = publicKey) -> ShieldFeed? {
        guard let keyData = Data(base64Encoded: key),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let sig = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines)),
              publicKey.isValidSignature(sig, for: data)
        else { return nil }
        return try? decoder.decode(ShieldFeed.self, from: data)
    }
}

@MainActor
final class ShieldFeedReader {
    static let shared = ShieldFeedReader()
    private(set) var current: ShieldFeed?
    private var timer: Timer?
    private let lastKey = "shield.feed.checked"

    /// The one Moyur had last time, then a look for a newer one, once a
    /// day, checked every six hours.
    func start() {
        if let data = try? Data(contentsOf: ShieldFeed.saved),
           let sig = try? String(contentsOf: ShieldFeed.saved.appendingPathExtension("sig"), encoding: .utf8),
           let feed = ShieldFeed.verified(data, signature: sig) {
            use(feed)
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            MainActor.assumeIsolated { ShieldFeedReader.shared.check() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (Store.testing ? 0.5 : 30)) { [weak self] in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    func check(force: Bool = false) {
        guard let address = ShieldFeed.address else { return }
        let last = Store.settings.double(forKey: lastKey)
        guard force || Store.testing || Date().timeIntervalSince1970 - last > 24 * 3600 else { return }
        Store.settings.set(Date().timeIntervalSince1970, forKey: lastKey)
        // By the proxy or VPN that pages go by (Proxy.swift).
        let session = ProxyNetwork.kept("shieldFeed") {
            let configuration = URLSessionConfiguration.ephemeral
            ProxyNetwork.stamp(configuration)
            return URLSession(configuration: configuration)
        }
        session.dataTask(with: address) { data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            session.dataTask(with: address.appendingPathExtension("sig")) { sig, response, _ in
                guard let sig, (response as? HTTPURLResponse)?.statusCode == 200,
                      let text = String(data: sig, encoding: .utf8),
                      let feed = ShieldFeed.verified(data, signature: text)
                else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { ShieldFeedReader.shared.take(feed, data: data, signature: text) }
                }
            }.resume()
        }.resume()
    }

    func take(_ feed: ShieldFeed, data: Data, signature: String) {
        if let current, feed.issued <= current.issued { return }
        try? FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true)
        try? data.write(to: ShieldFeed.saved, options: .atomic)
        try? signature.write(to: ShieldFeed.saved.appendingPathExtension("sig"), atomically: true, encoding: .utf8)
        use(feed)
    }

    private func use(_ feed: ShieldFeed) {
        current = feed
        if let keys = feed.youtubeKeys, !keys.isEmpty { YouTubeAds.keys = keys }
        if let hosts = feed.youtubeHosts, !hosts.isEmpty { YouTubeAds.hosts = hosts }
        if let breaks = feed.breaks { Shield.shared.learn(breaks: Set(breaks)) }
    }
}
