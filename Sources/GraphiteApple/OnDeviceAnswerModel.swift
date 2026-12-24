/**
 * File: OnDeviceAnswerModel.swift
 * -------------------------------
 * Layer: Apple
 * Description: Apple's language model on the device, and the system's reading of a text's language, for answers from notes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import FoundationModels
import GraphiteCore
import NaturalLanguage

/// Apple's on-device language model (`SystemLanguageModel`). Nothing leaves the device. Each request has a session of its own,
/// so no question sees an earlier one, and the system loads the model only when a question is asked.
public struct OnDeviceAnswerModel: AnswerLanguageModel {
    /// The notes are the person's own and the answer only repeats them, which is what this setting is for.
    private var model: SystemLanguageModel { SystemLanguageModel(guardrails: .permissiveContentTransformations) }

    public init() {}

    public var unavailability: AnswerModelUnavailability? {
        switch model.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): .deviceNotSupported
        case .unavailable(.appleIntelligenceNotEnabled): .turnedOff
        case .unavailable(.modelNotReady): .notReady
        case .unavailable: .unknown
        }
    }

    public var contextSize: Int { model.contextSize }

    public func reply(to prompt: String, instructions: String, maximumReplyTokens: Int) async throws -> String {
        // The likeliest words each time, so the same question to the same notes has the same answer.
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: maximumReplyTokens)
        return try await LanguageModelSession(model: model, instructions: instructions).respond(to: prompt, options: options).content
    }
}

extension LanguageReading {
    /// The system's language recognition, which runs on the device.
    public static let system = LanguageReading(languageCode: { text in
        NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue
    }, namingWords: { text in
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text
        return tagger.tags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitPunctuation, .omitWhitespace])
            .filter { tag, _ in tag == .noun || tag == .adjective || tag == .otherWord }.map { _, range in String(text[range]) }
    })
}
