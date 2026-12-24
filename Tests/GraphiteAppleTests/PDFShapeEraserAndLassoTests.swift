/**
 * File: PDFShapeEraserAndLassoTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: What the object eraser takes of a page's shapes, and a shape as the lasso copies, moves, recolours and
 *              pastes it, apart from its page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import PDFKit
import PencilKit
import CoreGraphics
import GraphiteCore
@testable import GraphiteApple

final class PDFShapeEraserAndLassoTests: XCTestCase {
    private let red = PDFTextColor(red: 1, green: 0, blue: 0)
    private let green = PDFTextColor(red: 0, green: 1, blue: 0)
    private let pageBox = CGRect(x: 0, y: 0, width: 400, height: 600)
    private static let triangle = [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100), CGPoint(x: 200, y: 300)]

    // MARK: The eraser

    func testABoxOrOvalIsTouchedOnItsOutlineAloneFilledOrNot() throws {
        for kind in [PDFShapeKind.rectangle, .oval] {
            let hollow = PDFShape(kind: kind, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 300, y: 200), borderColor: red, lineWidth: 4)
            var filled = hollow
            filled.fillColor = green
            XCTAssertTrue(hollow.isTouched(at: CGPoint(x: 200, y: 203), reach: 2), "\(kind): on the line")
            XCTAssertFalse(hollow.isTouched(at: CGPoint(x: 200, y: 150), reach: 2), "\(kind): writing inside is erased without it")
            XCTAssertTrue(filled.isTouched(at: CGPoint(x: 200, y: 203), reach: 2), "\(kind): on a filled one's line")
            XCTAssertFalse(filled.isTouched(at: CGPoint(x: 200, y: 150), reach: 2), "\(kind): writing on a filled one is erased without it")
            XCTAssertTrue(filled.isTouchedOrFilled(at: CGPoint(x: 200, y: 150), reach: 2), "\(kind): a tap of the lasso on a filled inside")
            XCTAssertFalse(hollow.isTouchedOrFilled(at: CGPoint(x: 200, y: 150), reach: 2), "\(kind): a tap of the lasso on an empty inside")
            filled.lineWidth = 0
            XCTAssertTrue(filled.isTouched(at: CGPoint(x: 200, y: 201), reach: 2), "\(kind): the edge of a fill without a border")
            XCTAssertFalse(filled.isTouched(at: CGPoint(x: 200, y: 210), reach: 2), "\(kind): outside")
        }
        let oval = PDFShape(kind: .oval, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 300, y: 200), borderColor: red, fillColor: green, lineWidth: 2)
        XCTAssertFalse(oval.isTouched(at: CGPoint(x: 105, y: 105), reach: 2), "The corner of an oval's box is beside it.")
    }

    func testAnOpenLineIsNotClosedAndAShapeThatShowsNothingIsNeverTouched() throws {
        let polygon = try XCTUnwrap(PDFShape(kind: .polygon, vertices: Self.triangle, borderColor: red, lineWidth: 2))
        let polyline = try XCTUnwrap(PDFShape(kind: .polyline, vertices: Self.triangle, borderColor: red, lineWidth: 2))
        // Halfway from the last point back to the first.
        let onTheClosingSide = CGPoint(x: 150, y: 200)
        XCTAssertTrue(polygon.isTouched(at: onTheClosingSide, reach: 3))
        XCTAssertFalse(polyline.isTouched(at: onTheClosingSide, reach: 3))
        XCTAssertFalse(polygon.isTouched(at: CGPoint(x: 200, y: 160), reach: 3), "Inside a hollow polygon")
        var filled = polygon
        filled.fillColor = green
        XCTAssertFalse(filled.isTouched(at: CGPoint(x: 200, y: 160), reach: 3), "Inside a filled polygon")
        XCTAssertTrue(filled.isTouched(at: onTheClosingSide, reach: 3))

        let line = PDFShape(kind: .arrow, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 100, y: 100), borderColor: red, lineWidth: 2)
        XCTAssertTrue(line.isTouched(at: CGPoint(x: 52, y: 50), reach: 3))
        XCTAssertFalse(line.isTouched(at: CGPoint(x: 80, y: 20), reach: 3))
        let unseen = PDFShape(kind: .rectangle, start: .zero, end: CGPoint(x: 50, y: 50), borderColor: red, lineWidth: 0)
        XCTAssertFalse(unseen.isTouched(at: CGPoint(x: 0, y: 25), reach: 3))
    }

    @MainActor func testAPassTakesEachShapeItTouchesOnceAndLeavesTapeAndHiddenShapes() throws {
        let document = try blankDocument()
        let box = PDFShape(name: "box", kind: .rectangle, start: CGPoint(x: 50, y: 50), end: CGPoint(x: 150, y: 150), borderColor: red, lineWidth: 2)
        var tape = PDFShape(name: "tape", kind: .rectangle, start: CGPoint(x: 40, y: 90), end: CGPoint(x: 160, y: 110),
                            borderColor: red, fillColor: green, lineWidth: 0)
        tape.isTape = true
        let hidden = PDFShape(name: "hidden", kind: .line, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 200, y: 100), borderColor: red, lineWidth: 2)
        for shape in [box, tape, hidden] { try PDFPageManager.apply(.addShape(page: 0, shape: shape), to: document) }
        let page = try XCTUnwrap(document.page(at: 0))

        var pass = PDFShapeEraserPass(page: page) { annotation in PDFShape(annotation: annotation)?.name != "hidden" }
        XCTAssertFalse(pass.hasNothingToTake)
        XCTAssertTrue(pass.touch(at: CGPoint(x: 100, y: 100), reach: 3).isEmpty, "Only tape and the hidden line are there.")
        XCTAssertEqual(pass.touch(at: CGPoint(x: 50, y: 100), reach: 3).compactMap(PDFShape.init(annotation:)).map(\.name), ["box"])
        XCTAssertTrue(pass.touch(at: CGPoint(x: 150, y: 100), reach: 3).isEmpty, "Taken already")
        XCTAssertEqual(pass.touched.count, 1)

        XCTAssertTrue(PDFShapeEraserPass(page: page) { _ in false }.hasNothingToTake)
    }

    // MARK: The lasso

    func testACopiedShapeCountsDownFromThePagesTopAndComesBackAsItWas() throws {
        let coordinates = try PageCoordinates(cropBox: pageBox, overlaySize: pageBox.size)
        let rectangle = PDFShape(name: "box", kind: .rectangle, start: CGPoint(x: 100, y: 400), end: CGPoint(x: 200, y: 500),
                                 borderColor: red, fillColor: green, lineWidth: 4, contents: "label", dashLengths: [6, 2])
        let polyline = try XCTUnwrap(PDFShape(kind: .polyline, vertices: Self.triangle, name: "open", borderColor: red, lineWidth: 2))
        for shape in [rectangle, polyline] {
            let copied = PDFCopiedShape(shape, opacity: .opaque, coordinates: coordinates)
            let decoded = try JSONDecoder().decode(PDFCopiedShape.self, from: JSONEncoder().encode(copied))
            XCTAssertEqual(decoded, copied)
            XCTAssertEqual(decoded.shape(named: shape.name, coordinates: coordinates), shape)
        }
        let copied = PDFCopiedShape(rectangle, opacity: .opaque, coordinates: coordinates)
        XCTAssertEqual(copied.points, [CGPoint(x: 100, y: 200), CGPoint(x: 200, y: 100)])
        XCTAssertEqual(copied.drawingBounds, CGRect(x: 98, y: 98, width: 104, height: 104))
    }

    func testAFrameThatMovesAndDoublesAShapeDoublesItsLine() throws {
        let coordinates = try PageCoordinates(cropBox: pageBox, overlaySize: pageBox.size)
        let polygon = try XCTUnwrap(PDFShape(kind: .polygon, vertices: Self.triangle, name: "corners", borderColor: red, lineWidth: 2))
        // In the drawing's coordinates, which count downward: twice as large about its corner, then 10 right and 20 down.
        let transform = CGAffineTransform(a: 2, b: 0, c: 0, d: 2, tx: 10, ty: 20)
        let placed = polygon.placed(by: transform, coordinates: coordinates)
        XCTAssertEqual(placed.lineWidth, 4, accuracy: 0.001)
        XCTAssertEqual(placed.vertices, [CGPoint(x: 210, y: -420), CGPoint(x: 610, y: -420), CGPoint(x: 410, y: -20)])
        let pasted = PDFCopiedShape(polygon, opacity: .opaque, coordinates: coordinates).transformed(by: transform)
        XCTAssertEqual(pasted.shape(named: "corners", coordinates: coordinates)?.vertices, placed.vertices)
        XCTAssertEqual(pasted.lineWidth, 4, accuracy: 0.001)
    }

    func testAColorGoesOnTheLineOrOnTheInsideOfAShapeWithoutOne() {
        let outlined = PDFShape(kind: .rectangle, start: .zero, end: CGPoint(x: 10, y: 10), borderColor: red, fillColor: red, lineWidth: 2)
        XCTAssertEqual(outlined.colored(green).borderColor, green)
        XCTAssertEqual(outlined.colored(green).fillColor, red)
        var borderless = outlined
        borderless.lineWidth = 0
        XCTAssertEqual(borderless.colored(green).fillColor, green)
        var tape = outlined
        tape.isTape = true
        XCTAssertEqual(tape.colored(green).fillColor, green)
    }

    func testAsInkAShapeIsItsOutlineInItsColor() throws {
        let coordinates = try PageCoordinates(cropBox: pageBox, overlaySize: pageBox.size)
        let rectangle = PDFShape(kind: .rectangle, start: CGPoint(x: 100, y: 400), end: CGPoint(x: 200, y: 500), borderColor: red,
                                 fillColor: green, lineWidth: 4)
        let stroke = try XCTUnwrap(PDFCopiedShape(rectangle, opacity: .opaque, coordinates: coordinates)
            .inkStroke(creationDate: Date(timeIntervalSinceReferenceDate: 0)))
        XCTAssertEqual(stroke.renderBounds.midX, 150, accuracy: 3)
        XCTAssertEqual(stroke.renderBounds.midY, 150, accuracy: 3)
        XCTAssertEqual(stroke.renderBounds.width, 104, accuracy: 6)
        XCTAssertFalse(stroke.path.contains { point in abs(point.location.x - 150) < 10 && abs(point.location.y - 150) < 10 }, "No fill")
        let color = try XCTUnwrap(stroke.ink.color.cgColor.components)
        XCTAssertEqual(Array(color.prefix(3)), [1, 0, 0])
    }

    private func blankDocument() throws -> PDFDocument {
        let data = NSMutableData()
        var mediaBox = pageBox
        let consumer = try XCTUnwrap(CGDataConsumer(data: data))
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        return try XCTUnwrap(PDFDocument(data: data as Data))
    }
}
