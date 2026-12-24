/**
 * File: MathSnippetFormulaHelpTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The brackets an editor colors in the formula being typed, and the LaTeX its preview is drawn from.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

@MainActor
final class MathSnippetFormulaHelpTests: XCTestCase {
    /// The brackets of the formula with their depths, `!` for one without a partner.
    private func colored(_ latex: String) -> [String] {
        MathSnippetBrackets(latex: latex, selection: NSRange(location: 0, length: 0)).brackets
            .sorted { left, right in left.range.location < right.range.location }
            .map { bracket in (latex as NSString).substring(with: bracket.range) + (bracket.depth.map(String.init) ?? "!") }
    }

    /// The pair around the cursor `¦` or the selection `⟦…⟧`.
    private func pair(_ marked: String) -> [String] {
        let start = marked.contains("⟦") ? "⟦" : "¦"
        let location = (marked as NSString).range(of: start).location
        let latex = marked.filter { character in !"¦⟦⟧".contains(character) }
        let length = marked.contains("⟧") ? (marked as NSString).range(of: "⟧").location - location - 1 : 0
        let ranges = MathSnippetBrackets(latex: latex, selection: NSRange(location: location, length: length)).pairAtSelection
        return ranges.map { range in "\(range.location)" + (latex as NSString).substring(with: range) }
    }

    func testPairsAreColoredByTheirDepth() {
        XCTAssertEqual(colored("\\frac{(a+b)}{c}"), ["{0", "(1", ")1", "}0", "{0", "}0"])
        XCTAssertEqual(colored("\\left( [x] \\right)"), ["\\left(0", "[1", "]1", "\\right)0"])
        XCTAssertEqual(colored("\\{a\\}"), ["\\{0", "\\}0"])
        XCTAssertEqual(colored("\\langle x \\rangle"), ["\\langle0", "\\rangle0"])
    }

    func testABracketWithoutAPartnerIsMarked() {
        XCTAssertEqual(colored("(a"), ["(!"])
        XCTAssertEqual(colored("\\frac{a}{b"), ["{0", "}0", "{!"])
        XCTAssertEqual(colored("{(}"), ["{0", "(!", "}0"], "Braces hold together before other brackets do.")
    }

    func testTheInnermostPairAroundTheCursor() {
        XCTAssertEqual(pair("\\frac{(a¦+b)}{c}"), ["6(", "10)"])
        XCTAssertEqual(pair("\\frac{(a+b)¦}{c}"), ["6(", "10)"], "A bracket the cursor touches counts.")
        XCTAssertEqual(pair("a¦ + (b)"), [])
        XCTAssertEqual(pair("a + ⟦(b)⟧ + (c)"), ["4(", "6)"])
    }

    // MARK: The preview

    private func preview(_ marked: String, group: String? = nil, firstLine: String = "$$") -> MathSnippetPreviewSource {
        let cursor = (marked as NSString).range(of: "¦").location
        let marks = MathSnippetPreviewSource.Marks(cursor: "▶", cursorColor: "#112233", groupColor: group)
        return MathSnippetTypist("¦").engine.previewSource(latex: marked.replacingOccurrences(of: "¦", with: ""), cursor: cursor,
                                                           quoteMarkerSource: firstLine, marks: marks)
    }

    private static let mark = "{\\textcolor{#112233}{▶}}"

    func testTheCursorIsMarkedWhereItBreaksNothing() {
        let rows: [(marked: String, expected: String)] = [
            ("a¦+b", "a@+b"), ("\\frac{a}{¦}", "\\frac{a}{@}"), ("x^{2¦}", "x^{2@}"), ("¦", "@"),
            // In a command's name the mark goes after it.
            ("\\al¦pha + b", "\\alpha@ + b"), ("\\alpha¦ + b", "\\alpha@ + b"),
            // Where it would become an argument, or be in a name or in text, there is none.
            ("\\fr¦ac{a}{b}", "\\frac{a}{b}"), ("\\frac¦{a}{b}", "\\frac{a}{b}"), ("\\begin{pma¦trix}a\\end{pmatrix}", "\\begin{pmatrix}a\\end{pmatrix}"),
            ("\\text{if¦}", "\\text{if}"), ("\\operatorname{ra¦nk}", "\\operatorname{rank}"), ("\\color{r¦ed}x", "\\color{red}x"),
            ("a % no¦te", "a % note")
        ]
        for row in rows {
            XCTAssertEqual(preview(row.marked).marked, row.expected.replacingOccurrences(of: "@", with: Self.mark), row.marked)
            XCTAssertEqual(preview(row.marked).plain, row.marked.replacingOccurrences(of: "¦", with: ""))
        }
    }

    func testTheGroupAtTheCursorGetsABackground() {
        XCTAssertEqual(preview("\\sqrt{x¦}", group: "#eeeeee").marked, "\\sqrt{\\colorbox{#eeeeee}{x\(Self.mark)}}")
        XCTAssertEqual(preview("x¦", group: "#eeeeee").marked, "x\(Self.mark)")
        XCTAssertEqual(preview("{a¦ & b}", group: "#eeeeee").marked, "{a\(Self.mark) & b}", "Cells cannot stand in a box.")
    }

    func testQuoteMarkersAreNotPartOfTheFormula() {
        XCTAssertEqual(preview("\n> a¦\n> > b\n> ", firstLine: "> $$").plain, "\n a\n > b\n ")
        XCTAssertEqual(preview("\n>> a¦\n", firstLine: ">> $$").plain, "\n a\n")
        XCTAssertEqual(preview("\n> a¦\n", firstLine: "$$").plain, "\n> a\n")
        XCTAssertEqual(preview("\r\n> a¦\r\n> > b\r\n> ", firstLine: "> $$").plain, "\n a\n > b\n ", "Windows line endings.")
    }

    /// The macros of formulas before it are no part of its own text, and the preview showed nothing for `\R`.
    func testThePreviewKnowsTheMacrosOfTheFormulasBeforeIt() {
        let note = #"$$\newcommand{\R}{\mathbb{R}}$$ $\R$"# as NSString
        let macros = NoteFormulaDefinitions(noteText: note).macros(neededBy: #"\R"#, before: note.length)
        let source = preview("\\R¦", firstLine: "$").drawn(with: macros)
        XCTAssertEqual(source.plain, #"\mathbb{R}"#)
        XCTAssertEqual(source.marked, #"\mathbb{R}"# + Self.mark)
    }
}
