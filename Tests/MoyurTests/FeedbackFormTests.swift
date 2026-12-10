import XCTest
@testable import Moyur

/// Send Feedback is a form on Moyur's site, never an email: what it fills in
/// rides after the #, which a browser never sends to a server.
final class FeedbackFormTests: XCTestCase {
    private func parts(_ url: URL) -> (URLComponents, [String: String]) {
        let page = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        var fragment = URLComponents()
        fragment.percentEncodedQuery = page.percentEncodedFragment
        var given: [String: String] = [:]
        for item in fragment.queryItems ?? [] { given[item.name] = item.value }
        return (page, given)
    }

    func testTheFormOnMoyursSiteWithNothingInTheQuery() {
        let (page, given) = parts(Links.feedbackURL(["about": "bug"]))
        XCTAssertEqual(page.scheme, "https")
        XCTAssertEqual(page.host, "moyur.saswatasg.com")
        XCTAssertEqual(page.path, "/feedback")
        XCTAssertNil(page.query, "nothing for the server to log")
        XCTAssertEqual(Set(given.keys), ["about", "version", "build", "os"])
        XCTAssertEqual(given["about"], "bug")
        XCTAssertEqual(given["version"], Updater.version)
        XCTAssertEqual(given["build"], String(Updater.build))
        XCTAssertNotNil(given["os"]?.range(of: #"^\d+\.\d+(\.\d+)?$"#, options: .regularExpression), given["os"] ?? "")
    }

    func testASiteAndWhatWasChosenAndNothingElse() {
        let (_, given) = parts(Links.feedbackURL(["about": "site", "site": "news.example.com", "state": "allowed always"]))
        XCTAssertEqual(given["site"], "news.example.com")
        XCTAssertEqual(given["state"], "allowed always")
        XCTAssertEqual(Set(given.keys), ["about", "site", "state", "version", "build", "os"])
    }

    func testAPlusStaysAPlusForThePagesURLSearchParams() {
        let url = Links.feedbackURL(["about": "site", "site": "a+b.example"])
        XCTAssertTrue(url.absoluteString.contains("site=a%2Bb.example"), url.absoluteString)
        XCTAssertFalse(url.absoluteString.contains("mailto"))
    }
}
