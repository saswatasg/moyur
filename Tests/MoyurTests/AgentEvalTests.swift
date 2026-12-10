import XCTest
@testable import Moyur

/// Where `eval` may run (AgentRules.evalAllows, spec section 10): this
/// Mac's own addresses, and hosts the person added, exactly.
@MainActor
final class AgentEvalTests: XCTestCase {
    private func allows(_ address: String, _ added: [String] = []) -> Bool {
        AgentRules.evalAllows(URL(string: address), added: added)
    }

    func testThisMacsOwnAddresses() {
        XCTAssertTrue(allows("http://localhost:3000/"))
        XCTAssertTrue(allows("http://127.0.0.1:8080/app"))
        XCTAssertTrue(allows("http://127.1.2.3/"))
        XCTAssertTrue(allows("http://[::1]:5173/"))
        XCTAssertTrue(allows("https://app.localhost/"))
        XCTAssertTrue(allows("http://shop.test/"))
        XCTAssertTrue(allows("http://LOCALHOST./"))
    }

    func testEverywhereElseRefused() {
        XCTAssertFalse(allows("https://example.com/"))
        XCTAssertFalse(allows("http://192.168.1.5/"))
        XCTAssertFalse(allows("http://localhost.example.com/"), "a name that only starts like this Mac's")
        XCTAssertFalse(allows("http://test.example.com/"))
        XCTAssertFalse(allows("http://127.0.0.1.example.com/"))
        XCTAssertFalse(allows("file:///tmp/a.html"))
        XCTAssertFalse(allows("about:blank"))
        XCTAssertFalse(AgentRules.evalAllows(nil, added: []))
    }

    func testAddedHostsExactly() {
        let added = ["staging.example.com"]
        XCTAssertTrue(allows("https://staging.example.com/login", added))
        XCTAssertFalse(allows("https://example.com/", added), "not the site it belongs to")
        XCTAssertFalse(allows("https://a.staging.example.com/", added), "nor its subdomains")
        XCTAssertFalse(allows("https://staging.example.com.evil.test.example/", added))
    }

    func testTypedSites() {
        XCTAssertEqual(AgentRules.evalHost("Staging.Example.com"), "staging.example.com")
        XCTAssertEqual(AgentRules.evalHost("https://staging.example.com:8443/path?q=1"), "staging.example.com")
        XCTAssertEqual(AgentRules.evalHost("192.168.1.5"), "192.168.1.5")
        XCTAssertNil(AgentRules.evalHost("com"), "a bare name would read as a whole domain")
        XCTAssertNil(AgentRules.evalHost(""))
        XCTAssertNil(AgentRules.evalHost("two words.com"))
        XCTAssertNil(AgentRules.evalHost("https://user@site.example.com"))
    }
}
