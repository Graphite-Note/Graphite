/**
 * File: MarkdownTableTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Reading a Markdown table from its source and editing it, every other character left as written.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MarkdownTableTests: XCTestCase {
    // MARK: Helpers

    private func table(_ source: String, file: StaticString = #filePath, line: UInt = #line) -> MarkdownTable? {
        let parsed = MarkdownTable.parse(source)
        if parsed == nil { XCTFail("Expected a table in \(source.debugDescription)", file: file, line: line) }
        return parsed
    }

    private func sources(_ table: MarkdownTable) -> [[String]] {
        table.rows.map { row in row.map(\.source) }
    }

    /// Every cell's range must hold exactly the cell's text, or be empty for an empty cell.
    private func assertRangesMatch(_ source: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let parsed = MarkdownTable.parse(source) else { return XCTFail("Not a table: \(source.debugDescription)", file: file, line: line) }
        let text = source as NSString
        for row in parsed.rows {
            for cell in row {
                XCTAssertLessThanOrEqual(NSMaxRange(cell.sourceRange), text.length, file: file, line: line)
                guard NSMaxRange(cell.sourceRange) <= text.length else { continue }
                XCTAssertEqual(text.substring(with: cell.sourceRange), cell.source, file: file, line: line)
            }
        }
    }

    // MARK: Parsing

    func testParsesATableWithOuterPipes() throws {
        let source = "| a | b |\n| --- | :-: |\n| 1 | 2 |\n"
        let parsed = try XCTUnwrap(table(source))
        XCTAssertEqual(sources(parsed), [["a", "b"], ["1", "2"]])
        XCTAssertEqual(parsed.columnCount, 2)
        XCTAssertEqual(parsed.bodyRowCount, 1)
        XCTAssertEqual(parsed.rows[0][0].sourceRange, NSRange(location: 2, length: 1))
        XCTAssertEqual(parsed.rows[0][1].sourceRange, NSRange(location: 6, length: 1))
        XCTAssertEqual(parsed.rows[1][0].sourceRange, NSRange(location: 26, length: 1))
        XCTAssertEqual(parsed.rows[1][1].sourceRange, NSRange(location: 30, length: 1))
        assertRangesMatch(source)
    }

    func testParsesATableWithoutOuterPipes() throws {
        let source = "a | b\n--|--\n1 | 2"
        let parsed = try XCTUnwrap(table(source))
        XCTAssertEqual(sources(parsed), [["a", "b"], ["1", "2"]])
        XCTAssertEqual(parsed.rows[0][1].sourceRange, NSRange(location: 4, length: 1))
        XCTAssertEqual(parsed.rows[1][0].sourceRange, NSRange(location: 12, length: 1))
        assertRangesMatch(source)
    }

    func testParsesAnIndentedTable() throws {
        let source = "   | a | b |\n   | - | - |\n   | 1 | 2 |\n"
        let parsed = try XCTUnwrap(table(source))
        XCTAssertEqual(sources(parsed), [["a", "b"], ["1", "2"]])
        XCTAssertEqual(parsed.rows[0][0].sourceRange, NSRange(location: 5, length: 1))
        assertRangesMatch(source)
    }

    func testParsesWindowsLineEndingsWithExactRanges() throws {
        let source = "| a | b |\r\n| - | - |\r\n| 1 | 2 |\r\n"
        let parsed = try XCTUnwrap(table(source))
        XCTAssertEqual(sources(parsed), [["a", "b"], ["1", "2"]])
        XCTAssertEqual(parsed.rows[0][1].sourceRange, NSRange(location: 6, length: 1))
        XCTAssertEqual(parsed.rows[1][0].sourceRange, NSRange(location: 24, length: 1))
        XCTAssertEqual(parsed.rows[1][1].sourceRange, NSRange(location: 28, length: 1))
    }

    func testParsesLoneCarriageReturnLineEndingsWithExactRanges() throws {
        let source = "| a | b |\r| - | - |\r| 1 | 2 |\r"
        let parsed = try XCTUnwrap(table(source))
        XCTAssertEqual(sources(parsed), [["a", "b"], ["1", "2"]])
        XCTAssertEqual(parsed.rows[1][0].sourceRange, NSRange(location: 22, length: 1))
        XCTAssertEqual(parsed.rows[1][1].sourceRange, NSRange(location: 26, length: 1))
    }

    func testEscapedPipeStaysInTheCell() throws {
        let source = "| a \\| b | c |\n| - | - |\n"
        let parsed = try XCTUnwrap(table(source))
        XCTAssertEqual(sources(parsed), [["a \\| b", "c"]])
        XCTAssertEqual(parsed.rows[0][0].sourceRange, NSRange(location: 2, length: 6))
        assertRangesMatch(source)
    }

    func testPipeInsideACodeSpanStillSplitsCells() throws {
        let parsed = try XCTUnwrap(table("| `a | b` | c |\n| - | - | - |\n"))
        XCTAssertEqual(sources(parsed), [["`a", "b`", "c"]])
    }

    func testParsesEmptyCellsWithInsertionPoints() throws {
        let source = "| a |\n| - |\n||\n|   |\n"
        let parsed = try XCTUnwrap(table(source))
        XCTAssertEqual(parsed.bodyRowCount, 2)
        XCTAssertEqual(parsed.rows[1], [MarkdownTable.Cell(source: "", sourceRange: NSRange(location: 13, length: 0))])
        XCTAssertEqual(parsed.rows[2], [MarkdownTable.Cell(source: "", sourceRange: NSRange(location: 17, length: 0))],
                       "Text typed into `|   |` goes after the first space.")
    }

    func testParsesRaggedRows() throws {
        let source = "| a | b | c |\n| - | - | - |\n| 1 |\n| 1 | 2 | 3 | 4 |\n"
        let parsed = try XCTUnwrap(table(source))
        XCTAssertEqual(sources(parsed), [["a", "b", "c"], ["1"], ["1", "2", "3", "4"]])
        XCTAssertEqual(parsed.columnCount, 3)
        XCTAssertEqual(parsed.alignments.count, 3)
        XCTAssertEqual(parsed.bodyRowCount, 2)
    }

    func testParsesEveryAlignment() throws {
        let parsed = try XCTUnwrap(table("| a | b | c | d |\n| --- | :--- | :---: | ---: |\n"))
        XCTAssertEqual(parsed.alignments, [.none, .left, .center, .right])
    }

    func testParsesAHeaderOnlyTable() throws {
        for source in ["| a | b |\n| - | - |", "| a | b |\n| - | - |\n"] {
            let parsed = try XCTUnwrap(table(source))
            XCTAssertEqual(parsed.bodyRowCount, 0)
            XCTAssertEqual(parsed.rows.count, 1)
        }
    }

    func testTableEndsAtABlankLine() throws {
        let parsed = try XCTUnwrap(table("| a |\n| - |\n| 1 |\n\nText | with pipe\n"))
        XCTAssertEqual(parsed.bodyRowCount, 1)
    }

    func testNonTablesReturnNil() {
        XCTAssertNil(MarkdownTable.parse(""))
        XCTAssertNil(MarkdownTable.parse("just text"))
        XCTAssertNil(MarkdownTable.parse("| a |"))
        XCTAssertNil(MarkdownTable.parse("| a | b |\nnext line"))
        XCTAssertNil(MarkdownTable.parse("a | b\n---"), "Without outer pipes the delimiter row needs a pipe too.")
        XCTAssertNil(MarkdownTable.parse("text\n---"))
        XCTAssertNil(MarkdownTable.parse("\n| - |"))
        XCTAssertNil(MarkdownTableEditing.insertingRow(atBodyIndex: 0, in: "not a table"))
        XCTAssertNil(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "x", in: ""))
    }

    func testParsesNonASCIIWithUTF16Offsets() throws {
        let source = "| é | 😀 | 日本 |\n| - | - | - |\n| x | y | z |"
        let parsed = try XCTUnwrap(table(source))
        XCTAssertEqual(sources(parsed), [["é", "😀", "日本"], ["x", "y", "z"]])
        XCTAssertEqual(parsed.rows[0][1].sourceRange, NSRange(location: 6, length: 2))
        XCTAssertEqual(parsed.rows[0][2].sourceRange, NSRange(location: 11, length: 2))
        XCTAssertEqual(parsed.rows[1][0].sourceRange, NSRange(location: 32, length: 1),
                       "The body starts after a header of 16 UTF-16 units and a delimiter row of 14, line breaks included.")
        assertRangesMatch(source)
    }

    // MARK: Replacing a cell

    func testReplacesOnlyTheCellText() {
        let source = "| a | b |\n| - | - |\n| 1 | 2 |\n"
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 1, with: "xyz", in: source),
                       "| a | b |\n| - | - |\n| 1 | xyz |\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "Header", in: source),
                       "| Header | b |\n| - | - |\n| 1 | 2 |\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "", in: source),
                       "| a | b |\n| - | - |\n|  | 2 |\n")
    }

    func testReplacingKeepsPaddingIndentationAndLineEndings() {
        let source = "  a   | b\r\n  --- | ---\r\n  1   | 2\r\n"
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 1, with: "22", in: source),
                       "  a   | b\r\n  --- | ---\r\n  1   | 22\r\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "x", in: source),
                       "  a   | b\r\n  --- | ---\r\n  x   | 2\r\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "x", in: "| a |\r| - |\r| 1 |\r"),
                       "| a |\r| - |\r| x |\r")
    }

    func testReplacingInAnEmptyCellKeepsItReadable() {
        let source = "| a |\n| - |\n||\n|   |\n| |\n"
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "x", in: source),
                       "| a |\n| - |\n| x |\n|   |\n| |\n", "`||` gets a space each side.")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 2, column: 0, with: "x", in: source),
                       "| a |\n| - |\n||\n| x  |\n| |\n", "`|   |` gets the text after its first space.")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 3, column: 0, with: "x", in: source),
                       "| a |\n| - |\n||\n|   |\n| x |\n")
    }

    func testReplacingPastARaggedRowsEndAddsEmptyCells() {
        let source = "| a | b | c |\n| - | - | - |\n| 1 |\n"
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 1, with: "x", in: source),
                       "| a | b | c |\n| - | - | - |\n| 1 | x |\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 2, with: "z", in: source),
                       "| a | b | c |\n| - | - | - |\n| 1 |  | z |\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 2, with: "", in: source), source,
                       "Clearing a cell that does not exist changes nothing.")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 2, with: "z", in: "a | b | c\n--|--|--\n1"),
                       "a | b | c\n--|--|--\n1 |  | z")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 2, with: "z", in: "|a|b|c|\n|-|-|-|\n|1|"),
                       "|a|b|c|\n|-|-|-|\n|1|  | z |")
    }

    func testReplacingOutsideTheTableReturnsNil() {
        let source = "| a | b |\n| - | - |\n| 1 | 2 |\n"
        XCTAssertNil(MarkdownTableEditing.replacingCell(row: 2, column: 0, with: "x", in: source))
        XCTAssertNil(MarkdownTableEditing.replacingCell(row: -1, column: 0, with: "x", in: source))
        XCTAssertNil(MarkdownTableEditing.replacingCell(row: 0, column: 2, with: "x", in: source))
        XCTAssertNil(MarkdownTableEditing.replacingCell(row: 0, column: -1, with: "x", in: source))
    }

    func testReplacingEscapesPipesAndTurnsLineBreaksIntoBreakTags() {
        let source = "| a | b |\n| - | - |\n| 1 | 2 |\n"
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "x|y\nz", in: source),
                       "| a | b |\n| - | - |\n| x\\|y<br>z | 2 |\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "x\\|y\r\nz\rw", in: source),
                       "| a | b |\n| - | - |\n| x\\|y<br>z<br>w | 2 |\n", "An escaped pipe stays; each break, CRLF included, is one tag.")
    }

    func testReplacingWithATrailingBackslashDoesNotEscapeTheNextPipe() {
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "x\\", in: "| a|\n| -|\n"), "| x\\ |\n| -|\n")
    }

    func testClearingAnEdgeCellOfALineWithoutOuterPipesKeepsTheCell() throws {
        let source = "a | b\n--|--\n1 | 2"
        let clearedFirst = try XCTUnwrap(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "", in: source))
        XCTAssertEqual(clearedFirst, "|  | b |\n| --|-- |\n| 1 | 2", "Under a header that starts with a pipe, a row has to as well (HUNT-781).")
        XCTAssertEqual(MarkdownTable.parse(clearedFirst)?.rows[0].map(\.source), ["", "b"])
        let clearedLast = try XCTUnwrap(MarkdownTableEditing.replacingCell(row: 0, column: 1, with: "", in: source))
        XCTAssertEqual(clearedLast, "| a | |\n| --|-- |\n| 1 | 2", "Obsidian's editor draws no table under `a | |`.")
        XCTAssertEqual(MarkdownTable.parse(clearedLast)?.rows[0].map(\.source), ["a", ""])
    }

    /// `- milk | 2` is a list item and `# 1 | 2` a heading: the row, and every row under it, left the table.
    func testAFirstCellThatWouldStartAnotherBlockKeepsItsLineInTheTable() {
        let source = "a | b\n--|--\n1 | 2\n3 | 4\n"
        for text in ["- milk", "1. one", "# 1", "> said", "```", "<div>"] {
            XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: text, in: source),
                           "a | b\n--|--\n | \(text) | 2\n3 | 4\n", "Obsidian ends such a table at a line that starts with a pipe.")
            XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: text, in: source),
                           "| \(text) | b |\n| --|-- |\n| 1 | 2\n| 3 | 4\n",
                           "Obsidian's editor draws a table whose header starts with a pipe only when it and the dashes end with one too.")
        }
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 1, with: "- milk", in: source), "a | b\n--|--\n1 | - milk\n3 | 4\n")
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 1, by: -1, in: "a | b\n--|--\n1 | - x\n"), "b | a\n--|--\n | - x | 1\n")
    }

    /// The row and, for a header, every line of the table got pipes for text that starts no block: `<b>` before other text.
    func testAFirstCellWithATagInItsTextLeavesTheLinesAsWritten() {
        let source = "a | b\n--|--\n1 | 2\n"
        for text in ["<b>x</b>", "<br>y", "<span style=\"color:red\">x</span>", "<mark>m</mark>", "#tag", "-5", "1.5", "a > b"] {
            XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: text, in: source), "a | b\n--|--\n\(text) | 2\n")
            XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: text, in: source), "\(text) | b\n--|--\n1 | 2\n")
        }
        for text in ["</div>", "<!-- c -->", "<hr/>", "<H2>"] {
            XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: text, in: source), "a | b\n--|--\n | \(text) | 2\n")
        }
    }

    /// `- | ---` is a list item too, and Obsidian's editor takes no pipe before the dashes of a header without one.
    func testASingleDashMovedToTheFrontOfTheDashesIsWrittenAsThree() {
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 1, by: -1, in: "a | b\n--- | -\n1 | 2\n"), "b | a\n--- | ---\n2 | 1\n")
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 0, in: "a | b | c\r\n:-: | - | -:\r\n1 | 2 | 3"), "b | c\r\n--- | -:\r\n2 | 3")
    }

    /// A `%%` comment at a line's end is part of no cell without a pipe after it: the row lost its cell, and the cells after it moved.
    func testACellOfACommentAloneStaysACellAtTheEdgeOfALineWithoutOuterPipes() throws {
        let source = "a | b | c\n--|--|--\n1 | %%x%% | 3\n"
        let edits: [(edited: String?, expected: String, cells: [String])] = [
            (MarkdownTableEditing.removingColumn(at: 0, in: source), "b | c\n--|--\n | %%x%% | 3\n", ["%%x%%", "3"]),
            (MarkdownTableEditing.removingColumn(at: 2, in: source), "a | b\n--|--\n1 | %%x%% |\n", ["1", "%%x%%"]),
            (MarkdownTableEditing.movingColumn(at: 1, by: -1, in: source), "b | a | c\n--|--|--\n | %%x%% | 1 | 3\n", ["%%x%%", "1", "3"]),
            (MarkdownTableEditing.movingColumn(at: 1, by: 1, in: source), "a | c | b\n--|--|--\n1 | 3 | %%x%% |\n", ["1", "3", "%%x%%"]),
            (MarkdownTableEditing.replacingCell(row: 1, column: 2, with: "%%y%%", in: source), "a | b | c\n--|--|--\n1 | %%x%% | %%y%% |\n",
             ["1", "%%x%%", "%%y%%"])
        ]
        for (edited, expected, cells) in edits {
            XCTAssertEqual(edited, expected)
            XCTAssertEqual(try MarkdownTable.parse(XCTUnwrap(edited))?.rows[1].map(\.source), cells)
        }
    }

    /// Regression: the row left the table with its only pipe, and an added column was not there.
    func testALineKeepsThePipeThatMakesItARow() throws {
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "new", in: "a | b\n--|--\nx \\| y\n1 | 2\n"), "a | b\n--|--\nnew |\n1 | 2\n")
        let widened = try XCTUnwrap(MarkdownTableEditing.insertingColumn(at: 0, in: "| %%c%%\n| ---\n| 1\n"))
        XCTAssertEqual(MarkdownTable.parse(widened)?.columnCount, 2, widened)
    }

    /// Obsidian's editor sees a pipe at the end of `b | \|` and draws a header with one only when it has one at both ends.
    func testAHeaderWhoseLastCellEndsInAnEscapedPipeGetsOuterPipes() {
        let source = "a | b\n--|--\n1 | 2\n"
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 1, with: "x|", in: source), "| a | x\\| |\n| --|-- |\n| 1 | 2\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 1, with: "x|", in: source), "a | b\n--|--\n1 | x\\|\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 1, with: "9", in: "a | \\|\n--|--\n1 | 2\n"), "a | \\|\n--|--\n1 | 9\n",
                       "An edit of a row leaves the header as it is written.")
    }

    func testARowWithoutALeadingPipeUnderAHeaderWithOneStaysARow() {
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "- milk", in: "| a | b |\n|--|--|\n1 | 2\n3 | 4\n"),
                       "| a | b |\n|--|--|\n| - milk | 2\n3 | 4\n")
    }

    func testAClearedHeaderCellOfACompactTableKeepsASpace() {
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "", in: "|a|b|\n|-|-|\n|1|2|"), "| |b|\n|-|-|\n|1|2|")
    }

    /// The scanner takes a list item with a pipe right under the table as a row; an edit elsewhere leaves it a list item.
    func testAnEditLeavesALineThatWasAnotherBlockAlready() {
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 1, with: "9", in: "a | b\n--|--\n1 | 2\n- x | y"),
                       "a | b\n--|--\n1 | 9\n- x | y")
    }

    func testReplacingWithNonASCIIText() {
        let source = "| é | 😀 | 日本 |\n| - | - | - |\n| x | y | z |"
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 2, with: "ü", in: source),
                       "| é | 😀 | ü |\n| - | - | - |\n| x | y | z |")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 2, with: "🎉 日本", in: source),
                       "| é | 😀 | 日本 |\n| - | - | - |\n| x | y | 🎉 日本 |")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "ñ", in: source),
                       "| é | 😀 | 日本 |\n| - | - | - |\n| ñ | y | z |")
    }

    func testReplacingACellWithItsEditableTextLeavesTheSourceUnchanged() {
        let sources = [
            "| a | b |\n| - | - |\n| 1 | 2 |\n",
            "a | b\n--|--\n1 | 2",
            "  | a<br/>x | b <BR> y |\r\n  |:-:|--:|\r\n  | 1 \\| 2 ||\r\n",
            "| a | b | c |\n| - | - | - |\n| 1 |\n| 1 | 2 | 3 | 4 |\n",
            "| é | 😀 | 日本 |\n| - | - | - |\n|   | x | |\n",
            "a | b\r--|--\r1<br />2\r",
            "| a | b |\n| - | - |",
            "x | y\n--|--\n|\n||\n",
        ]
        for source in sources {
            guard let parsed = MarkdownTable.parse(source) else { XCTFail("Not a table: \(source.debugDescription)"); continue }
            for (rowIndex, row) in parsed.rows.enumerated() {
                for (columnIndex, cell) in row.enumerated() {
                    let editable = MarkdownTableEditing.editableText(ofCellSource: cell.source)
                    XCTAssertEqual(MarkdownTableEditing.replacingCell(row: rowIndex, column: columnIndex, with: editable, in: source), source,
                                   "Row \(rowIndex), column \(columnIndex) of \(source.debugDescription)")
                }
            }
        }
    }

    func testEditableTextShowsBreakTagsAsLineBreaks() {
        XCTAssertEqual(MarkdownTableEditing.editableText(ofCellSource: "a<br>b"), "a\nb")
        XCTAssertEqual(MarkdownTableEditing.editableText(ofCellSource: "a<BR>b<Br/>c<br />d"), "a\nb\nc\nd")
        XCTAssertEqual(MarkdownTableEditing.editableText(ofCellSource: "a \\| b <brx> <b>"), "a \\| b <brx> <b>")
        XCTAssertEqual(MarkdownTableEditing.editableText(ofCellSource: ""), "")
    }

    // MARK: Rows

    func testInsertsARowAtStartMiddleAndEnd() {
        let source = "| a | b |\n| - | - |\n| 1 | 2 |\n| 3 | 4 |\n"
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 0, in: source),
                       "| a | b |\n| - | - |\n|  |  |\n| 1 | 2 |\n| 3 | 4 |\n")
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 1, in: source),
                       "| a | b |\n| - | - |\n| 1 | 2 |\n|  |  |\n| 3 | 4 |\n")
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 2, in: source),
                       "| a | b |\n| - | - |\n| 1 | 2 |\n| 3 | 4 |\n|  |  |\n")
        XCTAssertNil(MarkdownTableEditing.insertingRow(atBodyIndex: 3, in: source))
        XCTAssertNil(MarkdownTableEditing.insertingRow(atBodyIndex: -1, in: source))
    }

    func testInsertsARowIntoATableWithoutATrailingLineBreak() {
        let source = "| a | b |\n| - | - |\n| 1 | 2 |"
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 0, in: source), "| a | b |\n| - | - |\n|  |  |\n| 1 | 2 |")
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 1, in: source), "| a | b |\n| - | - |\n| 1 | 2 |\n|  |  |",
                       "The break goes before the appended row, so the source still ends without one.")
    }

    func testInsertsARowWithWindowsLineEndings() {
        let source = "| a | b |\r\n| - | - |\r\n| 1 | 2 |\r\n"
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 0, in: source), "| a | b |\r\n| - | - |\r\n|  |  |\r\n| 1 | 2 |\r\n")
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 1, in: source), "| a | b |\r\n| - | - |\r\n| 1 | 2 |\r\n|  |  |\r\n")
        let withoutFinalBreak = "| a | b |\r\n| - | - |\r\n| 1 | 2 |"
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 1, in: withoutFinalBreak), "| a | b |\r\n| - | - |\r\n| 1 | 2 |\r\n|  |  |")
    }

    func testInsertsARowIntoAHeaderOnlyTable() {
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 0, in: "| a | b |\n| - | - |"), "| a | b |\n| - | - |\n|  |  |")
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 0, in: "| a | b |\n| - | - |\n"), "| a | b |\n| - | - |\n|  |  |\n")
    }

    func testInsertedRowCopiesTheTablesStyle() throws {
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 1, in: "a | b\n--|--\n1 | 2"), "a | b\n--|--\n1 | 2\n |  |  |",
                       "A line with one pipe and no text is no row (HUNT-785); one that starts with a pipe ends such a table in Obsidian.")
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 0, in: "  | a |\n  | - |\n"), "  | a |\n  | - |\n  |  |\n")
        let inserted = try XCTUnwrap(MarkdownTableEditing.insertingRow(atBodyIndex: 1, in: "a | b | c\n--|--|--\n1 | 2 | 3"))
        XCTAssertEqual(MarkdownTable.parse(inserted)?.bodyRowCount, 2, "The new row still counts as a body row.")
    }

    func testRemovesRows() {
        let source = "| a | b |\n| - | - |\n| 1 | 2 |\n| 3 | 4 |\n"
        XCTAssertEqual(MarkdownTableEditing.removingRow(atBodyIndex: 0, in: source), "| a | b |\n| - | - |\n| 3 | 4 |\n")
        XCTAssertEqual(MarkdownTableEditing.removingRow(atBodyIndex: 1, in: source), "| a | b |\n| - | - |\n| 1 | 2 |\n")
        XCTAssertNil(MarkdownTableEditing.removingRow(atBodyIndex: 2, in: source))
        XCTAssertNil(MarkdownTableEditing.removingRow(atBodyIndex: -1, in: source))
        XCTAssertEqual(MarkdownTableEditing.removingRow(atBodyIndex: 1, in: "| a | b |\n| - | - |\n| 1 | 2 |\n| 3 | 4 |"),
                       "| a | b |\n| - | - |\n| 1 | 2 |", "The source still ends without a line break.")
        XCTAssertEqual(MarkdownTableEditing.removingRow(atBodyIndex: 0, in: "| a | b |\r\n| - | - |\r\n| 1 | 2 |\r\n| 3 | 4 |\r\n"),
                       "| a | b |\r\n| - | - |\r\n| 3 | 4 |\r\n")
    }

    func testRemovingTheOnlyBodyRowLeavesTheHeader() throws {
        XCTAssertEqual(MarkdownTableEditing.removingRow(atBodyIndex: 0, in: "| a | b |\n| - | - |\n| 1 | 2 |\n"), "| a | b |\n| - | - |\n")
        XCTAssertEqual(MarkdownTableEditing.removingRow(atBodyIndex: 0, in: "| a | b |\n| - | - |\n| 1 | 2 |"), "| a | b |\n| - | - |")
        let remaining = try XCTUnwrap(MarkdownTableEditing.removingRow(atBodyIndex: 0, in: "| a |\n| - |\n| 1 |"))
        XCTAssertEqual(MarkdownTable.parse(remaining)?.bodyRowCount, 0)
        XCTAssertNil(MarkdownTableEditing.removingRow(atBodyIndex: 0, in: remaining))
    }

    func testMovesRowsAndRefusesAtTheEdges() {
        let source = "| a |\n| - |\n| 1 |\n| 2 |\n| 3 |\n"
        XCTAssertEqual(MarkdownTableEditing.movingRow(atBodyIndex: 0, by: 1, in: source), "| a |\n| - |\n| 2 |\n| 1 |\n| 3 |\n")
        XCTAssertEqual(MarkdownTableEditing.movingRow(atBodyIndex: 2, by: -1, in: source), "| a |\n| - |\n| 1 |\n| 3 |\n| 2 |\n")
        XCTAssertEqual(MarkdownTableEditing.movingRow(atBodyIndex: 0, by: 2, in: source), "| a |\n| - |\n| 2 |\n| 3 |\n| 1 |\n")
        XCTAssertNil(MarkdownTableEditing.movingRow(atBodyIndex: 0, by: -1, in: source))
        XCTAssertNil(MarkdownTableEditing.movingRow(atBodyIndex: 2, by: 1, in: source))
        XCTAssertNil(MarkdownTableEditing.movingRow(atBodyIndex: 3, by: -1, in: source))
        XCTAssertEqual(MarkdownTableEditing.movingRow(atBodyIndex: 1, by: 0, in: source), source)
    }

    func testMovingTheLastRowWithoutALineBreakKeepsTheEnding() {
        XCTAssertEqual(MarkdownTableEditing.movingRow(atBodyIndex: 1, by: -1, in: "| a |\n| - |\n| 1 |\n| 2 |"), "| a |\n| - |\n| 2 |\n| 1 |")
        XCTAssertEqual(MarkdownTableEditing.movingRow(atBodyIndex: 0, by: 1, in: "| a |\n| - |\n  | 1 |\n| 2 |\n"),
                       "| a |\n| - |\n| 2 |\n  | 1 |\n", "A row keeps its own indentation.")
        XCTAssertEqual(MarkdownTableEditing.movingRow(atBodyIndex: 0, by: 1, in: "| a |\r\n| - |\r\n| 1 |\r\n| 2 |"), "| a |\r\n| - |\r\n| 2 |\r\n| 1 |")
    }

    // MARK: Columns

    private let tableWithoutOuterPipes = "a | b | c\n--|--|--\n1 | 2 | 3\n4 | 5 | 6\n"

    func testInsertsAColumnIntoATableWithoutOuterPipes() throws {
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 1, in: tableWithoutOuterPipes),
                       "a |  | b | c\n--| --- |--|--\n1 |  | 2 | 3\n4 |  | 5 | 6\n")
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 0, in: tableWithoutOuterPipes),
                       "|  | a | b | c |\n| --- | --|--|-- |\n|  | 1 | 2 | 3\n|  | 4 | 5 | 6\n")
        let appended = try XCTUnwrap(MarkdownTableEditing.insertingColumn(at: 3, in: tableWithoutOuterPipes))
        XCTAssertEqual(appended, "| a | b | c |  |\n| --|--|-- | --- |\n| 1 | 2 | 3\n| 4 | 5 | 6\n")
        let parsed = try XCTUnwrap(MarkdownTable.parse(appended))
        XCTAssertEqual(parsed.columnCount, 4)
        XCTAssertEqual(parsed.alignments.count, 4)
        XCTAssertNil(MarkdownTableEditing.insertingColumn(at: 4, in: tableWithoutOuterPipes))
        XCTAssertNil(MarkdownTableEditing.insertingColumn(at: -1, in: tableWithoutOuterPipes))
    }

    func testInsertsAColumnIntoATableWithOuterPipes() {
        let source = "| a | b |\n| - | - |\n| 1 | 2 |"
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 1, in: source), "| a |  | b |\n| - | --- | - |\n| 1 |  | 2 |")
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 0, in: source), "|  | a | b |\n| --- | - | - |\n|  | 1 | 2 |")
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 2, in: source), "| a | b |  |\n| - | - | --- |\n| 1 | 2 |  |")
    }

    func testInsertingAColumnLeavesRowsThatDoNotReachItAlone() {
        let source = "| a | b | c |\r\n| - | - | - |\r\n| 1 |\r\n"
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 2, in: source), "| a | b |  | c |\r\n| - | - | --- | - |\r\n| 1 |\r\n")
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 0, in: source), "|  | a | b | c |\r\n| --- | - | - | - |\r\n|  | 1 |\r\n")
    }

    func testRemovesColumnsFromATableWithoutOuterPipes() {
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 0, in: tableWithoutOuterPipes), "b | c\n--|--\n2 | 3\n5 | 6\n")
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 1, in: tableWithoutOuterPipes), "a | c\n--|--\n1 | 3\n4 | 6\n")
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 2, in: tableWithoutOuterPipes), "a | b\n--|--\n1 | 2\n4 | 5\n")
        XCTAssertNil(MarkdownTableEditing.removingColumn(at: 3, in: tableWithoutOuterPipes))
    }

    /// The one column left kept no pipe, so its header over the dashes became a heading (HUNT-781).
    func testRemovingAColumnOfTwoWithoutOuterPipesLeavesATable() {
        let source = "a | b\n--|--\n1 | 2\n"
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 0, in: source), "| b |\n| -- |\n| 2\n")
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 1, in: source), "| a |\n| -- |\n| 1 |\n")
        XCTAssertEqual(MarkdownTable.parse("| b\n| --\n| 2\n").map { sources($0) }, [["b"], ["2"]])
        XCTAssertEqual(MarkdownTable.parse("a |\n-- |\n1 |\n").map { sources($0) }, [["a"], ["1"]])
    }

    func testRemovesColumnsFromATableWithOuterPipes() {
        let source = "| a | b | c |\n| - | - | - |\n| 1 | 2 | 3 |"
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 0, in: source), "| b | c |\n| - | - |\n| 2 | 3 |")
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 1, in: source), "| a | c |\n| - | - |\n| 1 | 3 |")
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 2, in: source), "| a | b |\n| - | - |\n| 1 | 2 |")
    }

    func testRemovingTheOnlyColumnReturnsNil() {
        XCTAssertNil(MarkdownTableEditing.removingColumn(at: 0, in: "| a |\n| - |\n| 1 |\n"))
    }

    func testRemovingAColumnKeepsAnEmptyNeighbourAsACell() throws {
        let removedFirst = try XCTUnwrap(MarkdownTableEditing.removingColumn(at: 0, in: "a | | c\n--|--|--\n1 | | 3"))
        XCTAssertEqual(removedFirst, "| | c |\n| --|-- |\n| | 3")
        XCTAssertEqual(MarkdownTable.parse(removedFirst).map { sources($0) }, [["", "c"], ["", "3"]])
        let removedLast = try XCTUnwrap(MarkdownTableEditing.removingColumn(at: 2, in: "a | | c\n--|--|--\n1 | | 3"))
        XCTAssertEqual(removedLast, "| a | |\n| --|-- |\n| 1 | |")
        XCTAssertEqual(MarkdownTable.parse(removedLast).map { sources($0) }, [["a", ""], ["1", ""]])
    }

    func testARowIsFoundAgainAfterTheTableChanged() throws {
        let table = try XCTUnwrap(MarkdownTable.parse("| a |\n| - |\n| 1 |\n| 2 |"))
        let later = try XCTUnwrap(MarkdownTable.parse("| a |\n| - |\n| 0 |\n| 1 |\n| 1 |"))
        XCTAssertEqual(table.index(ofRow: 0, in: later), 0)
        XCTAssertEqual(table.index(ofRow: 1, in: later), 2, "The nearest of two.")
        XCTAssertNil(table.index(ofRow: 2, in: later), "Taken away.")
        XCTAssertEqual(table.index(ofRow: 2, in: later, changingColumn: 0), 2, "Its only cell is being typed in.")
    }

    func testACellIsFoundAgainAfterItsRowOrColumnMoved() throws {
        let table = try XCTUnwrap(MarkdownTable.parse("| a | b | c |\n| - | - | - |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |\n|  |  |  |"))
        func placeOfTheFive(in later: String) throws -> [Int]? {
            table.place(of: .init(row: 2, column: 1), in: try XCTUnwrap(MarkdownTable.parse(later))).map { place in [place.row, place.column] }
        }
        XCTAssertEqual(try placeOfTheFive(in: "| a | b | c |\n| - | - | - |\n| 0 |  |  |\n| 1 | 2 | 3 |\n| 4 | 5 | 7 |\n|  |  |  |"), [3, 1],
                       "A row put in above, and another cell of its row changed.")
        XCTAssertEqual(try placeOfTheFive(in: "| x | a | b | c |\n| - | - | - | - |\n|  | 1 | 2 | 3 |\n|  | 4 | 5 | 6 |\n|  |  |  |  |"), [2, 2])
        XCTAssertEqual(try placeOfTheFive(in: "| b | a | c |\n| - | - | - |\n| 5 | 4 | 6 |\n| 2 | 1 | 3 |\n|  |  |  |"), [1, 0])
        XCTAssertEqual(try placeOfTheFive(in: "| a | b | c |\n| - | - | - |\n| 1 | 2 | 3 |\n| 4 | five | 6 |\n|  |  |  |"), [2, 1])
        XCTAssertNil(try placeOfTheFive(in: "| a | c |\n| - | - |\n| 1 | 3 |\n| 4 | 6 |\n|  |  |"), "Its column was taken out.")
        XCTAssertNil(try placeOfTheFive(in: "| a | b | c |\n| - | - | - |\n| 1 | 2 | 3 |\n|  |  |  |"), "Its row was taken out.")
        let emptyRow = MarkdownTable.CellPlace(row: 3, column: 0)
        let withEmptyRowAbove = try XCTUnwrap(MarkdownTable.parse("| a | b | c |\n| - | - | - |\n|  |  |  |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |\n|  |  |  |"))
        XCTAssertEqual(table.place(of: emptyRow, in: withEmptyRowAbove), .init(row: 4, column: 0), "The empty row it was, not the new one.")
    }

    /// Without headers that tell the columns apart, a moved column was taken for the one now at its place, and a row taken out
    /// for another one: what was typed went into another cell.
    func testACellIsNotTakenForAnotherWhereHeadersOrRowsAreAlike() throws {
        func place(_ row: Int, _ column: Int, from source: String, to later: String) throws -> [Int]? {
            let table = try XCTUnwrap(MarkdownTable.parse(source)), laterTable = try XCTUnwrap(MarkdownTable.parse(later))
            return table.place(of: .init(row: row, column: column), in: laterTable).map { place in [place.row, place.column] }
        }
        for header in ["|  |  |", "| same | same |"] {
            XCTAssertEqual(try place(1, 0, from: header + "\n| - | - |\n| milk | no |\n| eggs | yes |", to: header + "\n| - | - |\n| no | milk |\n| yes | eggs |"), [1, 1])
            XCTAssertEqual(try place(2, 1, from: header + "\n| - | - |\n| milk | no |\n| eggs | yes |",
                                     to: header + "\n| - | - |\n| bread | no |\n| milk | no |\n| eggs | yes |"), [3, 1])
        }
        let list = "| item | shop | done |\n| - | - | - |\n| milk | north | no |\n| eggs | south | yes |"
        XCTAssertNil(try place(1, 2, from: list, to: "| item | shop | done |\n| - | - | - |\n| eggs | south | yes |\n| eggs | south | yes |"),
                     "The row was taken out and the next one doubled.")
        XCTAssertNil(try place(1, 2, from: list, to: "| item | shop | done |\n| - | - | - |\n| eggs | south | yes |\n| tea | north | no |"),
                     "The row was taken out and another put in below.")
        XCTAssertEqual(try place(2, 1, from: "| the a | the b |\n| - | - |\n| the 1 | the 2 |\n| the 3 | the 4 |",
                                 to: "| a | b |\n| - | - |\n| 1 | 2 |\n| 3 | 4 |"), [2, 1], "A word replaced in every cell.")
    }

    func testATableIsFoundAmongTheTablesAfterAChange() {
        XCTAssertEqual(MarkdownTable.index(ofTable: 1, in: ["a", "b"], after: ["a", "new", "b"]), 2)
        XCTAssertEqual(MarkdownTable.index(ofTable: 1, in: ["a", "b", "c"], after: ["b", "c", "new"]), 0)
        XCTAssertEqual(MarkdownTable.index(ofTable: 1, in: ["a", "b"], after: ["a2", "b2"]), 1)
        XCTAssertEqual(MarkdownTable.index(ofTable: 0, in: ["a", "a"], after: ["a", "a"]), 0)
        XCTAssertNil(MarkdownTable.index(ofTable: 1, in: ["a", "b", "c"], after: ["a", "c"]))
        XCTAssertNil(MarkdownTable.index(ofTable: 1, in: ["a", "b", "c"], after: ["a", "c", "new"]))
    }

    func testRemovingAColumnFromRaggedRows() {
        let source = "| a | b | c |\n| - | - | - |\n| 1 |\n"
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 2, in: source), "| a | b |\n| - | - |\n| 1 |\n", "A row without the cell is left alone.")
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 1, in: source), "| a | c |\n| - | - |\n| 1 |\n")
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 0, in: source), "| b | c |\n| - | - |\n| |\n",
                       "The row's only cell goes; an empty one stays, as a lone pipe would end the table (HUNT-785).")
    }

    func testMovesColumnsAndTheirAlignments() throws {
        let source = "a | b | c\n--|:-:|--\n1 | 2 | 3\n"
        let movedRight = try XCTUnwrap(MarkdownTableEditing.movingColumn(at: 0, by: 1, in: source))
        XCTAssertEqual(movedRight, "b | a | c\n:-:|--|--\n2 | 1 | 3\n")
        XCTAssertEqual(MarkdownTable.parse(movedRight)?.alignments, [.center, .none, .none])
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 2, by: -2, in: source), "c | a | b\n--|--|:-:\n3 | 1 | 2\n")
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 1, by: -1, in: source), "b | a | c\n:-:|--|--\n2 | 1 | 3\n")
        XCTAssertNil(MarkdownTableEditing.movingColumn(at: 0, by: -1, in: source))
        XCTAssertNil(MarkdownTableEditing.movingColumn(at: 2, by: 1, in: source))
        XCTAssertNil(MarkdownTableEditing.movingColumn(at: 3, by: -1, in: source))
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 1, by: 0, in: source), source)
    }

    func testMovingAColumnKeepsPaddingInPlace() {
        let source = "| a   | bbb |\n| --- | --- |\n| 1   | 2   |\n"
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 0, by: 1, in: source), "| bbb   | a |\n| --- | --- |\n| 2   | 1   |\n",
                       "Each cell's spacing stays at its position; only the text moves.")
    }

    func testMovingAColumnWithShortRowsTreatsMissingCellsAsEmpty() {
        let source = "| a | b |\n| - | - |\n| 1 |\n"
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 0, by: 1, in: source), "| b | a |\n| - | - |\n|  | 1 |\n",
                       "The short row's text moves to the second column, after an empty first cell.")
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 1, by: -1, in: source), "| b | a |\n| - | - |\n|  | 1 |\n")
        let threeColumns = "| a | b | c |\n| - | - | - |\n| 1 |\n"
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 1, by: 1, in: threeColumns), "| a | c | b |\n| - | - | - |\n| 1 |\n",
                       "A short row with nothing in the moved columns is left as written.")
    }

    func testACellMovedPastTheEndOfAShortRowWithoutAClosingPipeStaysInItsColumn() {
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 1, by: 1, in: "| a | b | c\n| - | - | -\n| 1 | 2"), "| a | c | b\n| - | - | -\n| 1 |  | 2",
                       "One pipe closes the emptied cell and opens the next: two put the text past the last column, where nothing shows it.")
        let grid = MarkdownTableGrid(rows: [["", "x"]], alignments: [.none, .none])
        XCTAssertEqual(MarkdownTableEditing.pasting(grid, atRow: 1, column: 0, in: "a | b\n- | -\n1"), "a | b\n- | -\n |  | x")
    }

    func testASpaceTypedFirstInALineWithoutALeadingPipeDoesNotIndentTheLine() {
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "    a word", in: "a | b\n- | -\n1 | 2"), "a word | b\n- | -\n1 | 2",
                       "Four spaces first would make code of the table.")
        XCTAssertEqual(CalloutTables.editingTable(at: 0, inCallout: "> [!note]\n> a | b\n> - | -\n> 1 | 2") { source in
            MarkdownTableEditing.replacingCell(row: 0, column: 0, with: " a word", in: source)
        }, "> [!note]\n> a word | b\n> - | -\n> 1 | 2")
    }

    func testColumnEditsWithNonASCIIText() {
        let source = "| é | 😀 | 日本 |\n| - | - | - |\n| x | y | z |"
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 1, by: 1, in: source), "| é | 日本 | 😀 |\n| - | - | - |\n| x | z | y |")
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 1, in: source), "| é | 日本 |\n| - | - |\n| x | z |")
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 2, in: source), "| é | 😀 |  | 日本 |\n| - | - | --- | - |\n| x | y |  | z |")
    }

    // MARK: Alignment

    func testSettingAlignmentKeepsTheDelimiterWidth() {
        let source = "| a | b |\n| ----- | --- |\n| 1 | 2 |\n"
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.center, ofColumn: 0, in: source), "| a | b |\n| :---: | --- |\n| 1 | 2 |\n")
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.left, ofColumn: 0, in: source), "| a | b |\n| :---- | --- |\n| 1 | 2 |\n")
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.right, ofColumn: 0, in: source), "| a | b |\n| ----: | --- |\n| 1 | 2 |\n")
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.center, ofColumn: 1, in: source), "| a | b |\n| ----- | :---: |\n| 1 | 2 |\n",
                       "A delimiter of three dashes grows to keep three dashes beside the colons.")
    }

    func testSettingAlignmentBackToNoneAndOnShortDelimiters() {
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.none, ofColumn: 0, in: "| a |\n| :---: |\n"), "| a |\n| ----- |\n")
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.left, ofColumn: 0, in: "| a |\n| :---: |\n"), "| a |\n| :---- |\n")
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.right, ofColumn: 1, in: "a | b\n--|--"), "a | b\n--|---:")
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.center, ofColumn: 1, in: "| a | b |\n| - |\n"), "| a | b |\n| - | :---: |\n")
    }

    func testSettingTheAlignmentAColumnAlreadyHasChangesNothing() {
        let source = "| a | b |\n| :-- | --: |\n"
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.left, ofColumn: 0, in: source), source)
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.right, ofColumn: 1, in: source), source)
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.none, ofColumn: 1, in: "| a | b |\n| - |\n"), "| a | b |\n| - |\n")
    }

    func testSettingAlignmentOutsideTheTableReturnsNil() {
        XCTAssertNil(MarkdownTableEditing.settingAlignment(.left, ofColumn: 2, in: "| a | b |\n| - | - |\n"))
        XCTAssertNil(MarkdownTableEditing.settingAlignment(.left, ofColumn: -1, in: "| a | b |\n| - | - |\n"))
        XCTAssertNil(MarkdownTableEditing.settingAlignment(.left, ofColumn: 0, in: "text"))
    }

    func testSettingAlignmentKeepsTheRestOfTheSourceWithWindowsLineEndings() {
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.center, ofColumn: 1, in: "  a | b\r\n  --|-----\r\n  1 | 2\r\n"),
                       "  a | b\r\n  --|:---:\r\n  1 | 2\r\n")
    }

    // MARK: `%%` comments

    /// The text's markers pair with the `%%` before them, so its pipe is in no comment.
    func testAPipeInTextWhoseMarkersPairWithAnEarlierOneIsEscaped() {
        let source = "| a | b | c |\n| - | - | - |\n| 5%% | x | y |\n"
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 2, with: "%% p | q %%", in: source),
                       "| a | b | c |\n| - | - | - |\n| 5%% | x | %% p \\| q %% |\n")
    }

    func testTextThatStaysInItsCellKeepsTheOtherCellsInPlace() {
        let source = "| a | b |\n| - | - |\n| x | y |\n| short |\n"
        for text in ["z", "z  ", "  z", "p|q", "p\\|q", "one\ntwo", "back\\", "", "   ", "%%note%%", "z %%p|q%%", "z%%"] {
            XCTAssertTrue(MarkdownTableEditing.keepsOtherCellsInPlace(writing: text, row: 1, column: 1, in: source), text)
        }
        XCTAssertTrue(MarkdownTableEditing.keepsOtherCellsInPlace(writing: "z", row: 2, column: 1, in: source), "A short row gains the cell.")
        XCTAssertTrue(MarkdownTableEditing.keepsOtherCellsInPlace(writing: "", row: 2, column: 1, in: source))
        XCTAssertTrue(MarkdownTableEditing.keepsOtherCellsInPlace(writing: "z", row: 0, column: 0, in: "a | b\r\n--|--\r\n1 | 2\r\n"), "No outer pipes, Windows line ends.")
        XCTAssertTrue(MarkdownTableEditing.keepsOtherCellsInPlace(writing: "z", row: 9, column: 0, in: source), "Nothing is written.")
    }

    func testAMarkerThatPairsOutsideItsCellMovesTheOtherCells() {
        XCTAssertFalse(MarkdownTableEditing.keepsOtherCellsInPlace(writing: "c%%", row: 1, column: 1, in: "| a | b | c |\n| - | - | - |\n| 5%% | c | d |\n"))
        XCTAssertFalse(MarkdownTableEditing.keepsOtherCellsInPlace(writing: "q%%", row: 1, column: 1, in: "| a | b |\n| - | - |\n| p | q |\n| r%% | s |\n"))
        XCTAssertFalse(MarkdownTableEditing.keepsOtherCellsInPlace(writing: "a%%", row: 0, column: 0, in: "| a | b |\n| - | - |\n| r%% | s |\n"), "Over the delimiter row.")
        XCTAssertFalse(MarkdownTableEditing.keepsOtherCellsInPlace(writing: "%%", row: 1, column: 1, in: "| a | b |\n| - | - |\n| x | y |\n| %% | w |\n"), "Over a row break, where it hides this row's last pipe.")
    }

    func testAPipeInACommentThatThePlaceOfTheTextClosesStaysAsWritten() {
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "p %% q | r", in: "| a | b |\n| - | - |\n| x | y %% |\n"),
                       "| a | b |\n| - | - |\n| p %% q | r | y %% |\n")
    }

    /// The table drawn never sees a comment: a pipe in one separates no cells, or the drawn table's indexes would name other cells here.
    func testAPipeInACommentSeparatesNoCells() throws {
        let source = "| a %% x | y %% | b |\n| - | - |\n| 1 | 2 |\n"
        let table = try XCTUnwrap(MarkdownTable.parse(source))
        XCTAssertEqual(table.columnCount, 2)
        XCTAssertEqual(table.rows[0].map(\.source), ["a %% x | y %%", "b"])
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 1, with: "B", in: source), "| a %% x | y %% | B |\n| - | - |\n| 1 | 2 |\n",
                       "The second cell drawn is `b`, not the comment's `y %%`.")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "A %% x | y %%", in: source), "| A %% x | y %% | b |\n| - | - |\n| 1 | 2 |\n",
                       "A comment written back keeps its pipe as it was.")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "a %% x | y %%", in: source), source)
    }

    /// The cell editor holds the cell's Markdown, comment included, so typing beside the comment keeps it.
    func testAnEditOfACellWithACommentKeepsTheComment() throws {
        let source = "| a %%note%% | b |\n| - | - |\n"
        let cell = try XCTUnwrap(MarkdownTable.parse(source)?.rows[0][0])
        let editable = MarkdownTableEditing.editableText(ofCellSource: cell.source)
        XCTAssertEqual(editable, "a %%note%%")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "A " + editable.dropFirst(2), in: source), "| A %%note%% | b |\n| - | - |\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 1, with: "B", in: source), "| a %%note%% | B |\n| - | - |\n")
    }

    /// The menu's commands use the same indexes as the cells.
    func testTheRowAndColumnCommandsCountCellsAsTheDrawnTableDoes() {
        let source = "| a %% x | y %% | b |\n| - | - |\n| 1 | 2 |\n"
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 1, in: source), "| a %% x | y %% |\n| - |\n| 1 |\n")
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 1, by: -1, in: source), "| b | a %% x | y %% |\n| - | - |\n| 2 | 1 |\n")
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 2, in: source), "| a %% x | y %% | b |  |\n| - | - | --- |\n| 1 | 2 |  |\n")
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 1, in: source), "| a %% x | y %% |  | b |\n| - | --- | - |\n| 1 |  | 2 |\n")
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.center, ofColumn: 1, in: source), "| a %% x | y %% | b |\n| - | :---: |\n| 1 | 2 |\n")
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 1, in: source), "| a %% x | y %% | b |\n| - | - |\n| 1 | 2 |\n|  |  |\n")
        XCTAssertEqual(MarkdownTableEditing.movingRow(atBodyIndex: 1, by: -1, in: "| a |\n| - |\n| 1 %%c%% |\n| 2 |\n"), "| a |\n| - |\n| 2 |\n| 1 %%c%% |\n")
    }

    func testACommentOutsideACellsPipesStaysWhereItIs() throws {
        let source = "%%c%% | a | b | %%d%%\n| - | - |\n"
        XCTAssertEqual(MarkdownTable.parse(source)?.rows[0].map(\.source), ["a", "b"])
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 1, with: "B", in: source), "%%c%% | a | B | %%d%%\n| - | - |\n")
        XCTAssertEqual(MarkdownTableEditing.insertingRow(atBodyIndex: 0, in: source), source + "|  |  |\n", "A new row does not repeat the comment.")
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 2, in: source), "%%c%% | a | b |  | %%d%%\n| - | - | --- |\n")
    }

    /// `one %%d%%` at the edge of a line without a pipe there is one cell: the comment stayed behind when its column was moved or
    /// taken out, and the cell editor did not show it.
    func testACommentBesideTheTextAtTheEdgeOfALineWithoutOuterPipesIsInItsCell() throws {
        let source = "a | b %%n%%\n--- | ---\n%%c%% one | two %%d%%\n"
        XCTAssertEqual(MarkdownTable.parse(source)?.rows.map { row in row.map(\.source) }, [["a", "b %%n%%"], ["%%c%% one", "two %%d%%"]])
        XCTAssertEqual(MarkdownTableEditing.movingColumn(at: 1, by: -1, in: source), "b %%n%% | a\n--- | ---\ntwo %%d%% | %%c%% one\n")
        XCTAssertEqual(MarkdownTableEditing.removingColumn(at: 0, in: source), "| b %%n%% |\n| --- |\n| two %%d%%\n")
        XCTAssertEqual(MarkdownTableEditing.insertingColumn(at: 2, in: source), "| a | b %%n%% |  |\n| --- | --- | --- |\n| %%c%% one | two %%d%%\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 1, with: "2 %%d%%", in: source), "a | b %%n%%\n--- | ---\n%%c%% one | 2 %%d%%\n")
    }

    /// A row of one cell needs no pipe, a header does: with such a row in its place the table was a line of text or a heading.
    func testARowWithoutPipesThatBecomesTheHeaderOfOneColumnKeepsTheTable() throws {
        let edits: [(source: String, row: Int, target: Int, expected: String, cells: [[String]])] = [
            ("| a |\n---\nb\nc\n", 1, 0, "| b |\n---\n| a |\nc\n", [["b"], ["a"], ["c"]]),
            ("| a |\n|---|\nb\nc\n", 0, 2, "| b |\n|---|\nc\n| a |\n", [["b"], ["c"], ["a"]]),
            ("| a\n---\nb %%c%%\n", 1, 0, "| b %%c%% |\n---\n| a\n", [["b %%c%%"], ["a"]])
        ]
        for (source, row, target, expected, cells) in edits {
            let moved = MarkdownTableEditing.movingRow(row, to: target, in: source)
            XCTAssertEqual(moved, expected)
            XCTAssertEqual(MarkdownTable.parse(expected)?.rows.map { row in row.map(\.source) }, cells)
        }
    }

    func testACommentInTheDelimiterRowIsLeftByAChangeOfAlignment() throws {
        let source = "| a | b |\n| - %%c%% | - |\n"
        XCTAssertEqual(MarkdownTable.parse(source)?.alignments, [MarkdownTable.ColumnAlignment.none, .none])
        XCTAssertEqual(MarkdownTableEditing.settingAlignment(.right, ofColumn: 0, in: source), "| a | b |\n| ---: %%c%% | - |\n")
    }

    /// A line break in a comment still ends the row for the table drawn, whose comments are blanked with their line breaks kept.
    func testACommentOverALineBreakIsLeftInPlaceByItsCells() throws {
        let source = "| a | b |\n| - | - |\n| c %% x\n  y %% | d |\n"
        XCTAssertEqual(MarkdownTable.parse(source)?.rows.map { row in row.map(\.source) }, [["a", "b"], ["c"], ["d"]])
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 2, column: 0, with: "D", in: source), "| a | b |\n| - | - |\n| c %% x\n  y %% | D |\n")
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "C", in: source), "| a | b |\n| - | - |\n| C %% x\n  y %% | d |\n")
    }

    func testAPipeOutsideACommentInACellOfCommentsIsStillEscaped() {
        XCTAssertEqual(MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "p|q %%r|s%%", in: "| a | b |\n| - | - |\n"),
                       "| p\\|q %%r|s%% | b |\n| - | - |\n")
    }

    func testEveryCellOfATableWithCommentsWritesBackUnchanged() throws {
        let sources = ["| a %% x | y %% | b |\n| - | - |\n| 1 %%z%% | |\n", "%%c%%| a |\n|-|\n| %%only%% |\n", "a %%p|q%% | b\r\n--|--\r\n1 | 2 %%r%%\r\n"]
        for source in sources {
            let parsed = try XCTUnwrap(MarkdownTable.parse(source), source.debugDescription)
            for (rowIndex, row) in parsed.rows.enumerated() {
                for (columnIndex, cell) in row.enumerated() {
                    XCTAssertEqual(MarkdownTableEditing.replacingCell(row: rowIndex, column: columnIndex, with: MarkdownTableEditing.editableText(ofCellSource: cell.source), in: source), source)
                }
            }
        }
    }
}
