/**
 * File: BaseHTMLMarkupValue.swift
 * -------------------------------
 * Layer: Core
 * Description: What single values in a base's `html()` markup stand for: a character reference, a link's address, and how
 *              full a progress bar is.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

enum BaseHTMLMarkupValue {
    private static let linkSchemes: Set<String> = ["http", "https", "mailto"]
    /// Named characters formulas use beyond the ones pasted markup has (`HTMLToMarkdown`).
    private static let additionalNamedCharacters: [String: String] = ["check": "✓", "cross": "✗", "star": "☆", "starf": "★"]

    /// The text of a character reference by what stands between its `&` and `;`, such as `eacute`, `#123` or `#x1F`; nil
    /// for a name nothing has.
    static func text(ofCharacterReference name: String) -> String? {
        guard name.hasPrefix("#") else { return HTMLToMarkdown.characterByEntityName[name] ?? additionalNamedCharacters[name] }
        let digits = name.dropFirst()
        let codePoint = digits.hasPrefix("x") || digits.hasPrefix("X") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits, radix: 10)
        // A code point that is no character (zero, a surrogate, beyond Unicode) shows
        // as the replacement character, as browsers show it.
        return codePoint.map { codePoint in codePoint == 0 ? "\u{FFFD}" : String(Unicode.Scalar(codePoint) ?? "\u{FFFD}") }
    }

    /// How full a `<progress>` or `<meter>` is, such as "40%"; nil for one that says no value.
    static func percentageText(_ attributes: [String: String]) -> String? {
        func number(_ attributeName: String) -> Double? {
            attributes[attributeName].flatMap { text in Double(decimalText: text.trimmingCharacters(in: .whitespaces)) }
        }
        guard let value = number("value") else { return nil }
        let minimum = number("min") ?? 0, maximum = number("max") ?? 1
        let share = (value - minimum) / (maximum - minimum)
        guard maximum > minimum, share.isFinite else { return nil }
        return "\(Int((min(max(share, 0), 1) * 100).rounded()))%"
    }

    /// A destination a tap may open: a web or mail address. Anything else, such as
    /// `javascript:`, `file:` or another app's scheme, is no link.
    static func linkDestination(_ reference: String) -> URL? {
        let trimmedReference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let destination = URL(string: trimmedReference), let scheme = destination.scheme?.lowercased(),
              linkSchemes.contains(scheme) else { return nil }
        return destination
    }
}
