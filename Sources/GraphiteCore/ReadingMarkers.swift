/**
 * File: ReadingMarkers.swift
 * --------------------------
 * Layer: Core
 * Description: The private-use characters the reading-view rewrite puts into a note's text, and the escape for the note's own.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import Foundation

/// The private-use characters the reading-view rewrite (`ObsidianInlineMarkup`) puts into a
/// note's text so the renderer's parser keeps colored and highlighted runs, checkboxes and
/// numbered equations in place, and the escape that keeps the note's own such characters
/// apart from them. The reading view and Live Preview both read the markers and restore the
/// escaped characters through this one type.
package enum ReadingMarkers {
    package static let colorStartMarker: Character = "\u{E000}"
    package static let colorHexEndMarker: Character = "\u{E001}"
    package static let colorEndMarker: Character = "\u{E002}"
    package static let highlightStartMarker: Character = "\u{E003}"
    package static let highlightEndMarker: Character = "\u{E004}"
    /// Stand for a task's `[ ]` and `[x]`, which the reading view draws as checkboxes.
    package static let uncheckedTaskMarker: Character = "\u{E005}"
    package static let checkedTaskMarker: Character = "\u{E006}"
    /// Stands for a `<br>` of the note, a line break within a paragraph or a table cell.
    package static let lineBreakMarker: Character = "\u{E007}"
    /// Around text of the note in `<u>`, which is underlined.
    package static let underlineStartMarker: Character = "\u{E00C}"
    package static let underlineEndMarker: Character = "\u{E00D}"
    /// Around text of the note on a coloured background (`<span style="background-color:…">`): the start, then the
    /// colour's hex and `colorHexEndMarker`, and the end.
    package static let backgroundStartMarker: Character = "\u{E008}"
    package static let backgroundEndMarker: Character = "\u{E00E}"
    /// Around text of the note in a smaller or larger font (`<small>`, `<font size>`, a `font-size` in a `style`):
    /// the start, then the factor its font is scaled by and `colorHexEndMarker`, and the end.
    package static let fontScaleStartMarker: Character = "\u{E00F}"
    package static let fontScaleEndMarker: Character = "\u{E010}"
    /// Around a display formula that has equation numbers, kept as written with its `\tag`
    /// commands, which the reading view lays out itself.
    package static let numberedEquationStartMarker: Character = "\u{E00A}"
    package static let numberedEquationEndMarker: Character = "\u{E00B}"
    static let numberedEquationStartScalar: Unicode.Scalar = "\u{E00A}"
    static let numberedEquationEndScalar: Unicode.Scalar = "\u{E00B}"
    /// Beside a `**` or `*` that Obsidian reads as bold or italic but CommonMark does not, as the closing `**` of
    /// `**Note:**text` (`ReadingEmphasisDelimiters`): framed as punctuation while the Markdown is parsed, it lets the
    /// delimiter open or close, and it is removed with its frames (`ReadingMarkerPunctuation.removingFrames`).
    package static let emphasisJoinMarker: Character = "\u{E011}"
    /// Around a highlight's text in a colour (`==🔴text==`): the start, then the colour's name (`HighlightColor`'s raw
    /// value) and `colorHexEndMarker`, and the end. A highlight without a colour keeps `highlightStartMarker`.
    package static let coloredHighlightStartMarker: Character = "\u{E012}"
    package static let coloredHighlightEndMarker: Character = "\u{E013}"
    /// Around bold, italic, struck-through and code text inside a link, which the parser would read as plain text
    /// (`ReadingLinkTextStyles`).
    static let linkBoldStartMarker: Character = "\u{E014}"
    static let linkBoldEndMarker: Character = "\u{E015}"
    static let linkItalicStartMarker: Character = "\u{E016}"
    static let linkItalicEndMarker: Character = "\u{E017}"
    static let linkStrikethroughStartMarker: Character = "\u{E018}"
    static let linkStrikethroughEndMarker: Character = "\u{E019}"
    static let linkCodeStartMarker: Character = "\u{E01A}"
    static let linkCodeEndMarker: Character = "\u{E01B}"
    /// Around the LaTeX a formula is drawn from when it uses macros defined in formulas before it: the formula as it is
    /// written follows the end, for a copy of the text (`ReadingMathPreparation.writtenLatex(of:)`).
    package static let expandedFormulaStartMarker: Character = "\u{E01C}"
    package static let expandedFormulaEndMarker: Character = "\u{E01D}"
    package static let expandedFormulaStartScalar: Unicode.Scalar = "\u{E01C}"
    package static let expandedFormulaEndScalar: Unicode.Scalar = "\u{E01D}"

    /// The markers, U+E000 to U+E008 and U+E00A to U+E01D, and the escape lead, U+E009. A note's own character in
    /// this range, such as an icon-font glyph, is escaped, so it is not turned into a checkbox or a color that
    /// deletes the text after it.
    private static let escapedScalarValues: ClosedRange<UInt32> = 0xE000...0xE01D
    package static let escapeLead: Unicode.Scalar = "\u{E009}"
    /// A character `escapedScalarValues.lowerBound + n` is written as the lead, then the
    /// scalar `standInOffset` above it, past the last marker. Stand-ins follow a lead only when written here.
    private static let standInOffset: UInt32 = 0x20

    /// A `$` the note writes as `\$`, which is no formula's: an escape like those above, whose stand-in is past theirs.
    static let escapedDollar = String(String.UnicodeScalarView([escapeLead, dollarStandIn]))
    private static let dollarStandIn: Unicode.Scalar = "\u{E03E}"
    /// A `|` that must not end a table's cell: an escape like the dollar's.
    private static let escapedPipe = String(String.UnicodeScalarView([escapeLead, pipeStandIn]))
    private static let pipeStandIn: Unicode.Scalar = "\u{E03F}"

    /// `text` with each character in the marker range written as the escape lead followed
    /// by a stand-in; `original(ofStandIn:)` gives the character back.
    package static func escaping(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { scalar in escapedScalarValues.contains(scalar.value) }) else { return text }
        var escaped = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if escapedScalarValues.contains(scalar.value), let standIn = Unicode.Scalar(scalar.value + standInOffset) {
                escaped.append(escapeLead)
                escaped.append(standIn)
            } else {
                escaped.append(scalar)
            }
        }
        return String(escaped)
    }

    /// What stands in code for a character written by its name or number: `&#124;` is how a table's cell holds a `|`, a line
    /// break is a space there, as in HTML, and a private-use character is no marker.
    static func codeText(ofCharacterReference character: String) -> String {
        if character == "|" { return escapedPipe }
        return character.allSatisfy(\.isNewline) ? " " : escaping(character)
    }

    /// The character an escape lead followed by `standIn` stands for, or nil when `standIn`
    /// is not a stand-in.
    package static func original(ofStandIn standIn: Unicode.Scalar) -> Unicode.Scalar? {
        if standIn == dollarStandIn { return "$" }
        if standIn == pipeStandIn { return "|" }
        guard standIn.value >= standInOffset, escapedScalarValues.contains(standIn.value - standInOffset) else { return nil }
        return Unicode.Scalar(standIn.value - standInOffset)
    }
}
