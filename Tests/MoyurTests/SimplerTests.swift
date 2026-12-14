import XCTest
@testable import Moyur

/// The simpler Moyur of 2026-12-14: Settings' plain pages, hints, and the
/// commands kept out of the menu bar.
final class SimplerTests: XCTestCase {
    /// Every group is on exactly one page, and every page has something.
    @MainActor func testEveryGroupOnOnePage() {
        let placed = SettingsIndex.rooms.flatMap(\.parts)
        XCTAssertEqual(placed.count, Set(placed).count, "a part on two pages")
        let drawn: Set<String> = ["shortcuts", "proxy", "ai", "extensions"]
        for group in SettingsIndex.groups where group.id != "theme" {
            XCTAssertTrue(placed.contains(group.id), "\(group.id) is on no page")
        }
        for part in placed where !drawn.contains(part) {
            XCTAssertNotNil(SettingsIndex.group(part), "\(part) isn't a group")
        }
        for room in SettingsPanel.Room.allCases {
            XCTAssertFalse(SettingsIndex.parts(of: room).isEmpty, "\(room) is empty")
            XCTAssertTrue(SettingsPanel.Room.blocks.flatMap { $0 }.contains(room), "\(room) isn't on the rail")
            XCTAssertEqual(SettingsPanel.Room.of(room.home), room, "\(room)'s page leads elsewhere")
        }
    }

    /// Each page is named for what it is about, in plain words.
    func testPagesHavePlainNames() {
        XCTAssertEqual(SettingsPanel.Room.allCases.map(\.title), [
            "Basics", "How it looks", "Tabs and windows", "Browsing the web", "Privacy and passwords",
            "Sync and backup", "Tools", "Keyboard and mouse", "Agents",
        ])
    }

    /// A hint waits for the welcome, the first day, and a day since the last.
    func testHintsWait() {
        let now = Date()
        let day: TimeInterval = 24 * 60 * 60
        XCTAssertFalse(Hints.ready(on: false, welcomed: true, since: now - 3 * day, last: nil, now: now), "off")
        XCTAssertFalse(Hints.ready(on: true, welcomed: false, since: now - 3 * day, last: nil, now: now), "welcome not done")
        XCTAssertFalse(Hints.ready(on: true, welcomed: true, since: now - 3600, last: nil, now: now), "first day")
        XCTAssertFalse(Hints.ready(on: true, welcomed: true, since: now - 3 * day, last: now - 3600, now: now), "one today")
        XCTAssertTrue(Hints.ready(on: true, welcomed: true, since: now - 3 * day, last: now - 2 * day, now: now))
        XCTAssertTrue(Hints.ready(on: true, welcomed: true, since: now - 3 * day, last: nil, now: now))
    }

    func testLocalPages() {
        for local in ["http://localhost:3000", "http://127.0.0.1:8080/x", "https://app.localhost", "http://shop.test"] {
            XCTAssertTrue(Hints.isLocal(URL(string: local)), local)
        }
        for away in ["https://example.com", "https://localhost.example.com", "https://test.com"] {
            XCTAssertFalse(Hints.isLocal(URL(string: away)), away)
        }
    }

    /// Hint ids are each their own.
    @MainActor func testHintsAreDistinct() {
        let ids = Hints.all.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
    }

    /// What left the menu bar is still a command, with its key.
    @MainActor func testOffMenuCommandsStillExist() {
        for id in Command.offMenu {
            XCTAssertNotNil(Command.named(id), id)
        }
        XCTAssertNotNil(ShortcutStore.shared.key(for: "view.hide"), "Hide Elements keeps ⇧⌘H")
    }
}
