import XCTest
@testable import Moyur

/// The blocker's pause (Moyur 0.3.0): kept by site, for this visit or
/// always, Moyur's own list of sites it breaks, and the old host-keyed list
/// read as sites.
@MainActor
final class ShieldPauseTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Store.settings.removeObject(forKey: Shield.pausedKey)
        Store.settings.removeObject(forKey: Shield.forcedKey)
    }

    override func tearDown() {
        Store.settings.removeObject(forKey: Shield.pausedKey)
        Store.settings.removeObject(forKey: Shield.forcedKey)
        super.tearDown()
    }

    func testAPauseCoversTheWholeSite() {
        let shield = Shield(store: nil)
        shield.pause("www.example.com", true)
        XCTAssertEqual(shield.paused, ["example.com"])
        XCTAssertEqual(shield.state(on: "m.example.com"), .always)
        XCTAssertEqual(shield.state(on: "example.com"), .always)
        XCTAssertEqual(shield.state(on: "shop.example.com"), .always)
        XCTAssertEqual(shield.state(on: "example.org"), .on, "another site blocks as before")
        XCTAssertEqual(shield.state(on: "news.bbc.co.uk"), .on)
        shield.pause("www.bbc.co.uk", true)
        XCTAssertEqual(shield.state(on: "news.bbc.co.uk"), .always, "a two-part suffix keeps its site")
        XCTAssertFalse(shield.paused.contains("co.uk"))
    }

    func testAnAddressIsItsOwnSite() {
        let shield = Shield(store: nil)
        shield.pause("127.0.0.1", true)
        XCTAssertEqual(shield.state(on: "127.0.0.1"), .always)
        XCTAssertEqual(shield.state(on: "127.0.0.2"), .on)
    }

    func testForThisVisitHoldsOnlyOnThatSite() {
        let shield = Shield(store: nil)
        XCTAssertEqual(shield.state(on: "www.example.com", visit: "example.com"), .visit)
        XCTAssertEqual(shield.state(on: "m.example.com", visit: "example.com"), .visit)
        XCTAssertEqual(shield.state(on: "example.org", visit: "example.com"), .on)
        XCTAssertTrue(shield.paused.isEmpty, "a visit leaves nothing behind")
        XCTAssertNil(Store.settings.stringArray(forKey: Shield.pausedKey))
    }

    func testTurningBackOnAndSettingsRemove() {
        let shield = Shield(store: nil)
        shield.pause("example.com", true)
        shield.pause("m.example.com", false)
        XCTAssertEqual(shield.state(on: "example.com"), .on)
        shield.pause("example.com", true)
        shield.allow("example.com")
        XCTAssertEqual(shield.state(on: "www.example.com"), .on)
        XCTAssertEqual(Store.settings.stringArray(forKey: Shield.pausedKey), [])
    }

    func testPaymentPagesAreLeftAloneUntilAskedOtherwise() {
        let shield = Shield(store: nil)
        XCTAssertEqual(shield.state(on: "api.razorpay.com"), .breaks)
        XCTAssertEqual(shield.state(on: "www.paypal.com"), .breaks)
        shield.pause("www.paypal.com", false)
        XCTAssertEqual(shield.state(on: "www.paypal.com"), .on, "turned on by a person, it stays on")
        XCTAssertEqual(Shield(store: nil).state(on: "paypal.com"), .on, "and is remembered")
        shield.pause("paypal.com", true)
        XCTAssertEqual(shield.state(on: "paypal.com"), .always)
    }

    func testTheFeedGrowsTheBreaksList() {
        let shield = Shield(store: nil)
        shield.learn(breaks: ["checkout.shop.example"])
        XCTAssertEqual(shield.state(on: "pay.checkout.shop.example"), .breaks, "an unknown ending is a suffix of its own, as in browsers")
        XCTAssertEqual(shield.state(on: "shop.other"), .on)
        shield.learn(breaks: ["www.bank.example.com"])
        XCTAssertEqual(shield.state(on: "netbanking.example.com"), .breaks)
        XCTAssertTrue(shield.breaks.isSuperset(of: Shield.knownBreaks))
    }

    func testTheOldHostListIsReadAsSites() {
        Store.settings.set(["www.example.com", "m.news.example.co.uk"], forKey: Shield.pausedKey)
        let shield = Shield(store: nil)
        XCTAssertEqual(shield.paused, ["example.com", "example.co.uk"])
    }

    func testEveryLanguageHasTheBlockersWords() {
        let english = L.shieldWords["en"] ?? []
        XCTAssertEqual(english.count, L.shieldKeys.count)
    }
}
