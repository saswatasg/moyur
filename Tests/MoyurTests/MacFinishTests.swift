import XCTest
@testable import Moyur

/// Moyur 1.4's pure pieces: saved groups merging, Tidy Tabs' names, web
/// apps' launcher addresses, Send Tab's outboxes and the recorder's sizes.
final class MacFinishTests: XCTestCase {
    func testSavedGroupsNewerCopyWins() {
        let id = UUID()
        let old = SavedGroup(id: id, name: "Old", colour: 1, saved: Date(timeIntervalSince1970: 100),
                             pages: [.init(url: "https://a.example", title: "A")])
        let new = SavedGroup(id: id, name: "New", colour: 2, saved: Date(timeIntervalSince1970: 200), pages: [])
        XCTAssertEqual(SavedGroupsMerge.merge([old], [new]).first?.name, "New")
        XCTAssertEqual(SavedGroupsMerge.merge([new], [old]).first?.name, "New")
        let other = SavedGroup(name: "Other", colour: nil, pages: [])
        XCTAssertEqual(SavedGroupsMerge.merge([old], [other]).count, 2)
    }

    func testSavedGroupsDropOldRemovalMarkers() {
        let marker = SavedGroup(name: "Gone", colour: nil, saved: Date().addingTimeInterval(-91 * 86_400),
                                pages: [], gone: true)
        XCTAssertTrue(SavedGroupsMerge.merge([marker], []).isEmpty)
        let recent = SavedGroup(name: "Gone", colour: nil, saved: Date(), pages: [], gone: true)
        XCTAssertEqual(SavedGroupsMerge.merge([recent], []).count, 1)
    }

    func testSavedGroupRoundTrips() throws {
        let group = SavedGroup(name: "Trip", colour: 3, saved: Date(timeIntervalSince1970: 1_000),
                               pages: [.init(url: "https://b.example/x", title: "B")])
        let data = try JSONEncoder.moyur.encode(group)
        XCTAssertEqual(try JSONDecoder.moyur.decode(SavedGroup.self, from: data), group)
    }

    func testTidyGroupNames() {
        XCTAssertEqual(Browser.groupName(forSite: "youtube.com"), "YouTube")
        XCTAssertEqual(Browser.groupName(forSite: "github.com"), "GitHub")
        XCTAssertEqual(Browser.groupName(forSite: "example.co.uk"), "Example")
        XCTAssertEqual(Browser.groupName(forSite: "bbc.co.uk"), "BBC")
    }

    func testWebAppAddressRoundTrips() throws {
        let site = try XCTUnwrap(URL(string: "https://mail.example.com/inbox?x=1&y=2#top"))
        let address = try XCTUnwrap(WebApps.address(for: site))
        XCTAssertEqual(address.scheme, "moyur-app")
        XCTAssertEqual(WebApps.site(from: address), site)
        // Only a website comes out of one.
        XCTAssertNil(WebApps.site(from: URL(string: "moyur-app://open?u=file:///etc/passwd")!))
        XCTAssertNil(WebApps.site(from: URL(string: "https://example.com")!))
    }

    func testWebAppFileNamesAndIDs() {
        XCTAssertEqual(WebApps.fileName("Mail: Inbox / Work"), "Mail- Inbox - Work")
        XCTAssertEqual(WebApps.fileName("  ...  "), "Web App")
        XCTAssertEqual(WebApps.stableID("https://a.example"), WebApps.stableID("https://a.example"))
        XCTAssertNotEqual(WebApps.stableID("https://a.example"), WebApps.stableID("https://b.example"))
    }

    func testSentTabsForThisMacOnceAndForAWeek() {
        let now = Date()
        let mine = SentTab(id: "1", to: "me", url: "https://a.example", title: "A", at: now)
        let theirs = SentTab(id: "2", to: "someone", url: "https://b.example", title: "B", at: now)
        let stale = SentTab(id: "3", to: "me", url: "https://c.example", title: "C", at: now.addingTimeInterval(-8 * 86_400))
        XCTAssertEqual(SentTab.forMe([mine, theirs, stale], me: "me", opened: [], now: now).map(\.id), ["1"])
        XCTAssertTrue(SentTab.forMe([mine], me: "me", opened: ["1"], now: now).isEmpty)
        XCTAssertEqual(SentTab.pruned([mine, stale], now: now).map(\.id), ["1"])
    }

    func testRecordingSizesAreEven() {
        XCTAssertEqual(PageRecorder.even(1001.4), 1000)
        XCTAssertEqual(PageRecorder.even(0.3), 2)
        XCTAssertTrue(PageRecorder.fileName(Date()).hasPrefix("Recording "))
        XCTAssertTrue(PageRecorder.fileName(Date()).hasSuffix(".mov"))
    }

    func testPDFSniffing() {
        XCTAssertTrue(PDFMarkup.isPDF(Data("%PDF-1.7\n...".utf8)))
        XCTAssertFalse(PDFMarkup.isPDF(Data("<html>".utf8)))
    }
}
