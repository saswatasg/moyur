import XCTest
@testable import Moyur

/// Choosing what comes over (ImportPicks.swift): a list's keys, and what a
/// pick leaves of bookmarks, history, passwords, open tabs and spaces.
final class ImportPicksTests: XCTestCase {
    private let marks: [Bookmark] = [
        .site("Loose", URL(string: "https://loose.example/")!),
        .folder("News", [.site("Paper", URL(string: "https://paper.example/")!),
                         .site("Radio", URL(string: "https://radio.example/")!)]),
        .folder("Empty", []),
    ]

    func testEverythingTickedKeepsEverything() {
        XCTAssertEqual(ImportLists.pruned(marks, ImportPick()), marks)
    }

    func testBookmarkKeysFollowWhereEachStands() {
        let rows = ImportLists.rows(bookmarks: marks)
        XCTAssertEqual(rows.map(\.id), ["b/0", "b/1", "b/2"])
        XCTAssertEqual(rows[1].children.map(\.id), ["b/1/0", "b/1/1"])
        // A folder is picked through its links; an empty one is its own.
        XCTAssertEqual(rows.leaves, ["b/0", "b/1/0", "b/1/1", "b/2"])
        XCTAssertEqual(rows.chosen(by: ImportPick(leftOut: ["b/1/0"])), 3)
    }

    func testAFolderStaysWhileAnythingInItDoes() {
        let one = ImportLists.pruned(marks, ImportPick(leftOut: ["b/1/0"]))
        XCTAssertEqual(one.map(\.title), ["Loose", "News", "Empty"])
        XCTAssertEqual(one[1].children?.map(\.title), ["Radio"])

        let none = ImportLists.pruned(marks, ImportPick(leftOut: ["b/1/0", "b/1/1", "b/2"]))
        XCTAssertEqual(none.map(\.title), ["Loose"])
    }

    func testHistoryBySiteBusiestFirst() {
        let now = Date()
        let places = [
            Chromium.Place(url: URL(string: "https://www.rare.example/")!, title: "", count: 1, last: now),
            Chromium.Place(url: URL(string: "https://busy.example/a")!, title: "", count: 5, last: now),
            Chromium.Place(url: URL(string: "https://busy.example/b")!, title: "", count: 2, last: now),
        ]
        let rows = ImportLists.rows(places: places)
        XCTAssertEqual(rows.map(\.title), ["busy.example", "rare.example"])
        XCTAssertEqual(rows.first?.detail, "2 pages")
        XCTAssertEqual(ImportLists.pruned(places, ImportPick(leftOut: ["h:rare.example"])).count, 2)
    }

    func testPasswordsLeftOutBySite() {
        let found = Chromium.Found(logins: [
            Login(host: "bank.example", user: "me", password: "a", used: nil, clear: false),
            Login(host: "mail.example", user: "me", password: "b", used: nil, clear: false),
        ], never: ["https://www.spam.example/"])
        let kept = ImportLists.pruned(found, ImportPick(leftOut: ["p:bank.example", "p:spam.example"]))
        XCTAssertEqual(kept.logins.map(\.host), ["mail.example"])
        XCTAssertEqual(kept.never, [])
        XCTAssertEqual(ImportLists.leftOutHosts(ImportPick(leftOut: ["p:bank.example", "h:other.example"])), ["bank.example"])
    }

    func testPasswordSitesFromAFile() {
        let csv = "name,url,username,password\nBank,https://www.bank.example/login,me,a\nMail,https://mail.example/,me,b\nNone,https://none.example/,me,\n"
        let rows = ImportLists.passwordRows(csv: [csv])
        XCTAssertEqual(rows.map(\.title), ["bank.example", "mail.example"])
    }

    func testOpenTabsByWindowAndTheirGroups() {
        let token = SessionImport.Token(high: 1, low: 2)
        var session = SessionImport.Snapshot()
        session.windows = [
            [SessionImport.Tab(url: URL(string: "https://a.example/")!, title: "A", pinned: false, group: token),
             SessionImport.Tab(url: URL(string: "https://b.example/")!, title: "B", pinned: false, group: nil)],
            [SessionImport.Tab(url: URL(string: "https://c.example/")!, title: "C", pinned: false, group: nil)],
        ]
        session.groups = [token: SessionImport.Group(title: "Work", collapsed: false)]
        let rows = ImportLists.rows(session: session)
        XCTAssertEqual(rows.map(\.title), ["Window 1", "Window 2"])
        XCTAssertEqual(rows[0].children.first?.detail.hasPrefix("Work · "), true)

        let kept = ImportLists.pruned(session, ImportPick(leftOut: ["t:0/0", "t:1/0"]))
        XCTAssertEqual(kept.windows.map { $0.map(\.title) }, [["B"]])
        XCTAssertTrue(kept.groups.isEmpty, "a group with no tab left goes with them")
        XCTAssertEqual(kept.found, 1)
    }

    func testSpacesAndTheirFavourites() {
        let item = ArcSidebar.Item(title: "Pin", url: URL(string: "https://pin.example/")!)
        let sidebar = ArcSidebar(
            favorites: [item],
            spaces: [ArcSidebar.Space(name: "Home", emoji: nil, symbol: "house", profile: "Default", pinned: [.item(item)]),
                     ArcSidebar.Space(name: "Work", emoji: nil, symbol: "briefcase", profile: "Default", pinned: [])])
        let rows = ImportLists.rows(sidebar: sidebar, favourites: "Favourites")
        XCTAssertEqual(rows.map(\.title), ["Favourites", "Home", "Work"])
        let kept = ImportLists.pruned(sidebar, ImportPick(leftOut: ["s:favorites", "s:0"]))
        XCTAssertEqual(kept.spaces.map(\.name), ["Work"])
        XCTAssertTrue(kept.favorites.isEmpty)
    }

    func testExtensionsByName() {
        let ids = ["bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"]
        let rows = ImportLists.rows(extensions: ids, names: [ids[0]: "Zebra", ids[1]: "Apple"])
        XCTAssertEqual(rows.map(\.title), ["Apple", "Zebra"])
        XCTAssertEqual(ImportLists.pruned(extensions: ids, ImportPick(leftOut: ["e:\(ids[0])"])), [ids[1]])
    }
}
