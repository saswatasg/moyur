import XCTest
@testable import Moyur

/// Moyur was called Pavo: what someone had under the old name comes along.
final class MoyurRenameTests: XCTestCase {
    func testPavosFolderMovesWholeWhenMoyurHasNone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rename-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let old = root.appendingPathComponent("Pavo"), new = root.appendingPathComponent("Moyur")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("tabs".utf8).write(to: old.appendingPathComponent("session.json"))

        Store.carryOver(from: old, to: new)

        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("session.json"), encoding: .utf8), "tabs")
    }

    func testMoyursOwnFolderIsNeverReplaced() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rename-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let old = root.appendingPathComponent("Pavo"), new = root.appendingPathComponent("Moyur")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        try Data("newer".utf8).write(to: new.appendingPathComponent("session.json"))

        Store.carryOver(from: old, to: new)

        XCTAssertTrue(FileManager.default.fileExists(atPath: old.path), "nothing moves over a folder Moyur already has")
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("session.json"), encoding: .utf8), "newer")
    }

    func testSettingsUnderPavosKeysMoveOnceAndNeverOverwrite() throws {
        let suite = "com.pavo.browser.test.rename-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("dusk", forKey: "pavo.theme")
        defaults.set(25, forKey: "pavo.focus.minutes")
        defaults.set("hi", forKey: "moyur.language")
        defaults.set("en", forKey: "pavo.language")
        defaults.set(true, forKey: "unrelated")

        Store.carryOverSettings(defaults)

        XCTAssertEqual(defaults.string(forKey: "moyur.theme"), "dusk")
        XCTAssertEqual(defaults.integer(forKey: "moyur.focus.minutes"), 25)
        XCTAssertEqual(defaults.string(forKey: "moyur.language"), "hi", "a key Moyur already set stays")
        XCTAssertNil(defaults.object(forKey: "pavo.theme"))
        XCTAssertNil(defaults.object(forKey: "pavo.language"))
        XCTAssertTrue(defaults.bool(forKey: "unrelated"))
    }

    func testPavoAndSearchAddressesStillOpenMoyursPages() throws {
        for old in ["pavo://settings/privacy", "search://settings/privacy", "moyur://settings/privacy"] {
            let page = try XCTUnwrap(InternalPage(url: XCTUnwrap(URL(string: old))), old)
            XCTAssertEqual(page.url.absoluteString, "moyur://settings/privacy", old)
        }
    }
}
