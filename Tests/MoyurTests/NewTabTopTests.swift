import XCTest
@testable import Moyur

/// Moyur's tab column (version A): New tab at the top, its tab just under
/// it with After current; the tools a row each in the foot.
@MainActor
final class NewTabTopTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        TestWorld.enter()
    }

    private var restore: (() -> Void)?

    override func tearDown() async throws {
        restore?()
        try await super.tearDown()
    }

    private func browser(sidebar: Bool, icons: Bool = false, place: NewTabPlace) -> Browser {
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.sideIcons, prefs.newTabPlace)
        restore = { (prefs.sidebar, prefs.sideIcons, prefs.newTabPlace) = before }
        prefs.sidebar = sidebar
        prefs.sideIcons = icons
        prefs.newTabPlace = place
        let browser = Browser(record: WindowRecord())
        for word in ["one", "two", "three"] {
            if browser.tabs.last?.isBlank == false {
                let tab = Tab(configuration: Web.configuration(space: browser.spaceID))
                browser.insert(tab, at: browser.tabs.count)
            }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(word)")!, title: word)
        }
        return browser
    }

    func testWithTabsDownTheSideNewTabsTabComesFirst() {
        let b = browser(sidebar: true, place: .next)
        XCTAssertEqual(b.placeForFront(), b.pinnedCount, "under New tab, after the pins")
        b.pin(b.tabs[2])
        XCTAssertEqual(b.placeForFront(), 1, "after the pin")
    }

    func testAcrossTheTopOrAsIconsItStaysAtTheEnd() {
        XCTAssertEqual(browser(sidebar: false, place: .next).placeForFront(), 3)
        restore?()
        XCTAssertEqual(browser(sidebar: true, icons: true, place: .next).placeForFront(), 3)
    }

    func testBottomAndTopStillMeanWhatTheySay() {
        XCTAssertEqual(browser(sidebar: true, place: .end).placeForFront(), 3)
        restore?()
        XCTAssertEqual(browser(sidebar: false, place: .top).placeForFront(), 0)
    }

    func testTheToolRowsHeight() {
        let prefs = Shared.prefs
        let n = ColumnTools.count(prefs)
        XCTAssertEqual(n, (prefs.bookmarksDoorShown ? 1 : 0) + DockStore.shared.toolsWithTabs(prefs).count)
        if n > 0 {
            XCTAssertEqual(ColumnTools.height(prefs), CGFloat(n) * prefs.sideRow + CGFloat(n - 1) * 2 + ColumnTools.under)
        }
    }
}
