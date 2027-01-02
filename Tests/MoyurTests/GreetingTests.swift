import SwiftUI
import XCTest
@testable import Moyur

/// The welcome's hello in every language (Greeting.swift).
@MainActor final class GreetingTests: XCTestCase {
    func testEveryLanguageSaysHello() {
        XCTAssertEqual(Set(Greeting.hellos.map(\.id)), Set(L.languages.map(\.id)))
        XCTAssertEqual(Greeting.hellos.count, L.languages.count)
        XCTAssertEqual(Greeting.hellos.prefix(2).map(\.word), ["Hello", "नमस्ते"])
        XCTAssertEqual(Set(Greeting.hellos.map(\.word)).count, Greeting.hellos.count, "no word twice")
    }

    /// Every word has letters, none empty or a missing letter's box, inside
    /// the room the greeting keeps.
    func testEveryWordIsDrawn() {
        for hello in Greeting.hellos {
            let word = GreetingWord.of(hello.word)
            XCTAssertGreaterThan(word.letters.count, 1, hello.word)
            XCTAssertLessThanOrEqual(word.width, GreetingWord.widest + 1, hello.word)
            for letter in word.letters {
                XCTAssertGreaterThan(letter.size.width * letter.size.height, 20, hello.word)
                XCTAssertGreaterThan(letter.middle.y - letter.size.height / 2, -Greeting.baseline, "\(hello.word) over the top")
                XCTAssertLessThan(letter.middle.y + letter.size.height / 2, Greeting.foot - Greeting.baseline - 8, "\(hello.word) into the language's name")
            }
        }
    }

    /// Read in its own direction: the first letter of Arabic is at the right.
    func testReadingOrder() {
        for (word, rightToLeft) in [("Hello", false), ("سلام", true), ("नमस्ते", false)] {
            let letters = GreetingWord.of(word).letters
            XCTAssertEqual(letters.first!.middle.x > letters.last!.middle.x, rightToLeft, word)
        }
    }

    func testTheRound() {
        let count = Greeting.hellos.count
        XCTAssertEqual(Greeting.place(at: 0, of: count).index, 0)
        XCTAssertNil(Greeting.place(at: 1, of: count).before)
        let second = Greeting.place(at: Greeting.first + 0.1, of: count)
        XCTAssertEqual(second.index, 1)
        XCTAssertEqual(second.before, 0)
        XCTAssertEqual(second.since, 0.1, accuracy: 0.001)
        let round = Greeting.first + Greeting.turn * Double(count - 1)
        XCTAssertEqual(Greeting.place(at: round - 0.01, of: count).index, count - 1)
        let again = Greeting.place(at: round + 0.2, of: count)
        XCTAssertEqual(again.index, 0, "round again")
        XCTAssertEqual(again.before, count - 1)
    }
}
