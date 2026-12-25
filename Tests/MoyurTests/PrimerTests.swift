import XCTest
@testable import Moyur

/// "Get to know Moyur", the list on a new tab (Primer.swift).
@MainActor
final class PrimerTests: XCTestCase {
    private func fresh() -> Primer {
        for key in ["primer.on", "primer.done"] { Store.settings.removeObject(forKey: key) }
        return Primer()
    }

    func testOffUntilTheWelcomeIsLeft() {
        let primer = fresh()
        XCTAssertFalse(primer.on, "an update never brings it up")
        primer.welcomeLeft()
        XCTAssertTrue(primer.on)
        XCTAssertTrue(Primer().on, "kept")
    }

    func testTicksAreKeptAndTheLastPutsItAway() {
        let primer = fresh()
        primer.welcomeLeft()
        for step in Primer.Step.allCases.dropLast() { primer.tick(step) }
        XCTAssertTrue(primer.on)
        XCTAssertEqual(Primer().done.count, 4)
        primer.tick(Primer.Step.allCases.last!)
        XCTAssertFalse(primer.on, "all done: gone")
        primer.on = true
        XCTAssertFalse(primer.done.contains(.split), "asked for again: from the start")
    }

    /// The board's height counts the list, and gives up its cards first,
    /// then all but the next step, for a short window.
    func testRoomForTheList() {
        let full = Today.plan(sites: 4, guide: 5, cards: 1, foot: true, room: 1000)
        XCTAssertEqual(full.guide, 5)
        XCTAssertTrue(full.cards)
        let short = Today.plan(sites: 4, guide: 5, cards: 1, foot: true, room: 300)
        XCTAssertEqual(short.guide, 5)
        XCTAssertFalse(short.cards)
        let tiny = Today.plan(sites: 4, guide: 5, cards: 1, foot: true, room: 170)
        XCTAssertEqual(tiny.guide, 1)
    }
}
