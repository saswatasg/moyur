import XCTest
@testable import Moyur

/// Moyur's chat: where a request may go, what of a conversation goes with
/// it, and what an answer may become on screen.
@MainActor
final class MoyurChatTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        Store.settings.removeObject(forKey: AICustom.setting)
    }

    // MARK: where

    func testEveryProviderIsInOneWay() {
        let placed = AIRoute.allCases.flatMap(\.providers)
        XCTAssertEqual(Set(placed), Set(AIProvider.allCases))
        XCTAssertEqual(placed.count, AIProvider.allCases.count)
        for provider in AIProvider.allCases where provider.needsKey {
            XCTAssertEqual(provider.base.scheme, "https", provider.name)
            XCTAssertEqual(provider.keyPage?.scheme, "https", provider.name)
            XCTAssertFalse(provider.defaultModel.isEmpty, provider.name)
        }
    }

    func testCustomAddress() {
        let good = [
            "https://api.example.com/v1": "https://api.example.com/v1/",
            " api.example.com/v1/ ": "https://api.example.com/v1/",
            "https://api.example.com/v1/chat/completions": "https://api.example.com/v1/",
            "https://API.Example.com:8443": "https://api.example.com:8443/",
            "localhost:8080/v1": "http://localhost:8080/v1/",
            "http://127.0.0.1:4000": "http://127.0.0.1:4000/",
        ]
        for (typed, kept) in good { XCTAssertEqual(AICustom.checked(typed)?.absoluteString, kept, typed) }
        for typed in ["", "http://api.example.com/v1", "http://192.168.1.4:11434/v1", "http://localhost.example.com/v1", "ftp://example.com",
                      "file:///etc/passwd", "javascript:alert(1)", "https://me:secret@example.com/v1", "https://example.com/v1?key=1",
                      "https://example.com/#a", "https://", "two words.com"] {
            XCTAssertNil(AICustom.checked(typed), typed)
        }
    }

    /// Only the very service that was given: not another host, another port,
    /// another folder or plain http.
    func testCustomIsHeldToItsAddress() {
        XCTAssertFalse(AIClient.allowed(URL(string: "https://none.invalid/chat/completions")!, for: .custom), "no address yet")
        Store.settings.set("https://api.example.com:8443/v1/", forKey: AICustom.setting)
        XCTAssertTrue(AIClient.allowed(URL(string: "https://api.example.com:8443/v1/chat/completions")!, for: .custom))
        for other in ["https://api.example.com/v1/chat/completions", "http://api.example.com:8443/v1/chat/completions",
                      "https://evil.example.com:8443/v1/chat/completions", "https://api.example.com:8443/v2/chat/completions"] {
            XCTAssertFalse(AIClient.allowed(URL(string: other)!, for: .custom), other)
        }
        XCTAssertEqual(AIProvider.custom.origin, "custom@api.example.com:8443")
    }

    func testKeysGoOnlyWhereNeeded() throws {
        Store.settings.set("https://api.example.com/v1/", forKey: AICustom.setting)
        let asked = [AIMessage(role: .user, text: "Hi")]
        let bare = try AIClient.request(.custom, model: "m", system: "s", messages: asked, key: nil)
        XCTAssertNil(bare.value(forHTTPHeaderField: "Authorization"))
        let keyed = try AIClient.request(.custom, model: "m", system: "s", messages: asked, key: "abc")
        XCTAssertEqual(keyed.value(forHTTPHeaderField: "Authorization"), "Bearer abc")
        XCTAssertThrowsError(try AIClient.request(.groq, model: "m", system: "s", messages: asked, key: nil))
        let groq = try AIClient.request(.groq, model: "openai/gpt-oss-120b", system: "s", messages: asked, key: "k")
        XCTAssertEqual(groq.url?.absoluteString, "https://api.groq.com/openai/v1/chat/completions")
        XCTAssertFalse(groq.url!.absoluteString.contains("abc"))
        let local = try AIClient.request(.ollama, model: "m", system: "s", messages: asked, key: "never")
        XCTAssertNil(local.value(forHTTPHeaderField: "Authorization"))
    }

    func testAnotherServiceForgetsTheFirstOnesKey() {
        let prefs = Preferences()
        prefs.setCustomAI(URL(string: "https://one.example.com/v1/")!)
        XCTAssertEqual(AIKeys.save("first-key", for: .custom), .kept)
        prefs.setAIModel("model-one", for: .custom)
        prefs.setCustomAI(URL(string: "https://one.example.com/v2/")!)
        XCTAssertNotNil(AIKeys.hint(for: .custom), "the same service")
        prefs.setCustomAI(URL(string: "https://two.example.com/v1/")!)
        XCTAssertNil(AIKeys.hint(for: .custom))
        XCTAssertEqual(prefs.aiModel(for: .custom), "")
        prefs.setCustomAI(URL(string: "https://one.example.com/v1/")!)
        XCTAssertNil(AIKeys.hint(for: .custom), "the first one's key is gone, not only out of sight")
        AIKeys.forgetAll()
    }

    // MARK: what goes

    private func page(_ name: String, _ size: Int = 200) -> AIPage.Read {
        AIPage.shaped(title: name, url: URL(string: "https://example.com/\(name)?token=hidden"), text: String(repeating: name + " ", count: size / (name.count + 1)), links: [])
    }

    private func turn(_ question: String, _ answer: String = "", page: AIPage.Read? = nil, origin: String = "a", failed: String? = nil) -> MoyurChat.Turn {
        var turn = MoyurChat.Turn(question: question, ask: .question(question), page: page, shy: false, origin: origin, name: origin)
        turn.answer = answer
        turn.done = !answer.isEmpty || failed != nil
        turn.failed = failed
        return turn
    }

    func testAnswersOfOneProviderStayWithIt() {
        let sent = MoyurChat.messages([turn("private", "kept here", page: page("secret"), origin: "ollama"), turn("one", "first"),
                                       turn("lost", failed: "no"), turn("two")], room: 60_000, fence: "f")
        XCTAssertEqual(sent.map(\.text), ["one", "first", "two"])
        XCTAssertEqual(sent.map(\.role), [.user, .assistant, .user])
    }

    func testAPageGoesOnceAndLatest() {
        let read = page("alpha")
        let sent = MoyurChat.messages([turn("one", "first", page: read), turn("two", page: read)], room: 60_000, fence: "fence-1")
        XCTAssertEqual(sent.count, 3)
        XCTAssertEqual(sent[0].text, "one")
        XCTAssertTrue(sent[2].text.contains("<fence-1>") && sent[2].text.contains("alpha alpha"))
        XCTAssertFalse(sent[2].text.contains("token"), "the address goes without its query")
    }

    func testRoomIsKept() {
        let long = (1...40).map { turn("question \($0)", String(repeating: "x", count: 1000)) }
        let sent = MoyurChat.messages(long + [turn("now")], room: 5000, fence: "f")
        XCTAssertEqual(sent.first?.role, .user)
        XCTAssertEqual(sent.last?.text, "now")
        XCTAssertLessThanOrEqual(sent.map(\.text.count).reduce(0, +), 5000)
        // The newest question goes whole, however long, and an older page is dropped.
        let big = MoyurChat.messages([turn("old", "answer", page: page("old", 4000)), turn("new", page: page("new", 4000))], room: 5000, fence: "f")
        XCTAssertTrue(big.last!.text.contains("new new"))
        XCTAssertFalse(big.contains { $0.text.contains("old old") })
        XCTAssertTrue(big[0].text.contains("no longer included"))
    }

    func testPagesAreCutToTheProvider() {
        let text = String(repeating: "word ", count: 20_000)
        let read = AIPage.shaped(title: "t", url: nil, text: text, links: [], limit: AIProvider.groq.pageLimit)
        XCTAssertTrue(read.cut)
        XCTAssertLessThan(read.text.count, AIProvider.groq.pageLimit + 20)
        for provider in AIProvider.allCases { XCTAssertLessThan(provider.pageLimit, provider.room, provider.name) }
    }

    // MARK: what is shown

    func testAnswersHaveNothingLive() {
        let blocks = ChatFormat.blocks("""
        ## Title
        See [your bank](https://evil.example/login) and ![x](https://evil.example/p.png?d=1) or <https://a.example>.

        - **one**
          - two
        ```swift
        let a = "[b](c)"
        ```
        after
        """)
        XCTAssertEqual(blocks.count, 4)
        guard case .words(let first) = blocks[0], case .words(let list) = blocks[1], case .code(let code) = blocks[2] else { return XCTFail("\(blocks)") }
        for case .words(let words) in blocks { for run in words.runs { XCTAssertNil(run.link); XCTAssertNil(run.imageURL) } }
        XCTAssertTrue(String(first.characters).contains("your bank (https://evil.example/login)"), String(first.characters))
        XCTAssertTrue(String(first.characters).hasPrefix("Title\n"))
        XCTAssertEqual(String(list.characters), "•  one\n    •  two")
        XCTAssertEqual(code, #"let a = "[b](c)""#)
    }

    func testAnUnclosedFenceIsStillCode() {
        XCTAssertEqual(ChatFormat.blocks("```\nabc"), [.code("abc")])
        XCTAssertEqual(ChatFormat.blocks(""), [])
    }

    func testNoticesNameWhereItGoes() {
        for provider in AIProvider.allCases where !provider.isLocal && provider != .custom {
            XCTAssertTrue(AIAssist.notice(for: provider).contains(provider.host), provider.name)
        }
        XCTAssertTrue(AIAssist.notice(for: .mistral).contains("train"))
        XCTAssertTrue(AIAssist.explain(AIError.http(429, "slow down"), from: .groq).contains("Groq's limit"))
    }
}
