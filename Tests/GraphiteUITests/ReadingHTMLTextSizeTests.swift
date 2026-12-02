/**
 * File: ReadingHTMLTextSizeTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: HTML that sizes or colors text (<small>, <font size>, <span style="font-size">) is drawn, not
 *              printed, in the reading view and Live Preview's tables (HUNT-399, Textual patch 39).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 02/12/2026
 */

import XCTest
import AppKit
import SwiftUI
@testable import Textual
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class ReadingHTMLTextSizeTests: XCTestCase {
    private static let textSize: CGFloat = 17

    /// The tables a note can make smaller in Obsidian, each cell in a smaller font: they showed
    /// their tags as text.
    private static let smallTables: [(shape: String, markdown: String, scale: Double)] = [
        ("span in pixels", #"| <span style="font-size:12px">Name</span> | <span style="font-size:12px">Value</span> |"# + "\n| - | - |\n" + #"| <span style="font-size:12px">alpha</span> | <span style="font-size:12px">1</span> |"#, 0.75),
        ("span in em", #"| <span style='font-size: 0.8em'>Name</span> | Value |"# + "\n| - | - |\n" + #"| <span style='font-size: 0.8em'>alpha</span> | 1 |"#, 0.8),
        ("span in percent", #"| Name | Value |"# + "\n| - | - |\n" + #"| <span style="font-size:80%;">alpha</span> | 1 |"#, 0.8),
        ("font element", #"| Name | Value |"# + "\n| - | - |\n" + #"| <font size="2">alpha</font> | 1 |"#, 13.0 / 16),
        ("small element", "| Name | Value |\n| - | - |\n| <small>alpha</small> | 1 |", 1 / 1.2),
        ("keyword", #"| Name | Value |"# + "\n| - | - |\n" + #"| <span style="font-size: small">alpha</span> | 1 |"#, 13.0 / 16),
    ]

    func testATableSizedWithHTMLShowsNoTagsAndScalesItsCells() throws {
        for table in Self.smallTables {
            let drawn = try parsed(table.markdown)
            let characters = String(drawn.characters)
            XCTAssertFalse(characters.contains("<") || characters.contains(">"), "\(table.shape): \(characters)")
            let alpha = try XCTUnwrap(drawn.runs.first { run in String(drawn[run.range].characters) == "alpha" }, table.shape)
            XCTAssertEqual(try XCTUnwrap(alpha[FontScaleAttribute.self], table.shape), table.scale, accuracy: 0.001, table.shape)
        }
    }

    func testAColorGivenWithHTMLIsDrawn() throws {
        let drawn = try parsed(#"<span style="color: rgb(255, 0, 0)">red</span> and <font color="blue">blue</font> and plain"#)
        XCTAssertEqual(String(drawn.characters).trimmingCharacters(in: .newlines), "red and blue and plain")
        let colored = drawn.runs.filter { run in run.foregroundColor != nil }.map { run in String(drawn[run.range].characters) }
        XCTAssertEqual(colored, ["red", "blue"])
    }

    /// A span in a span multiplies, as CSS sizes the inner one from the outer one's font.
    func testNestedSizesMultiply() throws {
        let drawn = try parsed(#"<small>outer <span style="font-size: 50%">inner</span></small>"#)
        let inner = try XCTUnwrap(drawn.runs.first { run in String(drawn[run.range].characters) == "inner" })
        XCTAssertEqual(try XCTUnwrap(inner[FontScaleAttribute.self]), 0.5 / 1.2, accuracy: 0.001)
    }

    /// The scale reaches the drawing: Textual draws a scaled run in a smaller font, and a table of
    /// small cells is shorter than the same table in the note's size.
    func testSmallCellsDrawATableShorterThanPlainCells() throws {
        let plain = try drawnHeight(of: "| Name | Value |\n| - | - |\n| alpha | 1 |\n| beta | 2 |\n| gamma | 3 |")
        let small = try drawnHeight(of: "| <small>Name</small> | <small>Value</small> |\n| - | - |\n| <small>alpha</small> | <small>1</small> |\n"
                                      + "| <small>beta</small> | <small>2</small> |\n| <small>gamma</small> | <small>3</small> |")
        // Each of the four rows loses about two points of its line (17-point text at 14 points); the cells' padding,
        // which follows the table's font, stays. Without the scale, the two tables are as tall.
        XCTAssertLessThan(small, plain - 6, "plain \(plain), small \(small)")
    }

    /// A table written in HTML is drawn as a table, its cells in the size its `style` gives (HUNT-400): it showed as text.
    func testATableWrittenInHTMLIsDrawnAsATableInItsSize() throws {
        let drawn = try parsed("<table style=\"font-size:12px\">\n<tr><th>Name</th><th>Value</th></tr>\n<tr><td>alpha</td><td>1</td></tr>\n</table>")
        XCTAssertFalse(String(drawn.characters).contains("<"), String(drawn.characters))
        let alpha = try XCTUnwrap(drawn.runs.first { run in String(drawn[run.range].characters) == "alpha" })
        XCTAssertEqual(try XCTUnwrap(alpha[FontScaleAttribute.self]), 0.75, accuracy: 0.001)
        let intent = try XCTUnwrap(alpha.presentationIntent)
        XCTAssertTrue(intent.components.contains { component in
            if case .tableCell = component.kind { true } else { false }
        }, "alpha is in a table cell")
    }

    // MARK: Helpers

    private func parsed(_ markdown: String) throws -> AttributedString {
        let text = ReadingBlockText.readingText(markdown, colorsEnabled: false, paletteHexByName: [:], usesStrictLineBreaks: true)
        return try ObsidianMarkdownParser(baseURL: nil, textSize: Double(Self.textSize)).attributedString(for: text)
    }

    /// The height of the note's Markdown drawn by the reading view's parser in a hosting view.
    private func drawnHeight(of markdown: String) throws -> CGFloat {
        let prepared = ObsidianInlineMarkup.preparedForReading(markdown, colorsEnabled: false, paletteHexByName: [:])
        let view = StructuredText(prepared, parser: ObsidianMarkdownParser(baseURL: nil, textSize: Double(Self.textSize)))
            .font(.system(size: Self.textSize))
            .textual.tableCellStyle(ObsidianTableCellStyle())
            .frame(width: 500, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        let hostingView = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hostingView
        defer { window.contentView = nil }
        for _ in 0..<3 { hostingView.layoutSubtreeIfNeeded() }
        let height = hostingView.fittingSize.height
        XCTAssertGreaterThan(height, 0)
        return height
    }
}
