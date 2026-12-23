/**
 * File: PDFFindWordings.swift
 * ---------------------------
 * Layer: UI
 * Description: The ways a page of a PDF may have the text typed in the find field: as typed, and with typographic
 *              apostrophes and quotation marks for the straight ones.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(macOS)
import Foundation

/// PDFKit's find compares the text typed with the page's text as it stands: "don't" was not found in a PDF that prints it
/// with a curly apostrophe. A text that goes on over the end of a line is `PDFFindLineEnds`' to find.
enum PDFFindWordings {
    /// The text itself, and its other wording when that is different.
    static func wordings(of text: String) -> [String] {
        let typographicText = typographic(text)
        return typographicText == text ? [text] : [text, typographicText]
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
