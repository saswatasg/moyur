import XCTest
@testable import Moyur

/// The simpler Moyur of 2026-12-14: Settings' plain pages, hints, and the
/// commands kept out of the menu bar.
final class SimplerTests: XCTestCase {
    /// Every row is in exactly one place, on a page or a small page behind
    /// one, and every place has something.
    @MainActor func testEveryRowInOnePlace() {
        var placed: [String] = []
        for room in SettingsPanel.Room.allCases {
            let plan = SettingsIndex.plan(room)
            XCTAssertFalse(plan.sections.isEmpty, "\(room) is empty")
            XCTAssertTrue(SettingsPanel.Room.blocks.flatMap { $0 }.contains(room), "\(room) isn't on the rail")
            XCTAssertEqual(plan.subs.map(\.id).count, Set(plan.subs.map(\.id)).count)
            let words = plan.sections.flatMap(\.rows)
            // Each small page has its row, and each such row its page.
            XCTAssertEqual(Set(words.filter { $0.hasPrefix(">") }.map { String($0.dropFirst()) }), Set(plan.subs.map(\.id)), "\(room)")
            for word in words + plan.subs.flatMap(\.sections).flatMap(\.rows) where !word.hasPrefix(">") {
                let rows = SettingsIndex.items(for: word)
                XCTAssertTrue(word.hasPrefix("part:") || !rows.isEmpty || word == "group:devices", "\(word) is nothing")
                placed += rows.map(\.id)
            }
        }
        XCTAssertEqual(placed.count, Set(placed).count, "in two places: \(Dictionary(grouping: placed) { $0 }.filter { $0.value.count > 1 }.keys)")
        let all = SettingsIndex.items.filter { !$0.findOnly && !SettingsIndex.movedToTools.contains($0.id) }.map(\.id)
        XCTAssertEqual(Set(all).subtracting(placed), [], "on no page")
    }

    /// Each page is named for what it is about, in plain words.
    func testPagesHavePlainNames() {
        XCTAssertEqual(SettingsPanel.Room.allCases.map(\.title), [
            "You and Moyur", "Passwords and autofill", "Privacy and security", "Appearance", "Search",
            "Tabs and startup", "Performance", "AI and agents", "Downloads", "Languages and typing",
            "Pages and video", "Keyboard and mouse", "Extensions", "About Moyur",
        ])
    }

    /// A place's address leads back to it, and the names older versions,
    /// menus and saved tabs used still lead somewhere sensible.
    func testPlacesByName() {
        for path in SettingsIndex.paths { XCTAssertEqual(SettingsPanel.Place(named: path)?.path, path) }
        for (old, new) in ["general": "you", "sync": "you", "appearance": "look", "moyurtheme": "look/themes", "appearance/moyurtheme": "look/themes",
                           "tools": "look/buttons", "browsing": "media", "spaces": "tabs/spaces", "agents": "ai/agents",
                           "shortcuts": "keyboard/shortcuts", "keyboard/shortcuts": "keyboard/shortcuts", "proxy": "privacy/proxy",
                           "vpn": "privacy/proxy", "usage": "privacy/usage", "clear": "privacy/clear", "permissions": "privacy/permissions",
                           "passwords": "passwords", "extensions": "extensions", "about": "about", "tabs/closing": "tabs/switching"] {
            XCTAssertEqual(SettingsPanel.Place(named: old)?.path, new, old)
        }
        XCTAssertNil(SettingsPanel.Place(named: "nonsense"))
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
