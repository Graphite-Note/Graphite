/**
 * File: PDFShapeOpacityTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The opacity of another application's shape on a PDF page, read from the shape's dictionary or from the
 *              appearance the file draws it with, and kept when the shape is written again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import PDFKit
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteApple

final class PDFShapeOpacityTests: XCTestCase {
    private func shapeAnnotation(in document: PDFDocument) throws -> PDFAnnotation {
        try XCTUnwrap(document.page(at: 0)?.annotations.first { annotation in PDFShape.isShape(annotation) })
    }

    private func opacity(entries: String, appearance: String?) throws -> PDFShapeOpacity {
        let document = try XCTUnwrap(PDFDocument(data: TranslucentShapePDF.data(entries: entries, appearance: appearance)))
        return PDFShapeOpacity(of: try shapeAnnotation(in: document))
    }

    func testTheOpacityIsReadFromTheShapesDictionaryWhereNoAppearanceTellsIt() throws {
        XCTAssertEqual(try opacity(entries: "/C [1 0 0] /IC [0 0 1] /CA 0.4 /NM (box)", appearance: nil), PDFShapeOpacity(line: 0.4, inside: 0.4))
        XCTAssertEqual(try opacity(entries: "/C [1 0 0] /IC [0 0 1] /CA 0.4 /ca 0.2", appearance: "/Picture Do"), PDFShapeOpacity(line: 0.4, inside: 0.2),
                       "Also for a shape without a name.")
        XCTAssertEqual(try opacity(entries: "/C [1 0 0]", appearance: nil), .opaque)
        XCTAssertEqual(try opacity(entries: "/C [1 0 0] /CA 7", appearance: nil), .opaque, "A value out of range is brought into it.")
        XCTAssertEqual(try opacity(entries: "/C [1 0 0] /IC [0 0 1] /CA 0", appearance: nil), .opaque, "PDFKit shows it all the same; moved, it would vanish.")
    }

    func testTheOpacityIsReadFromTheAppearanceAsReadersShowIt() throws {
        let colors = "/C [1 0 0] /IC [0 0 1]"
        XCTAssertEqual(try opacity(entries: colors, appearance: "q /Half gs 0 0 120 80 re f Q 0 0 120 80 re S"), PDFShapeOpacity(line: 1, inside: 0.5))
        XCTAssertEqual(try opacity(entries: colors, appearance: "q /Half gs 0 0 120 80 re B Q"), PDFShapeOpacity(line: 0.5, inside: 0.5))
        XCTAssertEqual(try opacity(entries: colors, appearance: "/Half gs 0 0 120 80 re S"), PDFShapeOpacity(line: 0.5, inside: 0.5))
        XCTAssertEqual(try opacity(entries: colors, appearance: "/Missing gs q q Q Q Q 0 0 120 80 re S"), .opaque,
                       "A state the file does not have and one restored too often change nothing.")
        XCTAssertEqual(try opacity(entries: colors + " /CA 0.4", appearance: "0 0 120 80 re B"), .opaque, "The page shows the appearance, and it is opaque.")
        XCTAssertEqual(try opacity(entries: "/C [1 0 0]", appearance: "q /Half gs 0 0 120 80 re f Q 0 0 120 80 re S"), .opaque,
                       "What is filled of a shape without an inside is not the opacity of one given to it later.")
    }

    /// PDFKit gives a missing or empty `/C` or `/IC` as a wholly transparent colour. Taken for an opacity, it hid `/CA`, and
    /// a colour chosen for the line later was written wholly transparent, which PDFKit draws black.
    func testAShapeWithoutAColourKeepsItsOpacityAndTakesTheColourChosenLater() throws {
        for entries in ["/IC [0 0 1] /CA 0.4 /NM (box)", "/C [] /IC [0 0 1] /CA 0.4 /NM (box)"] {
            var document = try XCTUnwrap(PDFDocument(data: TranslucentShapePDF.data(entries: entries, appearance: nil)))
            let edge = CGPoint(x: TranslucentShapePDF.shapeRectangle.minX + 0.5, y: TranslucentShapePDF.middle.y)
            func change(_ makeNext: (PDFShape) -> PDFShape) throws {
                let annotation = try shapeAnnotation(in: document)
                var shape = try XCTUnwrap(PDFShape(annotation: annotation))
                shape.opacity = PDFShapeOpacity(of: annotation)
                try PDFPageManager.apply(.replaceShape(PDFAnnotationReference(annotation: annotation, pageIndex: 0), with: makeNext(shape)), to: document)
                document = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(document.dataRepresentation())))
            }
            func assertShown(_ expected: [Double], at place: CGPoint, _ message: String) throws {
                let shown = try XCTUnwrap(TranslucentShapePDF.shownColor(at: place, on: XCTUnwrap(document.page(at: 0))))
                for (shownComponent, expectedComponent) in zip(shown, expected) {
                    XCTAssertEqual(shownComponent, expectedComponent, accuracy: 0.02, "\(message) \(entries)")
                }
            }

            try change { shape in shape.moved(by: CGVector(dx: 1, dy: 0)) }
            try change { shape in shape.moved(by: CGVector(dx: -1, dy: 0)) }
            try assertShown([0.6, 0.6, 1], at: TranslucentShapePDF.middle, "The inside.")
            try assertShown([0.6, 0.6, 1], at: edge, "It had no line and gets none.")

            try change { shape in
                var restyled = shape
                restyled.borderColor = PDFTextColor(red: 1, green: 0, blue: 0)
                restyled.fillColor = nil
                restyled.lineWidth = 6
                return restyled
            }
            try assertShown([1, 0.6, 0.6], at: CGPoint(x: edge.x + 2, y: edge.y), "The line chosen for it.")
        }
    }

    /// Moved twice with the file saved and read again between, as PDFKit writes no `/CA` for the shape it draws anew.
    func testAShapeMovedTwiceStaysAsTranslucentAsItWasDrawn() throws {
        let entries = "/C [1 0 0] /IC [1 0 0] /CA 0.4 /BS << /W 2 >> /NM (box)"
        var document = try XCTUnwrap(PDFDocument(data: TranslucentShapePDF.data(entries: entries, appearance: nil)))
        for moveCount in 1...2 {
            let annotation = try shapeAnnotation(in: document)
            var shape = try XCTUnwrap(PDFShape(annotation: annotation))
            shape.opacity = PDFShapeOpacity(of: annotation)
            XCTAssertEqual(shape.opacity.line, 0.4, accuracy: 0.001)
            XCTAssertEqual(shape.opacity.inside, 0.4, accuracy: 0.001)
            try PDFPageManager.apply(.replaceShape(PDFAnnotationReference(annotation: annotation, pageIndex: 0),
                                                   with: shape.moved(by: CGVector(dx: 20, dy: 0))), to: document)
            let replaced = try shapeAnnotation(in: document)
            XCTAssertEqual(PDFShapeOpacity(of: replaced).line, 0.4, accuracy: 0.001, "Before the file is saved.")
            document = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(document.dataRepresentation())))
            let page = try XCTUnwrap(document.page(at: 0))
            let place = CGPoint(x: TranslucentShapePDF.middle.x + CGFloat(20 * moveCount), y: TranslucentShapePDF.middle.y)
            let shown = try XCTUnwrap(TranslucentShapePDF.shownColor(at: place, on: page))
            XCTAssertEqual(shown[0], 1, accuracy: 0.01)
            XCTAssertEqual(shown[1], 0.6, accuracy: 0.02, "White shows through after move \(moveCount).")
        }
    }

    func testALineAndItsHeadKeepTheirOpacity() throws {
        let entries = "/L [50 50 150 110] /C [0 0 1] /IC [0 0 1] /LE [/None /ClosedArrow] /CA 0.5 /BS << /W 6 >>"
        let document = try XCTUnwrap(PDFDocument(data: TranslucentShapePDF.data(subtype: "Line", entries: entries, appearance: nil)))
        let annotation = try shapeAnnotation(in: document)
        var shape = try XCTUnwrap(PDFShape(annotation: annotation))
        shape.opacity = PDFShapeOpacity(of: annotation)
        XCTAssertEqual(shape.opacity, PDFShapeOpacity(line: 0.5, inside: 0.5))
        let written = shape.makeAnnotation(authorName: nil)
        XCTAssertEqual(Double(written.color.cgColor.alpha), 0.5, accuracy: 0.001)
        XCTAssertEqual(Double(try XCTUnwrap(written.interiorColor).cgColor.alpha), 0.5, accuracy: 0.001)
    }
}
