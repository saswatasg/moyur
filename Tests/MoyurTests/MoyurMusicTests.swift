import XCTest
@testable import Moyur

/// The welcome's music, Bansuri dawn: drawn whole, never too loud, and
/// looping without a jump at the seam.
final class MoyurMusicTests: XCTestCase {
    func testItIsAboutAMinuteOfStereoUnderFullScale() {
        let (left, right) = MoyurMusic.render()
        XCTAssertEqual(left.count, Int(MoyurMusic.length * MoyurMusic.sampleRate))
        XCTAssertEqual(left.count, right.count)
        XCTAssertEqual(MoyurMusic.length, 63, accuracy: 0.001)
        let peak = max(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0)
        XCTAssertLessThanOrEqual(peak, 0.701)
        XCTAssertGreaterThan(peak, 0.5, "drawn to just under full scale")
        XCTAssertFalse(left.contains { !$0.isFinite } || right.contains { !$0.isFinite })
    }

    func testTheLoopHasNoSeam() {
        let (left, right) = MoyurMusic.render()
        // From the last sample round to the first is no bigger a step than
        // the piece takes anywhere else.
        let steps = zip(left, left.dropFirst()).map { abs($1 - $0) }
        let largest = steps.max() ?? 0
        XCTAssertLessThanOrEqual(abs(left[0] - left[left.count - 1]), largest + 0.0001)
        XCTAssertLessThanOrEqual(abs(right[0] - right[right.count - 1]), largest + 0.01)
    }

    func testTheFluteKeepsToBhupalisFiveNotesAndEndsBeforeTheLoop() {
        let used = Set(MoyurMusic.phrases.flatMap { $0.notes.map(\.0) })
        XCTAssertTrue(used.isSubset(of: [".D", "S", "R", "G", "P", "D"]), "Sa Re Ga Pa Dha only, no Ma or Ni")
        let last = MoyurMusic.phrases.map { $0.start + $0.notes.reduce(0) { $0 + $1.1 } }.max() ?? 0
        XCTAssertLessThan(last, MoyurMusic.length - 3, "a rest before it comes round")
    }
}
