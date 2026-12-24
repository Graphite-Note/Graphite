/**
 * File: PDFShapePolygonTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Polygons and polylines in a PDF, standard `/Polygon` and `/PolyLine` annotations with an appearance, and
 *              the shape of a page a pen stroke held into its shape becomes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import PDFKit
import CoreGraphics
import GraphiteCore
@testable import GraphiteApple

final class PDFShapePolygonTests: XCTestCase {
    private let red = PDFTextColor(red: 1, green: 0, blue: 0)
    private let green = PDFTextColor(red: 0, green: 1, blue: 0)
    /// Fractions of their box that a binary number holds exactly, so vertices read back compare as equal.
    private static let corners = [CGPoint(x: 100, y: 100), CGPoint(x: 356, y: 164), CGPoint(x: 164, y: 356)]
    /// Keeps a document alive while its annotation is read.
    private var documents: [PDFDocument] = []

    // MARK: In the file

    func testAPolygonAndAPolylineAreStandardAnnotationsWithAnAppearanceAndComeBack() throws {
        let document = try blankDocument()
        let polygon = try XCTUnwrap(PDFShape(kind: .polygon, vertices: Self.corners, name: "corners", borderColor: red, fillColor: green, lineWidth: 6))
        let polyline = try XCTUnwrap(PDFShape(kind: .polyline, vertices: Self.corners, name: "open", borderColor: red, fillColor: green, lineWidth: 2,
                                              dashLengths: [8, 4]))
        try PDFPageManager.apply(.addShape(page: 0, shape: polygon), to: document)
        try PDFPageManager.apply(.addShape(page: 0, shape: polyline), to: document)

        try PDFAnnotationDictionaryReading.withAnnotationDictionaries(in: try XCTUnwrap(document.dataRepresentation())) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in PDFAnnotationDictionaryReading.name("Subtype", in: dictionary) }, ["Polygon", "PolyLine"])
            for dictionary in dictionaries {
                XCTAssertTrue(PDFAnnotationDictionaryReading.hasKey("AP", in: dictionary), "Readers that draw only appearances show it.")
                XCTAssertEqual(PDFAnnotationDictionaryReading.numbers("Vertices", in: dictionary), [100, 100, 356, 164, 164, 356])
                XCTAssertEqual(PDFAnnotationDictionaryReading.numbers("C", in: dictionary), [1, 0, 0])
            }
            XCTAssertEqual(PDFAnnotationDictionaryReading.numbers("IC", in: try XCTUnwrap(dictionaries.first)), [0, 1, 0])
            XCTAssertFalse(PDFAnnotationDictionaryReading.hasKey("IC", in: try XCTUnwrap(dictionaries.last)), "An open line has no inside.")
        }

        let annotations = try XCTUnwrap(try reread(document).page(at: 0)).annotations
        let readBack = annotations.compactMap(PDFShape.init(annotation:))
        XCTAssertEqual(readBack.map(\.kind), [.polygon, .polyline])
        XCTAssertEqual(readBack.map(\.name), ["corners", "open"])
        XCTAssertEqual(readBack.map(\.vertices), [Self.corners, Self.corners])
        XCTAssertEqual(readBack.map(\.fillColor), [green, nil])
        XCTAssertEqual(readBack.map(\.dashLengths), [[], [8, 4]])
        XCTAssertEqual(readBack.first?.lineWidth ?? 0, 6, accuracy: 0.01)
        XCTAssertTrue(annotations.allSatisfy(PDFShape.isShape))
    }

    /// The appearance is drawn where the vertices are, also on a page that is turned and whose box does not begin at zero.
    func testAPolygonShowsItsFillAndBorderFromTheSavedFileOnATurnedPage() throws {
        for rotation in [0, 90, 180, 270] {
            let document = try blankDocument()
            try XCTUnwrap(document.page(at: 0)).rotation = rotation
            let polygon = try XCTUnwrap(PDFShape(kind: .polygon, vertices: Self.corners, borderColor: red, fillColor: green, lineWidth: 8))
            try PDFPageManager.apply(.addShape(page: 0, shape: polygon), to: document)
            let page = try XCTUnwrap(try reread(document).page(at: 0))
            let inside = CGPoint(x: (100 + 356 + 164) / 3, y: (100 + 164 + 356) / 3)
            XCTAssertEqual(try color(of: page, at: inside), [0, 255, 0], "\(rotation): the fill")
            XCTAssertEqual(try color(of: page, at: CGPoint(x: 228, y: 132)), [255, 0, 0], "\(rotation): the border between two corners")
            XCTAssertEqual(try color(of: page, at: CGPoint(x: 330, y: 320)), [255, 255, 255], "\(rotation): outside the triangle, inside its box")
        }
    }

    // MARK: Changes

    func testResizingAndMovingScaleAndMoveTheVertices() throws {
        let triangle = try XCTUnwrap(PDFShape(kind: .polygon, vertices: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 50, y: 100)],
                                              borderColor: red, lineWidth: 2))
        XCTAssertEqual(triangle.moving(.end, to: CGPoint(x: 200, y: 50)).vertices,
                       [CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 100, y: 50)])
        XCTAssertEqual(triangle.moved(by: CGVector(dx: 5, dy: 7)).vertices, [CGPoint(x: 5, y: 7), CGPoint(x: 105, y: 7), CGPoint(x: 55, y: 107)])
        XCTAssertTrue(triangle.contains(CGPoint(x: 50, y: 30), tolerance: 1), "Inside")
        XCTAssertFalse(triangle.contains(CGPoint(x: 5, y: 80), tolerance: 1), "In the box, beside the triangle")
    }

    func testAChangedPolygonKeepsItsCornersAndItsPlaceAmongThePagesShapes() throws {
        let document = try blankDocument()
        let polygon = try XCTUnwrap(PDFShape(kind: .polygon, vertices: Self.corners, name: "corners", borderColor: red, lineWidth: 2))
        try PDFPageManager.apply(.addShape(page: 0, shape: polygon), to: document)
        try PDFPageManager.apply(.addShape(page: 0, shape: PDFShape(name: "box", kind: .rectangle, start: .zero, end: CGPoint(x: 50, y: 50),
                                                                    borderColor: red, lineWidth: 1)), to: document)
        var restyled = polygon
        restyled.fillColor = green
        restyled.lineWidth = 5
        let reference = PDFAnnotationReference(pageIndex: 0, name: "corners", annotationType: "Polygon", bounds: polygon.bounds)
        try PDFPageManager.apply(.replaceShape(reference, with: restyled), to: document)
        let shapes = try XCTUnwrap(try reread(document).page(at: 0)).annotations.compactMap(PDFShape.init(annotation:))
        XCTAssertEqual(shapes.map(\.name), ["corners", "box"])
        XCTAssertEqual(shapes.first?.vertices, Self.corners)
        XCTAssertEqual(shapes.first?.fillColor, green)
        XCTAssertEqual(shapes.first?.lineWidth ?? 0, 5, accuracy: 0.01)
    }

    func testAPolygonCopiedWithItsPageKeepsItsVertices() throws {
        let document = try blankDocument()
        let polygon = try XCTUnwrap(PDFShape(kind: .polygon, vertices: Self.corners, borderColor: red, lineWidth: 2))
        try PDFPageManager.apply(.addShape(page: 0, shape: polygon), to: document)
        let copied = try XCTUnwrap(try XCTUnwrap(document.page(at: 0)).copy() as? PDFPage)
        let other = PDFDocument()
        other.insert(copied, at: 0)
        let page = try XCTUnwrap(try reread(other).page(at: 0))
        XCTAssertEqual(page.annotations.compactMap(PDFShape.init(annotation:)).map(\.vertices), [Self.corners])
    }

    func testTooFewOrTooManyVerticesMakeNoShape() {
        XCTAssertNil(PDFShape(kind: .polygon, vertices: Array(Self.corners.prefix(2)), borderColor: red, lineWidth: 1))
        XCTAssertNotNil(PDFShape(kind: .polyline, vertices: Array(Self.corners.prefix(2)), borderColor: red, lineWidth: 1))
        XCTAssertNil(PDFShape(kind: .polygon, vertices: Array(repeating: .zero, count: PDFShape.maximumVertexCount + 1), borderColor: red, lineWidth: 1))
        XCTAssertNil(PDFShape(kind: .polyline, vertices: [.zero, CGPoint(x: Double.nan, y: 0)], borderColor: red, lineWidth: 1))
        XCTAssertNil(PDFShape(kind: .rectangle, vertices: Self.corners, borderColor: red, lineWidth: 1))
    }

    /// What Graphite cannot write again, as a cloud or a line with arrowheads, stays PDFKit's to show.
    func testAPolygonDrawnOtherwiseByAnotherApplicationIsNotTakenAsAShape() throws {
        let plain = try annotation(of: "/Polygon", with: "")
        XCTAssertEqual(PDFShape(annotation: plain)?.vertices, [CGPoint(x: 10, y: 10), CGPoint(x: 100, y: 10), CGPoint(x: 55, y: 90)])
        XCTAssertTrue(PDFShape.isShape(plain))
        for (subtype, entry) in [("/Polygon", "/BE << /S /C /I 2 >>"), ("/Polygon", "/IT /PolygonCloud"), ("/PolyLine", "/LE [/OpenArrow /None]")] {
            let drawnOtherwise = try annotation(of: subtype, with: entry)
            XCTAssertNil(PDFShape(annotation: drawnOtherwise), entry)
            XCTAssertFalse(PDFShape.isShape(drawnOtherwise), entry)
        }
    }

    // MARK: A held stroke's shape

    func testAHeldStrokesShapeIsThePagesShapeInThePensColorAndWidth() throws {
        // The drawing is twice the page in each direction, and counts downward from the page's top.
        let coordinates = try PageCoordinates(cropBox: CGRect(x: 10, y: 20, width: 300, height: 400), overlaySize: CGSize(width: 600, height: 800))
        let color = VectorInkColor(clampingRed: 1, green: 0, blue: 0, alpha: 0.5)
        func pageShape(_ recognized: RecognizedShape) -> PDFShape? { PDFShape(held: recognized, coordinates: coordinates, color: color, width: 6) }
        let square = [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100), CGPoint(x: 300, y: 200), CGPoint(x: 100, y: 200)]

        let rectangle = try XCTUnwrap(pageShape(.polygon(corners: square)))
        XCTAssertEqual(rectangle.kind, .rectangle)
        XCTAssertEqual(rectangle.boxRectangle, CGRect(x: 60, y: 320, width: 100, height: 50))
        XCTAssertEqual(rectangle.borderColor, red)
        XCTAssertEqual(rectangle.lineWidth, 3, accuracy: 0.001)
        XCTAssertEqual(rectangle.opacity, PDFShapeOpacity(line: 0.5, inside: 0.5))
        XCTAssertNil(rectangle.fillColor)

        let turned = try XCTUnwrap(pageShape(.polygon(corners: [CGPoint(x: 100, y: 140), CGPoint(x: 140, y: 100),
                                                                CGPoint(x: 240, y: 200), CGPoint(x: 200, y: 240)])))
        XCTAssertEqual(turned.kind, .polygon)
        XCTAssertEqual(turned.vertices.first?.x ?? 0, 60, accuracy: 0.001)
        XCTAssertEqual(turned.vertices.first?.y ?? 0, 350, accuracy: 0.001)
        XCTAssertEqual(pageShape(.polygon(corners: Array(square.prefix(3))))?.kind, .polygon)

        let oval = try XCTUnwrap(pageShape(.ellipse(center: CGPoint(x: 200, y: 200), horizontalRadius: 80, verticalRadius: 40, rotation: .pi / 2)))
        XCTAssertEqual(oval.kind, .oval)
        XCTAssertEqual(oval.boxRectangle, CGRect(x: 90, y: 280, width: 40, height: 80), "On its side, the radii change places.")

        let arrow = try XCTUnwrap(pageShape(.arrow(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 200, y: 400))))
        XCTAssertEqual(arrow.kind, .arrow)
        XCTAssertEqual(arrow.start, CGPoint(x: 10, y: 420))
        XCTAssertEqual(arrow.end, CGPoint(x: 110, y: 220))
        XCTAssertEqual(pageShape(.line(start: .zero, end: CGPoint(x: 10, y: 0)))?.kind, .line)
    }

    func testAnArcAndAnOvalAtAnAngleStayStrokes() throws {
        let coordinates = try PageCoordinates(cropBox: CGRect(x: 0, y: 0, width: 300, height: 400), overlaySize: CGSize(width: 300, height: 400))
        let color = VectorInkColor(clampingRed: 0, green: 0, blue: 0, alpha: 1)
        let strokes: [RecognizedShape] = [
            .arc(center: .zero, radius: 50, startAngle: 0, sweepAngle: 1), .curvedArrow(center: .zero, radius: 50, startAngle: 0, sweepAngle: 1),
            .ellipse(center: CGPoint(x: 100, y: 100), horizontalRadius: 80, verticalRadius: 40, rotation: 0.4)
        ]
        for recognized in strokes {
            XCTAssertFalse(PDFShape.holds(recognized), "\(recognized)")
            XCTAssertNil(PDFShape(held: recognized, coordinates: coordinates, color: color, width: 2), "\(recognized)")
        }
        XCTAssertTrue(PDFShape.holds(.ellipse(center: .zero, horizontalRadius: 40, verticalRadius: 40, rotation: 0.4)), "A circle has no angle.")
    }

    // MARK: Helpers

    /// The one annotation of a page written by hand, as another application might write it.
    private func annotation(of subtype: String, with entry: String) throws -> PDFAnnotation {
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 400] /Annots [4 0 R] >>",
            "<< /Type /Annot /Subtype \(subtype) /Rect [0 0 120 120] /Vertices [10 10 100 10 55 90] /C [1 0 0] \(entry) >>"
        ]
        var text = "%PDF-1.6\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(text.utf8.count)
            text += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let crossReferenceOffset = text.utf8.count
        text += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { text += String(format: "%010d 00000 n \n", offset) }
        text += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(crossReferenceOffset)\n%%EOF\n"
        let document = try XCTUnwrap(PDFDocument(data: Data(text.utf8)))
        documents.append(document)
        return try XCTUnwrap(try XCTUnwrap(document.page(at: 0)).annotations.first)
    }

    private func blankDocument() throws -> PDFDocument {
        try XCTUnwrap(PDFDocument(data: PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank))))
    }

    private func reread(_ document: PDFDocument) throws -> PDFDocument {
        try XCTUnwrap(PDFDocument(data: try XCTUnwrap(document.dataRepresentation())))
    }

    /// The 0 to 255 colour a reader shows at a point of the page, given in the page's own coordinates.
    private func color(of page: PDFPage, at point: CGPoint) throws -> [Int] {
        let cropBox = page.bounds(for: .cropBox)
        let isOnItsSide = page.rotation % 180 != 0
        let width = Int(isOnItsSide ? cropBox.height : cropBox.width), height = Int(isOnItsSide ? cropBox.width : cropBox.height)
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                  space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            page.draw(with: .cropBox, to: context)
        }
        let shown = point.applying(page.transform(for: .cropBox))
        let offset = ((height - 1 - Int(shown.y)) * width + Int(shown.x)) * 4
        return (0..<3).map { component in Int(bytes[offset + component]) }
    }
}
