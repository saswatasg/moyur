import AppKit
import XCTest
@testable import Moyur

/// Small faults found in the last look before 1.10.0, each kept fixed here.
/// The ones that need a page are in Tests/address_honest.py,
/// private_links.py and agent_keys.py.
@MainActor
final class FinalCheckTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    // MARK: an agent's keys

    private func gate(_ about: [String: Any], enter: Bool, shift: Bool = false) -> String? {
        AgentRules.gate(focused: about, enter: enter, shift: shift, on: URL(string: "https://shop.example/"))?.1
    }

    func testEnterAndSpaceOnAButtonAreAClick() {
        let buy: [String: Any] = ["field": false, "gate": ["role": "button", "name": "Buy now"]]
        XCTAssertEqual(gate(buy, enter: true), "Buy now")
        XCTAssertEqual(gate(buy, enter: false), "Buy now")
        XCTAssertNil(gate(["field": false, "gate": ["role": "button", "name": "Show more"]], enter: false))
    }

    func testShiftEnterSendsAFieldsFormButNotAWritingBox() {
        let form: [String: Any] = ["action": "", "secrets": [String](), "button": "Send"]
        XCTAssertEqual(gate(["field": true, "writes": true, "form": form], enter: true, shift: true), "Send")
        XCTAssertNil(gate(["field": false, "writes": true, "composer": true], enter: true, shift: true))
        XCTAssertEqual(gate(["field": false, "writes": true, "composer": true], enter: true), "Send")
        // Space in a field is a space.
        XCTAssertNil(gate(["field": true, "writes": true, "form": form], enter: false))
    }

    func testWhichKeysWrite() throws {
        for key in ["a", "space", "shift+a"] { XCTAssertTrue(AgentRules.writes(try XCTUnwrap(AgentRules.key(key))), key) }
        for key in ["Tab", "Escape", "Backspace", "Delete", "ArrowDown", "Home"] {
            XCTAssertFalse(AgentRules.writes(try XCTUnwrap(AgentRules.key(key))), key)
        }
    }

    // MARK: files

    func testDownloadNamesReadTheWayTheyAre() {
        XCTAssertEqual(Browser.fileName("photo\u{202E}gpj.exe"), "photogpj.exe")
        XCTAssertEqual(Browser.fileName(".profile"), "_profile")
        XCTAssertEqual(Browser.fileName("../../.ssh/config"), "config")
        XCTAssertEqual(Browser.fileName(""), "download")
        XCTAssertEqual(Browser.fileName(".."), "download")
        let long = Browser.fileName(String(repeating: "x", count: 400) + ".pdf")
        XCTAssertTrue(long.hasSuffix("x.pdf") && long.utf16.count == 200, long)
        XCTAssertEqual(Browser.fileName("a." + String(repeating: "b", count: 400)).utf16.count, 200)
        // Hindi's joiner is part of the word.
        XCTAssertEqual(Browser.fileName("क्\u{200D}ष.pdf"), "क्\u{200D}ष.pdf")
    }

    func testADamagedFileIsSetAsideNotReadAsEmpty() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("list.json")
        XCTAssertNil(Store.saved([String].self, in: file))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
        try Data(#"["one"]"#.utf8).write(to: file)
        XCTAssertEqual(Store.saved([String].self, in: file), ["one"])
        try Data(#"["one""#.utf8).write(to: file)
        XCTAssertNil(Store.saved([String].self, in: file))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1, "what was there is kept beside it")
    }

    // MARK: a certificate you went on past

    func testAPageLetPastABadCertificateIsNotCalledSecure() throws {
        let url = try XCTUnwrap(URL(string: "https://expired.example.org/pay"))
        XCTAssertEqual(AtRest.of(url)?.kind, .secure)
        Dialogs.excused.insert("expired.example.org|abc")
        defer { Dialogs.excused.remove("expired.example.org|abc") }
        XCTAssertEqual(AtRest.of(url)?.kind, .notSecure)
        XCTAssertEqual(AtRest.of(URL(string: "https://example.org/"))?.kind, .secure)
    }
}
