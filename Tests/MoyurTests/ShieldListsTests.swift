import CryptoKit
import WebKit
import XCTest
@testable import Moyur

/// Shield's community lists and feed (Moyur 0.3.0): a chunk with Moyur's own
/// rules after it, a chunk whose bytes aren't the manifest's, the real
/// chunks compiled by WebKit (when build/ShieldLists is there), and the
/// feed's signature.
@MainActor
final class ShieldListsTests: XCTestCase {
    private var folder: URL!

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("moyur-lists-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    private func chunk(_ name: String, _ body: String) -> ShieldLists.Chunk {
        let data = Data(body.utf8)
        try? data.write(to: folder.appendingPathComponent(name))
        return .init(file: name, rules: 1, sha256: ShieldLists.hex(SHA256.hash(data: data)))
    }

    func testMoyursOwnRulesGoLast() throws {
        let c = chunk("a.json", #"[{"action":{"type":"block"},"trigger":{"url-filter":"ads"}}]"#)
        let tail = Data(#"[{"action":{"type":"ignore-previous-rules"},"trigger":{"url-filter":"pay"}}]"#.utf8)
        let source = try XCTUnwrap(ShieldLists.source(of: c, in: folder, tail: tail))
        let rules = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(source.json.utf8)) as? [[String: Any]])
        XCTAssertEqual(rules.count, 2)
        XCTAssertEqual((rules[1]["action"] as? [String: String])?["type"], "ignore-previous-rules")
        XCTAssertTrue(source.identifier.hasPrefix("moyur-lists-"))
        let other = try XCTUnwrap(ShieldLists.source(of: c, in: folder, tail: Data("[]".utf8)))
        XCTAssertNotEqual(source.identifier, other.identifier, "a new tail is a new compiled list")
        XCTAssertEqual(try JSONSerialization.jsonObject(with: Data(other.json.utf8)) as? [Any] as? NSArray, try JSONSerialization.jsonObject(with: Data(#"[{"action":{"type":"block"},"trigger":{"url-filter":"ads"}}]"#.utf8)) as? NSArray)
    }

    func testAChunkThatIsntTheManifestsIsLeftOut() {
        var c = chunk("b.json", "[]")
        c = .init(file: c.file, rules: 0, sha256: String(repeating: "0", count: 64))
        XCTAssertNil(ShieldLists.source(of: c, in: folder, tail: Data("[]".utf8)))
        XCTAssertNil(ShieldLists.source(of: .init(file: "missing.json", rules: 0, sha256: ""), in: folder, tail: Data("[]".utf8)))
    }

    func testShieldsTailCoversPaymentsAndYouTubesTest() throws {
        let tail = Shield(store: nil).tail
        let filters = tail.compactMap { ($0["trigger"] as? [String: Any])?["url-filter"] as? String }
        XCTAssertTrue(filters.contains(Shield.networkFilter(for: "razorpay.com")))
        XCTAssertTrue(filters.contains { $0.contains("ad_status") })
        XCTAssertTrue(tail.allSatisfy { ($0["action"] as? [String: String])?["type"] == "ignore-previous-rules" })
    }

    /// The chunks build.sh made, as WebKit compiles them with Moyur's own
    /// rules after each. Skipped when they haven't been made.
    func testTheBuiltChunksCompile() throws {
        let built = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("build/ShieldLists")
        guard let manifest = ShieldLists.readManifest(in: built) else { throw XCTSkip("no build/ShieldLists yet") }
        XCTAssertGreaterThan(manifest.chunks.reduce(0) { $0 + $1.rules }, 20_000)
        XCTAssertTrue(manifest.chunks.allSatisfy { $0.rules <= 30_000 })
        let store = try XCTUnwrap(WKContentRuleListStore(url: folder))
        let tail = try JSONSerialization.data(withJSONObject: Shield(store: nil).tail, options: [.sortedKeys])
        for chunk in manifest.chunks {
            let source = try XCTUnwrap(ShieldLists.source(of: chunk, in: built, tail: tail), chunk.file)
            let done = expectation(description: chunk.file)
            store.compileContentRuleList(forIdentifier: source.identifier, encodedContentRuleList: source.json) { list, error in
                XCTAssertNotNil(list, "\(chunk.file): \(error?.localizedDescription ?? "")")
                done.fulfill()
            }
            wait(for: [done], timeout: 60)
        }
    }

    func testTheFeedIsTakenOnlySigned() throws {
        let key = Curve25519.Signing.PrivateKey()
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
        let data = Data(#"{"breaks":["shop.example.com"],"issued":"2026-12-05T10:00:00Z","youtubeKeys":["adPlacements"]}"#.utf8)
        let signature = try key.signature(for: data).base64EncodedString()
        let feed = try XCTUnwrap(ShieldFeed.verified(data, signature: signature, key: publicKey))
        XCTAssertEqual(feed.breaks, ["shop.example.com"])
        XCTAssertEqual(feed.youtubeKeys, ["adPlacements"])
        var changed = data
        changed[changed.count - 3] = UInt8(ascii: "X")
        XCTAssertNil(ShieldFeed.verified(changed, signature: signature, key: publicKey), "a changed feed is refused")
        XCTAssertNil(ShieldFeed.verified(data, signature: signature), "and one signed by another key")
        XCTAssertNil(ShieldFeed.verified(data, signature: "not base64", key: publicKey))
    }

    func testTheBuiltInFeedKeyIsAKey() {
        XCTAssertNotNil(Data(base64Encoded: ShieldFeed.publicKey).flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) })
    }
}
