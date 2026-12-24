/**
 * File: TextColorEditingTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Colouring text from the iPhone's Aa panel: the word at the cursor and a selection coloured with the
 *              Colors syntax, coloured text given another colour, the colour found around the cursor, and taken away.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteCore

final class TextColorEditingTests: XCTestCase {
    private func applied(_ edit: MarkdownTextEdit?, to text: String) throws -> (text: String, selection: NSRange) {
        let edit = try XCTUnwrap(edit)
        return ((text as NSString).replacingCharacters(in: edit.range, with: edit.replacement), edit.selectionAfter)
    }

    func testAColourOverSeveralLinesColoursEachLinesText() throws {
        let text = "- a\n- b\n\n# Title"
        let edit = try XCTUnwrap(TextColorEditing.coloring(in: text as NSString, selection: NSRange(location: 0, length: (text as NSString).length), hex: "#086ddd"))
        let colored = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertEqual(colored, "- ~={#086ddd}a=~\n- ~={#086ddd}b=~\n\n# ~={#086ddd}Title=~", "The items stay items.")
        let again = try XCTUnwrap(TextColorEditing.coloring(in: colored as NSString, selection: edit.selectionAfter, hex: "#e93147"))
        XCTAssertEqual((colored as NSString).replacingCharacters(in: again.range, with: again.replacement), colored.replacingOccurrences(of: "086ddd", with: "e93147"),
                       "Another colour replaces the first.")
    }

    func testTheWordAtTheCursorIsColouredAndTheCursorStaysInIt() throws {
        let text = "Some words here"
        let result = try applied(TextColorEditing.coloring(in: text as NSString, selection: NSRange(location: 7, length: 0), hex: "#E93147"), to: text)
        XCTAssertEqual(result.text, "Some ~={#e93147}words=~ here")
        XCTAssertEqual((result.text as NSString).substring(to: result.selection.location), "Some ~={#e93147}wo")
    }

    func testASelectionIsColouredAndStaysSelected() throws {
        let text = "Some words here"
        let result = try applied(TextColorEditing.coloring(in: text as NSString, selection: NSRange(location: 5, length: 10), hex: "#086ddd"), to: text)
        XCTAssertEqual(result.text, "Some ~={#086ddd}words here=~")
        XCTAssertEqual((result.text as NSString).substring(with: result.selection), "words here")
    }

    func testNoWordAtTheCursorWritesAnEmptySectionToTypeIn() throws {
        let text = "Some "
        let result = try applied(TextColorEditing.coloring(in: text as NSString, selection: NSRange(location: 5, length: 0), hex: "#086ddd"), to: text)
        XCTAssertEqual(result.text, "Some ~={#086ddd}=~")
        XCTAssertEqual(result.selection, NSRange(location: 16, length: 0))
    }

    func testThePlaceholderStandsWhereThereIsNoWordAndIsSelectedForTypingOver() throws {
        let text = "Some words "
        let empty = try applied(TextColorEditing.coloring(in: text as NSString, selection: NSRange(location: 11, length: 0), hex: "#086ddd",
                                                          placeholder: "blue"), to: text)
        XCTAssertEqual(empty.text, "Some words ~={#086ddd}blue=~")
        XCTAssertEqual((empty.text as NSString).substring(with: empty.selection), "blue")
        let word = try applied(TextColorEditing.coloring(in: text as NSString, selection: NSRange(location: 7, length: 0), hex: "#086ddd",
                                                         placeholder: "blue"), to: text)
        XCTAssertEqual(word.text, "Some ~={#086ddd}words=~ ", "A word at the cursor is coloured, no other is written into it.")
    }

    func testColouredTextTakesTheNewColourInItsMarkerWithoutNesting() throws {
        let text = "Some ~={#e93147}words=~ here"
        let result = try applied(TextColorEditing.coloring(in: text as NSString, selection: NSRange(location: 18, length: 0), hex: "#086ddd"), to: text)
        XCTAssertEqual(result.text, "Some ~={#086ddd}words=~ here")
        XCTAssertEqual(result.selection, NSRange(location: 18, length: 0))
        let named = "Some ~={red}words=~ here"
        let renamed = try applied(TextColorEditing.coloring(in: named as NSString, selection: NSRange(location: 14, length: 0), hex: "#086ddd",
                                                            paletteHexByName: ["red": "#e93147"]), to: named)
        XCTAssertEqual(renamed.text, "Some ~={#086ddd}words=~ here", "A colour written by name is found through the palette.")
    }

    func testAColourSpanIsRecolouredInPlace() throws {
        let text = "Some <span style=\"color:#e03e3e\">words</span> here"
        let cursor = NSRange(location: (text as NSString).range(of: "wor").location + 2, length: 0)
        let result = try applied(TextColorEditing.coloring(in: text as NSString, selection: cursor, hex: "#086ddd"), to: text)
        XCTAssertTrue(result.text.contains("#086ddd") && !result.text.contains("#e03e3e"), result.text)
        XCTAssertTrue(result.text.hasSuffix(">words</span> here"), "No second colour is nested: \(result.text)")
    }

    func testALinkTheSelectionCutsIsColouredWhole() throws {
        let text = "a [[My Note]] b"
        for selection in [NSRange(location: 0, length: 6), NSRange(location: 5, length: 0)] {
            let result = try applied(TextColorEditing.coloring(in: text as NSString, selection: selection, hex: "#086ddd"), to: text)
            XCTAssertTrue(result.text.contains("[[My Note]]=~ b"), result.text)
        }
        let lines = try applied(TextColorEditing.coloring(in: "\(text)\nc" as NSString, selection: NSRange(location: 6, length: 11), hex: "#086ddd"), to: "\(text)\nc")
        XCTAssertEqual(lines.text, "a ~={#086ddd}[[My Note]] b=~\n~={#086ddd}c=~")
    }

    /// A colour chosen with a colour's own mark selected was written into that mark, and both colours were gone.
    func testAColourChosenInAColoursMarkRecoloursItsText() throws {
        let text = "a ~={#e93147}red=~ b"
        for selection in [NSRange(location: 6, length: 3), NSRange(location: 8, length: 0), NSRange(location: 2, length: 11)] {
            let result = try applied(TextColorEditing.coloring(in: text as NSString, selection: selection, hex: "#086ddd"), to: text)
            XCTAssertEqual(result.text, "a ~={#086ddd}red=~ b")
        }
        let named = "a ~={berry}red=~ b"
        let result = try applied(TextColorEditing.coloring(in: named as NSString, selection: NSRange(location: 5, length: 5), hex: "#086ddd"), to: named)
        XCTAssertEqual(result.text, "a ~={berry}~={#086ddd}red=~=~ b")
    }

    func testTheColourAroundTheCursorOrTheWholeSelection() {
        let text = "Plain ~={#e93147}red words=~ plain" as NSString
        XCTAssertEqual(TextColorEditing.colorHex(around: NSRange(location: 19, length: 0), in: text), "#e93147")
        XCTAssertEqual(TextColorEditing.colorHex(around: NSRange(location: 17, length: 9), in: text), "#e93147")
        XCTAssertNil(TextColorEditing.colorHex(around: NSRange(location: 2, length: 0), in: text))
        XCTAssertNil(TextColorEditing.colorHex(around: NSRange(location: 2, length: 20), in: text), "A selection reaching past the colour is not coloured.")
        let span = "A <span style=\"color:#e03e3e\">word</span>" as NSString
        XCTAssertEqual(TextColorEditing.colorHex(around: NSRange(location: span.range(of: "wo").location + 1, length: 0), in: span), "#e03e3e")
    }

    func testRemovingTakesTheColourAwayAndKeepsTheWords() throws {
        let text = "Some ~={#e93147}words=~ here"
        let result = try applied(TextColorEditing.removing(in: text as NSString, selection: NSRange(location: 18, length: 0)), to: text)
        XCTAssertEqual(result.text, "Some words here")
        XCTAssertNil(TextColorEditing.removing(in: "Some words" as NSString, selection: NSRange(location: 3, length: 0)))
    }
}
