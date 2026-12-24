/**
 * File: PrintedLineGapsTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The gaps between lines found in a picture of a block, where a page may cut it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
import CoreGraphics
@testable import GraphiteCore

final class PrintedLineGapsTests: XCTestCase {
    func testAGapIsABandOfRowsThatRepeatTheRowAbove() {
        // Rows 0–3 a line, 4–9 the same row six times, 10–13 a line, 14–15 a band too short.
        var repeats = Array(repeating: false, count: 18)
        for row in 5...9 { repeats[row] = true }
        repeats[15] = true
        XCTAssertEqual(PrintedLineGaps.cutOffsets(rowRepeatsPrevious: repeats, pixelsPerPoint: 2), [3.5], "The middle of rows 4 to 9, at 2 pixels per point.")
    }

    func testAPictureOfTwoLinesHasItsGapBetweenThem() throws {
        let picture = try pictureOfTwoLines(rows: 0..<40)
        let offsets = PrintedLineGaps.cutOffsets(inBands: [picture], pixelsPerPoint: 1)
        XCTAssertTrue(offsets.contains { offset in offset > 14 && offset < 26 }, "A cut between the lines: \(offsets)")
        XCTAssertFalse(offsets.contains { offset in (4...14).contains(offset) || (26...36).contains(offset) }, "No cut inside a line: \(offsets)")
    }

    /// A block too tall for one picture is drawn in several, and its gaps are where one picture has them.
    func testABlockInSeveralPicturesHasTheGapsOfOnePicture() throws {
        let whole = PrintedLineGaps.cutOffsets(inBands: [try pictureOfTwoLines(rows: 0..<40)], pixelsPerPoint: 1)
        for lastRowOfFirst in [8, 20, 30] {
            let bands = [try pictureOfTwoLines(rows: 0..<(lastRowOfFirst + 1)), try pictureOfTwoLines(rows: lastRowOfFirst..<40)]
            XCTAssertEqual(PrintedLineGaps.cutOffsets(inBands: bands, pixelsPerPoint: 1), whole, "Divided after row \(lastRowOfFirst).")
        }
    }

    /// The given rows, from the top, of a picture 40 rows tall with two "lines" of text, drawn as rows of glyph-like marks that
    /// change from row to row.
    private func pictureOfTwoLines(rows: Range<Int>) throws -> CGImage {
        let width = 40
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: rows.count, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: rows.count))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for row in rows where (4..<14).contains(row) || (26..<36).contains(row) {
            context.fill(CGRect(x: row % 7, y: rows.upperBound - row - 1, width: 3 + row % 5, height: 1))
        }
        return try XCTUnwrap(context.makeImage())
    }
}
