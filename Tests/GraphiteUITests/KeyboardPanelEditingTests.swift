/**
 * File: KeyboardPanelEditingTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The edits of the iPhone's writing panels on a note's text: the block pad's quote, blocks added below the
 *              line, its line moves and indentation, the bin, and the Aa panel's embed and footnote.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class KeyboardPanelEditingTests: XCTestCase {
    func testQuoteTurnsTheLineIntoAQuoteAndBack() throws {
        let text = "words" as NSString
        let quoted = try XCTUnwrap(edit(.quote, text, NSRange(location: 2, length: 0)))
        XCTAssertEqual(quoted, "> words")
        XCTAssertEqual(try XCTUnwrap(edit(.quote, quoted as NSString, NSRange(location: 4, length: 0))), "words")
    }

    func testBlocksGoOnLinesOfTheirOwnBelowTheCursorsLine() throws {
        let text = "one\ntwo" as NSString
        let cursor = NSRange(location: 1, length: 0)
        let code = try XCTUnwrap(edit(.insertCodeBlock, text, cursor))
        XCTAssertTrue(code.hasPrefix("one\n```\n"), code)
        XCTAssertTrue(code.hasSuffix("```\ntwo") || code.hasSuffix("```\n\ntwo"), code)
        XCTAssertTrue(try XCTUnwrap(edit(.insertMathBlock, text, cursor)).contains("one\n$$\n"))
        XCTAssertTrue(try XCTUnwrap(edit(.insertCallout, text, cursor)).contains("one\n> [!note]"))
        XCTAssertTrue(try XCTUnwrap(edit(.insertEmbedBlock, text, cursor)).contains("one\n![[]]"))
        let codeEdit = try XCTUnwrap(MarkdownEditing.edit(for: .insertCodeBlock, in: text, selection: cursor, indentUnit: "\t"))
        XCTAssertEqual((code as NSString).substring(to: codeEdit.selectionAfter.location), "one\n```\n",
                       "The cursor waits inside the block.")
    }

    func testEmbedWrapsTheSelectionAndFootnoteAddsItsDefinition() throws {
        let text = "see photo here" as NSString
        XCTAssertEqual(try XCTUnwrap(edit(.insertEmbed, text, text.range(of: "photo"))), "see ![[photo]] here")
        XCTAssertEqual(try XCTUnwrap(edit(.insertFootnote, "Text" as NSString, NSRange(location: 4, length: 0))), "Text[^1]\n\n[^1]: ")
    }

    /// The block pad's left pad: up and down move the lines, left and right outdent and indent.
    func testTheLinePadMovesAndIndentsTheLine() throws {
        let text = "- a\n- b" as NSString
        let onB = NSRange(location: 6, length: 0)
        XCTAssertEqual(try XCTUnwrap(edit(.moveLinesUp, text, onB)), "- b\n- a")
        XCTAssertEqual(try XCTUnwrap(edit(.moveLinesDown, text, NSRange(location: 2, length: 0))), "- b\n- a")
        let indented = try XCTUnwrap(edit(.indent, text, onB))
        XCTAssertEqual(indented, "- a\n\t- b")
        XCTAssertEqual(try XCTUnwrap(edit(.outdent, indented as NSString, NSRange(location: 7, length: 0))), "- a\n- b")
    }

    func testTheBinDeletesTheBlockOrTheSelection() throws {
        let text = "first\n- one\n- two" as NSString
        XCTAssertEqual(try XCTUnwrap(edit(.deleteBlock, text, NSRange(location: 9, length: 0))), "first\n- two")
        XCTAssertEqual(try XCTUnwrap(edit(.deleteSelection, text, text.range(of: "irs"))), "ft\n- one\n- two")
        XCTAssertNil(edit(.deleteSelection, text, NSRange(location: 2, length: 0)))
    }

    func testTheTextColourKeyColoursTheWordAndTakesTheColourAway() throws {
        let palette = ["red": "#e93147"]
        let coloured = try XCTUnwrap(edit(.textColor(hex: "#e93147", paletteHexByName: palette), "Some words" as NSString, NSRange(location: 7, length: 0)))
        XCTAssertEqual(coloured, "Some ~={#e93147}words=~")
        XCTAssertEqual(try XCTUnwrap(edit(.textColor(hex: nil, paletteHexByName: palette), coloured as NSString, NSRange(location: 18, length: 0))),
                       "Some words")
        XCTAssertEqual(try XCTUnwrap(edit(.textColor(hex: nil, paletteHexByName: palette), "A ~={red}word=~" as NSString, NSRange(location: 11, length: 0))),
                       "A word", "A colour written by the palette's name is taken away too.")
        XCTAssertNil(edit(.textColor(hex: nil, paletteHexByName: palette), "Some words" as NSString, NSRange(location: 3, length: 0)))
    }

    func testCommandsMadeByTheTextViewHaveNoTextEdit() {
        let text = "words" as NSString
        for command: EditorCommand in [.toggleFold, .key(.deleteBackward), .key(.selectBlock), .key(.moveCursor(.left)), .undo] {
            XCTAssertNil(MarkdownEditing.edit(for: command, in: text, selection: NSRange(location: 1, length: 0), indentUnit: "\t"))
        }
    }

    private func edit(_ command: EditorCommand, _ text: NSString, _ selection: NSRange) -> String? {
        MarkdownEditing.edit(for: command, in: text, selection: selection, indentUnit: "\t").map { edit in
            text.replacingCharacters(in: edit.range, with: edit.replacement)
        }
    }
}
