/**
 * File: TableLayoutCacheTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A rendered table remembers what its cells measured (Textual patch 48) and still follows every change of
 *              its cells and of the width it is offered.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import AppKit
import SwiftUI
import GraphiteTestSupport
@testable import Textual

@MainActor
final class TableLayoutCacheTests: XCTestCase {
    private static let offered = CGSize(width: 1_000, height: 1_000)

    func testATableFollowsACellThatGrowsARowThatIsAddedAndItsSpacing() {
        let controller = NSHostingController(rootView: GrowingTable(cell: GrowingCell()))
        XCTAssertEqual(controller.sizeThatFits(in: Self.offered), CGSize(width: 100, height: 20))
        controller.rootView = GrowingTable(cell: GrowingCell(size: CGSize(width: 180, height: 50)))
        XCTAssertEqual(controller.sizeThatFits(in: Self.offered), CGSize(width: 240, height: 50), "the table kept the size its cell had before")
        controller.rootView.rowCount = 2
        XCTAssertEqual(controller.sizeThatFits(in: Self.offered), CGSize(width: 240, height: 100), "the table has no room for its new row")
        controller.rootView.spacing = 10
        XCTAssertEqual(controller.sizeThatFits(in: Self.offered), CGSize(width: 250, height: 110), "the table kept its old spacing")
    }

    /// Only the cell is evaluated again, as when a picture in it has loaded; nothing given to the table changes.
    func testATableFollowsACellThatGrowsByItself() async throws {
        let cell = GrowingCell()
        let controller = NSHostingController(rootView: GrowingTable(cell: cell))
        XCTAssertEqual(controller.sizeThatFits(in: Self.offered), CGSize(width: 100, height: 20))
        cell.size = CGSize(width: 180, height: 50)
        try await waitUntil("the table has the size of its grown cell") {
            controller.sizeThatFits(in: Self.offered) == CGSize(width: 240, height: 50)
        }
    }

    func testATableOfferedOtherWidthsAndTheFirstAgainHasTheFirstSizeAgain() {
        let table = StructuredText(markdown: "| First | Second |\n| - | - |\n| A sentence that wraps where it is narrow | Another one that wraps |\n")
        let controller = NSHostingController(rootView: table)
        let widths: [CGFloat] = [700, 150, 320, 260, 210, 180, 700]
        let sizes = widths.map { width in controller.sizeThatFits(in: CGSize(width: width, height: 5_000)) }
        XCTAssertEqual(sizes.first, sizes.last)
        XCTAssertGreaterThan(sizes[1].height, sizes[0].height, "the text does not wrap at 150 points")
        // More widths than the table remembers: each is measured as in a table shown for the first time.
        for (width, size) in zip(widths, sizes) {
            let fresh = NSHostingController(rootView: table).sizeThatFits(in: CGSize(width: width, height: 5_000))
            XCTAssertEqual(size, fresh, "at \(width) points")
        }
    }
}

@MainActor @Observable
private final class GrowingCell {
    var size: CGSize

    init(size: CGSize = CGSize(width: 40, height: 20)) { self.size = size }
}

private struct GrowingCellView: View {
    let cell: GrowingCell
    var body: some View { Color.red.frame(width: cell.size.width, height: cell.size.height) }
}

/// Two columns; the first cell of every row has the size the test sets.
private struct GrowingTable: View {
    var cell: GrowingCell
    var rowCount = 1
    var spacing: CGFloat = 0

    var body: some View {
        StructuredText.TableColumnsLayout(horizontalSpacing: spacing, verticalSpacing: spacing) {
            ForEach(0..<rowCount, id: \.self) { row in
                GrowingCellView(cell: cell)
                    .layoutValue(key: StructuredText.TableColumnsLayoutRoleKey.self, value: .cell(row: row, column: 0))
                Color.blue.frame(width: 60, height: 20)
                    .layoutValue(key: StructuredText.TableColumnsLayoutRoleKey.self, value: .cell(row: row, column: 1))
            }
        }
    }
}
