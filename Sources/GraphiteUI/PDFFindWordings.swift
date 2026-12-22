/**
 * File: PDFFindWordings.swift
 * ---------------------------
 * Layer: UI
 * Description: The ways a page of a PDF may have the text typed in the find field: with a line of the page ending
 *              between two of its words, and with typographic apostrophes and quotation marks for the straight ones.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import Foundation

/// PDFKit's find compares the text typed with the page's text as it stands, where each line ends with a line break: a
/// phrase that goes on in the next line was not found, nor "don't" in a PDF that prints it with a curly apostrophe.
enum PDFFindWordings {
    /// The most spaces of a text that are also tried as the end of a line, so a pasted paragraph does not search the PDF
    /// hundreds of times over.
    private static let maximumLineEnds = 24

    /// The text itself first, then the other wordings, all different. A page breaks a phrase over two lines, rarely over
    /// three, which is not looked for.
    static func wordings(of text: String) -> [String] {
        let typographicText = typographic(text)
        let quotations = typographicText == text ? [text] : [text, typographicText]
        return quotations + quotations.flatMap { quotation in
            quotation.indices.filter { index in quotation[index] == " " }.prefix(maximumLineEnds).map { index in
                quotation.replacingCharacters(in: index...index, with: "\n")
            }
        }
    }

    /// The text with curly quotation marks, an opening one at the start and after a space or an opening bracket.
    private static func typographic(_ text: String) -> String {
        var opensQuotation = true
        return String(text.map { character in
            defer { opensQuotation = character.isWhitespace || "([{".contains(character) }
            switch character {
            case "'": return opensQuotation ? "‘" : "’"
            case "\"": return opensQuotation ? "“" : "”"
            default: return character
            }
        })
    }
}
#endif
