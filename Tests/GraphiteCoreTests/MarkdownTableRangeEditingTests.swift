/**
 * File: MarkdownTableRangeEditingTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Tests of a row above the header, moving any row or column by any number of places, and clearing, deleting, copying and pasting a table's cells.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MarkdownTableRangeEditingTests: XCTestCase {
    private let table = """
    | Name | Size |
    | :--- | ---: |
    | b    | 10   |
    | a    | 2    |
    """

    func testRowAboveTheHeaderBecomesTheHeader() {
        XCTAssertEqual(MarkdownTableEditing.insertingRowAboveHeader(in: table), """
        |  |  |
        | :--- | ---: |
        | Name | Size |
        | b    | 10   |
        | a    | 2    |
        """)
    }

    func testMovingTheHeaderIntoTheBody() {
        XCTAssertEqual(MarkdownTableEditing.movingRow(0, to: 2, in: table), """
        | b    | 10   |
        | :--- | ---: |
        | a    | 2    |
        | Name | Size |
        """)
        XCTAssertEqual(MarkdownTableEditing.movingRow(1, to: 1, in: table), table)
        XCTAssertNil(MarkdownTableEditing.movingRow(1, to: 3, in: table))
    }

    /// A row with fewer or more cells than the header, moved to its place, left a header that no longer matched the
    /// delimiter row, and the table became plain text (HUNT-780).
    func testARowOfAnotherLengthMovedToTheHeaderKeepsTheTable() {
        let ragged = "| h | x |\n| - | - |\n| 1 |\n| 2 | b | c |\n"
        XCTAssertEqual(MarkdownTableEditing.movingRow(1, to: 0, in: ragged), "| 1 |  |\n| - | - |\n| h | x |\n| 2 | b | c |\n")
        XCTAssertEqual(MarkdownTableEditing.movingRow(0, to: 1, in: ragged), "| 1 |  |\n| - | - |\n| h | x |\n| 2 | b | c |\n")
        XCTAssertEqual(MarkdownTableEditing.movingRow(2, to: 0, in: ragged), "| 2 | b | c |\n| - | - | --- |\n| h | x |\n| 1 |\n")
        XCTAssertEqual(MarkdownTableEditing.movingRow(1, to: 2, in: ragged), "| h | x |\n| - | - |\n| 2 | b | c |\n| 1 |\n",
                       "A row that stays in the body stays as written.")
    }

    /// Without outer pipes, an empty header read as one cell, and rows without a leading pipe under a header that has
    /// one were no rows of the table in Live Preview (HUNT-781).
    func testARowAboveTheHeaderOfATableWithoutOuterPipesKeepsTheTable() throws {
        let source = "a | b\n--|--\n1 | 2\n"
        let edited = try XCTUnwrap(MarkdownTableEditing.insertingRowAboveHeader(in: source))
        XCTAssertEqual(edited, "|  |  |\n| --|-- |\n| a | b\n| 1 | 2\n")
        XCTAssertEqual(MarkdownTable.parse(edited)?.rows.map { row in row.map(\.source) }, [["", ""], ["a", "b"], ["1", "2"]])
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: edited as NSString).first)
        XCTAssertEqual(block.markdown + "\n", edited, "Every row is still part of the table drawn.")
    }

    /// A grip dragged across several rows or columns moves its row or column that far in one
    /// edit, the ones between shifting by one, the header line and the delimiter kept in place.
    func testAGripDragMovesARowOrAColumnByMoreThanOnePlace() {
        let fourRows = "| h | x |\n| - | :-: |\n| 1 | a |\n| 2 | b |\n| 3 | c |\n"
        XCTAssertEqual(MarkdownTableEditing.movingRow(3, to: 1, in: fourRows), "| h | x |\n| - | :-: |\n| 3 | c |\n| 1 | a |\n| 2 | b |\n")
        XCTAssertEqual(MarkdownTableEditing.movingRow(1, to: 3, in: fourRows), "| h | x |\n| - | :-: |\n| 2 | b |\n| 3 | c |\n| 1 | a |\n")
        XCTAssertEqual(MarkdownTableEditing.movingRow(3, to: 0, in: fourRows), "| 3 | c |\n| - | :-: |\n| h | x |\n| 1 | a |\n| 2 | b |\n",
                       "The last row dragged onto the header becomes the header.")
        let fourColumns = "| a | b | c | d |\n| :- | -- | -: | -- |\n| 1 | 2 | 3 | 4 |\n"
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 0, by: 3, in: fourColumns), "| b | c | d | a |\n| -- | -: | -- | :- |\n| 2 | 3 | 4 | 1 |\n")
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 3, by: -2, in: fourColumns), "| a | d | b | c |\n| :- | -- | -- | -: |\n| 1 | 4 | 2 | 3 |\n")
    }

    func testNewColumnTakesTheGivenAlignment() {
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 2, alignment: .right, in: table).flatMap(MarkdownTable.parse)?.alignments, [.left, .right, .right])
    }

    func testClearingARangeEmptiesOnlyItsCells() {
        let range = MarkdownTableCellRange(anchorRow: 2, anchorColumn: 1, headRow: 1, headColumn: 1)
        let cleared = MarkdownTableEditing.clearingCells(in: range, in: table).flatMap(MarkdownTable.parse)
        XCTAssertEqual(cleared?.rows.map { $0.map(\.source) }, [["Name", "Size"], ["b", ""], ["a", ""]])
    }

    func testDeletingWholeRowsColumnsOrPartOfTheTable() {
        let rows = MarkdownTableEditing.deletingCells(in: MarkdownTableCellRange(rows: 1...1, columns: 0...1), in: table).flatMap(MarkdownTable.parse)
        XCTAssertEqual(rows?.rows.map { $0.map(\.source) }, [["Name", "Size"], ["a", "2"]])
        let columns = MarkdownTableEditing.deletingCells(in: MarkdownTableCellRange(rows: 0...2, columns: 0...0), in: table).flatMap(MarkdownTable.parse)
        XCTAssertEqual(columns?.rows.map { $0.map(\.source) }, [["Size"], ["10"], ["2"]])
        let part = MarkdownTableEditing.deletingCells(in: MarkdownTableCellRange(rows: 0...1, columns: 0...0), in: table).flatMap(MarkdownTable.parse)
        XCTAssertEqual(part?.rows.map { $0.map(\.source) }, [["", "Size"], ["", "10"], ["a", "2"]])
        XCTAssertNil(MarkdownTableEditing.deletingCells(in: MarkdownTableCellRange(rows: 0...2, columns: 0...1), in: table))
    }

    func testCopiedCellsMakeAnAlignedMarkdownTableAndHTML() throws {
        let grid = try XCTUnwrap(MarkdownTableEditing.grid(of: MarkdownTableCellRange(rows: 0...1, columns: 0...1), in: table))
        XCTAssertEqual(grid.markdownTable, """
        | Name | Size |
        | :--- | ---: |
        | b    |   10 |
        """)
        XCTAssertTrue(HTMLToMarkdown.isPictureOfItsPlainText(grid.htmlTable), "Pasted into a note, the Markdown table is taken")
        XCTAssertEqual(grid.htmlTable, "<!-- graphite --><table><thead><tr><th>Name</th><th>Size</th></tr></thead><tbody><tr><td>b</td><td>10</td></tr></tbody></table>")
        XCTAssertEqual(MarkdownTableGrid(markdownTable: grid.markdownTable), grid)
    }

    func testPastingGrowsTheTableAndKeepsEscapes() throws {
        let grid = MarkdownTableGrid(rows: [["x \\| y", "z"], ["p", "q"]], alignments: [.center, .right])
        let pasted = try XCTUnwrap(MarkdownTableEditing.pasting(grid, atRow: 2, column: 1, in: table).flatMap(MarkdownTable.parse))
        XCTAssertEqual(pasted.rows.map { $0.map(\.source) }, [["Name", "Size", ""], ["b", "10", ""], ["a", "x \\| y", "z"], ["", "p", "q"]])
        XCTAssertEqual(pasted.alignments, [.left, .right, .right], "only the added column takes the copied alignment")
        let onHeader = try XCTUnwrap(MarkdownTableEditing.pasting(grid, atRow: 0, column: 0, in: table).flatMap(MarkdownTable.parse))
        XCTAssertEqual(onHeader.alignments, [.center, .right])
    }
}
