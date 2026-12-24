/**
 * File: VaultPassageSearchTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The passages of a vault that a question may be answered from, found through its index.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

final class VaultPassageSearchTests: XCTestCase {
    private var index: VaultIndex!

    override func setUp() async throws {
        let directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
    }

    private func note(_ path: String, _ markdown: String) throws -> IndexedFile {
        IndexedFile(path: try VaultPath(path), size: 1, modified: Date(timeIntervalSince1970: 100), markdown: markdown)
    }

    private func found(_ question: VaultQuestion, limit: Int = 8) async throws -> AnswerNotes.Found {
        try await index.answerNotes.passages(question, limit)
    }

    func testThePassageThatAnswersIsFoundUnderItsHeadingInOtherForms() async throws {
        let filler = try (1...20).map { number in try note("Day \(number).md", "The weather was fine and the garden grew.") }
        try await index.update(filler + [
            note("House/Heating.md", "# Heating\nOld boiler.\n## Who to call\nDana Lind approves and repairs."), note("Approach.md", "The approach to the summit."),
        ], generation: "test")
        let passages = try await found(VaultQuestion("Who gives the approval for the heating?")).passages
        XCTAssertEqual(passages.first?.path.rawValue, "House/Heating.md")
        XCTAssertEqual(passages.first?.headings, ["Heating", "Who to call"])
    }

    func testAWordNoNoteHasIsTold() async throws {
        try await index.update([note("Washing machine.md", "Bought in 2021.")], generation: "test")
        let result = try await found(VaultQuestion("When was the dishwasher bought?"))
        XCTAssertTrue(result.missingWords.contains(VaultQuestion("dishwasher").terms[0].text))
        XCTAssertFalse(result.missingWords.contains(VaultQuestion("bought").terms[0].text))
    }

    func testADayFindsTheNoteNamedAfterItAndJapaneseTheTextItIsIn() async throws {
        try await index.update([
            note("Journal/2026-12-15.md", "Ran along the lake."), note("Journal/2026-12-16.md", "Ran again."), note("旅行.md", "京都の宿は駅の近くです。"),
        ], generation: "test")
        let day = QuestionDay(words: "December 15th", possibleDates: ["2026-12-15"])
        let ofTheDay = try await found(VaultQuestion("What did I do on December 15th?", days: [day])).passages
        XCTAssertEqual(ofTheDay.first?.path.rawValue, "Journal/2026-12-15.md")
        let japanese = try await found(VaultQuestion("京都の宿はどこですか")).passages
        XCTAssertEqual(japanese.map(\.path.rawValue), ["旅行.md"])
    }

    func testOnlyNotesAreReadAndTheLimitHolds() async throws {
        try await index.update([
            note("A.md", "The lighthouse."), note("B.md", "The lighthouse."), note("C.md", "The lighthouse."), note("Paper.pdf", "The lighthouse."),
        ], generation: "test")
        let all = try await found(VaultQuestion("lighthouse")).passages
        XCTAssertEqual(all.map(\.path.rawValue).sorted(), ["A.md", "B.md", "C.md"])
        let two = try await found(VaultQuestion("lighthouse"), limit: 2).passages
        XCTAssertEqual(two.count, 2)
    }

    func testQuotesAndSignsOfAQuestionDoNotBreakTheSearch() async throws {
        try await index.update([note("Music.md", "AC/DC, \"Thunderstruck\" (live)")], generation: "test")
        for question in ["What is \"Thunderstruck\"?", "AC/DC - live*", "NEAR(thunderstruck) OR", "'; DROP TABLE search; --", "???", ""] {
            _ = try await found(VaultQuestion(question))
        }
        let passages = try await found(VaultQuestion("Is \"Thunderstruck\" live*?")).passages
        XCTAssertEqual(passages.map(\.path.rawValue), ["Music.md"])
    }

    func testTheLanguageSampleHoldsNotesFromAllOverTheVault() async throws {
        try await index.update(try (1...300).map { number in try note("Note \(number).md", "Text \(number)") }, generation: "test")
        let sample = try await index.answerNotes.languageSample()
        XCTAssertGreaterThan(sample.count, 40)
        XCTAssertLessThanOrEqual(sample.count, 60)
    }
}
