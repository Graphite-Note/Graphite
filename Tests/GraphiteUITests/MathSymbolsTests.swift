/**
 * File: MathSymbolsTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: The Aa panel's maths symbols write LaTeX at the cursor: a command over the selection, a template around it with
 *              the cursor inside the first braces, a space only where a letter follows a command.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class MathSymbolsTests: XCTestCase {
    private func apply(_ symbol: MathSymbol, to text: String, selection: NSRange) -> (text: String, cursor: Int) {
        let source = text as NSString
        let edit = symbol.edit(in: source, selection: selection)
        let result = source.replacingCharacters(in: edit.range, with: edit.replacement)
        return (result, edit.selectionAfter.location)
    }

    func testAFractionOpensItsNumeratorWithTheCursorInside() {
        let result = apply(.fraction, to: "$$", selection: NSRange(location: 1, length: 0))
        XCTAssertEqual(result.text, "$\\frac{}{}$")
        XCTAssertEqual(result.cursor, 7, "Inside the first braces.")
    }

    func testATemplateKeepsTheSelectionInsideItsFirstBraces() {
        let result = apply(.fraction, to: "$x$", selection: NSRange(location: 1, length: 1))
        XCTAssertEqual(result.text, "$\\frac{x}{}$")
        XCTAssertEqual(result.cursor, 8, "After the selected numerator.")
    }

    func testAScriptStaysAfterItsBaseWithTheCursorInsideTheBraces() {
        let result = apply(.superscript, to: "$x$", selection: NSRange(location: 1, length: 1))
        XCTAssertEqual(result.text, "$x^{}$")
        XCTAssertEqual(result.cursor, 4)
    }

    func testACommandReplacesTheSelectionAndLeavesTheCursorAfterIt() {
        let alpha = MathSymbol.greekLetters.first { symbol in symbol.name == "Alpha" }!
        let result = apply(alpha, to: "$ $", selection: NSRange(location: 1, length: 1))
        XCTAssertEqual(result.text, "$\\alpha$")
        XCTAssertEqual(result.cursor, 7)
    }

    func testACommandBeforeALetterGetsASpaceSoItIsNotReadAsAnotherCommand() {
        let alpha = MathSymbol.greekLetters.first { symbol in symbol.name == "Alpha" }!
        let result = apply(alpha, to: "$x$", selection: NSRange(location: 1, length: 0))
        XCTAssertEqual(result.text, "$\\alpha x$")
        XCTAssertEqual(result.cursor, 8, "After the space, where x follows.")
        XCTAssertEqual(apply(alpha, to: "$2$", selection: NSRange(location: 1, length: 0)).text, "$\\alpha2$", "No space before a digit.")
    }

    /// What typing `key` right after the key's `\\alpha` in `$…$` leaves; the text as typed when no space is needed.
    private func typing(_ key: String, afterAlphaIn written: inout WrittenMathCommand, note: String = "$\\alpha$", at location: Int = 7) -> String {
        let source = note as NSString
        let range = NSRange(location: location, length: 0)
        let edit = written.typingEdit(replacing: range, with: key, in: source) ?? MarkdownTextEdit(range: range, replacement: key, selectionAfter: range)
        return source.replacingCharacters(in: edit.range, with: edit.replacement)
    }

    /// `x` typed right after the key's `\\alpha` made `\\alphax`, which no renderer knows.
    func testALetterTypedRightAfterAKeysCommandGetsASpaceAndNothingElseDoes() throws {
        let alpha = try XCTUnwrap(MathSymbol.greekLetters.first { symbol in symbol.name == "Alpha" })
        var written = WrittenMathCommand()
        XCTAssertEqual(typing("x", afterAlphaIn: &written), "$\\alphax$", "A command typed by hand is left alone.")
        written.remember(.insertMath(alpha))
        XCTAssertEqual(typing("x", afterAlphaIn: &written), "$\\alpha x$")
        XCTAssertEqual(typing("x", afterAlphaIn: &written), "$\\alphax$", "Only the first key after it.")
        for key in ["$", "_", "2", " ", "}", "xy"] {
            written.remember(.insertMath(alpha))
            XCTAssertEqual(typing(key, afterAlphaIn: &written), "$\\alpha\(key)$")
        }
        written.remember(.insertMath(alpha))
        XCTAssertEqual(typing("x", afterAlphaIn: &written, note: "$\\alpha$ and", at: 12), "$\\alpha$ andx", "Typed elsewhere.")
        written.remember(.insertMath(alpha))
        written.remember(.bold)
        XCTAssertEqual(typing("x", afterAlphaIn: &written), "$\\alphax$", "Another command came between.")
        written.remember(.insertMath(.squareRoot))
        XCTAssertEqual(typing("x", afterAlphaIn: &written), "$\\alphax$")
    }

    func testTheRowHasTheSymbolsAskedForAndEachWritesALatexCommand() {
        let displays = MathSymbol.row.map(\.display)
        for symbol in ["α", "β", "π", "≤", "≥", "≠", "∞", "∑", "∫", "√", "→", "x²", "x₂", "a/b"] {
            XCTAssertTrue(displays.contains(symbol), symbol)
        }
        XCTAssertEqual(Set(displays).count, displays.count, "No two keys look alike.")
        XCTAssertTrue(MathSymbol.row.allSatisfy { symbol in symbol.latex.contains("\\") || symbol.latex.hasPrefix("^") || symbol.latex.hasPrefix("_") })
        XCTAssertEqual(MathSymbol.fraction.latex, "\\frac{}{}")
    }

    func testTheEditorCommandWritesTheSymbolLikeAnyPanelCommand() {
        let edit = MarkdownEditing.panelEdit(for: .insertMath(.squareRoot), in: "$$" as NSString, selection: NSRange(location: 1, length: 0))
        XCTAssertEqual(edit?.replacement, "\\sqrt{}")
    }
}
