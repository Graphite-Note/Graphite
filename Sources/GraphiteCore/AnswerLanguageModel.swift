/**
 * File: AnswerLanguageModel.swift
 * -------------------------------
 * Layer: Core
 * Description: What answering from notes needs of the device: a language model, and the languages and naming words of a text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

/// Why the device's language model cannot write an answer.
public enum AnswerModelUnavailability: Equatable, Sendable {
    case deviceNotSupported
    case turnedOff
    /// Still being downloaded by the system.
    case notReady
    case unknown
}

/// A language model on the device. A protocol because tests answer in its place: the real one is on few devices, and words
/// its answers differently from one system version to the next.
public protocol AnswerLanguageModel: Sendable {
    /// Nil while the model can be asked.
    var unavailability: AnswerModelUnavailability? { get }
    /// How much the model reads and writes for one request, in tokens.
    var contextSize: Int { get }
    /// The model's reply, of no more than `maximumReplyTokens`. Throws when the model declines or the text is too long for it.
    func reply(to prompt: String, instructions: String, maximumReplyTokens: Int) async throws -> String
}

/// What the system tells about a text's language.
public struct LanguageReading: Sendable {
    /// The language code of a text ("de"), or nil when it is not clear.
    public let languageCode: @Sendable (String) -> String?
    /// The nouns, names and adjectives of a text, as written.
    public let namingWords: @Sendable (String) -> [String]

    public init(languageCode: @escaping @Sendable (String) -> String?, namingWords: @escaping @Sendable (String) -> [String]) {
        self.languageCode = languageCode
        self.namingWords = namingWords
    }
}

/// Where the passages come from: the index of one vault.
public struct AnswerNotes: Sendable {
    public struct Found: Equatable, Sendable {
        /// Best first.
        public let passages: [NotePassage]
        /// Words of the question, as `VaultQuestion.Term.text`, that no note has.
        public let missingWords: Set<String>

        public init(passages: [NotePassage], missingWords: Set<String>) {
            self.passages = passages
            self.missingWords = missingWords
        }
    }

    public let passages: @Sendable (VaultQuestion, _ limit: Int) async throws -> Found
    /// The beginnings of some notes, to tell which languages the vault is written in.
    public let languageSample: @Sendable () async throws -> [String]

    public init(passages: @escaping @Sendable (VaultQuestion, _ limit: Int) async throws -> Found,
                languageSample: @escaping @Sendable () async throws -> [String]) {
        self.passages = passages
        self.languageSample = languageSample
    }
}
