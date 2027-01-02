import XCTest
@testable import Moyur

/// Today on a new tab and Moyur's own downloads (Moyur 0.3.1): a site's
/// short name, how a file is cut into pieces, which answers are taken over,
/// and the small stores behind them.
@MainActor
final class TodayLanesTests: XCTestCase {
    // MARK: Today

    func testSiteNameFromItsTitle() {
        XCTAssertEqual(Today.name(title: "GitHub: Let\u{2019}s build from here", host: "github.com"), "GitHub")
        XCTAssertEqual(Today.name(title: "YouTube", host: "youtube.com"), "YouTube")
        XCTAssertEqual(Today.name(title: "BBC - Home", host: "bbc.co.uk"), "BBC")
        XCTAssertEqual(Today.name(title: "", host: "example.com"), "Example")
        XCTAssertEqual(Today.name(title: "", host: "en.wikipedia.org"), "Wikipedia")
        XCTAssertEqual(Today.name(title: "GitHub: Let\u{2019}s build from here, together", host: "github.com"), "GitHub")
    }

    func testSiteNameNeverShowsWhatElseIsInTheTitle() {
        // An address in the title isn't the site's name: the host stands in
        // for it, by the word that tells it from the site's other addresses.
        XCTAssertEqual(Today.name(title: "Inbox (3) - someone@gmail.com - Gmail", host: "mail.google.com"), "Mail")
    }

    func testHostDropsWWW() {
        XCTAssertEqual(Today.host(of: URL(string: "https://www.Example.com/a")!), "example.com")
    }

    func testPlanDropsWhatDoesNotFit() {
        // Room for the sites only: the cards go first, then a row of sites.
        let full = Today.plan(sites: 8, cards: 2, foot: true, room: 1000)
        XCTAssertTrue(full.cards)
        XCTAssertEqual(full.sites, 8)
        let tight = Today.plan(sites: 8, cards: 2, foot: true, room: Today.sitesHeight(8) + Today.parting + Today.footHeight)
        XCTAssertFalse(tight.cards)
        XCTAssertEqual(tight.sites, 8)
        let tiny = Today.plan(sites: 8, cards: 2, foot: true, room: Today.tileHeight)
        XCTAssertEqual(Today.cardHeight(rows: 3), 118, "three rows")
        XCTAssertLessThan(Today.cardHeight(rows: 1), Today.cardHeight(rows: 2), "a card is as tall as its rows")
        XCTAssertEqual(tiny.sites, Today.columns)
        XCTAssertFalse(tiny.foot)
    }

    func testHalfReadAddressDropsTheFragment() {
        XCTAssertEqual(HalfRead.address(URL(string: "https://a.example/post#comments")!), "https://a.example/post")
    }

    func testBlockedDayKey() {
        var parts = DateComponents()
        parts.year = 2026; parts.month = 12; parts.day = 5; parts.hour = 10
        let date = Calendar.current.date(from: parts)!
        XCTAssertEqual(BlockedTally.day(date), "2026-12-05")
    }

    // MARK: Lanes

    func testPlanCoversTheFileOnceInOrder() {
        let total: Int64 = 10 * 1024 * 1024 + 7
        let pieces = LaneJob.plan(total, count: 4)
        XCTAssertEqual(pieces.count, 4)
        XCTAssertEqual(pieces.first?.start, 0)
        XCTAssertEqual(pieces.last?.end, total - 1)
        for (a, b) in zip(pieces, pieces.dropFirst()) { XCTAssertEqual(a.end + 1, b.start) }
        XCTAssertEqual(pieces.reduce(0) { $0 + $1.left }, total)
    }

    func testSmallFileIsOnePiece() {
        let pieces = LaneJob.plan(Lanes.leastPiece + 10, count: 8)
        XCTAssertEqual(pieces.count, 1)
        XCTAssertEqual(pieces[0].end, Lanes.leastPiece + 9)
    }

    private func answer(_ headers: [String: String], status: Int = 200, url: String = "https://files.example/big.zip") -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: url)!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    func testTakesOnlyBigRangedPlainGets() {
        let saved = Store.settings.object(forKey: Lanes.connectionsKey)
        defer { Store.settings.set(saved, forKey: Lanes.connectionsKey) }
        Store.settings.removeObject(forKey: Lanes.connectionsKey)
        let get = URLRequest(url: URL(string: "https://files.example/big.zip")!)
        let big = ["Accept-Ranges": "bytes", "Content-Length": "\(8 << 20)"]
        XCTAssertTrue(Lanes.takes(answer(big), request: get))
        XCTAssertFalse(Lanes.takes(answer(["Content-Length": "\(8 << 20)"]), request: get), "no ranges")
        XCTAssertFalse(Lanes.takes(answer(["Accept-Ranges": "bytes", "Content-Length": "1000"]), request: get), "small")
        XCTAssertFalse(Lanes.takes(answer(["Accept-Ranges": "bytes"]), request: get), "no size")
        XCTAssertFalse(Lanes.takes(answer(big.merging(["Content-Encoding": "gzip"]) { $1 }), request: get), "encoded")
        XCTAssertFalse(Lanes.takes(answer(big, status: 206), request: get))
        XCTAssertFalse(Lanes.takes(answer(big, url: "ftp://files.example/big.zip"), request: get))
        var post = get
        post.httpMethod = "POST"
        XCTAssertFalse(Lanes.takes(answer(big), request: post), "a form's download")
        XCTAssertFalse(Lanes.takes(answer(big), request: nil))
        Store.settings.set(0, forKey: Lanes.connectionsKey)
        XCTAssertFalse(Lanes.takes(answer(big), request: get), "Off")
    }

    func testConnectionsDefaultToFour() {
        let saved = Store.settings.object(forKey: Lanes.connectionsKey)
        defer { Store.settings.set(saved, forKey: Lanes.connectionsKey) }
        Store.settings.removeObject(forKey: Lanes.connectionsKey)
        XCTAssertEqual(Lanes.connections, 4)
        Store.settings.set(3, forKey: Lanes.connectionsKey)
        XCTAssertEqual(Lanes.connections, 4, "only 1, 2, 4, 8 or Off")
        Store.settings.set(8, forKey: Lanes.connectionsKey)
        XCTAssertEqual(Lanes.connections, 8)
    }

    func testSavedJobKeepsNoCookie() throws {
        let job = LaneJob(saved: .init(
            id: UUID(), url: URL(string: "https://files.example/big.zip")!, headers: ["Referer": "https://files.example/"],
            name: "big.zip", destination: URL(fileURLWithPath: "/tmp/big.zip"), total: 4 << 20, etag: "\"a\"", modified: nil,
            pieces: LaneJob.plan(4 << 20, count: 2), state: .paused, space: nil, profile: UUID(), source: nil,
            added: Date(), problem: nil))
        let data = try JSONEncoder().encode(job.saved)
        let text = String(decoding: data, as: UTF8.self).lowercased()
        XCTAssertFalse(text.contains("cookie"))
        XCTAssertTrue(job.part.lastPathComponent == "big.zip.moyurpart")
    }
}
