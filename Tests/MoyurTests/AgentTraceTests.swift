import XCTest
@testable import Moyur

/// What `network` and `console` hide before an agent sees a page's answer
/// (AgentTrace.masked): values under keys named like secrets, whatever
/// their case or spacing, and the card-like numbers AgentActivity masks.
@MainActor
final class AgentTraceTests: XCTestCase {
    func testSecretKeysMasked() {
        let answer = #"{"items":[1,2],"access_token": "abc123","Password":"hunter2","sessionId":"s-9","name":"Chai"}"#
        let masked = AgentTrace.masked(answer)
        XCTAssertFalse(masked.contains("abc123"))
        XCTAssertFalse(masked.contains("hunter2"))
        XCTAssertFalse(masked.contains("s-9"))
        XCTAssertTrue(masked.contains(#""name":"Chai""#), "other values stay")
        XCTAssertTrue(masked.contains(#""access_token": "•••""#))
    }

    func testCardNumbersMasked() {
        XCTAssertFalse(AgentTrace.masked("paid with 4111 1111 1111 1111 today").contains("4111 1111 1111 1111"))
    }

    func testPlainTextUntouched() {
        let text = "hello from page · 2 items"
        XCTAssertEqual(AgentTrace.masked(text), text)
    }
}
