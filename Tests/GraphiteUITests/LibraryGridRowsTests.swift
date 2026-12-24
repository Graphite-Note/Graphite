/**
 * File: LibraryGridRowsTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Where the library's grid on the iPad and the iPhone places its columns and rows: as many columns as fit, rows
 *              as high as their highest tile, and rows measured only when they come near the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteUI

final class LibraryGridRowsTests: XCTestCase {
    func testTheColumnsFillTheWidthAndStayWithinTheirWidestAndNarrowest() {
        // 834 points: five columns of at least 140 fit in 794, 20 apart.
        let columns = LibraryGridColumns(gridWidth: 834, minimumTileWidth: 140, besideFold: nil)
        XCTAssertEqual(columns.count, 5)
        XCTAssertEqual(columns.width, (794 - 80) / 5, accuracy: 0.001)
        XCTAssertEqual(columns.leading(ofColumn: 0), 20, accuracy: 0.001)
        XCTAssertEqual(columns.leading(ofColumn: 4) + columns.width, 814, accuracy: 0.001)

        // One column does not grow past 1.3 times its least width, and stands in the middle then.
        let narrow = LibraryGridColumns(gridWidth: 330, minimumTileWidth: 140, besideFold: nil)
        XCTAssertEqual(narrow.count, 1)
        XCTAssertEqual(narrow.width, 182, accuracy: 0.001)
        XCTAssertEqual(narrow.leading(ofColumn: 0), (330 - 182) / 2, accuracy: 0.001)
    }

    /// iPhone Duo half open: the system's bars stand at the right, so the right half is the narrower one.
    func testTheColumnsStandOnTheirOwnSideOfAFold() throws {
        let fold = CGRect(x: 450, y: 0, width: 50, height: 669)
        let foldedColumns = try XCTUnwrap(LibraryGridColumns.besideFold(in: [fold], gridWidth: 867, minimumTileWidth: 140))
        let columns = LibraryGridColumns(gridWidth: 867, minimumTileWidth: 140, besideFold: foldedColumns)
        XCTAssertEqual(columns.count, 4)
        XCTAssertEqual(columns.leading(ofColumn: 0), LibraryGridColumns.paddingPoints)
        XCTAssertLessThanOrEqual(columns.leading(ofColumn: 1) + columns.width, fold.minX + 0.001)
        XCTAssertGreaterThanOrEqual(columns.leading(ofColumn: 2), fold.maxX - 0.001)
        XCTAssertLessThanOrEqual(columns.leading(ofColumn: 3) + columns.width, 867 - LibraryGridColumns.paddingPoints + 0.001)
    }

    func testWithoutAFoldTheColumnsAreTheGridsOwn() {
        XCTAssertNil(LibraryGridColumns.besideFold(in: [], gridWidth: 867, minimumTileWidth: 140))
    }

    func testNoWidthStillHasAColumn() {
        XCTAssertEqual(LibraryGridColumns(gridWidth: 0, minimumTileWidth: 140, besideFold: nil).count, 1)
    }

    func testTheItemsOfARowEndWithTheListing() {
        let columns = LibraryGridColumns(gridWidth: 834, minimumTileWidth: 140, besideFold: nil)
        XCTAssertEqual(columns.rowCount(itemCount: 0), 0)
        XCTAssertEqual(columns.rowCount(itemCount: 12), 3)
        XCTAssertEqual(columns.items(inRow: 1, itemCount: 12), 5..<10)
        XCTAssertEqual(columns.items(inRow: 2, itemCount: 12), 10..<12)
    }

    func testRowsCountAsEstimatedUntilTheyAreMeasured() {
        var rows = LibraryGridRows(rowCount: 100, estimatedHeight: 100)
        XCTAssertEqual(rows.top(ofRow: 0), 20)
        XCTAssertEqual(rows.top(ofRow: 1), 148)
        XCTAssertEqual(rows.contentHeight, 12_812, "A hundred rows of 100, 99 gaps of 28, and 20 above and below.")

        var measuredRows: [Int] = []
        XCTAssertTrue(rows.measure(2..<4) { row in
            measuredRows.append(row)
            return 130
        })
        XCTAssertEqual(measuredRows, [2, 3])
        XCTAssertEqual(rows.top(ofRow: 3), 20 + 2 * 128 + 158)
        XCTAssertEqual(rows.contentHeight, 12_872, "Two rows are 30 taller than estimated.")
        XCTAssertFalse(rows.measure(2..<4) { _ in 0 }, "A row is measured once.")
        XCTAssertTrue(rows.hasUnmeasuredRow(in: 3..<5))
        XCTAssertFalse(rows.hasUnmeasuredRow(in: 2..<4))
    }

    func testTheRowsInAPartOfTheGridAreThoseThatTouchIt() {
        let rows = LibraryGridRows(rowCount: 10, estimatedHeight: 100)
        XCTAssertEqual(rows.rows(from: 0, to: 20), 0..<0, "The padding above the first row.")
        XCTAssertEqual(rows.rows(from: 0, to: 21), 0..<1)
        XCTAssertEqual(rows.rows(from: 119, to: 149), 0..<2)
        XCTAssertEqual(rows.rows(from: 120, to: 148).count, 0, "Between two rows.")
        XCTAssertEqual(rows.rows(from: 120, to: 149), 1..<2)
        XCTAssertEqual(rows.rows(from: -500, to: 100_000), 0..<10)
        XCTAssertEqual(rows.rows(from: 50_000, to: 100_000).count, 0)
        XCTAssertEqual(LibraryGridRows(rowCount: 0, estimatedHeight: 100).rows(from: 0, to: 100).count, 0)
        XCTAssertEqual(LibraryGridRows(rowCount: 0, estimatedHeight: 100).contentHeight, 0)
    }

    func testHeightsMeasuredBeforeAListingChangedAreTakenOver() {
        var rows = LibraryGridRows(rowCount: 3, estimatedHeight: 100)
        rows.restore([120, nil, 140])
        XCTAssertTrue(rows.isMeasured(0))
        XCTAssertFalse(rows.isMeasured(1))
        XCTAssertEqual(rows.height(ofRow: 1), 100)
        XCTAssertEqual(rows.top(ofRow: 2), 20 + 148 + 128)
        rows.restore([10])
        XCTAssertEqual(rows.height(ofRow: 0), 120, "Heights of another number of rows are not the grid's.")
    }
}
