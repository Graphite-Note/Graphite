/**
 * File: SpokenLanguageChoice.swift
 * --------------------------------
 * Layer: Core
 * Description: Which of the languages a device can transcribe answers to the language a person has chosen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// The languages a device can transcribe, by locale identifier (`en_US`), and the one that stands for a wanted language.
public enum SpokenLanguageChoice {
    /// The one of `available` that answers to `wanted`: the same region, else the language in the same script and in the
    /// region most of its speakers live in, else in any region. Nil when the device cannot transcribe the language.
    public static func closest(to wanted: String, among available: [String]) -> String? {
        let wantedLanguage = SpokenLanguage(wanted)
        let candidates = available.map { identifier in (identifier: identifier, language: SpokenLanguage(identifier)) }
            .filter { candidate in candidate.language.code == wantedLanguage.code && candidate.language.script == wantedLanguage.script }
        let sameRegion = candidates.first { candidate in candidate.language.region == wantedLanguage.region }
        let mainRegion = SpokenLanguage(wantedLanguage.code + "_" + wantedLanguage.script).region
        let largest = candidates.first { candidate in candidate.language.region == mainRegion }
        return (sameRegion ?? largest ?? candidates.min { first, second in first.identifier < second.identifier })?.identifier
    }
}

/// A locale's language, script and region, each filled in with the language's most likely one where the identifier has none.
private struct SpokenLanguage {
    let code: String
    let script: String
    let region: String?

    init(_ identifier: String) {
        let language = Locale.Language(identifier: identifier)
        let filledIn = Locale.Language(identifier: language.maximalIdentifier)
        code = filledIn.languageCode?.identifier ?? identifier
        script = filledIn.script?.identifier ?? ""
        region = filledIn.region?.identifier
    }
}
