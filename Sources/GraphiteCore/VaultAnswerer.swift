/**
 * File: VaultAnswerer.swift
 * -------------------------
 * Layer: Core
 * Description: Answers a question from a vault's notes, with the notes it took the answer from, or says that they do not hold it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

/// What a vault's notes say to a question.
public enum VaultAnswer: Equatable, Sendable {
    /// The notes state it; `sources` are the passages that do.
    case answered(String, sources: [NotePassage])
    /// The passages may answer it, which the check could not confirm: they are shown as the notes write them, the likeliest first.
    case unsure([NotePassage])
    /// The notes do not state it. The passages closest to it may still help; none when no note has a word of the question.
    case notInNotes(closest: [NotePassage])
    /// The device's language model cannot be asked: only the passages are shown, the likeliest first.
    case passagesOnly([NotePassage], AnswerModelUnavailability)
}

/// Finds passages, lets the language model answer from them, and has it check the answer. An answer that is not confirmed is
/// never given as one. A question that finds no answer is tried once more in other words and in the vault's other languages.
public struct VaultAnswerer: Sendable {
    /// Passages the model reads for the first try and for the second, which looks wider.
    static let passagesOfFirstTry = 8
    static let passagesOfSecondTry = 12
    /// Passages shown when there is no answer.
    static let maximumShownPassages = 4
    /// Tokens kept for the instructions, the question and the reply.
    static let tokensBesidePassages = 900
    static let maximumLanguageCount = 5

    private let notes: AnswerNotes
    private let model: any AnswerLanguageModel
    private let languages: LanguageReading

    public init(notes: AnswerNotes, model: any AnswerLanguageModel, languages: LanguageReading) {
        self.notes = notes
        self.model = model
        self.languages = languages
    }

    public func answer(_ text: String, now: Date, calendar: Calendar) async throws -> VaultAnswer {
        let days = QuestionDay.days(in: text, now: now, calendar: calendar)
        let question = VaultQuestion(text, days: days)
        let found = try await notes.passages(question, Self.passagesOfFirstTry)
        if let unavailability = model.unavailability {
            return found.passages.isEmpty ? .notInNotes(closest: []) : .passagesOnly(shown(found.passages), unavailability)
        }
        let today = QuestionDay.written(now, calendar: calendar)
        if let answer = try await answer(to: question, from: found, today: today) { return answer }
        let rewordings = try await rewordings(of: question)
        let widerQuestion = VaultQuestion(text, days: days, rewordings: rewordings)
        let foundAgain = rewordings.isEmpty ? found : try await notes.passages(widerQuestion, Self.passagesOfSecondTry)
        if !Set(foundAgain.passages).isSubset(of: found.passages), let answer = try await answer(to: widerQuestion, from: foundAgain, today: today) {
            return answer
        }
        return .notInNotes(closest: shown(found.passages.isEmpty ? foundAgain.passages : found.passages))
    }

    /// Nil when the passages do not state the answer.
    private func answer(to question: VaultQuestion, from found: AnswerNotes.Found, today: String) async throws -> VaultAnswer? {
        let passages = passagesThatFit(found.passages)
        guard !passages.isEmpty else { return nil }
        guard let replyText = try await reply(to: AnswerPrompts.answer(to: question, from: passages, today: today)) else {
            return .unsure(shown(passages)) // The model declined: the notes speak for themselves.
        }
        guard let reply = AnswerPrompts.answer(inReply: replyText, passageCount: passages.count) else { return nil }
        let sources = reply.sources.map { place in passages[place] }
        let check = AnswerPrompts.check(of: reply.answer, to: question, from: sources, missingWords: missingWords(of: question, in: found, besides: sources))
        guard Self.holdsNumbers(of: reply.answer, in: sources, question: question), try await self.reply(to: check).map(AnswerPrompts.confirms) == true else {
            return .unsure(shown(sources + passages.filter { passage in !sources.contains(passage) }))
        }
        return .answered(reply.answer, sources: sources)
    }

    private func rewordings(of question: VaultQuestion) async throws -> [String] {
        let questionLanguage = languages.languageCode(question.text)
        let codes = Set(try await notes.languageSample().compactMap(languages.languageCode)).subtracting([questionLanguage].compactMap(\.self))
        let english = Locale(identifier: "en")
        let names = codes.compactMap { code in english.localizedString(forLanguageCode: code) }.sorted().prefix(Self.maximumLanguageCount)
        let reply = try await reply(to: AnswerPrompts.rewording(of: question, inLanguages: Array(names)))
        return reply?.split(whereSeparator: \.isNewline).map(String.init) ?? []
    }

    /// Nil when the model declines: a request it finds unsafe, a language it does not write, or a text too long for it.
    private func reply(to request: AnswerPrompts.Request) async throws -> String? {
        do {
            return try await model.reply(to: request.prompt, instructions: request.instructions, maximumReplyTokens: request.maximumReplyTokens)
        } catch {
            try Task.checkCancellation()
            return nil
        }
    }

    /// The words the question names and no note has, such as the "quantum" of an exam no note is about. Only passages in the
    /// question's language can miss a word.
    private func missingWords(of question: VaultQuestion, in found: AnswerNotes.Found, besides sources: [NotePassage]) -> [String] {
        guard !found.missingWords.isEmpty, let questionLanguage = languages.languageCode(question.text),
              sources.contains(where: { passage in languages.languageCode(passage.text) == questionLanguage }) else { return [] }
        return languages.namingWords(question.text).filter { word in
            VaultQuestion.words(in: word).contains { part in found.missingWords.contains(VaultQuestion.searchedForm(of: part)) }
        }
    }

    /// Whether every number of the answer is written in its sources or in the question: a number that is not was made up or
    /// added together. Single digits are let through, for the notes may write them as words.
    static func holdsNumbers(of answer: String, in sources: [NotePassage], question: VaultQuestion) -> Bool {
        let written = numbers(in: ([question.text] + question.days.flatMap(\.possibleDates) + sources.flatMap { passage in
            [passage.path.rawValue, passage.text] + passage.headings
        }).joined(separator: " "))
        guard numbers(in: answer).allSatisfy({ number in number.count < 2 || written.contains(number) }) else { return false }
        // 八万四千円 came back as "eight thousand four hundred yen": such a number cannot be compared once it is translated.
        let isTranslated = !SearchTextTokens.containsLettersMatchedInsideWords(answer)
        return !isTranslated || !sources.contains { passage in passage.text.contains(/[〇一二三四五六七八九十百千万億]{2,}/) }
    }

    private static func numbers(in text: String) -> Set<String> {
        Set(text.split { character in !character.isWholeNumber }.map(String.init))
    }

    /// The best passages the model can read at once.
    private func passagesThatFit(_ passages: [NotePassage]) -> [NotePassage] {
        var remainingTokens = model.contextSize - Self.tokensBesidePassages
        return Array(passages.prefix { passage in
            remainingTokens -= AnswerPrompts.estimatedTokenCount(of: passage)
            return remainingTokens >= 0
        })
    }

    private func shown(_ passages: [NotePassage]) -> [NotePassage] {
        Array(passages.prefix(Self.maximumShownPassages))
    }
}
