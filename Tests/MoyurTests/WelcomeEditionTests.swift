import XCTest
@testable import Moyur

/// The welcome shows once more after an update that brings a new one
/// (WelcomePanel.edition): to everyone who last saw an older one, or none,
/// and never again once this one is walked through.
final class WelcomeEditionTests: XCTestCase {
    func testSomeoneWelcomedBeforeEditionsSeesItOnce() {
        XCTAssertTrue(WelcomePanel.due(seen: 0, edition: 2))
    }

    func testAnOlderEditionIsDue() {
        XCTAssertTrue(WelcomePanel.due(seen: 1, edition: 2))
    }

    func testTheSameEditionIsNotDueAgain() {
        XCTAssertFalse(WelcomePanel.due(seen: 2, edition: 2))
    }

    func testANewerOneSeenIsNotDue() {
        // A Mac that ran a later Moyur and went back to this one.
        XCTAssertFalse(WelcomePanel.due(seen: 3, edition: 2))
    }

    func testThisReleaseRaisesTheEdition() {
        XCTAssertGreaterThanOrEqual(WelcomePanel.edition, 2)
    }
}
