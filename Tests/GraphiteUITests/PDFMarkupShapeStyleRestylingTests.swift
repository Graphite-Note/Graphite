/**
 * File: PDFMarkupShapeStyleRestylingTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: Giving a selected shape another colour, fill or width: another application's line width stays until another
 *              width is chosen, and a filled box without a border gets none by another fill.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import CoreGraphics
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import XCTest

final class PDFMarkupShapeStyleRestylingTests: XCTestCase {
    private let red = PDFTextColor(red: 1, green: 0, blue: 0)
    private let blue = PDFTextColor(red: 0, green: 0, blue: 1)

    private func rectangle(lineWidth: Double, fillColor: PDFTextColor? = nil) -> PDFShape {
        PDFShape(kind: .rectangle, start: .zero, end: CGPoint(x: 100, y: 50), borderColor: .black, fillColor: fillColor, lineWidth: lineWidth)
    }

    /// The style a control of the row or of the iPad's menu hands over: the shape's own with one part changed.
    private func restyled(_ shape: PDFShape, _ change: (inout PDFMarkupShapeStyle) -> Void) -> PDFShape {
        var style = PDFMarkupShapeStyle(shape: shape)
        change(&style)
        return style.restyling(shape)
    }

    func testAnotherColorKeepsALineWidthTheRowDoesNotOffer() {
        for lineWidth in [0.5, 2, 12] {
            let recolored = restyled(rectangle(lineWidth: lineWidth)) { style in style.borderColor = red }
            XCTAssertEqual(recolored.borderColor, red)
            XCTAssertEqual(recolored.lineWidth, lineWidth)
        }
    }

    func testAnotherWidthIsGiven() {
        XCTAssertEqual(restyled(rectangle(lineWidth: 12)) { style in style.width = .fine }.lineWidth, PDFMarkupInkWidth.fine.points)
        XCTAssertEqual(restyled(rectangle(lineWidth: 2.5)) { style in style.width = .bold }.lineWidth, PDFMarkupInkWidth.bold.points)
    }

    func testABoxWithoutABorderKeepsNoneWithAnotherFill() {
        let borderless = rectangle(lineWidth: 0, fillColor: blue)
        let refilled = restyled(borderless) { style in style.fillColor = red }
        XCTAssertEqual(refilled.fillColor, red)
        XCTAssertEqual(refilled.lineWidth, 0)
        XCTAssertGreaterThan(restyled(borderless) { style in style.borderColor = red }.lineWidth, 0, "A border colour chosen gives it a border.")
        XCTAssertGreaterThan(restyled(borderless) { style in style.fillColor = nil }.lineWidth, 0, "Without fill and border nothing of it would show.")
    }
}
