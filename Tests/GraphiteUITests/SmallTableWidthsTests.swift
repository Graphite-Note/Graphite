/**
 * File: SmallTableWidthsTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A table of few rows on a screen makes one view for each cell (Textual patch 70), and is laid out as one that
 *              learns its widths from hidden copies of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import AppKit
import SwiftUI
import XCTest
import GraphiteTestSupport
@testable import GraphiteUI
@testable import Textual

@MainActor
final class SmallTableWidthsTests: XCTestCase {
    // MARK: The tables

    private static let layers = "| Number | Material of the layer | Remark |\n| ---: | --- | :---: |\n" + (1...12).map { row in
        let remark = switch row % 5 {
        case 0: "**bold words** and `code`"
        case 1: "see [the page of it](https://example.com/\(row))"
        case 2: "is $x_{\(row)}^2 + y$ here"
        case 3: "one<br>two words"
        default: ""
        }
        return "| \(row) | gallium arsenide on sapphire \(row) | \(remark) |\n"
    }.joined()
    private static let fromRightToLeft = "| الاسم الكامل | العدد |\n| --- | --- |\n"
        + (1...9).map { row in "| أحمد بن محمد \(row) | \(row) |\n" }.joined()

    @Observable
    final class ShownText {
        var markdown: String
        var fontSize: CGFloat = 16

        init(_ markdown: String) { self.markdown = markdown }
    }

    private final class Recorder {
        var layout: StructuredText.TableLayout?
        var styledCellCount = 0
    }

    private struct CountingCellStyle: StructuredText.TableCellStyle {
        let recorder: Recorder

        func makeBody(configuration: Configuration) -> some View {
            let _ = recorder.styledCellCount += 1
            ObsidianTableCellStyle().makeBody(configuration: configuration)
        }
    }

    private struct ShownTable: View {
        let text: ShownText
        let recorder: Recorder
        let hasHiddenCopies: Bool

        var body: some View {
            StructuredText(markdown: text.markdown, syntaxExtensions: [.math])
                .overlayPreferenceValue(StructuredText.TableCell.BoundsKey.self) { bounds in
                    GeometryReader { geometry in
                        let _ = recorder.layout = StructuredText.TableLayout(bounds, geometry: geometry)
                        Color.clear
                    }
                }
                .font(.system(size: text.fontSize))
                .textual.tableStyle(ObsidianTableStyle())
                .textual.tableCellStyle(CountingCellStyle(recorder: recorder))
                .textual.tableRowsOnDemand(!hasHiddenCopies)
        }
    }

    // MARK: Showing them

    /// One table, whose text and width can change while it is shown.
    @MainActor private final class Shown {
        let text: ShownText
        let recorder = Recorder()
        private let host: NSHostingView<ShownTable>

        init(_ markdown: String, hasHiddenCopies: Bool, width: CGFloat) {
            text = ShownText(markdown)
            host = NSHostingView(rootView: ShownTable(text: text, recorder: recorder, hasHiddenCopies: hasHiddenCopies))
            layOut(width: width)
        }

        func layOut(width: CGFloat) {
            host.frame = NSRect(x: 0, y: 0, width: width, height: 2_000)
            host.layoutSubtreeIfNeeded()
        }
    }

    private func assertSameLayout(_ shown: Shown, _ other: Shown, _ description: String, line: UInt = #line) throws {
        let layout = try XCTUnwrap(shown.recorder.layout), other = try XCTUnwrap(other.recorder.layout)
        XCTAssertEqual(layout.numberOfRows, other.numberOfRows, description, line: line)
        XCTAssertEqual(layout.numberOfColumns, other.numberOfColumns, description, line: line)
        for column in other.columnIndices {
            XCTAssertEqual(layout.columnBounds(column), other.columnBounds(column), "column \(column), \(description)", line: line)
        }
        for row in other.rowIndices { XCTAssertEqual(layout.rowBounds(row), other.rowBounds(row), "row \(row), \(description)", line: line) }
    }

    // MARK: Tests

    func testColumnsAndRowsLieAsWithHiddenCopies() throws {
        for markdown in [Self.layers, Self.fromRightToLeft] {
            for width: CGFloat in [120, 180, 260, 340, 420, 700] {
                let shown = Shown(markdown, hasHiddenCopies: false, width: width), other = Shown(markdown, hasHiddenCopies: true, width: width)
                try assertSameLayout(shown, other, "\(width) points")
            }
        }
    }

    func testAShownTableFollowsItsWidthItsTextAndItsFont() throws {
        let shown = Shown(Self.layers, hasHiddenCopies: false, width: 700), other = Shown(Self.layers, hasHiddenCopies: true, width: 700)
        func change(_ description: String, _ change: (Shown) -> Void) throws {
            change(shown)
            change(other)
            try assertSameLayout(shown, other, description)
        }
        try change("narrower") { table in table.layOut(width: 240) }
        let widthBefore = try XCTUnwrap(shown.recorder.layout).columnBounds(1).width
        try change("a longer word") { table in
            table.text.markdown = Self.layers.replacingOccurrences(of: "gallium arsenide on sapphire 7", with: "aluminiumgalliumarsenide on sapphire 7")
            table.layOut(width: 240)
        }
        XCTAssertGreaterThan(try XCTUnwrap(shown.recorder.layout).columnBounds(1).width, widthBefore, "the column has no room for its longest word")
        try change("larger text") { table in table.text.fontSize = 22; table.layOut(width: 240) }
        try change("wide again") { table in table.layOut(width: 1_200) }
    }

    func testATableHasOneViewForEachCell() {
        for width: CGFloat in [240, 1_200] {
            let shown = Shown(Self.layers, hasHiddenCopies: false, width: width), other = Shown(Self.layers, hasHiddenCopies: true, width: width)
            XCTAssertLessThan(shown.recorder.styledCellCount, 13 * 3 + 12, "Hidden copies are styled as well; a few cells of known size are measured.")
            XCTAssertGreaterThan(other.recorder.styledCellCount, 13 * 3 + 12, "The other table has them.")
        }
    }
}
