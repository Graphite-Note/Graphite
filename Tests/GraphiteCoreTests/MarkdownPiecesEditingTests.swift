/**
 * File: MarkdownPiecesEditingTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: A selection of several pieces deleted, replaced, indented and moved as one edit that takes no other text with it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MarkdownPiecesEditingTests: XCTestCase {
    private let list = "1. one\n2. two\n3. three\n4. four\n5. five\n"

    private func ranges(of pieces: [String], in text: String) -> [NSRange] { pieces.map { piece in (text as NSString).range(of: piece) } }

    private func applying(_ edit: MarkdownTextEdit?, to text: String) throws -> String {
        let edit = try XCTUnwrap(edit)
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    private func replacing(_ pieces: [String], with inserted: String, in text: String) throws -> String {
        try applying(MarkdownEditing.replacing(pieces: ranges(of: pieces, in: text), with: inserted, in: text as NSString, renumberingListsWithTabSize: 4), to: text)
    }

    func testDeletedItemsLeaveTheOthersCountedAgainAndWhole() throws {
        XCTAssertEqual(try replacing(["2. two\n", "4. four\n"], with: "", in: list), "1. one\n2. three\n3. five\n")
        XCTAssertEqual(try replacing(["two", "four"], with: "", in: list), "1. one\n2. \n3. three\n4. \n5. five\n")
        // "10." becomes "9." behind the piece before it on the same line, which moved that piece.
        XCTAssertEqual(try replacing(["foo", "bar\n"], with: "", in: "8. a\n10. foo bar\n11. baz\n"), "8. a\n9.  11. baz\n")
    }

    func testPastedTextGoesInOnceForAllPieces() throws {
        XCTAssertEqual(try replacing(["one", "three"], with: "new", in: "one two three four"), "new two  four")
        XCTAssertEqual(try replacing(["2. two\n", "4. four\n"], with: "2. two\n4. four\n", in: list), "1. one\n2. two\n3. four\n4. three\n5. five\n")
    }

    func testTabReachesTheLinesOfEveryPieceAndNestedLinesOnce() throws {
        func indented(_ pieces: [String], outdents: Bool = false, in text: String) -> (text: String, selected: [String]) {
            let result = MarkdownEditing.changingIndentation(ofEach: ranges(of: pieces, in: text), outdents: outdents, in: text as NSString, indentUnit: "\t", tabSize: 4)
            let changed = (text as NSString).replacingCharacters(in: result.edit.range, with: result.edit.replacement)
            return (changed, result.selectionsAfter.map { range in (changed as NSString).substring(with: range) })
        }
        let inList = indented(["two", "four"], in: list)
        XCTAssertEqual(inList.text, "1. one\n\t1. two\n2. three\n\t1. four\n3. five\n")
        XCTAssertEqual(inList.selected, ["two", "four"])
        let back = indented(["two", "four"], outdents: true, in: inList.text)
        XCTAssertEqual(back.text, list)
        XCTAssertEqual(back.selected, ["two", "four"])
        XCTAssertEqual(indented(["b", "d"], in: "- a\n- b\n\t- c\n\t- d\n- e\n").text, "- a\n\t- b\n\t\t- c\n\t\t- d\n- e\n", "The nested item moves once.")
    }

    func testTheLinesOfEveryPieceMoveByOneLine() throws {
        func moved(up: Bool, _ pieces: [String], in text: String) throws -> (text: String, selected: [String]) {
            let result = try XCTUnwrap(MarkdownEditing.movingLines(up: up, ofEach: ranges(of: pieces, in: text), in: text as NSString))
            let changed = (text as NSString).replacingCharacters(in: result.edit.range, with: result.edit.replacement)
            return (changed, result.selectionsAfter.map { range in (changed as NSString).substring(with: range) })
        }
        let up = try moved(up: true, ["two", "4. four\n"], in: list)
        XCTAssertEqual(up.text, "1. two\n2. one\n3. four\n4. three\n5. five\n")
        XCTAssertEqual(up.selected, ["two", "3. four\n"])
        let down = try moved(up: false, ["b", "d"], in: "a\nb\nc\nd\ne")
        XCTAssertEqual(down.text, "a\nc\nb\ne\nd")
        XCTAssertEqual(down.selected, ["b", "d"])
        XCTAssertEqual(try moved(up: true, ["a", "c"], in: "a\nb\nc").text, "a\nc\nb", "The first line stays.")
        XCTAssertNil(MarkdownEditing.movingLines(up: true, ofEach: ranges(of: ["a", "b"], in: "a\nb\nc"), in: "a\nb\nc"))
    }

    func testPiecesDraggedTogetherMoveAndAreCountedAgain() throws {
        func dragged(_ pieces: [String], as text: String, before place: String, in note: String) -> MarkdownTextEdit? {
            DraggedTextMove.edit(movingEachOf: ranges(of: pieces, in: note), as: text, to: (note as NSString).range(of: place).location, in: note as NSString,
                                 renumberingListsWithTabSize: 4)
        }
        XCTAssertEqual(try applying(dragged(["2. two\n", "4. four\n"], as: "2. two\n4. four\n", before: "1. one", in: list), to: list),
                       "1. two\n2. four\n3. one\n4. three\n5. five\n")
        XCTAssertEqual(try applying(dragged(["one ", "three "], as: "one three ", before: "four", in: "one two three four"), to: "one two three four"), "two one three four")
        XCTAssertNil(dragged(["2. two\n", "4. four\n"], as: "2. two\n4. four\n", before: "our", in: list), "Let go on itself.")
    }
}
