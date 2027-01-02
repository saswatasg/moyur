import AppKit
import SwiftUI
import XCTest
@testable import Moyur

/// The address line's words in a narrow sidebar: the site itself is the last
/// thing cut (AddressWords), so a long subdomain can't stand in for it.
@MainActor
final class AddressWordsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func drawn(_ address: String, width: CGFloat) throws -> Data {
        let url = try XCTUnwrap(URL(string: address))
        let words = AddressWords(rest: try XCTUnwrap(AtRest.of(url)), after: AddressLine.after(url))
            .font(.system(size: 13)).frame(width: width, height: 28, alignment: .leading)
        let renderer = ImageRenderer(content: words)
        renderer.scale = 2
        return try XCTUnwrap(renderer.nsImage?.tiffRepresentation)
    }

    /// The same to the eye: macOS rounds a symbol's edges one shade either way
    /// from one drawing to the next.
    private func same(_ one: Data, _ two: Data) -> Bool {
        one.count == two.count && zip(one, two).allSatisfy { abs(Int($0) - Int($1)) <= 2 }
    }

    /// Two sites that differ only in the name registered look different, at
    /// the narrowest the sidebar goes; what follows the name doesn't show.
    func testTheSiteShowsHoweverLongItsSubdomain() throws {
        for scheme in ["https", "http"] {
            let one = try drawn("\(scheme)://login.accounts.microsoft.com.session.evil.com/a/long/path/to/a/page", width: 104)
            let two = try drawn("\(scheme)://login.accounts.microsoft.com.session.good.com/a/long/path/to/a/page", width: 104)
            XCTAssertFalse(same(one, two), "\(scheme): the registered name is cut")
            let path = try drawn("\(scheme)://login.accounts.microsoft.com.session.evil.com/b", width: 104)
            XCTAssertTrue(same(one, path), "\(scheme): the path gives way first")
        }
    }

    func testWithRoomTheWholeAddressShows() throws {
        XCTAssertFalse(same(try drawn("https://en.wikipedia.org/wiki/Peafowl", width: 400), try drawn("https://en.wikipedia.org/wiki/Peacock", width: 400)))
    }
}
