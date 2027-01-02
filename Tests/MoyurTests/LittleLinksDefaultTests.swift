import XCTest
@testable import Moyur

/// Links from other apps are ordinary tabs, for a new install and for one
/// from before (Preferences.settleLittleLinks), unless chosen; each in a settings suite of
/// its own, removed afterwards.
final class LittleLinksDefaultTests: XCTestCase {
    private var suite = ""
    private var store: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "com.pavo.browser.test.little-default-\(getpid())-\(UUID().uuidString)"
        store = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        store.removePersistentDomain(forName: suite)
        store = nil
        super.tearDown()
    }

    private var little: Bool? { store.object(forKey: Preferences.littleKey) as? Bool }

    func testANewInstallGetsTabs() {
        Preferences.settleLittleLinks(in: store)
        XCTAssertEqual(little, false)
    }

    func testAnInstallFromBeforeKeepsThemOff() {
        for key in ["welcomed", "glyph", "passkeys.for", "passkeys.entitled"] {
            store.removePersistentDomain(forName: suite)
            store.set(key == "glyph" ? "letters" as Any : true as Any, forKey: key)
            Preferences.settleLittleLinks(in: store)
            XCTAssertEqual(little, false, "an install with \(key) written")
        }
    }

    /// On, written down by a new install's first launch rather than chosen.
    func testTheEarlierDefaultIsTakenBackOnce() {
        store.set(SyncDefault.new, forKey: SyncDefault.key)
        store.set(true, forKey: Preferences.littleKey)
        Preferences.settleLittleLinks(in: store, testing: false)
        XCTAssertEqual(little, false)
        store.set(true, forKey: Preferences.littleKey)
        Preferences.settleLittleLinks(in: store, testing: false)
        XCTAssertEqual(little, true, "chosen since")
    }

    func testAChoiceMadeStands() {
        store.set(SyncDefault.existing, forKey: SyncDefault.key)
        store.set(true, forKey: Preferences.littleKey)
        Preferences.settleLittleLinks(in: store, testing: false)
        XCTAssertEqual(little, true)

        store.removePersistentDomain(forName: suite)
        store.set(false, forKey: Preferences.littleKey)
        Preferences.settleLittleLinks(in: store)
        XCTAssertEqual(little, false)
    }

    /// The second launch of a new install finds the lines the first one
    /// wrote, and leaves a choice made since alone.
    func testSettledOnceForANewInstall() {
        Preferences.settleLittleLinks(in: store)
        store.set(true, forKey: "welcomed")
        store.set(false, forKey: "passkeys.for")
        store.set(true, forKey: Preferences.littleKey)
        Preferences.settleLittleLinks(in: store)
        XCTAssertEqual(little, true)
    }
}
