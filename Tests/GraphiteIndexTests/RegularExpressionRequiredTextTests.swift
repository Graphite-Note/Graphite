/**
 * File: RegularExpressionRequiredTextTests.swift
 * ----------------------------------------------
 * Layer: Index tests
 * Description: The text every match of a pattern holds, against ICU's own answers for made-up patterns and texts.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteTestSupport
import XCTest
@testable import GraphiteIndex

final class RegularExpressionRequiredTextTests: XCTestCase {
    func testTheLongestRunThatEveryMatchHoldsIsFound() {
        let runs: [String: String?] = [
            #"Lecture 9\d+"#: "Lecture 9", #"\d{4}-\d{2}"#: "-", "colou?r": "colo", "ab*cd": "cd", "ab+cd": "ab", "a{2}bcd": "bcd",
            #"\$\$x\.y"#: "$$x.y", "(ab|cd)efg": "efg", "[xyz]ab[^]c]": nil, "[a[b]c]de": "de", "^todo$": "todo", "caf\u{E9} noir": " noir",
        ]
        for (pattern, run) in runs {
            XCTAssertEqual(requiredText(pattern).map { text in String(decoding: text.bytes, as: UTF8.self) }, run, pattern)
        }
    }

    func testAPatternWithoutSuchARunOrWithUnknownSyntaxGivesNone() {
        for pattern in ["cat|dog", #"\d+"#, "a?", "(?i)word", "(?x)a b", "(?#note)word", #"\Qa.b\E"#, #"\x41bc"#, #"\u0041bc"#, #"\p{Lu}bc"#,
                        #"(a)\1bc"#, #"[\Q]\E]bc"#, "(a", "[a"] {
            XCTAssertNil(requiredText(pattern), pattern)
        }
    }

    func testCharactersThatFoldToASCIILettersLeaveTheAnswerToThePattern() {
        // Those whose capitals or small letters hold an ASCII letter; ICU matches many of them without case.
        for value in UInt32(0x80)...0x1FFFF {
            guard let scalar = Unicode.Scalar(value) else { continue }
            let properties = scalar.properties
            let forms = properties.lowercaseMapping + properties.uppercaseMapping + properties.lowercaseMapping.uppercased()
            guard forms.unicodeScalars.contains(where: \.isASCII) else { continue }
            var text = "x" + String(scalar)
            XCTAssertTrue(text.withUTF8(RegularExpressionRequiredText.holdsCharacterThatFoldsToASCII), String(value, radix: 16))
        }
        for (pattern, text) in [("strasse", "Stra\u{DF}e"), ("kelvin", "\u{212A}elvin"), ("find", "\u{FB01}nd")] {
            XCTAssertEqual(requiredText(pattern)?.mayBeHeld(by: text), true, pattern)
        }
        XCTAssertEqual(requiredText("strasse")?.mayBeHeld(by: "Caf\u{E9} \u{2014} \u{1F600}"), false)
    }

    func testNoMatchIsEverMissed() throws {
        var generator = SeededRandomNumberGenerator(seed: 20_261_223)
        let pieces = ["a", "b", "S", "s", "k", "fi", " ", "-", "9", ".", "\\.", "\\d", "\\w", "\\b", "^", "$", "[ab]", "[^a]", "[a[b]]", "(ab)", "(a|b)", "(?:ks)",
                      "(?=a)", "(?!b)", "(?<=s)", "\\(", "|", "\u{E9}", "\u{DF}"]
        let repetitions = ["", "", "", "", "*", "+", "?", "{2}", "{0,1}", "{1,}", "*?", "++"]
        let letters = ["a", "b", "A", "B", "s", "S", "ss", "k", "f", "i", " ", "-", "9", ".", "(", "\n", "\u{E9}", "\u{DF}", "\u{212A}", "\u{17F}", "\u{FB01}", "\u{1F600}"]
        var ruledOutCount = 0
        for _ in 0..<4_000 {
            let pattern = (0..<Int.random(in: 1...5, using: &generator)).map { _ in
                (pieces.randomElement(using: &generator) ?? "") + (repetitions.randomElement(using: &generator) ?? "")
            }.joined()
            let isCaseSensitive = Bool.random(using: &generator)
            guard let regularExpression = try? NSRegularExpression(pattern: pattern, options: SearchRegularExpressions.options(isCaseSensitive: isCaseSensitive)),
                  let requiredText = RegularExpressionRequiredText(pattern: pattern, isCaseSensitive: isCaseSensitive) else { continue }
            for _ in 0..<12 {
                let text = (0..<Int.random(in: 0...9, using: &generator)).map { _ in letters.randomElement(using: &generator) ?? "" }.joined()
                guard !requiredText.mayBeHeld(by: text) else { continue }
                ruledOutCount += 1
                do {
                    let match = try TimeLimitedRegularExpression.firstMatch(of: regularExpression, in: text, maximumDuration: .milliseconds(100))
                    XCTAssertNil(match, "\(pattern) in \(text)")
                } catch TimeLimitedRegularExpression.Interruption.timeLimitExceeded {
                    // ICU repeats a place such as `^*?` without end and never answers.
                    continue
                }
            }
        }
        XCTAssertGreaterThan(ruledOutCount, 1_000)
    }

    private func requiredText(_ pattern: String) -> RegularExpressionRequiredText? {
        RegularExpressionRequiredText(pattern: pattern, isCaseSensitive: false)
    }
}
