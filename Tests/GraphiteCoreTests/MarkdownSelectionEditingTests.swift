/**
 * File: MarkdownSelectionEditingTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The iPhone writing panels' moves and deletions on a note's text: the cursor pad, selection mode's two
 *              edges, Select Block, the bin for a block and for a selection, and Footnote.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MarkdownSelectionEditingTests: XCTestCase {
    // MARK: The cursor pad

    func testTheCursorMovesByWholeCharactersAndStaysAtTheNotesEdges() {
        let text = "a😀b" as NSString
        XCTAssertEqual(MarkdownEditing.location(movedFrom: 1, .right, in: text), 3, "An emoji is one step.")
        XCTAssertEqual(MarkdownEditing.location(movedFrom: 3, .left, in: text), 1)
        XCTAssertEqual(MarkdownEditing.location(movedFrom: 0, .left, in: text), 0)
        XCTAssertEqual(MarkdownEditing.location(movedFrom: text.length, .right, in: text), text.length)
    }

    func testUpAndDownKeepTheColumnInsideTheOtherLine() {
        let text = "abcd\nxy\nlonger" as NSString
        XCTAssertEqual(MarkdownEditing.location(movedFrom: 3, .down, in: text), 7, "Column 3 of a two-letter line is its end.")
        XCTAssertEqual(MarkdownEditing.location(movedFrom: 6, .down, in: text), 9)
        XCTAssertEqual(MarkdownEditing.location(movedFrom: 9, .up, in: text), 6)
        XCTAssertEqual(MarkdownEditing.location(movedFrom: 2, .up, in: text), 2, "The first line has nothing above it.")
        XCTAssertEqual(MarkdownEditing.location(movedFrom: 10, .down, in: text), 10, "The last line has nothing below it.")
    }

    func testASelectionGivesWayToItsEdgeInTheArrowsDirection() {
        let text = "abcdef" as NSString
        let selection = NSRange(location: 1, length: 2)
        XCTAssertEqual(MarkdownEditing.cursor(moved: .left, from: selection, in: text), NSRange(location: 1, length: 0))
        XCTAssertEqual(MarkdownEditing.cursor(moved: .right, from: selection, in: text), NSRange(location: 3, length: 0))
        XCTAssertEqual(MarkdownEditing.cursor(moved: .left, from: NSRange(location: 2, length: 0), in: text), NSRange(location: 1, length: 0))
    }

    // MARK: Selection mode

    func testSelectionModeMovesEachEdgeAndNeverCrossesThem() {
        let text = "abcdef" as NSString
        let cursor = NSRange(location: 2, length: 0)
        XCTAssertEqual(MarkdownEditing.selection(movingEdge: .end, .right, of: cursor, in: text), NSRange(location: 2, length: 1))
        XCTAssertEqual(MarkdownEditing.selection(movingEdge: .start, .left, of: cursor, in: text), NSRange(location: 1, length: 1))
        let one = NSRange(location: 2, length: 1)
        XCTAssertEqual(MarkdownEditing.selection(movingEdge: .end, .left, of: one, in: text), cursor, "The edges meet: a cursor.")
        XCTAssertEqual(MarkdownEditing.selection(movingEdge: .end, .left, of: cursor, in: text), cursor, "The end does not pass the start.")
        XCTAssertEqual(MarkdownEditing.selection(movingEdge: .start, .right, of: one, in: text), NSRange(location: 3, length: 0))
        XCTAssertEqual(MarkdownEditing.selection(movingEdge: .start, .right, of: cursor, in: text), cursor, "The start does not pass the end.")
        let lines = "first\nsecond" as NSString
        XCTAssertEqual(MarkdownEditing.selection(movingEdge: .end, .down, of: NSRange(location: 2, length: 0), in: lines),
                       NSRange(location: 2, length: 6), "Down takes the end to the same column of the next line.")
    }

    // MARK: Blocks

    func testABlockIsItsLinesTextWithTheItemsNestedUnderIt() {
        let list = "- one\n    - child\n- two" as NSString
        let block = MarkdownEditing.blockRange(at: 3, in: list)
        XCTAssertEqual(list.substring(with: block), "one\n    - child")
        let heading = "## Title\nbody" as NSString
        XCTAssertEqual(heading.substring(with: MarkdownEditing.blockRange(at: 5, in: heading)), "Title")
        let quote = "> quoted words" as NSString
        XCTAssertEqual(quote.substring(with: MarkdownEditing.blockRange(at: 4, in: quote)), "quoted words")
        let task = "- [ ] buy milk\nafter" as NSString
        XCTAssertEqual(task.substring(with: MarkdownEditing.blockRange(at: 8, in: task)), "buy milk")
    }

    func testTheBinDeletesTheBlockWithItsWholeLinesAndOneLineBreak() {
        let text = "first\n- one\n    - child\n- two" as NSString
        let edit = MarkdownEditing.deletingBlock(at: NSRange(location: text.range(of: "one").location, length: 0), in: text)
        XCTAssertEqual(applying(edit, to: text), "first\n- two")
        XCTAssertEqual(edit.selectionAfter, NSRange(location: 6, length: 0))
        let last = "first\nlast" as NSString
        let lastEdit = MarkdownEditing.deletingBlock(at: NSRange(location: 8, length: 0), in: last)
        XCTAssertEqual(applying(lastEdit, to: last), "first", "The last line goes with the line break before it.")
    }

    func testTheBinDeletesASelectionAndWholeSelectedLinesWithTheirLineBreak() throws {
        let words = "one two three" as NSString
        let wordEdit = try XCTUnwrap(MarkdownEditing.deletingSelection(words.range(of: "two"), in: words))
        XCTAssertEqual(applying(wordEdit, to: words), "one  three")
        let lines = "a\nb\nc" as NSString
        let lineEdit = try XCTUnwrap(MarkdownEditing.deletingSelection(NSRange(location: 2, length: 1), in: lines))
        XCTAssertEqual(applying(lineEdit, to: lines), "a\nc", "A whole line leaves no empty line behind.")
        let item = "- one\n- two" as NSString
        let itemEdit = try XCTUnwrap(MarkdownEditing.deletingSelection(item.range(of: "one"), in: item))
        XCTAssertEqual(applying(itemEdit, to: item), "- two", "Selected from after its marker, the item goes whole.")
        XCTAssertNil(MarkdownEditing.deletingSelection(NSRange(location: 1, length: 0), in: lines), "Nothing selected: nothing to delete.")
    }

    /// The bins left the numbers as they were, so a list read 1, 3, 4 with its second item gone.
    func testTheBinsCountANumberedListAgain() throws {
        let list = "1. one\n2. two\n\t1. sub\n3. three\n4. four\n\nEnd" as NSString
        let two = NSRange(location: list.range(of: "two").location, length: 0)
        let blockEdit = MarkdownEditing.deletingBlock(at: two, in: list)
        XCTAssertEqual(applying(blockEdit, to: list), "1. one\n2. three\n3. four\n\nEnd")
        XCTAssertEqual(blockEdit.selectionAfter, NSRange(location: 7, length: 0))
        let selectionEdit = try XCTUnwrap(MarkdownEditing.deletingSelection(list.range(of: "three"), in: list))
        XCTAssertEqual(applying(selectionEdit, to: list), "1. one\n2. two\n\t1. sub\n3. four\n\nEnd")
        let partOfTwoItems = try XCTUnwrap(MarkdownEditing.deletingSelection(list.range(of: "ree\n4. fo"), in: list))
        XCTAssertEqual(applying(partOfTwoItems, to: list), "1. one\n2. two\n\t1. sub\n3. thur\n\nEnd")
        let paragraphs = "Words\n\n5. a\n7. b" as NSString
        XCTAssertEqual(applying(MarkdownEditing.deletingBlock(at: NSRange(location: 1, length: 0), in: paragraphs), to: paragraphs), "\n5. a\n7. b",
                       "A list that lost no item keeps its numbers.")
    }

    // MARK: Footnotes

    func testAFootnoteIsNumberedAfterTheHighestAndDefinedAtTheEnd() {
        let plain = "Text" as NSString
        let first = MarkdownEditing.insertingFootnote(in: plain, selection: NSRange(location: 4, length: 0))
        XCTAssertEqual(applying(first, to: plain), "Text[^1]\n\n[^1]: ")
        XCTAssertEqual(first.selectionAfter, NSRange(location: ("Text[^1]\n\n[^1]: " as NSString).length, length: 0))
        let withNote = "A[^2] B\n\n[^2]: note" as NSString
        let next = MarkdownEditing.insertingFootnote(in: withNote, selection: NSRange(location: 7, length: 0))
        XCTAssertEqual(applying(next, to: withNote), "A[^2] B[^3]\n\n[^2]: note\n[^3]: ", "A definition already last keeps the new one beside it.")
        let trailingBreak = "Text\n" as NSString
        XCTAssertEqual(applying(MarkdownEditing.insertingFootnote(in: trailingBreak, selection: NSRange(location: 4, length: 0)), to: trailingBreak),
                       "Text[^1]\n\n[^1]: ")
        let named = "See[^note]" as NSString
        XCTAssertTrue(applying(MarkdownEditing.insertingFootnote(in: named, selection: NSRange(location: 3, length: 0)), to: named).hasPrefix("See[^1]"),
                      "A named footnote takes no number.")
    }

    /// Each footnote was set apart from the one before it, and its lines ended otherwise than the note's.
    func testAFootnoteInANoteWithWindowsLineEndingsKeepsThem() {
        func withFootnote(_ text: String, at location: Int) -> String {
            applying(MarkdownEditing.insertingFootnote(in: text as NSString, selection: NSRange(location: location, length: 0)), to: text as NSString)
        }
        XCTAssertEqual(withFootnote("One\r\nTwo", at: 3), "One[^1]\r\nTwo\r\n\r\n[^1]: ")
        XCTAssertEqual(withFootnote("One\r\n", at: 3), "One[^1]\r\n\r\n[^1]: ")
        XCTAssertEqual(withFootnote("A[^1] B\r\n\r\n[^1]: note", at: 7), "A[^1] B[^2]\r\n\r\n[^1]: note\r\n[^2]: ")
    }

    private func applying(_ edit: MarkdownTextEdit, to text: NSString) -> String {
        text.replacingCharacters(in: edit.range, with: edit.replacement)
    }
}
