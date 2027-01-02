import AppKit
import SwiftUI
import XCTest
@testable import Moyur

/// The bookmark folder called Home: its sites by their saved titles, sixteen
/// at most, first on a blank tab's Today.
@MainActor
final class HomeGridTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func site(_ title: String) -> Bookmark { .site(title, URL(string: "https://\(title.lowercased()).example/")!) }

    func testHomeSitesAreTheTopLevelHomeFoldersPages() {
        _ = NSApplication.shared
        let list = Bookmarks(file: "home-grid-test.json")
        defer { list.retire() }

        list.adopt([site("Elsewhere")])
        XCTAssertTrue(list.homeSites.isEmpty, "no Home folder, no grid")

        let many = (0..<20).map { site("S\($0)") }
        list.adopt([.folder("Work", [.folder("Home", [site("Nested")])]),
                    .folder(" home ", [site("A"), .folder("Sub", [site("Deep")]), site("B")] + many)])
        XCTAssertEqual(list.homeSites.prefix(2).map(\.title), ["A", "B"], "any case, top level only, pages only")
        XCTAssertEqual(list.homeSites.count, 16, "four rows of four")

        list.adopt([.folder("Home", [site("A")])])
        XCTAssertEqual(list.homeSites.map(\.label), ["A"], "a change to the list shows at once")
    }

    /// Today (0.3.1) stands under the field of a blank tab only: not once
    /// the tab has a page, not with the switch off; with Site tiles on, the
    /// tiles stand there instead.
    func testTodayIsDrawnOnABlankTabOnly() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let saved = browser.bookmarks.roots
        defer { browser.bookmarks.adopt(saved); browser.closeAll() }
        let was = (browser.prefs.homeGrid, browser.prefs.homeTiles)
        defer { browser.prefs.homeGrid = was.0; browser.prefs.homeTiles = was.1 }
        browser.prefs.homeGrid = true
        browser.prefs.homeTiles = false

        browser.bookmarks.adopt([.folder("Home", [site("A"), site("B")])])
        XCTAssertEqual(browser.active?.isBlank, true)
        XCTAssertTrue(Today.shows(browser))
        XCTAssertGreaterThan(HomeGrid.height(browser), 0, "drawn for a blank tab")
        browser.prefs.homeGrid = false
        XCTAssertFalse(Today.shows(browser))
        XCTAssertEqual(HomeGrid.height(browser), 0, "gone with the switch off")
        browser.prefs.homeGrid = true
        browser.active?.restore(url: URL(string: "https://example.com/")!, title: "x")
        XCTAssertFalse(Today.shows(browser))
        XCTAssertEqual(HomeGrid.height(browser), 0, "and what lies under it doesn't make room for it (#1381)")
    }

    /// The Home folder's sites come first and kept; what Today says it needs
    /// is what it draws: rows of chips, the cards, the line at its foot.
    func testTodayHeightIsWhatItDraws() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let saved = browser.bookmarks.roots
        defer { browser.bookmarks.adopt(saved); browser.closeAll() }
        let was = (browser.prefs.homeGrid, browser.prefs.homeTiles)
        defer { browser.prefs.homeGrid = was.0; browser.prefs.homeTiles = was.1 }
        browser.prefs.homeGrid = true
        browser.prefs.homeTiles = false
        browser.bookmarks.adopt([.folder("Home", (0..<5).map { site("S\($0)") })])
        guard let tab = browser.active else { return XCTFail("no tab") }
        let history = browser.history(of: tab)
        let sites = Today.sites(browser, history: history)
        XCTAssertEqual(sites.prefix(5).map(\.name), (0..<5).map { "S\($0)" }, "the Home folder first")
        XCTAssertTrue(sites.prefix(5).allSatisfy { $0.pinned != nil })
        XCTAssertLessThanOrEqual(sites.count, Today.most)
        let cards = Today.cards(browser, history: history)
        let plan = Today.plan(sites: sites.count, cards: cards.count, rows: cards.map(\.rows.count).max() ?? 0,
                              foot: Today.foot(sites: sites.count, blocked: BlockedTally.shared.week), room: nil)
        XCTAssertEqual(HomeGrid.height(browser), plan.height)
        XCTAssertEqual(Today.sitesHeight(6), Today.tileHeight, "one row of six")
        XCTAssertEqual(Today.sitesHeight(12), 2 * Today.tileHeight + Today.gap, "two rows and the gap between")
        XCTAssertEqual(Today.plan(sites: 0, cards: 0, foot: Today.foot(sites: 0, blocked: 0), room: nil).height, 0,
                       "nothing to show, nothing drawn, not even the foot")
    }
}
