/**
 * File: NotePassagesTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: A note cut into passages, the words of a question, and which passages rank first for it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NotePassagesTests: XCTestCase {
    private func passages(_ note: String) throws -> [NotePassage] {
        NotePassages.passages(ofNote: note, at: try VaultPath("Folder/Note.md"))
    }

    func testEachHeadingStartsAPassageThatKnowsTheHeadingsAroundIt() throws {
        let found = try passages("Intro\n\n# Trip\nPacked.\n## Flight\nGate B4.\n# Costs\n120 francs.\n")
        XCTAssertEqual(found.map(\.headings), [[], ["Trip"], ["Trip", "Flight"], ["Costs"]])
        XCTAssertEqual(found.map(\.text), ["Intro", "Packed.", "Gate B4.", "120 francs."])
    }

    func testThePropertiesAreAPassageWithoutTheirDashes() throws {
        XCTAssertEqual(try passages("---\nauthor: Le Guin\nrating: 5\n---\nA fine book.").map(\.text), ["author: Le Guin\nrating: 5", "A fine book."])
    }

    func testANumberSignInACodeBlockIsNoHeading() throws {
        let found = try passages("# Server\n```sh\n# restart it\nmake restart\n```\n")
        XCTAssertEqual(found.map(\.headings), [["Server"]])
        XCTAssertTrue(found[0].text.contains("# restart it"))
    }

    func testALongNoteIsCutBetweenItsLinesAndLosesNone() throws {
        let lines = (1...80).map { number in "Line \(number) says something about the garden." }
        let found = try passages(lines.joined(separator: "\n"))
        XCTAssertGreaterThan(found.count, 4)
        XCTAssertEqual(found.flatMap { passage in passage.text.components(separatedBy: "\n") }, lines)
        for passage in found { XCTAssertLessThanOrEqual(passage.text.utf16.count, NotePassages.maximumLength + 20) }
    }

    func testTextWithoutLineBreaksIsCutBetweenItsSentences() throws {
        let sentences = (1...60).map { number in "Sentence number \(number) is here." }
        let found = try passages(sentences.joined(separator: " "))
        XCTAssertGreaterThan(found.count, 1)
        for sentence in sentences { XCTAssertEqual(found.count { passage in passage.text.contains(sentence) }, 1, sentence) }
    }

    func testEachPassageOfALongTableStartsWithTheTablesHeader() throws {
        let rows = (1...120).map { number in "| Seed \(number) | \(number) weeks |" }
        let found = try passages("Seeds:\n| Name | Time |\n| --- | --- |\n" + rows.joined(separator: "\n") + "\n\nAfter the table.")
        XCTAssertGreaterThan(found.count, 2)
        for passage in found.dropFirst() where passage.text.contains("Seed ") { XCTAssertTrue(passage.text.hasPrefix("| Name | Time |\n| --- | --- |"), passage.text) }
        for row in rows { XCTAssertEqual(found.count { passage in passage.text.contains(row) }, 1, row) }
    }

    func testAnEmptyNoteHasNoPassage() throws {
        XCTAssertEqual(try passages(""), [])
        XCTAssertEqual(try passages("\n\n# Only a heading\n\n"), [])
    }

    func testTheExcerptIsTheLineThatSharesMostWordsAndReadsWithoutItsMarkdown() throws {
        let passage = NotePassage(path: try VaultPath("Heating.md"), headings: [], text: "Bought in 2019.\n- **Repairs:** call [[Dana Lind]]\n| --- |")
        XCTAssertEqual(passage.readableExcerpt(sharingWordsWith: "Who repairs the heating? Dana Lind"), "Repairs: call Dana Lind")
    }
}

final class VaultQuestionTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .gmt
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
    }

    func testAWordIsLookedForByThePartItsOtherFormsShare() {
        XCTAssertEqual(VaultQuestion.searchedForm(of: "approves"), VaultQuestion.searchedForm(of: "approval"))
        XCTAssertEqual(VaultQuestion.searchedForm(of: "bus"), "bus")
        XCTAssertEqual(VaultQuestion.searchedForm(of: "20261215"), "20261215")
        XCTAssertEqual(VaultQuestion.searchedForm(of: "東京旅行"), "東京旅行")
    }

    func testAccentsAndCaseDoNotMatter() {
        XCTAssertEqual(VaultQuestion("CAFÉ").terms, VaultQuestion("cafe").terms)
    }

    func testJapaneseIsPartedIntoWordsLookedForInsideTheText() {
        let terms = VaultQuestion("京都の宿はどこですか").terms
        XCTAssertTrue(terms.contains { term in term.text == "京都" && term.match == .insideText }, "\(terms)")
    }

    func testEachWordIsTakenOnceAndTheQuestionsOwnCountMoreThanARewordings() throws {
        let terms = VaultQuestion("dentist dentist", rewordings: ["dentist, Zahnarzt"]).terms
        XCTAssertEqual(terms.count, 2)
        XCTAssertGreaterThan(try XCTUnwrap(terms.first).weight, try XCTUnwrap(terms.last).weight)
    }

    func testADayWithoutAYearThatIsStillToComeIsLookedForInTheYearBeforeToo() throws {
        let days = QuestionDay.days(in: "What did I do on December 15th?", now: try date(2026, 11, 2), calendar: calendar)
        XCTAssertEqual(days.first?.possibleDates, ["2025-12-15", "2026-12-15"])
        XCTAssertEqual(VaultQuestion("x", days: days).terms.first?.match, .phrase)
    }

    func testADayInThePastOrWithItsYearIsOneDate() throws {
        let now = try date(2026, 12, 24)
        XCTAssertEqual(QuestionDay.days(in: "What did I do on December 15th?", now: now, calendar: calendar).first?.possibleDates, ["2026-12-15"])
        XCTAssertEqual(QuestionDay.days(in: "What happens on March 3, 2027?", now: now, calendar: calendar).first?.possibleDates, ["2027-03-03"])
        XCTAssertEqual(QuestionDay.days(in: "Who repairs the heating?", now: now, calendar: calendar), [])
    }
}

final class PassageRankingTests: XCTestCase {
    private func ranking(_ question: String, noteCounts: [String: Int], totalNoteCount: Int = 100) -> PassageRanking {
        PassageRanking(terms: VaultQuestion(question).terms.compactMap { term in
            noteCounts[term.text].map { count in PassageRanking.CountedTerm(term, noteCount: count, totalNoteCount: totalNoteCount) }
        })
    }

    private func passage(_ path: String, _ text: String, headings: [String] = []) throws -> NotePassage {
        NotePassage(path: try VaultPath(path), headings: headings, text: text)
    }

    func testAWordFewNotesHaveCountsMoreThanOneMostHave() throws {
        let ranked = ranking("the heating", noteCounts: ["the": 98, "heati": 2])
        XCTAssertEqual(ranked.terms.map(\.term.text), ["heati"], "A word nearly every note has says nothing.")
        let common = try passage("A.md", "the the the the"), rare = try passage("B.md", "Heating: call Dana.")
        XCTAssertEqual(ranked.best(5, of: [common, rare]), [rare])
    }

    func testTheNotesNameAndHeadingsCountForALineThatDoesNotRepeatThem() throws {
        let ranked = ranking("lasagne oven", noteCounts: ["lasag": 2, "ove": 20])
        let named = try passage("Lasagne.md", "In the oven for 40 minutes."), other = try passage("Bread.md", "In the oven for 50 minutes.")
        XCTAssertEqual(ranked.best(2, of: [other, named]), [named, other])
    }

    func testEqualPassagesFollowTheirPathAndTheLimitHolds() throws {
        let ranked = ranking("garden", noteCounts: ["gard": 3])
        let notes = try ["C.md", "A.md", "B.md"].map { path in try passage(path, "garden") }
        XCTAssertEqual(ranked.best(2, of: notes).map(\.path.rawValue), ["A.md", "B.md"])
    }
}
