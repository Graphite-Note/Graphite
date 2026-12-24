/**
 * File: VaultAnswererTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Answers from a vault's notes with a made-up model: its replies read, checked, tried again and never invented.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

final class AnswerPromptsTests: XCTestCase {
    func testTheReplysMarksAreReadAndTakenOutOfTheAnswer() {
        XCTAssertEqual(AnswerPrompts.answer(inReply: "[2][1] Dana Lind repairs it [2].", passageCount: 3), .init(sources: [1, 0], answer: "Dana Lind repairs it."))
        XCTAssertEqual(AnswerPrompts.answer(inReply: "[1, 3]\nAt 14:00.", passageCount: 3), .init(sources: [0, 2], answer: "At 14:00."))
        XCTAssertEqual(AnswerPrompts.answer(inReply: "[1] [1]\nGate B4\nin the evening", passageCount: 1), .init(sources: [0], answer: "Gate B4 in the evening"))
    }

    func testAReplyWithoutASourceIsNoAnswer() {
        for reply in ["[0]", "[0] The notes do not say.", "Dana Lind.", "[7] Dana Lind.", "[1]", ""] {
            XCTAssertNil(AnswerPrompts.answer(inReply: reply, passageCount: 3), reply)
        }
        XCTAssertNil(AnswerPrompts.answer(inReply: "[1] Dana.", passageCount: 0))
    }

    func testOnlyAYesConfirms() {
        XCTAssertTrue(AnswerPrompts.confirms("Yes."))
        XCTAssertFalse(AnswerPrompts.confirms("No"))
        XCTAssertFalse(AnswerPrompts.confirms(""))
    }

    func testTheModelIsToldWhichDayTheQuestionMeans() {
        let question = VaultQuestion("What did I do last Tuesday?", days: [QuestionDay(words: "last Tuesday", possibleDates: ["2026-12-22"])])
        let prompt = AnswerPrompts.answer(to: question, from: [], today: "2026-12-24").prompt
        XCTAssertTrue(prompt.contains("Today is 2026-12-24. “last Tuesday” is 2026-12-22."), prompt)
    }
}

final class VaultAnswererTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)
    private let calendar = Calendar(identifier: .gregorian)
    /// Tells English and German apart by a word, and names every word with a capital.
    private let languages = LanguageReading(languageCode: { text in text.contains(" der ") || text.contains(" die ") ? "de" : "en" },
                                            namingWords: { text in text.split(separator: " ").map(String.init) })

    private func passage(_ path: String, _ text: String) throws -> NotePassage { NotePassage(path: try VaultPath(path), headings: [], text: text) }

    private func answer(_ question: String, passages: [NotePassage], reworded: [NotePassage]? = nil, missingWords: Set<String> = [],
                        languageSample: [String] = [], model: FakeAnswerModel) async throws -> VaultAnswer {
        let notes = AnswerNotes(passages: { asked, limit in
            let isReworded = asked.terms.contains { term in term.weight == VaultQuestion.addedWordWeight }
            return AnswerNotes.Found(passages: Array((isReworded ? reworded ?? passages : passages).prefix(limit)), missingWords: missingWords)
        }, languageSample: { languageSample })
        return try await VaultAnswerer(notes: notes, model: model, languages: languages).answer(question, now: now, calendar: calendar)
    }

    func testAConfirmedAnswerComesWithTheNotesItIsFrom() async throws {
        let heating = try passage("Heating.md", "Dana Lind repairs the heating."), garden = try passage("Garden.md", "Heating of the greenhouse.")
        let model = FakeAnswerModel { request in request.isCheck ? "Yes" : "[2] Dana Lind repairs it." }
        let found = try await answer("Who repairs the heating?", passages: [garden, heating], model: model)
        XCTAssertEqual(found, .answered("Dana Lind repairs it.", sources: [heating]))
        XCTAssertEqual(model.requests.count, 2, "One answer and one check.")
        XCTAssertFalse(model.requests[1].prompt.contains("greenhouse"), "The check reads only what the answer is from.")
    }

    func testAnAnswerTheCheckDoubtsIsNotGiven() async throws {
        let washing = try passage("Washing machine.md", "Bought in 2021.")
        let model = FakeAnswerModel { request in request.isCheck ? "No" : "[1] It was bought in 2021." }
        let found = try await answer("When was the dishwasher bought?", passages: [washing], missingWords: ["dishwas"], model: model)
        XCTAssertEqual(found, .unsure([washing]))
    }

    func testTheCheckIsToldTheWordNoNoteHas() async throws {
        let washing = try passage("Washing machine.md", "Bought in 2021.")
        let model = FakeAnswerModel { request in request.isCheck ? "No" : "[1] In 2021." }
        _ = try await answer("When was the dishwasher bought?", passages: [washing], missingWords: [VaultQuestion.searchedForm(of: "dishwasher")], model: model)
        XCTAssertTrue(model.requests[1].prompt.contains("does not contain the word dishwasher"), model.requests[1].prompt)
    }

    func testANumberTheNotesDoNotHaveIsDoubtedWithoutAskingTheCheck() async throws {
        let costs = try passage("Costs.md", "Hotel 120\nTrain 85")
        let model = FakeAnswerModel { request in request.isCheck ? "Yes" : "[1] It cost 205 in all." }
        let found = try await answer("What did the trip cost?", passages: [costs], model: model)
        XCTAssertEqual(found, .unsure([costs]))
        XCTAssertEqual(model.requests.count, 1)
    }

    func testNumbersAreFoundInTheNoteItsNameAndTheQuestion() throws {
        let sources = [try passage("Journal/2026-12-15.md", "Ran 12.5 km")]
        let question = VaultQuestion("How far did I run in week 51?")
        XCTAssertTrue(VaultAnswerer.holdsNumbers(of: "12.5 km on 2026-12-15 in week 51, in 2 parts", in: sources, question: question))
        XCTAssertFalse(VaultAnswerer.holdsNumbers(of: "13 km", in: sources, question: question))
    }

    /// Seen on 2026-12-24: the model wrote 84,000 yen as "eight thousand four hundred yen".
    func testANumberWrittenInJapaneseWordsIsQuotedAndNotTranslated() throws {
        let sources = [try passage("買い物.md", "洗濯機は八万四千円でした。")]
        let question = VaultQuestion("How much was the washing machine?")
        XCTAssertFalse(VaultAnswerer.holdsNumbers(of: "It cost eight thousand four hundred yen.", in: sources, question: question))
        XCTAssertTrue(VaultAnswerer.holdsNumbers(of: "八万四千円でした。", in: sources, question: question))
    }

    func testWithoutAnAnswerTheQuestionIsTriedOnceMoreInOtherWordsAndLanguages() async throws {
        let german = try passage("Zahnarzt.md", "Termin am Montag, der Arzt heisst Keller."), other = try passage("Other.md", "Nothing here.")
        let model = FakeAnswerModel { request in
            if request.isRewording { return "tooth doctor\nWer ist der Zahnarzt?" }
            if request.isCheck { return "Yes" }
            return request.prompt.contains("Keller") ? "[1] Keller." : "[0]"
        }
        let found = try await answer("Who is the dentist?", passages: [other], reworded: [german], languageSample: ["Das ist der Garten."], model: model)
        XCTAssertEqual(found, .answered("Keller.", sources: [german]))
        XCTAssertTrue(model.requests.contains { request in request.isRewording && request.prompt.contains("German") })
    }

    func testWhatNoNoteSaysIsSaidSoWithTheClosestNotes() async throws {
        let closest = try (1...6).map { number in try passage("Note \(number).md", "text") }
        let model = FakeAnswerModel { request in request.isRewording ? "other words" : "[0]" }
        let found = try await answer("Who won?", passages: closest, model: model)
        XCTAssertEqual(found, .notInNotes(closest: Array(closest.prefix(VaultAnswerer.maximumShownPassages))))
        XCTAssertEqual(model.requests.count, 2, "The same passages are not read twice.")
    }

    func testAVaultWithNoneOfTheWordsIsNotReadByTheModelForAnAnswer() async throws {
        let model = FakeAnswerModel { _ in "other words" }
        let found = try await answer("Who won?", passages: [], model: model)
        XCTAssertEqual(found, .notInNotes(closest: []))
        XCTAssertFalse(model.requests.contains(where: \.isAnswer))
    }

    func testAModelThatDeclinesLeavesTheNotesToSpeak() async throws {
        let heating = try passage("Heating.md", "Dana Lind repairs the heating.")
        let model = FakeAnswerModel { _ in throw FakeAnswerModel.Declined() }
        let found = try await answer("Who repairs the heating?", passages: [heating], model: model)
        XCTAssertEqual(found, .unsure([heating]))
    }

    func testWithoutAModelOnlyThePassagesAreShown() async throws {
        let heating = try passage("Heating.md", "Dana Lind repairs the heating.")
        let model = FakeAnswerModel(unavailability: .turnedOff)
        let found = try await answer("Who repairs the heating?", passages: [heating], model: model)
        XCTAssertEqual(found, .passagesOnly([heating], .turnedOff))
        let nothingFound = try await answer("Who repairs the heating?", passages: [], model: model)
        XCTAssertEqual(nothingFound, .notInNotes(closest: []))
        XCTAssertEqual(model.requests, [])
    }

    func testOnlyAsManyPassagesAreReadAsTheModelHoldsAtOnce() async throws {
        let long = try (1...8).map { number in try passage("Note \(number).md", "marker\(number) " + String(repeating: "word ", count: 130)) }
        let model = FakeAnswerModel(contextSize: 1_600) { request in request.isCheck ? "Yes" : "[1] A word." }
        _ = try await answer("Which word?", passages: long, model: model)
        XCTAssertTrue(model.requests[0].prompt.contains("marker1 "))
        XCTAssertFalse(model.requests[0].prompt.contains("marker4 "))
    }

    func testAStoppedQuestionStopsInsteadOfAnswering() async throws {
        let heating = try passage("Heating.md", "Dana Lind repairs the heating.")
        let model = FakeAnswerModel { _ in
            withUnsafeCurrentTask { task in task?.cancel() }
            throw CancellationError()
        }
        let notes = AnswerNotes(passages: { _, _ in AnswerNotes.Found(passages: [heating], missingWords: []) }, languageSample: { [] })
        let answerer = VaultAnswerer(notes: notes, model: model, languages: languages)
        let asking = Task { [now, calendar] in try await answerer.answer("Who repairs the heating?", now: now, calendar: calendar) }
        let result = await asking.result
        XCTAssertThrowsError(try result.get()) { error in XCTAssertTrue(error is CancellationError) }
    }
}
