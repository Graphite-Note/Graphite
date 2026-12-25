/**
 * File: BaseColumnLinesTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The lines between a base table's columns, drawn once for a row instead of in every cell.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import SwiftUI
import XCTest
@testable import GraphiteUI

@MainActor
final class BaseColumnLinesTests: XCTestCase {
    func testALineEndsEachColumnButTheFirstAndTheLast() {
        let lines = BaseColumnLines(columnWidths: [240, 170, 100, 90], lineWidth: 0.5)
        XCTAssertEqual(lines.lineStarts, [409.5, 509.5], "The first column's cell draws its own, which stays with it when it is pinned.")
        let drawn = lines.path(in: CGRect(x: 0, y: 0, width: 600, height: 38)).boundingRect
        XCTAssertEqual(drawn, CGRect(x: 409.5, y: 0, width: 100.5, height: 38))
    }

    func testATableOfOneOrTwoColumnsHasNoLineOfItsRows() {
        for columnWidths in [[], [240], [240, 170]] as [[CGFloat]] {
            XCTAssertTrue(BaseColumnLines(columnWidths: columnWidths, lineWidth: 1).path(in: CGRect(x: 0, y: 0, width: 600, height: 38)).isEmpty)
        }
    }
}
