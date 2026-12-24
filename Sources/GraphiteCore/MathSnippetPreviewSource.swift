/**
 * File: MathSnippetPreviewSource.swift
 * ------------------------------------
 * Layer: Core
 * Description: The LaTeX a preview of the formula being typed is drawn from: the formula with the cursor marked in it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// The formula around the cursor, ready to be typeset beside it.
public struct MathSnippetPreviewSource: Equatable, Sendable {
    /// How the cursor and the group around it are marked: LaTeX and `#rrggbb` colors.
    public struct Marks: Equatable, Sendable {
        /// What stands at the cursor; empty for no mark.
        public let cursor: String
        public let cursorColor: String
        /// The background of the `{…}` around the cursor; nil leaves it as it is.
        public let groupColor: String?

        public init(cursor: String, cursorColor: String, groupColor: String?) {
            self.cursor = cursor
            self.cursorColor = cursorColor
            self.groupColor = groupColor
        }
    }

    /// The formula as it is written.
    public let plain: String
    /// The formula with its marks; `plain` where a mark would change what the LaTeX says.
    public let marked: String

    private init(plain: String, marked: String) {
        self.plain = plain
        self.marked = marked
    }

    /// The same with what the formulas before it define, which are no part of its own text.
    package func drawn(with macros: LaTeXMacros) -> MathSnippetPreviewSource {
        guard !macros.isEmpty else { return self }
        return MathSnippetPreviewSource(plain: LaTeXMacroExpansion.expanding(plain, with: macros), marked: LaTeXMacroExpansion.expanding(marked, with: macros))
    }

    /// - Parameters:
    ///   - quoteMarkerSource: The line the formula begins in, whose quote markers its other lines have too.
    ///   - areas: The commands whose arguments hold a name or text, where a mark breaks the formula.
    init(latex: String, cursor: Int, quoteMarkerSource: String, marks: Marks, areas: LaTeXMacroAreas) {
        plain = Self.withoutQuoteMarkers(latex, asIn: quoteMarkerSource)
        let formula = LaTeXFormula(latex)
        guard let position = Self.markPosition(for: min(max(cursor, 0), formula.units.count), in: formula, areas: areas) else {
            marked = plain
            return
        }
        let mark = marks.cursor.isEmpty ? "" : "{\\textcolor{\(marks.cursorColor)}{\(marks.cursor)}}"
        let end = formula.units.count
        guard let groupColor = marks.groupColor, let group = Self.innermostGroup(of: formula, around: position) else {
            marked = Self.withoutQuoteMarkers(formula.text(0..<position) + mark + formula.text(position..<end), asIn: quoteMarkerSource)
            return
        }
        let boxed = formula.text(group.lowerBound..<position) + mark + formula.text(position..<group.upperBound)
        marked = Self.withoutQuoteMarkers(formula.text(0..<group.lowerBound) + "\\colorbox{\(groupColor)}{" + boxed + "}"
                                              + formula.text(group.upperBound..<end), asIn: quoteMarkerSource)
    }

    /// Where the cursor's mark can stand: at the cursor, or after the command it is in; nil
    /// where a mark would change what the LaTeX says.
    private static func markPosition(for cursor: Int, in formula: LaTeXFormula, areas: LaTeXMacroAreas) -> Int? {
        for enclosure in formula.enclosures(at: cursor) {
            if case .argument(let command, let index) = enclosure.kind, areas.kind(command: command, argumentIndex: index) != nil { return nil }
        }
        guard let token = formula.tokens.first(where: { token in token.range.lowerBound < cursor && cursor <= token.range.upperBound }) else { return cursor }
        switch token.kind {
        case .comment: return nil
        case .character: return cursor
        case .command, .escapedSign:
            // `\frac▶{a}` would make the mark the fraction's numerator.
            return opensArgument(formula.units, from: token.range.upperBound) ? nil : token.range.upperBound
        }
    }

    private static func opensArgument(_ units: [UInt16], from position: Int) -> Bool {
        let next = units[position...].first { unit in ![0x20, 0x09, 0x0A, 0x0D].contains(unit) }
        return next == UInt16(UInt8(ascii: "{")) || next == UInt16(UInt8(ascii: "["))
    }

    /// The inside of the innermost `{…}` that holds `position`; nil for one with cells or
    /// lines, which cannot stand in a box.
    private static func innermostGroup(of formula: LaTeXFormula, around position: Int) -> Range<Int>? {
        let pair = formula.brackets().pairs.last { pair in
            formula.text(pair.opening) == "{" && pair.opening.upperBound <= position && position <= pair.closing.lowerBound
        }
        guard let pair else { return nil }
        let inside = pair.opening.upperBound..<pair.closing.lowerBound, written = formula.text(inside)
        return written.contains("&") || written.contains("\\\\") ? nil : inside
    }

    /// The lines of a formula in a quote start with its `>` signs, which are not LaTeX.
    private static func withoutQuoteMarkers(_ latex: String, asIn source: String) -> String {
        let depth = source.prefix { character in character == ">" || character == " " || character == "\t" }.count { character in character == ">" }
        guard depth > 0 else { return latex }
        // A Windows line ending is one character, which is not "\n".
        let lines = latex.split(omittingEmptySubsequences: false) { character in character == "\n" || character == "\r\n" }
        return ([lines[0]] + lines.dropFirst().map { line in
            var rest = line, remaining = depth
            while remaining > 0, let marker = rest.firstIndex(where: { character in character != " " && character != "\t" }), rest[marker] == ">" {
                rest = rest[rest.index(after: marker)...]
                remaining -= 1
            }
            return rest
        }).joined(separator: "\n")
    }
}
