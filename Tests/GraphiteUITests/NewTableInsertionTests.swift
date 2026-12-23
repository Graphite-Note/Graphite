/**
 * File: NewTableInsertionTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Insert › Table: an empty line before and after the table where the text around has none, and on the
 *              phone in Live Preview the cursor below the table while its view edits the first cell.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class NewTableInsertionTests: XCTestCase {
    private let table = EditorContextMenuContent.tableBlock

    private func applied(_ edit: MarkdownTextEdit, to source: String) -> String {
        (source as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    /// Seen on an iPhone: after a list the table's lines continued the list's last item and were never a table.
    func testATableAfterAListGetsAnEmptyLineBeforeIt() {
        let source = "- milk\n- eggs\n"
        let edit = MarkdownSession.menuBlockEdit(table, in: source as NSString, after: (source as NSString).length)
        XCTAssertEqual(applied(edit, to: source), "- milk\n- eggs\n\n" + table + "\n")
    }

    func testATableBetweenParagraphsGetsAnEmptyLineOnEachSide() {
        let source = "First line\nNext line"
        let edit = MarkdownSession.menuBlockEdit(table, in: source as NSString, after: 10)
        XCTAssertEqual(applied(edit, to: source), "First line\n\n" + table + "\n\nNext line")
    }

    func testATableInAnEmptyNoteOrAfterAnEmptyLineGetsNoExtraLine() {
        XCTAssertEqual(applied(MarkdownSession.menuBlockEdit(table, in: "", after: 0), to: ""), table + "\n")
        let source = "Text\n\n"
        let edit = MarkdownSession.menuBlockEdit(table, in: source as NSString, after: 6)
        XCTAssertEqual(applied(edit, to: source), "Text\n\n" + table + "\n")
    }

    /// Insert › Horizontal Rule with the cursor in a paragraph made the paragraph a heading.
    func testARuleAfterAParagraphGetsAnEmptyLineBeforeIt() {
        let rule = EditorContextMenuContent.horizontalRule
        XCTAssertEqual(applied(MarkdownSession.menuBlockEdit(rule, in: "Some text", after: 9), to: "Some text"), "Some text\n\n---\n")
        let source = "First line\nNext line"
        XCTAssertEqual(applied(MarkdownSession.menuBlockEdit(rule, in: source as NSString, after: 10), to: source), "First line\n\n---\n\nNext line")
        XCTAssertEqual(applied(MarkdownSession.menuBlockEdit(rule, in: source as NSString, after: 11), to: source), "First line\n\n---\n\nNext line")
    }

    func testARuleOnANotesFirstLineDoesNotOpenItsProperties() {
        let rule = EditorContextMenuContent.horizontalRule
        XCTAssertEqual(applied(MarkdownSession.menuBlockEdit(rule, in: "", after: 0), to: ""), "***\n")
        let source = "---\na: 1\n---\nText"
        XCTAssertEqual(applied(MarkdownSession.menuBlockEdit(rule, in: source as NSString, after: 0), to: source), "---\na: 1\n---\n\n---\n\nText")
    }

    func testTheGridInsertionPutsTheCursorBelowTheTableAndSaysWhereTheTableStarts() throws {
        let source = "- milk\n"
        let edit = MarkdownSession.menuBlockEdit(table, in: source as NSString, after: 7)
        let gridInsertion = try XCTUnwrap(NewTableCellEditing.insertionLeavingTheGrid(edit, in: source as NSString))
        let text = applied(gridInsertion.edit, to: source) as NSString
        XCTAssertEqual(gridInsertion.tableStart, 8)
        XCTAssertEqual(text.substring(from: gridInsertion.tableStart), table + "\n")
        XCTAssertEqual(gridInsertion.edit.selectionAfter, NSRange(location: text.length, length: 0), "On the line after the table.")
    }

    func testATableEndingTheNoteGetsALineForTheCursor() throws {
        let edit = MarkdownTextEdit(range: NSRange(location: 4, length: 0), replacement: "\n\n" + table, selectionAfter: NSRange(location: 0, length: 0))
        let gridInsertion = try XCTUnwrap(NewTableCellEditing.insertionLeavingTheGrid(edit, in: "Text"))
        let text = applied(gridInsertion.edit, to: "Text") as NSString
        XCTAssertEqual(text as String, "Text\n\n" + table + "\n")
        XCTAssertEqual(gridInsertion.edit.selectionAfter.location, text.length)
    }

    /// The table goes into such a note with the note's line endings, and was not found there: its Markdown stayed on the screen.
    func testTheGridInsertionFindsTheTableInANoteWithWindowsLineEndings() throws {
        let windowsTable = table.replacingOccurrences(of: "\n", with: "\r\n")
        let source = "Text\r\n\r\n"
        let edit = MarkdownSession.menuBlockEdit(table, in: source as NSString, after: 8)
        let gridInsertion = try XCTUnwrap(NewTableCellEditing.insertionLeavingTheGrid(edit, in: source as NSString))
        let text = applied(gridInsertion.edit, to: source)
        XCTAssertEqual(text, source + windowsTable + "\r\n")
        XCTAssertEqual(gridInsertion.tableStart, 8)
        XCTAssertEqual(gridInsertion.edit.selectionAfter.location, text.utf16.count)

        let editAtTheEnd = MarkdownTextEdit(range: NSRange(location: 8, length: 0), replacement: windowsTable, selectionAfter: NSRange(location: 8, length: 0))
        let insertionAtTheEnd = try XCTUnwrap(NewTableCellEditing.insertionLeavingTheGrid(editAtTheEnd, in: source as NSString))
        XCTAssertEqual(applied(insertionAtTheEnd.edit, to: source), source + windowsTable + "\r\n", "The line added has the note's own line ending.")
        XCTAssertEqual(insertionAtTheEnd.edit.selectionAfter.location, text.utf16.count)
    }

    func testAnEditWithoutATableIsLeftAlone() {
        let edit = MarkdownTextEdit(range: NSRange(location: 0, length: 0), replacement: "**", selectionAfter: NSRange(location: 1, length: 0))
        XCTAssertNil(NewTableCellEditing.insertionLeavingTheGrid(edit, in: ""))
    }

    /// Seen leaving the reading view: the table's first view was replaced a moment later, and the replacement must edit the
    /// cell again; after that, or once the keyboard goes, a table drawn again is not edited.
    func testTheRequestIsAnsweredForItsTableAtMostTwiceAndForgottenWithTheKeyboard() {
        let editing = NewTableCellEditing()
        editing.request(tableStartingAt: 12)
        XCTAssertFalse(editing.takeRequest(forTableStartingAt: 40))
        XCTAssertFalse(editing.takeRequest(forTableStartingAt: nil))
        XCTAssertTrue(editing.takeRequest(forTableStartingAt: 12))
        XCTAssertTrue(editing.takeRequest(forTableStartingAt: 12), "The view that replaced the first one.")
        XCTAssertFalse(editing.takeRequest(forTableStartingAt: 12), "A table drawn again later is not edited again.")
        editing.request(tableStartingAt: 30)
        editing.forgetRequest()
        XCTAssertFalse(editing.takeRequest(forTableStartingAt: 30), "Forgotten once the keyboard went.")
    }
}
