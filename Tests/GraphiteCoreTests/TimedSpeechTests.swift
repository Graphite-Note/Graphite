/**
 * File: TimedSpeechTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: Recognized words become paragraphs at pauses and ends of sentences, never inside a word.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class TimedSpeechTests: XCTestCase {
    private let rules = TranscriptParagraphRules()

    /// A phrase of words of half a second each, from `start` on, with a space before each word but the first.
    private func phrase(_ text: String, at start: Double, wordSeconds: Double = 0.5) -> TimedSpeechPhrase {
        TimedSpeechPhrase(parts: text.split(separator: " ").enumerated().map { position, word in
            TimedSpeechPart(text: (position == 0 ? "" : " ") + word, startSeconds: start + Double(position) * wordSeconds,
                            endSeconds: start + Double(position + 1) * wordSeconds)
        })
    }

    func testNothingRecognizedIsNoParagraph() {
        XCTAssertEqual(rules.paragraphs(of: []), [])
        XCTAssertEqual(rules.paragraphs(of: [TimedSpeechPhrase(parts: [])]), [])
        let silence = TimedSpeechPhrase(parts: [TimedSpeechPart(text: " ", startSeconds: 0, endSeconds: 1), TimedSpeechPart(text: ".", startSeconds: 1, endSeconds: 1)])
        XCTAssertEqual(rules.paragraphs(of: [silence]), [], "Spaces and punctuation alone say nothing.")
    }

    func testPhrasesShortlyAfterEachOtherAreOneParagraph() {
        let paragraphs = rules.paragraphs(of: [phrase("Good morning.", at: 1.4), phrase("Let us start.", at: 3)])
        XCTAssertEqual(paragraphs, [TranscriptParagraph(startSeconds: 1.4, text: "Good morning. Let us start.")])
    }

    func testALongPauseAlwaysStartsAParagraphAndAShortOneOnlyAfterAWhile() {
        let long = rules.paragraphs(of: [phrase("One.", at: 0), phrase("Two.", at: 9)])
        XCTAssertEqual(long.map(\.startSeconds), [0, 9])
        let early = rules.paragraphs(of: [phrase("One.", at: 0), phrase("Two.", at: 3)])
        XCTAssertEqual(early.map(\.text), ["One. Two."], "A pause of 2.5 s after half a second of speech.")
        let words = Array(repeating: "word", count: 32).joined(separator: " ")
        let late = rules.paragraphs(of: [phrase(words, at: 0), phrase("Next.", at: 18.5)])
        XCTAssertEqual(late.map(\.startSeconds), [0, 18.5], "The same pause after 16 s of speech.")
    }

    func testAPauseInsideAPhraseCountsToo() {
        let parts = [TimedSpeechPart(text: "Yes.", startSeconds: 0, endSeconds: 1), TimedSpeechPart(text: " Later.", startSeconds: 30, endSeconds: 31)]
        XCTAssertEqual(rules.paragraphs(of: [TimedSpeechPhrase(parts: parts)]).map(\.text), ["Yes.", "Later."])
    }

    func testSpeechWithoutAPauseEndsAtASentenceAndElseIsCutBetweenWords() {
        let sentences = (0..<20).map { number in phrase("This is sentence number \(number) here.", at: Double(number) * 3) }
        let atSentences = rules.paragraphs(of: sentences)
        XCTAssertEqual(atSentences.count, 2)
        XCTAssertEqual(atSentences[1].startSeconds, 45, "The first sentence that starts after 45 s of speech.")
        XCTAssertTrue(atSentences[0].text.hasSuffix("number 14 here."))

        let endless = rules.paragraphs(of: [phrase(Array(repeating: "word", count: 400).joined(separator: " "), at: 0)])
        XCTAssertEqual(endless.map(\.startSeconds), [0, 90, 180])
        XCTAssertTrue(endless.allSatisfy { paragraph in paragraph.text.split(separator: " ").allSatisfy { word in word == "word" } })
    }

    func testAParagraphNeverEndsInsideAWordOrBeforeItsPunctuation() {
        var short = TranscriptParagraphRules()
        short.longPauseSeconds = 1
        let parts = [TimedSpeechPart(text: "un", startSeconds: 0, endSeconds: 1), TimedSpeechPart(text: "believable", startSeconds: 5, endSeconds: 6),
                     TimedSpeechPart(text: "!", startSeconds: 9, endSeconds: 9), TimedSpeechPart(text: " Yes", startSeconds: 12, endSeconds: 13)]
        XCTAssertEqual(short.paragraphs(of: [TimedSpeechPhrase(parts: parts)]).map(\.text), ["unbelievable!", "Yes"])
    }

    func testLanguagesWithoutSpacesGetNone() {
        let japanese = [TimedSpeechPhrase(parts: [TimedSpeechPart(text: "おはよう。", startSeconds: 0, endSeconds: 1)]),
                        TimedSpeechPhrase(parts: [TimedSpeechPart(text: "始めます。", startSeconds: 1, endSeconds: 2)])]
        XCTAssertEqual(rules.paragraphs(of: japanese).map(\.text), ["おはよう。始めます。"])
        let korean = [TimedSpeechPhrase(parts: [TimedSpeechPart(text: "안녕하세요.", startSeconds: 0, endSeconds: 1)]),
                      TimedSpeechPhrase(parts: [TimedSpeechPart(text: "시작합니다.", startSeconds: 1, endSeconds: 2)])]
        XCTAssertEqual(rules.paragraphs(of: korean).map(\.text), ["안녕하세요. 시작합니다."])
    }

    func testAPartNeverEndsBeforeItStarts() {
        XCTAssertEqual(TimedSpeechPart(text: "a", startSeconds: 5, endSeconds: 2).endSeconds, 5)
    }

    /// Two hours of speech, a phrase of twelve words every five seconds.
    func testTwoHoursOfSpeechKeepEveryWordInOrder() {
        let phrases = (0..<1_440).map { number in phrase("p\(number) a b c d e f g h i j k.", at: Double(number) * 5, wordSeconds: 0.4) }
        let paragraphs = rules.paragraphs(of: phrases)
        let words = paragraphs.flatMap { paragraph in paragraph.text.split(separator: " ") }
        XCTAssertEqual(words.count, 1_440 * 12)
        XCTAssertEqual(words.filter { word in word.hasPrefix("p") }.map(String.init), (0..<1_440).map { number in "p\(number)" })
        XCTAssertEqual(paragraphs.map(\.startSeconds), paragraphs.map(\.startSeconds).sorted())
        XCTAssertTrue(zip(paragraphs, paragraphs.dropFirst()).allSatisfy { first, second in second.startSeconds - first.startSeconds <= 95 })
    }
}
