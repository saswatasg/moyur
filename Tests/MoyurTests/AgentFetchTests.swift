import XCTest
@testable import Moyur

/// `fetch`'s plain rules (AgentFetch): robots.txt as RFC 9309 reads it,
/// the cookies that go with a request, the scripts a page's HTML runs, and
/// the per-site memory of pages that need JavaScript.
@MainActor
final class AgentFetchTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testRobotsEveryCrawler() {
        let robots = Robots("""
            # comment
            User-agent: *
            Disallow: /private
            Allow: /private/open
            Disallow: /*.pdf$
            Disallow:
            """)
        XCTAssertTrue(robots.allows("/"))
        XCTAssertFalse(robots.allows("/private"))
        XCTAssertFalse(robots.allows("/private/page?x=1"))
        XCTAssertTrue(robots.allows("/private/open/page"), "the longer Allow wins")
        XCTAssertFalse(robots.allows("/files/a.pdf"))
        XCTAssertTrue(robots.allows("/files/a.pdf?download=1"), "$ ends the path")
    }

    func testRobotsNamedGroupWins() {
        let robots = Robots("""
            User-agent: *
            Disallow: /

            User-agent: Googlebot
            User-agent: Moyur
            Disallow: /search
            """)
        XCTAssertTrue(robots.allows("/docs"), "the group naming Moyur, not *'s")
        XCTAssertFalse(robots.allows("/search?q=1"))
        XCTAssertTrue(Robots("").allows("/anything"), "none at all lets everything")
        XCTAssertTrue(Robots("<html>not robots</html>").allows("/x"))
    }

    func testRobotsTieGoesToAllow() {
        let robots = Robots("User-agent: *\nDisallow: /page\nAllow: /page\n")
        XCTAssertTrue(robots.allows("/page"))
    }

    func testCookiesForARequest() throws {
        func cookie(_ name: String, domain: String, path: String = "/", secure: Bool = false, expires: Date? = nil) -> HTTPCookie {
            var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: "1", .domain: domain, .path: path]
            if secure { properties[.secure] = "TRUE" }
            if let expires { properties[.expires] = expires }
            return HTTPCookie(properties: properties)!
        }
        let all = [
            cookie("host", domain: "docs.example.com"),
            cookie("domain", domain: ".example.com"),
            cookie("other", domain: "example.org"),
            cookie("deep", domain: "docs.example.com", path: "/api"),
            cookie("safe", domain: "docs.example.com", secure: true),
            cookie("gone", domain: "docs.example.com", expires: Date(timeIntervalSinceNow: -60)),
        ]
        let page = try XCTUnwrap(URL(string: "http://docs.example.com/guide"))
        XCTAssertEqual(Set(AgentFetch.cookies(all, for: page).map(\.name)), ["host", "domain"])
        let api = try XCTUnwrap(URL(string: "https://docs.example.com/api/v1"))
        XCTAssertEqual(Set(AgentFetch.cookies(all, for: api).map(\.name)), ["host", "domain", "deep", "safe"])
        let apish = try XCTUnwrap(URL(string: "https://docs.example.com/apis"))
        XCTAssertFalse(AgentFetch.cookies(all, for: apish).map(\.name).contains("deep"), "a path's prefix on a boundary only")
    }

    func testScriptsInHTML() {
        let html = """
            <script>var a=1</script><SCRIPT src="/app.js"></SCRIPT><script type="module" src="/m.js"></script>
            <script type="application/ld+json">{}</script><script type='text/template'></script>
            """
        XCTAssertEqual(AgentReader.scripts(in: Data(html.utf8)), 3)
        XCTAssertEqual(AgentReader.scripts(in: Data("<p>no scripts</p>".utf8)), 0)
    }

    func testSitesRemembered() {
        let fetch = AgentFetch.shared
        let now = Date()
        XCTAssertNil(fetch.needsJS("app.example.test", now: now))
        fetch.remember("App.Example.test", needsJS: true, now: now)
        XCTAssertEqual(fetch.needsJS("app.example.test", now: now), true)
        fetch.remember("docs.example.test", needsJS: false, now: now)
        XCTAssertEqual(fetch.needsJS("docs.example.test", now: now), false)
        XCTAssertNil(fetch.needsJS("app.example.test", now: now.addingTimeInterval(AgentFetch.remembered + 60)), "forgotten after 30 days")
        Store.settings.removeObject(forKey: AgentFetch.memoryKey)
    }
}
