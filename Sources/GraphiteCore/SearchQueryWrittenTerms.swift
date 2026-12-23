/**
 * File: SearchQueryWrittenTerms.swift
 * -----------------------------------
 * Layer: Core
 * Description: A search query parted into its terms as they are written, for advice that names or leaves out one of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

extension SearchQueryParser {
    /// The query's characters with plain quotes: the iPad keyboard turns typed quotes into curly ones.
    static func charactersWithPlainQuotes(of query: String) -> [Character] {
        Array(query.replacingOccurrences(of: "[\u{201C}\u{201D}\u{201E}\u{201F}\u{2033}]", with: "\"", options: .regularExpression))
    }

    /// The query's terms as written, parted at the spaces between them: a phrase, a property, a group and a regular expression
    /// stay whole, each with the operator and the `-` before it (`path:"My Folder"`, `-(paris rome)`, `path: Trips`).
    public static func writtenTerms(in query: String) -> [String] {
        let characters = charactersWithPlainQuotes(of: query)
        var terms: [String] = []
        var index = 0
        while index < characters.count {
            if characters[index].isWhitespace { index += 1; continue }
            let start = index
            var groupDepth = 0
            while index < characters.count {
                let character = characters[index]
                if character.isWhitespace {
                    // An operator belongs to the term after it, also after a space.
                    let written = String(characters[start..<index].drop { sign in sign == "-" })
                    guard groupDepth > 0 || (written.hasSuffix(":") && SearchScope(rawValue: written.dropLast().lowercased()) != nil) else { break }
                    while index < characters.count, characters[index].isWhitespace { index += 1 }
                    continue
                }
                let startsPattern = index == start || characters[index - 1].isWhitespace || "-(:".contains(characters[index - 1])
                if character == "\"" {
                    index = readDelimited(characters, from: index + 1, closing: "\"").1
                } else if character == "[", let closing = closingBracketIndex(in: characters, from: index + 1) {
                    index = closing + 1
                } else if character == "/", startsPattern, let closing = regularExpressionClosingIndex(in: characters, from: index + 1), closing > index + 1 {
                    index = closing + 1
                } else {
                    if character == "(" { groupDepth += 1 } else if character == ")" { groupDepth = max(0, groupDepth - 1) }
                    index += 1
                }
            }
            terms.append(String(characters[start..<index]).trimmingCharacters(in: .whitespaces))
        }
        return terms
    }
}
