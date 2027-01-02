import AppKit
import XCTest
@testable import Moyur

/// The page as a card goes edge to edge when the window fills the screen
/// (#607).
@MainActor
final class CardFullScreenTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testNoCardInFullScreen() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let prefs = browser.prefs
        let saved = (prefs.sidebar, prefs.cards)
        defer { prefs.sidebar = saved.0; prefs.cards = saved.1 }
        prefs.sidebar = true
        prefs.cards = true

        browser.fullScreen = false
        XCTAssertTrue(browser.asCards, "A card in a window")
        browser.fullScreen = true
        XCTAssertFalse(browser.asCards, "Edge to edge in full screen")
        browser.fullScreen = false
        prefs.cards = false
        XCTAssertFalse(browser.asCards, "Edge to edge chosen: never a card")
        prefs.cards = true
        prefs.sidebar = false
        XCTAssertTrue(browser.asCards, "Tabs across the top: a card as beside the column")
    }
}
