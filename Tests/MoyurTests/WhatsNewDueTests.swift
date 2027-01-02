import XCTest
@testable import Moyur

/// When the What's New card comes up by itself (WhatsNew.due).
final class WhatsNewDueTests: XCTestCase {
    private func due(_ seen: String?, welcoming: Bool = false, welcomed: Bool = true) -> [Bool] {
        let answer = WhatsNew.due(seen: seen, version: "1.10.0", welcoming: welcoming, welcomed: welcomed)
        return [answer.due, answer.seen]
    }

    func testAfterAnUpdateOnce() {
        XCTAssertEqual(due("1.9.0"), [true, true])
        XCTAssertEqual(due(nil), [true, true], "from a version that kept no line")
        XCTAssertEqual(due("1.10.0"), [false, false])
    }

    /// The welcome says what Moyur is, so a new install has nothing new.
    func testANewInstallHasSeenIt() {
        XCTAssertEqual(due(nil, welcoming: true, welcomed: false), [false, true])
    }

    /// An update that brings a new welcome: the card waits for the end of
    /// it, and for the next launch if the welcome was left unfinished.
    func testAWelcomeAfterAnUpdateDoesNotUseItUp() {
        XCTAssertEqual(due("1.9.0", welcoming: true), [false, false])
        XCTAssertEqual(due("1.9.0"), [true, true])
    }
}
