/**
 * File: LibraryGridKeysTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The library's grid with a keyboard, as the Finder's icon view: where the arrow keys take the highlight,
 *              ⇧ with an arrow extending it from the anchor, type-select's matching and pause, and the column count.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class LibraryGridKeysTests: XCTestCase {
    private func paths(_ names: String...) throws -> [VaultPath] { try names.map(VaultPath.init) }

    func testTheArrowsMoveAcrossARowAndBetweenRowsAndStopAtTheEdges() {
        // Seven tiles in three columns: rows 0 1 2 / 3 4 5 / 6.
        XCTAssertEqual(LibraryGridMove.target(from: nil, direction: .down, count: 7, columnCount: 3), 0, "Nothing highlighted: the first tile.")
        XCTAssertEqual(LibraryGridMove.target(from: 1, direction: .right, count: 7, columnCount: 3), 2)
        XCTAssertEqual(LibraryGridMove.target(from: 2, direction: .right, count: 7, columnCount: 3), 3, "Right at a row's end goes on to the next row.")
        XCTAssertEqual(LibraryGridMove.target(from: 0, direction: .left, count: 7, columnCount: 3), 0)
        XCTAssertEqual(LibraryGridMove.target(from: 6, direction: .right, count: 7, columnCount: 3), 6)
        XCTAssertEqual(LibraryGridMove.target(from: 4, direction: .up, count: 7, columnCount: 3), 1)
        XCTAssertEqual(LibraryGridMove.target(from: 1, direction: .up, count: 7, columnCount: 3), 1, "The top row stays.")
        XCTAssertEqual(LibraryGridMove.target(from: 1, direction: .down, count: 7, columnCount: 3), 4)
        XCTAssertEqual(LibraryGridMove.target(from: 5, direction: .down, count: 7, columnCount: 3), 6, "Down over a shorter last row reaches its last tile.")
        XCTAssertEqual(LibraryGridMove.target(from: 6, direction: .down, count: 7, columnCount: 3), 6, "The last row stays.")
        XCTAssertNil(LibraryGridMove.target(from: nil, direction: .right, count: 0, columnCount: 3), "An empty folder has nothing to reach.")
    }

    func testTheColumnCountIsWhatTheAdaptiveGridFits() {
        // 140 pt tiles, 20 pt apart, inside 20 pt of padding: 3 fit in 500, 2 in 499.
        XCTAssertEqual(LibraryGridMove.columnCount(width: 500, padding: 20, minimumColumnWidth: 140, spacing: 20), 3)
        XCTAssertEqual(LibraryGridMove.columnCount(width: 499, padding: 20, minimumColumnWidth: 140, spacing: 20), 2)
        XCTAssertEqual(LibraryGridMove.columnCount(width: 0, padding: 20, minimumColumnWidth: 140, spacing: 20), 1)
    }

    func testAnArrowHighlightsTheTileItReachesAloneAndShiftExtendsFromTheAnchor() throws {
        let shown = try paths("A.md", "B.md", "C.md", "D.md", "E.md", "F.md")
        var selection = LibrarySelection()
        selection.move(.right, extending: false, among: shown, columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, [shown[0]], "Nothing highlighted: the first tile.")
        XCTAssertFalse(selection.isSelecting, "The highlight is not the Select mode with its bar.")
        selection.apply(.replace, to: shown[1], among: shown)
        selection.move(.down, extending: false, among: shown, columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, [shown[4]])

        selection.move(.left, extending: true, among: shown, columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, Set(shown[3...4]))
        selection.move(.up, extending: true, among: shown, columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, Set(shown[0...4]), "⇧↑ from D reaches A: every tile from A to the anchor E.")
        selection.move(.right, extending: false, among: shown, columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, [shown[1]], "A plain arrow moves on from the tile last reached, alone.")
    }

    func testTypeSelectFindsTheFirstNameThatBeginsWithWhatWasTypedAndForgetsItAfterAPause() {
        let names = ["Lecture 1", "Lab", "écoute", "Notes"]
        var typeSelect = LibraryTypeSelect()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        XCTAssertEqual(LibraryTypeSelect.match(typeSelect.type("l", at: start), in: names), 0)
        XCTAssertEqual(LibraryTypeSelect.match(typeSelect.type("a", at: start.addingTimeInterval(0.3)), in: names), 1, "“la” is Lab.")
        XCTAssertEqual(typeSelect.type("e", at: start.addingTimeInterval(2)), "e", "A pause starts a new name.")
        XCTAssertEqual(LibraryTypeSelect.match("E", in: names), 2, "Case and accents are ignored.")
        XCTAssertNil(LibraryTypeSelect.match("z", in: names))
        XCTAssertNil(LibraryTypeSelect.match("", in: names))
    }

    func testTheHighlightKeepsOnlyListedTilesAndForgetsWhereTheKeysMovedFrom() throws {
        let shown = try paths("A.md", "B.md", "C.md")
        var selection = LibrarySelection()
        selection.apply(.replace, to: shown[2], among: shown)
        selection.keepListed(Array(shown[0...1]))
        XCTAssertEqual(selection.chosenCount, 0)
        XCTAssertNil(selection.focusPath)
        selection.move(.right, extending: false, among: Array(shown[0...1]), columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, [shown[0]], "A moved or deleted tile leaves the keys to start over.")
    }
}
