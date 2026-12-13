import Foundation
import XCTest
@testable import Moyur

/// A history taking in slices from another Mac (History.adopt, Sync with
/// iCloud): places merged, removals and a clearing obeyed, and its own
/// removals written down to go the other way.
@MainActor
final class HistorySyncTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var made: [History] = []

    override func tearDown() {
        for history in made {
            Store.settings.removeObject(forKey: "history.gone." + history.name)
            Store.settings.removeObject(forKey: "history.cleared." + history.name)
            history.retire()
        }
        made = []
        super.tearDown()
    }

    /// A history with nothing on disk, read.
    private func history() async throws -> History {
        let history = History(file: "history-sync-test-\(UUID().uuidString).json", read: { _ in nil })
        made.append(history)
        for _ in 0..<200 where !history.ready { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(history.ready)
        return history
    }

    private func entry(_ url: String, _ title: String = "", count: Int = 1, at last: Date) -> HistoryChunk.Entry {
        HistoryChunk.Entry(url: url, title: title, count: count, last: last)
    }

    func testPlacesFromAnotherMacArriveAndMerge() async throws {
        let history = try await history()
        let url = URL(string: "https://example.com/page")!
        history.record(url, title: "Here")
        let later = Date().addingTimeInterval(60)
        history.adopt(HistoryChunk(visits: [
            entry("https://example.com/page", "There", count: 5, at: later),
            entry("https://other.example/", "Other", at: Date()),
        ]))
        let page = try XCTUnwrap(history.everything().first { $0.url == url })
        XCTAssertEqual(page.count, 5, "the larger count, not the sum")
        XCTAssertEqual(page.title, "There", "the newer visit's title")
        XCTAssertTrue(history.has(URL(string: "https://other.example/")!))
    }

    func testRemovalsAndAClearingFromAnotherMacAreObeyed() async throws {
        let history = try await history()
        let kept = URL(string: "https://kept.example/")!
        let gone = URL(string: "https://gone.example/")!
        history.record(gone, title: "Gone")
        history.record(kept, title: "Kept")
        history.adopt(HistoryChunk(gone: [History.identity(for: gone): Date().addingTimeInterval(5)]))
        XCTAssertFalse(history.has(gone))
        XCTAssertTrue(history.has(kept))
        // Removed there after this Mac's visit: an older slice doesn't bring it back.
        history.adopt(HistoryChunk(visits: [entry(gone.absoluteString, at: Date().addingTimeInterval(-60))]))
        XCTAssertFalse(history.has(gone))
        history.adopt(HistoryChunk(cleared: Date().addingTimeInterval(10)))
        XCTAssertTrue(history.everything().isEmpty)
    }

    func testRemovingHereIsWrittenDownForTheOtherMacs() async throws {
        let history = try await history()
        let url = URL(string: "https://example.com/secret")!
        history.record(url, title: "Secret")
        history.forget(History.identity(for: url))
        let chunks = try XCTUnwrap(history.chunks())
        XCTAssertEqual(chunks.flatMap(\.gone.keys), [History.identity(for: url)])
        XCTAssertFalse(chunks.flatMap(\.visits).contains { $0.url == url.absoluteString })
        history.record(URL(string: "https://example.com/next")!, title: "Next")
        history.forget()
        let after = try XCTUnwrap(history.chunks())
        XCTAssertNotNil(after.first?.cleared, "clearing everything goes too")
        XCTAssertTrue(after.allSatisfy { $0.visits.isEmpty && $0.gone.isEmpty })
    }
}
