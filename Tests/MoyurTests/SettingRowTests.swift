import SwiftUI
import XCTest
@testable import Moyur

/// A setting's row in Settings where there is little room, as with the side
/// panel open: its control goes under the words (SettingRow).
@MainActor
final class SettingRowTests: XCTestCase {
    private func height(at width: CGFloat,
                        detail: String = "Your bookmarks in a row above the page, or at the top of the sidebar") -> CGFloat {
        let row = SettingRow(icon: "bookmark", title: "Bookmarks bar", detail: detail, more: "More") {
            Color.clear.frame(width: 235, height: 26)
        }
        return NSHostingView(rootView: row.frame(width: width)).fittingSize.height
    }

    func testTheControlIsBesideTheWordsWhereThereIsRoom() {
        XCTAssertLessThan(height(at: 560), 75)
    }

    /// Beside them, the title stood one letter to a line: over 200 points.
    func testTheControlGoesUnderThemWhereThereIsNot() {
        let tall = height(at: 330)
        XCTAssertGreaterThan(tall, 75, "the control has a line of its own")
        XCTAssertLessThan(tall, 140, "and the words their width")
    }

    /// Language's words, beside its menu: the end of them was cut off.
    func testWordsOfThreeLinesAreWhole() {
        let one = height(at: 490, detail: "Off")
        let three = height(at: 490, detail: "Moyur's tools, the welcome and the greeting. The rest of the window is English")
        XCTAssertGreaterThan(three, one + 24, "two more lines, not one")
    }
}
