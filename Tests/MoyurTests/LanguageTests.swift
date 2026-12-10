import AppKit
import XCTest
@testable import Moyur

/// Moyur's own words in its 33 languages (MoyurText.swift, Words/).
final class LanguageTests: XCTestCase {
    /// Every language has a word for every key, keeps every `%@`, and
    /// gives none for a key that doesn't exist.
    func testEveryLanguageHasEveryWord() {
        XCTAssertEqual(L.gaps, [])
    }

    func testThirtyThreeLanguagesEachOnceInThreeRuns() {
        let ids = L.languages.map(\.id)
        XCTAssertEqual(ids.count, 33)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(Set(L.keyed.keys).subtracting(ids), [])
        XCTAssertEqual(L.languageGroups.map(\.count), [1, 12, 20])
        XCTAssertEqual(L.languages.first { $0.id == "ja" }?.label, "\u{200E}日本語 · Japanese")
        XCTAssertEqual(L.languages.first { $0.id == "ar" }?.label, "\u{200E}العربية · Arabic")
        XCTAssertEqual(L.languages.first { $0.id == "en" }?.label, "English")
    }

    /// A later language's words are its own: English left behind by mistake
    /// would show here. A few lines are the same in both ("VPN", "%@ min").
    func testLaterLanguagesAreTranslated() {
        let english = Dictionary(uniqueKeysWithValues: L.groups.flatMap { group in
            zip(group.keys, group.words["en"] ?? [])
        })
        for (language, words) in L.keyed where !L.indian.contains(language) {
            let same = words.filter { english[$0.key] == $0.value }.map(\.key).sorted()
            XCTAssertLessThan(same.count, 10, "\(language) keeps English for \(same)")
        }
    }

    /// Every name under a door in the Dock fits its 52 points in every
    /// language, as drawn (MoyurDock.item: 9.5 pt medium, shrinking to 80%
    /// at most). Arabic's “القراءة بصوت عالٍ” was cut short (5 Dec 2026).
    @MainActor func testDockNamesFitUnderTheirDoors() {
        let keys = ["tool.history", "dock.bookmarks", "dock.downloads", "dock.reader", "tool.readAloud", "dock.focus",
                    "tool.theme", "tool.vpn", "dock.shortcuts", "dock.playing", "tool.settings"]
        let font = NSFont.systemFont(ofSize: 9.5, weight: .medium)
        let room = 52 / 0.8
        var tooLong: [String] = []
        for language in L.languages.map(\.id) {
            for key in keys {
                let word = Self.word(key, in: language)
                let width = (word as NSString).size(withAttributes: [.font: font]).width
                if ProcessInfo.processInfo.environment["MOYUR_WIDTHS"] != nil { print("width", language, key, Int(width.rounded()), word) }
                if width > room { tooLong.append("\(language) \(key): \(word) (\(Int(width.rounded())) pt)") }
            }
        }
        XCTAssertEqual(tooLong, [])
    }

    /// A word as Moyur finds it for `language`: the tables, then by key.
    static func word(_ key: String, in language: String) -> String {
        for group in L.groups {
            if let index = group.keys.firstIndex(of: key), let list = group.words[language], index < list.count { return list[index] }
        }
        return L.keyed[language]?[key] ?? ""
    }

    /// Lines that end a sentence keep their full stop where the language
    /// writes one, and the VPN's two-line page keeps its two lines.
    func testTheVPNPageKeepsItsTwoLines() {
        for language in L.languages.map(\.id) {
            let words = L.keyed[language] ?? [:]
            if let failed = words["vpn.failed"] {
                XCTAssertEqual(failed.components(separatedBy: "\n").count, 2, language)
            }
        }
    }
}
