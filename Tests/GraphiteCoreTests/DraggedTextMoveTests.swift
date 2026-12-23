/**
 * File: DraggedTextMoveTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Text dragged within a note moves as one edit, later or earlier in the note, and nothing moves when it
 *              is let go on itself.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

/// Text dragged within a note and let go elsewhere in it (HUNT-377).
final class DraggedTextMoveTests: XCTestCase {
    private func applying(_ edit: MarkdownTextEdit, to text: String) -> String {
        (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testTextMovedLaterInTheNoteIsOneEditWithTheMovedTextSelected() throws {
        let text = "## Second law\n\n- Heat flows from hot to cold.\n"
        let dragged = (text as NSString).range(of: "Second ")
        let edit = try XCTUnwrap(DraggedTextMove.edit(moving: dragged, to: (text as NSString).length, in: text as NSString))
        let moved = applying(edit, to: text)
        XCTAssertEqual(moved, "## law\n\n- Heat flows from hot to cold.\nSecond ")
        XCTAssertEqual((moved as NSString).substring(with: edit.selectionAfter), "Second ")
        // Only the span from the dragged text to the place it was let go changes.
        XCTAssertEqual(edit.range.location, dragged.location)
    }

    func testTextMovedEarlierInTheNoteGoesWhereItWasLetGo() throws {
        let text = "Alpha beta gamma."
        let dragged = (text as NSString).range(of: "gamma")
        let edit = try XCTUnwrap(DraggedTextMove.edit(moving: dragged, to: 0, in: text as NSString))
        let moved = applying(edit, to: text)
        XCTAssertEqual(moved, "gammaAlpha beta .")
        XCTAssertEqual(edit.selectionAfter, NSRange(location: 0, length: 5))
    }

    func testNothingMovesWhenTheTextIsLetGoOnItselfOrTheRangeIsWrong() {
        let text = "Alpha beta gamma." as NSString
        let dragged = text.range(of: "beta")
        XCTAssertNil(DraggedTextMove.edit(moving: dragged, to: dragged.location, in: text))
        XCTAssertNil(DraggedTextMove.edit(moving: dragged, to: dragged.location + 2, in: text))
        XCTAssertNil(DraggedTextMove.edit(moving: dragged, to: NSMaxRange(dragged), in: text))
        XCTAssertNil(DraggedTextMove.edit(moving: NSRange(location: 3, length: 0), to: 10, in: text))
        XCTAssertNil(DraggedTextMove.edit(moving: NSRange(location: 15, length: 5), to: 0, in: text))
        XCTAssertNil(DraggedTextMove.edit(moving: dragged, to: text.length + 1, in: text))
    }

    func testTextOutsideTheBasicPlaneMovesWhole() throws {
        let text = "One 🧪 two" as NSString
        let dragged = text.range(of: "🧪 ")
        let edit = try XCTUnwrap(DraggedTextMove.edit(moving: dragged, to: text.length, in: text))
        XCTAssertEqual(applying(edit, to: text as String), "One two🧪 ")
    }

    func testTextMovedBesideABlockStandsOnLinesOfItsOwn() throws {
        let text = "Alpha beta.\n\n> [!note]\n> Body\nLater words.\n"
        let source = text as NSString
        let calloutEnd = NSMaxRange(source.range(of: "Body"))
        let earlier = try XCTUnwrap(DraggedTextMove.edit(dropping: "Alpha ", takenFrom: source.range(of: "Alpha "), onLinesOfItsOwnAt: calloutEnd, in: source))
        XCTAssertEqual(applying(earlier, to: text), "beta.\n\n> [!note]\n> Body\n\nAlpha \n\nLater words.\n")
        XCTAssertEqual(earlier.selectionAfter.length, 0)
        let later = try XCTUnwrap(DraggedTextMove.edit(dropping: "words", takenFrom: source.range(of: "words"), onLinesOfItsOwnAt: calloutEnd, in: source))
        XCTAssertEqual(applying(later, to: text), "Alpha beta.\n\n> [!note]\n> Body\n\nwords\n\nLater .\n")
        let copied = try XCTUnwrap(DraggedTextMove.edit(dropping: "New", takenFrom: nil, onLinesOfItsOwnAt: calloutEnd, in: source))
        XCTAssertEqual(applying(copied, to: text), "Alpha beta.\n\n> [!note]\n> Body\n\nNew\n\nLater words.\n")
        XCTAssertNil(DraggedTextMove.edit(dropping: "Body", takenFrom: source.range(of: "Body"), onLinesOfItsOwnAt: calloutEnd, in: source))
    }

    /// Pieces selected with the Command key held, dragged onto a table: only the first was taken from its old place, and the
    /// others stood in the note twice.
    func testPiecesDraggedBesideABlockAreAllTakenFromTheirOldPlaces() throws {
        let table = "| a |\n| --- |\n| 1 |"
        let text = "Alpha beta gamma.\n\n\(table)\n\nLater words.\n"
        let source = text as NSString
        let pieces = ["Alpha ", "words"].map { piece in source.range(of: piece) }
        let tableEnd = NSMaxRange(source.range(of: table))
        let edit = try XCTUnwrap(DraggedTextMove.edit(dropping: "Alpha \nwords", takenFromEachOf: pieces, onLinesOfItsOwnAt: tableEnd, in: source))
        XCTAssertEqual(applying(edit, to: text), "beta gamma.\n\n\(table)\n\nAlpha \nwords\n\nLater .\n")
        XCTAssertNil(DraggedTextMove.edit(dropping: "x", takenFromEachOf: [NSRange(location: 0, length: 4), NSRange(location: 6, length: 4)],
                                          onLinesOfItsOwnAt: 8, in: source), "Let go on itself.")
        let copy = try XCTUnwrap(DraggedTextMove.edit(dropping: "words", takenFromEachOf: [], onLinesOfItsOwnAt: tableEnd, in: source))
        XCTAssertEqual(applying(copy, to: text), "Alpha beta gamma.\n\n\(table)\n\nwords\n\nLater words.\n")
    }

    // MARK: Numbered lists

    private func movedText(_ dragged: String, before place: String?, in text: String) throws -> (text: String, selected: String) {
        let source = text as NSString
        let location = place.map { place in source.range(of: place).location } ?? source.length
        let edit = try XCTUnwrap(DraggedTextMove.edit(moving: source.range(of: dragged), to: location, in: source, renumberingListsWithTabSize: 4))
        let moved = applying(edit, to: text)
        return (moved, (moved as NSString).substring(with: edit.selectionAfter))
    }

    func testAListItemMovedWithinItsListIsCountedAtBothPlaces() throws {
        let list = "Intro\n\n1. one\n2. two\n3. three\n4. four\n\nEnd"
        let earlier = try movedText("4. four\n", before: "2. two", in: list)
        XCTAssertEqual(earlier.text, "Intro\n\n1. one\n2. four\n3. two\n4. three\n\nEnd")
        XCTAssertEqual(earlier.selected, "2. four\n")
        let later = try movedText("2. two\n", before: "4. four", in: list)
        XCTAssertEqual(later.text, "Intro\n\n1. one\n2. three\n3. two\n4. four\n\nEnd")
        XCTAssertEqual(later.selected, "3. two\n")
        let out = try movedText("2. two\n", before: "Intro", in: list)
        XCTAssertEqual(out.text, "2. two\nIntro\n\n1. one\n2. three\n3. four\n\nEnd")
        XCTAssertEqual(out.selected, "2. two\n")
    }

    func testMovingATenthItemKeepsTheSelectionOnItsText() throws {
        let list = (1...11).map { number in "\(number). item \(number)\n" }.joined()
        let first = try movedText("11. item 11\n", before: "1. item 1\n", in: list)
        XCTAssertTrue(first.text.hasPrefix("1. item 11\n2. item 1\n3. item 2\n"))
        XCTAssertTrue(first.text.hasSuffix("10. item 9\n11. item 10\n"))
        XCTAssertEqual(first.selected, "1. item 11\n")
    }

    /// The place after the move was counted by how much the number it stood in had shrunk, and landed before the note's start:
    /// AppKit raises an exception for such a selection.
    func testTextLetGoInsideANumberStaysInTheNote() throws {
        let list = "10. a\n99. x\nabc\nde\n" as NSString
        for location in 0...4 {
            let edit = try XCTUnwrap(DraggedTextMove.edit(moving: list.range(of: "99. x\nab"), to: location, in: list, renumberingListsWithTabSize: 4))
            XCTAssertGreaterThanOrEqual(edit.selectionAfter.location, 0)
            XCTAssertLessThanOrEqual(NSMaxRange(edit.selectionAfter), applying(edit, to: list as String).utf16.count)
        }
        let wide = "3. three\n99. x\n2. two\n2. two\n> 1. q\n" as NSString
        let edit = try XCTUnwrap(DraggedTextMove.edit(moving: NSRange(location: 9, length: 24), to: 1, in: wide, renumberingListsWithTabSize: 4))
        XCTAssertGreaterThanOrEqual(edit.selectionAfter.location, 0)
    }

    func testAListBetweenTheTwoPlacesKeepsItsNumbers() throws {
        let moved = try movedText("text\n", before: nil, in: "text\nmore\n\n5. a\n1. b\n\nEnd\n")
        XCTAssertEqual(moved.text, "more\n\n5. a\n1. b\n\nEnd\ntext\n")
    }

    func testAListWhoseFirstItemMovesDownStillStartsWithItsNumber() throws {
        let list = "1. one\n2. two\n3. three\n" as NSString
        let edit = try XCTUnwrap(DraggedTextMove.edit(moving: NSRange(location: 0, length: 7), to: list.length, in: list, renumberingListsWithTabSize: 4))
        XCTAssertEqual(list.replacingCharacters(in: edit.range, with: edit.replacement), "1. two\n2. three\n3. one\n")
    }
}
