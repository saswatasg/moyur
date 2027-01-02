import XCTest
@testable import Moyur

/// Connecting an agent (AgentConnect.swift) in a home of the test's own,
/// never the person's: each app's file gains Moyur's entry and keeps the rest,
/// a copy is kept first, and Remove takes only Moyur out. And what reads as a
/// press that needs the person's yes (AgentRules.risky).
final class AgentConnectTests: XCTestCase {
    private var home: URL!
    private var bridge: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("moyur-connect-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        // A stand-in bridge: any executable file.
        bridge = home.appendingPathComponent("moyur-agent")
        try Data("#!/bin/sh\n".utf8).write(to: bridge)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bridge.path)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    func testCursorKeepsItsOtherServersAndABackup() throws {
        let file = AgentConnect.file(.cursor, home: home)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"mcpServers":{"other":{"command":"/bin/echo"}},"theme":"dark"}"#.utf8).write(to: file)
        XCTAssertFalse(AgentConnect.connected(.cursor, home: home))
        _ = try AgentConnect.connect(.cursor, home: home, bridge: bridge, tools: false)
        XCTAssertTrue(AgentConnect.connected(.cursor, home: home))
        let top = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let servers = try XCTUnwrap(top["mcpServers"] as? [String: Any])
        XCTAssertNotNil(servers["other"], "the rest stays")
        XCTAssertEqual(top["theme"] as? String, "dark")
        XCTAssertEqual((servers["moyur"] as? [String: Any])?["command"] as? String, bridge.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.appendingPathExtension("moyur-backup").path), "a copy kept first")

        _ = try AgentConnect.remove(.cursor, home: home, tools: false)
        XCTAssertFalse(AgentConnect.connected(.cursor, home: home))
        let after = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertNotNil((after["mcpServers"] as? [String: Any])?["other"])
    }

    func testClaudeDesktopFileMadeWhenThereIsNone() throws {
        try FileManager.default.createDirectory(at: AgentConnect.file(.claudeDesktop, home: home).deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        XCTAssertTrue(AgentConnect.present(.claudeDesktop, home: home))
        _ = try AgentConnect.connect(.claudeDesktop, home: home, bridge: bridge, tools: false)
        XCTAssertTrue(AgentConnect.connected(.claudeDesktop, home: home))
    }

    func testCodexTableAddedOnceAndTakenOutAlone() throws {
        let file = AgentConnect.file(.codex, home: home)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("model = \"o4\"\n\n[mcp_servers.other]\ncommand = \"x\"\n".utf8).write(to: file)
        _ = try AgentConnect.connect(.codex, home: home, bridge: bridge, tools: false)
        _ = try AgentConnect.connect(.codex, home: home, bridge: bridge, tools: false)
        var text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(text.components(separatedBy: "[mcp_servers.moyur]").count - 1, 1, "once, however often")
        XCTAssertTrue(text.contains("command = \"\(bridge.path)\""))
        XCTAssertTrue(text.contains("[mcp_servers.other]"))
        _ = try AgentConnect.remove(.codex, home: home, tools: false)
        text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertFalse(text.contains("moyur"))
        XCTAssertTrue(text.contains("model = \"o4\"") && text.contains("[mcp_servers.other]"))
    }

    /// An entry for another copy of Moyur (a build folder's, one moved or
    /// thrown away) isn't this copy's: Settings shows it unticked, and
    /// connecting puts this copy's bridge in its place, once.
    func testAnEntryForAnotherCopyIsNotThisOnesAndIsReplaced() throws {
        let other = home.appendingPathComponent("Old/Moyur.app/Contents/MacOS/moyur-agent")
        for app in [AgentConnect.App.claudeDesktop, .cursor, .codex] {
            let file = AgentConnect.file(app, home: home)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if app == .codex {
                try Data("[mcp_servers.moyur]\ncommand = \"\(other.path)\"\nargs = []\n\n[mcp_servers.other]\ncommand = \"x\"\n".utf8).write(to: file)
            } else {
                try Data(#"{"mcpServers":{"moyur":{"command":"\#(other.path)","args":[]}}}"#.utf8).write(to: file)
            }
            XCTAssertTrue(AgentConnect.connected(app, home: home), "\(app)")
            XCTAssertEqual(AgentConnect.linked(app, home: home), other.path, "\(app)")
            XCTAssertTrue(AgentConnect.elsewhere(app, home: home, bridge: bridge), "\(app): another copy's")
            _ = try AgentConnect.connect(app, home: home, bridge: bridge, tools: false)
            XCTAssertEqual(AgentConnect.linked(app, home: home), bridge.path, "\(app): this copy's now")
            XCTAssertFalse(AgentConnect.elsewhere(app, home: home, bridge: bridge), "\(app)")
            if app == .codex {
                let text = try String(contentsOf: file, encoding: .utf8)
                XCTAssertEqual(text.components(separatedBy: "[mcp_servers.moyur]").count - 1, 1)
                XCTAssertTrue(text.contains("[mcp_servers.other]"))
            }
        }
    }

    func testAFileThatIsNotJSONIsLeftAlone() throws {
        let file = AgentConnect.file(.cursor, home: home)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        XCTAssertThrowsError(try AgentConnect.connect(.cursor, home: home, bridge: bridge, tools: false))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "not json")
    }

    @MainActor func testPressesThatNeedAYes() {
        for label in ["Place order", "Buy now", "Pay ₹499", "Send", "Post", "Delete account", "Sign in", "Log in", "Checkout", "Submit"] {
            XCTAssertTrue(AgentRules.risky(label), label)
        }
        for label in ["Next", "Search", "Read more", "Show replies", "Menu", "", "Signature styles", "Posters"] {
            XCTAssertFalse(AgentRules.risky(label), label)
        }
    }

    /// The gate's list (AgentGate.json) reads, and has English, Hindi and
    /// Bengali words for each thing a press could do.
    @MainActor func testGateListReads() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("AgentGate.json")
        let rules = try JSONDecoder().decode(AgentRules.GateRules.self, from: Data(contentsOf: file))
        let pairs = AgentRules.GateRules.pairs(rules.words)
        XCTAssertEqual(pairs.map(\.0), ["buy", "pay", "send", "delete", "sign in", "agree"])
        for (deed, words) in pairs {
            XCTAssertTrue(words.contains { $0.unicodeScalars.contains { (0x0900...0x097F).contains($0.value) } }, "\(deed) in Hindi")
            XCTAssertTrue(words.contains { $0.unicodeScalars.contains { (0x0980...0x09FF).contains($0.value) } }, "\(deed) in Bengali")
        }
        XCTAssertTrue(rules.paymentHosts.contains("razorpay.com"))
        // A button that deletes waits in every language Moyur speaks.
        let delete = pairs.first { $0.0 == "delete" }?.1 ?? []
        for word in ["\u{939}\u{91F}\u{93E}\u{90F}\u{901}", "eliminar", "supprimer", "l\u{F6}schen", "excluir", "elimina", "\u{443}\u{434}\u{430}\u{43B}\u{438}\u{442}\u{44C}",
                     "\u{524A}\u{9664}", "\u{C0AD}\u{C81C}", "\u{5220}\u{9664}", "\u{522A}\u{9664}", "\u{62D}\u{630}\u{641}", "sil", "hapus", "x\u{F3}a", "verwijderen",
                     "usu\u{144}", "\u{432}\u{438}\u{434}\u{430}\u{43B}\u{438}\u{442}\u{438}", "futa"] {
            XCTAssertTrue(delete.contains(word), word)
        }
        let says = { AgentRules.deed($0, by: pairs) }
        XCTAssertEqual(says("SATIN AL"), "buy")
        XCTAssertEqual(says("S\u{130}L"), "delete")
        XCTAssertEqual(says("G\u{130}R\u{130}\u{15E} YAP"), "sign in")
        XCTAssertEqual(says("Commander"), "buy")
        XCTAssertEqual(says(" Zahlen "), "pay")
        for plain in ["Wing Commander", "wissen", "aktuelle zahlen", "F\u{F6}deration", "Job posting", "SIGNAL", "INDEX"] {
            XCTAssertNil(says(plain), plain)
        }
    }

    /// A countdown in a button's name isn't a new button; a new price is.
    @MainActor func testACountdownIsStillTheSameButton() {
        XCTAssertEqual(AgentRules.steady("Pay \u{20B9}499 (04:31)"), AgentRules.steady("Pay \u{20B9}499 (04:30)"))
        XCTAssertEqual(AgentRules.steady("Confirm (28)"), AgentRules.steady("Confirm (7)"))
        XCTAssertNotEqual(AgentRules.steady("Pay \u{20B9}499"), AgentRules.steady("Pay \u{20B9}4,999"))
        XCTAssertNotEqual(AgentRules.steady("Pay (499)"), AgentRules.steady("Pay (999)"))
        XCTAssertTrue(AgentRules.composes(true))
        XCTAssertFalse(AgentRules.composes(["Bold", "Submit"]))
    }

    /// What makes a press wait: its words, where it goes, a form's secret
    /// fields, a payment site, an unnamed button's icon.
    @MainActor func testTheGate() {
        let shop = URL(string: "https://shop.example/cart")
        XCTAssertEqual(AgentRules.gate(label: "Delete draft", info: [:], on: shop)?.why, "It could delete")
        XCTAssertNil(AgentRules.gate(label: "Next", info: ["role": "button"], on: shop))
        // An unnamed button whose icon can't be read: only in a form, a
        // dialog or on a sign-in page.
        let page = URL(string: "https://example.com/article")
        XCTAssertNil(AgentRules.gate(label: "", info: ["role": "button", "icon": "swiper-next"], on: page))
        XCTAssertEqual(AgentRules.gate(label: "", info: ["role": "button", "icon": "x7", "inForm": true], on: page)?.why, "An unnamed button in a form")
        XCTAssertEqual(AgentRules.gate(label: "", info: ["role": "button", "inDialog": true], on: page)?.why, "An unnamed button in a dialog")
        XCTAssertEqual(AgentRules.gate(label: "", info: ["role": "button", "signIn": true], on: page)?.why, "An unnamed button on a sign-in page")
        XCTAssertEqual(AgentRules.gate(label: "", info: ["role": "button"], on: URL(string: "https://example.com/login"))?.why, "An unnamed button on a sign-in page")
        XCTAssertNil(AgentRules.gate(label: "Next", info: ["role": "button", "inForm": true], on: page))
        XCTAssertNil(AgentRules.gate(label: "", info: ["role": "link", "inDialog": true], on: page))
        XCTAssertEqual(AgentRules.gate(label: "Go on", info: ["href": "https://shop.example/checkout"], on: shop)?.payment, true)
        XCTAssertEqual(AgentRules.gate(label: "Go on", info: ["href": "https://api.razorpay.com/pay/x"], on: shop)?.why, "It goes to a payment site")
        XCTAssertEqual(AgentRules.gate(label: "Next", info: ["role": "button"], on: URL(string: "https://checkout.razorpay.com/v1"))?.payment, true)
        XCTAssertEqual(AgentRules.gate(label: "Continue", info: ["form": ["action": "https://shop.example/session", "secrets": ["password"], "button": "Continue"]],
                                       on: shop)?.why, "The form has a password in it")
        XCTAssertEqual(AgentRules.gate(label: "", info: ["role": "button", "icon": "icon-trash #trash"], on: shop)?.why,
                       "An unnamed button that looks like delete")
        XCTAssertNil(AgentRules.gate(label: "", info: ["role": "button", "icon": "binder-clips"], on: shop))
        // A search form sends nothing that needs a yes; a box with a send
        // button near it does.
        XCTAssertNil(AgentRules.gate(form: ["action": "https://shop.example/search", "secrets": [], "button": "Search"], composer: false, on: shop))
        XCTAssertEqual(AgentRules.gate(form: nil, composer: true, on: shop)?.why, "It could send")
        XCTAssertEqual(AgentRules.gate(form: ["action": "", "secrets": ["upi"], "button": "Verify"], composer: false, on: shop)?.payment, true)
    }
}
