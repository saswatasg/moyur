import XCTest
@testable import Moyur

/// The name an agent's download is kept under in Moyur Agent
/// (AgentDownloads.name): the page's suggestion, made safe.
final class AgentDownloadsTests: XCTestCase {
    func testNames() {
        XCTAssertEqual(AgentDownloads.name("report.csv"), "report.csv")
        XCTAssertEqual(AgentDownloads.name("../../etc/passwd"), "passwd", "its last part only")
        XCTAssertEqual(AgentDownloads.name(".profile"), "profile", "never hidden")
        XCTAssertEqual(AgentDownloads.name("...zshrc"), "zshrc")
        XCTAssertEqual(AgentDownloads.name(""), "download")
        XCTAssertEqual(AgentDownloads.name("."), "download")
        XCTAssertEqual(AgentDownloads.name("a:b.txt"), "a-b.txt")
        XCTAssertEqual(AgentDownloads.name("tab\there.txt"), "tab-here.txt")
        XCTAssertEqual(AgentDownloads.name(String(repeating: "x", count: 300)).count, 200)
    }
}
