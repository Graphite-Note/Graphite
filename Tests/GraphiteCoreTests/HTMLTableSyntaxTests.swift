/**
 * File: HTMLTableSyntaxTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: A table written in HTML is found on lines of its own and read as a Markdown table, its sizes kept; the tags
 *              that size text are paired as Obsidian draws them, wrappers and code included (HUNT-400).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import XCTest
@testable import GraphiteCore

final class HTMLTableSyntaxTests: XCTestCase {
    private static let table = """
        <table style="font-size: 12px">
          <thead>
            <tr><th>Name</th><th>Value</th></tr>
          </thead>
          <tbody>
            <tr><td>alpha</td><td style="font-size:80%">1 | 2</td></tr>
            <tr><td><b>beta</b><br>second line</td></tr>
          </tbody>
        </table>
        """

    func testATableWrittenInHTMLIsReadAsAMarkdownTableWithItsSizes() throws {
        let markdown = try XCTUnwrap(HTMLTableSyntax.markdownTable(fromLines: Self.table))
        XCTAssertEqual(markdown, """
            | <span style="font-size: 12px">Name</span> | <span style="font-size: 12px">Value</span> |
            | --- | --- |
            | <span style="font-size: 12px">alpha</span> | <span style="font-size: 12px; font-size:80%">1 \\| 2</span> |
            | <span style="font-size: 12px"><b>beta</b><br>second line</span> |  |
            """)
        XCTAssertEqual(HTMLTableSyntax.markdownTable(fromLines: "<table><tr><td>one</td></tr></table>"), "| one |\n| --- |")
        XCTAssertNil(HTMLTableSyntax.markdownTable(fromLines: "<table>\n</table>"), "A table of no cell is no table.")
    }

    func testTheReadingViewDrawsAnHTMLTableAsATableAndItsCellsInTheirSize() {
        let prepared = ObsidianInlineMarkup.preparedForReading("Before\n" + Self.table + "\nAfter", colorsEnabled: false, paletteHexByName: [:])
        let lines = prepared.components(separatedBy: "\n")
        XCTAssertEqual(lines.first, "Before")
        XCTAssertEqual(lines[1], "", "A blank line parts the table from the paragraph above.")
        XCTAssertEqual(lines[3], "| --- | --- |")
        XCTAssertTrue(lines[2].contains("\(ReadingMarkers.fontScaleStartMarker)0.75\(ReadingMarkers.colorHexEndMarker)Name\(ReadingMarkers.fontScaleEndMarker)"), lines[2])
        XCTAssertFalse(prepared.contains("<td") || prepared.contains("<span") || prepared.contains("<table"), prepared)
        XCTAssertEqual(lines.suffix(2), ["", "After"])
    }

    func testOnlyATableOnLinesOfItsOwnClosedBeforeABlankLineIsFound() {
        func lastLine(_ text: String) -> Int? {
            let lines = text.components(separatedBy: "\n")
            return HTMLTableSyntax.lastLineIndex(ofTableStartingAt: 0, lineCount: lines.count, line: { index in lines[index] })
        }
        XCTAssertEqual(lastLine("<table>\n<tr><td>a</td></tr>\n</table>\nafter"), 2)
        XCTAssertEqual(lastLine("<TABLE class=\"x\"><tr><td>a</td></tr></TABLE>"), 0)
        XCTAssertNil(lastLine("<table>\n<tr><td>a</td></tr>\n\n</table>"), "A blank line ends an HTML block.")
        XCTAssertNil(lastLine("<table>\n<tr><td>a</td></tr>"), "Never closed.")
        XCTAssertNil(lastLine("<table>\n<tr><td><table><tr><td>a</td></tr></table></td></tr>\n</table>"), "A table in a table stays as written.")
        XCTAssertNil(lastLine("    <table><tr><td>a</td></tr></table>"), "Indented four spaces, it is code.")
        XCTAssertNil(lastLine("<tables>"))
        XCTAssertNil(lastLine("<table><tr><td>a</td></tr></table> and text"))
    }

    func testATableInCodeStaysAsWritten() {
        let fenced = "```html\n<table><tr><td>a</td></tr></table>\n```"
        XCTAssertEqual(HTMLTableSyntax.markdownTablesKeepingLineIndices(in: fenced).text, fenced)
        XCTAssertEqual(LivePreviewBlockScanner.blocks(in: fenced as NSString).filter { block in block.kind == .htmlTable }.count, 0)
    }

    func testLivePreviewFindsAnHTMLTableAsABlockOfItsLines() throws {
        let note = "Intro\n\n" + Self.table + "\n\nAfter\n"
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: note as NSString).first { block in block.kind == .htmlTable })
        XCTAssertEqual((note as NSString).substring(with: block.range), Self.table + "\n")
        XCTAssertEqual(block.markdown, Self.table)
        XCTAssertFalse(block.holdsEditableTable, "Its cells are edited as source.")
    }

    func testTagsThatSizeTextArePairedAndWrappersFound() {
        let text = """
            <div style="font-size: 80%">

            a <small>small</small> <!-- <big>commented</big> --> `<big>code</big>` <span>open

            </div>
            """ as NSString
        let tags = InlineHTMLStyleTags.found(in: text)
        XCTAssertEqual(tags.elements.map { element in text.substring(with: element.contentRange) }, ["small"])
        XCTAssertEqual(tags.elements.first?.fontScale ?? 0, 1 / 1.2, accuracy: 0.001)
        XCTAssertEqual(tags.wrapperTagRanges.map(text.substring(with:)), ["<div style=\"font-size: 80%\">", "</div>"])
        XCTAssertEqual(tags.unpairedTagRanges.map(text.substring(with:)), ["<span>"])
    }

    func testTheLinesAroundTablesKeepTheirIndices() {
        let note = "- [ ] one\n<table>\n<tr><td>a</td></tr>\n</table>\n- [ ] two\n\n<table><tr><td>b</td></tr></table>\n- [ ] three"
        let (text, lineIndices) = HTMLTableSyntax.markdownTablesKeepingLineIndices(in: note)
        let noteLines = note.components(separatedBy: "\n"), lines = text.components(separatedBy: "\n")
        XCTAssertEqual(lineIndices?.count, lines.count)
        for (line, lineIndex) in zip(lines, lineIndices ?? []) where line.hasPrefix("- ") { XCTAssertEqual(noteLines[lineIndex], line) }
        XCTAssertNil(HTMLTableSyntax.markdownTablesKeepingLineIndices(in: "- [ ] one\n<b>two</b>").lineIndices)
    }
}
