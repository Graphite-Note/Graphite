/**
 * File: SearchTextMatching.swift
 * ------------------------------
 * Layer: Core
 * Description: Whether a name holds the text typed in a search field, whatever the capitals and accents, in every
 *              system language.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

extension String {
    /// Whether this text holds `searchText`, ignoring capitals and accents.
    ///
    /// In Turkish and Azerbaijani the capital of `i` is `İ`, and `I` is the capital of `ı`. The system's own comparison
    /// follows that, so on a Mac in those languages "inter" does not find the font "Inter", nor "insert" the command
    /// "Insert Table". Names here are in any language, so there the text is also looked for by the common rules.
    public func containsSearchText(_ searchText: String, locale: Locale = .current) -> Bool {
        let ignoringCapitalsAndAccents: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if range(of: searchText, options: ignoringCapitalsAndAccents, range: nil, locale: locale) != nil { return true }
        guard let languageCode = locale.language.languageCode?.identifier, ["tr", "az"].contains(languageCode) else { return false }
        return range(of: searchText, options: ignoringCapitalsAndAccents, range: nil, locale: .withCommonCapitals) != nil
    }
}

extension Locale {
    /// A language in which `I` is the capital of `i`. Named, as a search without a locale takes three times as long.
    fileprivate static let withCommonCapitals = Locale(identifier: "en_US_POSIX")
}
