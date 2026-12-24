/**
 * File: GoodnotesShapePlannerTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Goodnotes shapes and fills planned as editable shapes, or as ink with the reason.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation
import XCTest
@testable import NotebookImport

/// Planning Goodnotes shapes and fills on small pages built from the reader's value types. Eleven units are six points.
final class GoodnotesShapePlannerTests: XCTestCase {
    private static let accuracy = 1e-9
    private static let blue = NotebookImportColor(red: 0, green: 0, blue: 1, alpha: 0.5)
    private static let paleGreen = NotebookImportColor(red: 0, green: 1, blue: 0, alpha: 0.1)

    // MARK: Editable shapes

    func testAnUprightRectangleIsAnEditableRectangleOnTheMiddleOfItsBorder() throws {
        let rectangle = GoodnotesShape.Geometry.rectangle(center: CGPoint(x: 110, y: 220), size: CGSize(width: 88, height: 44), angleRadians: 0)
        let plan = try Self.plan([Self.shape(rectangle, unitWidth: 5.5, offset: CGVector(dx: 11, dy: -22))])
        XCTAssertEqual(plan.strokes, [])
        XCTAssertEqual(plan.report, [])
        let shape = try XCTUnwrap(plan.shapes.first)
        XCTAssertEqual(shape.kind, .rectangle)
        // The center (121, 198) units is (66, 108) points, and the size 48 × 24 points.
        Self.assertBox(shape, CGRect(x: 42, y: 96, width: 48, height: 24))
        XCTAssertEqual(shape.lineWidth, 3, accuracy: Self.accuracy)
        XCTAssertEqual(shape.lineColor, Self.blue)
        XCTAssertNil(shape.fillColor)
        XCTAssertEqual(shape.dashLengths, [])
    }

    func testARectangleTurnedByAQuarterHasItsSidesExchanged() throws {
        let rectangle = GoodnotesShape.Geometry.rectangle(center: CGPoint(x: 110, y: 110), size: CGSize(width: 88, height: 44), angleRadians: -.pi / 2)
        Self.assertBox(try XCTUnwrap(try Self.plan([Self.shape(rectangle)]).shapes.first), CGRect(x: 48, y: 36, width: 24, height: 48))
    }

    func testAnUprightEllipseAndACircleAtAnyAngleAreEditableOvals() throws {
        let ellipse = GoodnotesShape.Geometry.ellipse(center: CGPoint(x: 110, y: 110), radii: CGSize(width: 44, height: 22), angleRadians: .pi)
        let circle = GoodnotesShape.Geometry.ellipse(center: CGPoint(x: 330, y: 330), radii: CGSize(width: 22, height: 22), angleRadians: 0.7)
        let plan = try Self.plan([Self.shape(ellipse, counter: 1), Self.shape(circle, counter: 2)])
        XCTAssertEqual(plan.shapes.map(\.kind), [.oval, .oval])
        Self.assertBox(plan.shapes[0], CGRect(x: 36, y: 48, width: 48, height: 24))
        Self.assertBox(plan.shapes[1], CGRect(x: 168, y: 168, width: 24, height: 24))
        XCTAssertEqual(plan.report, [])
    }

    func testALineOfTwoPointsIsAnEditableLineWithItsDashesInPoints() throws {
        let line = GoodnotesShape.Geometry.polyline([CGPoint(x: 0, y: 11), CGPoint(x: 110, y: 22)])
        let plan = try Self.plan([Self.shape(line, dashPattern: [22, 11])])
        let shape = try XCTUnwrap(plan.shapes.first)
        XCTAssertEqual(shape.kind, .line)
        XCTAssertEqual(shape.start.y, 6, accuracy: Self.accuracy)
        XCTAssertEqual(shape.end.x, 60, accuracy: Self.accuracy)
        XCTAssertEqual(shape.end.y, 12, accuracy: Self.accuracy)
        XCTAssertEqual(shape.dashLengths.count, 2)
        XCTAssertEqual(shape.dashLengths.first ?? 0, 12, accuracy: Self.accuracy)
        XCTAssertEqual(shape.dashLengths.last ?? 0, 6, accuracy: Self.accuracy)
        XCTAssertEqual(plan.report, [], "An editable shape keeps its dashes.")
    }

    func testDashesOfNoLengthLeaveTheShapeUnbrokenAndAreReported() throws {
        let line = GoodnotesShape.Geometry.polyline([.zero, CGPoint(x: 110, y: 0)])
        let plan = try Self.plan([Self.shape(line, dashPattern: [0, 11])])
        XCTAssertEqual(plan.shapes.first?.dashLengths, [])
        XCTAssertEqual(plan.report, [.dashesNotKept(strokeCount: 1)])
    }

    // MARK: Polygons and polylines

    func testATurnedRectangleIsAPolygonThroughItsCornersTurnedClockwiseAboutItsMiddle() throws {
        let rectangle = GoodnotesShape.Geometry.rectangle(center: CGPoint(x: 110, y: 110), size: CGSize(width: 88, height: 44), angleRadians: .pi / 6)
        let plan = try Self.plan([Self.shape(rectangle, unitWidth: 5.5)])
        XCTAssertEqual(plan.strokes, [])
        XCTAssertEqual(plan.report, [])
        let shape = try XCTUnwrap(plan.shapes.first)
        XCTAssertEqual(shape.kind, .polygon)
        XCTAssertEqual(shape.lineWidth, 3, accuracy: Self.accuracy)
        // Sides of 48 and 24 points about (60, 60), turned by 30 degrees with y downwards.
        let across = 3.0.squareRoot()
        Self.assertCorners(shape, [CGPoint(x: 66 - 12 * across, y: 48 - 6 * across), CGPoint(x: 66 + 12 * across, y: 72 - 6 * across),
                                   CGPoint(x: 54 + 12 * across, y: 72 + 6 * across), CGPoint(x: 54 - 12 * across, y: 48 + 6 * across)])
    }

    func testALineWithCornersIsAPolygonWhereItComesBackToItsStartAndAPolylineWhereNot() throws {
        let triangle = [CGPoint(x: 0, y: 0), CGPoint(x: 110, y: 0), CGPoint(x: 55, y: 55)]
        let inPoints = [CGPoint(x: 0, y: 0), CGPoint(x: 60, y: 0), CGPoint(x: 30, y: 30)]
        for (points, kind) in [(triangle + [.zero], ImportedShape.Kind.polygon), (triangle + [CGPoint(x: 0.5, y: 0.5)], .polygon),
                               (triangle, .polyline), ([triangle[0]] + triangle, .polyline)] {
            let plan = try Self.plan([Self.shape(.polyline(points))])
            let shape = try XCTUnwrap(plan.shapes.first, "\(points)")
            XCTAssertEqual(shape.kind, kind, "\(points)")
            Self.assertCorners(shape, inPoints)
            XCTAssertEqual(plan.strokes, [], "\(points)")
            XCTAssertEqual(plan.report, [], "\(points)")
        }
    }

    func testAFillOfATurnedBoxOrOfATriangleMakesOneFilledPolygon() throws {
        let turned = GoodnotesShape.Geometry.rectangle(center: CGPoint(x: 110, y: 110), size: CGSize(width: 88, height: 44), angleRadians: 0.3)
        let triangle = GoodnotesShape.Geometry.polyline([.zero, CGPoint(x: 110, y: 0), CGPoint(x: 55, y: 55), .zero])
        for geometry in [turned, triangle] {
            let plan = try Self.plan([Self.shape(geometry, unitWidth: 5.5, counter: 1), Self.fill(geometry, outlines: ["element-1"], counter: 2)])
            XCTAssertEqual(plan.shapes.map(\.kind), [.polygon], "\(geometry)")
            XCTAssertEqual(plan.shapes.first?.fillColor, Self.paleGreen, "\(geometry)")
            XCTAssertEqual(plan.shapes.first?.lineColor, Self.blue, "\(geometry)")
            XCTAssertEqual(plan.shapes.first?.lineWidth ?? 0, 3, accuracy: Self.accuracy, "\(geometry)")
            XCTAssertEqual(plan.report, [], "\(geometry)")
        }
    }

    func testAFillOfALineWithCornersIsClosedAndAFillOfAStraightLineIsLeftOut() throws {
        let open = GoodnotesShape.Geometry.polyline([.zero, CGPoint(x: 110, y: 0), CGPoint(x: 55, y: 55)])
        let filled = try Self.plan([Self.fill(open, outlines: [], counter: 1)])
        XCTAssertEqual(filled.shapes.map(\.kind), [.polygon])
        XCTAssertEqual(filled.shapes.first?.lineWidth, 0)
        let straight = try Self.plan([Self.fill(.polyline([.zero, CGPoint(x: 110, y: 0)]), outlines: [], counter: 1)])
        XCTAssertEqual(straight.shapes, [])
        XCTAssertEqual(straight.report, [.elementsNotYetConverted(kind: .shapeFill, count: 1)])
    }

    // MARK: Shapes that stay ink

    func testShapesGraphiteHasNoKindForStayInkAndTheReportSaysWhy() throws {
        let center = CGPoint(x: 220, y: 220)
        let zigzag = (0...ImportedShape.mostVertices).map { index in CGPoint(x: Double(index) * 2, y: index % 2 == 0 ? 0 : 22) }
        let geometries: [(GoodnotesShape.Geometry, ImportShapeAsInkReason)] = [
            (.ellipse(center: center, radii: CGSize(width: 88, height: 44), angleRadians: 0.3), .turned),
            (.polyline(zigzag), .manyCorners),
            (.arcThroughThreePoints(.zero, CGPoint(x: 55, y: 55), CGPoint(x: 110, y: 0)), .curved),
            (.polyline([center, CGPoint(x: 221, y: 220)]), .tooSmall),
            (.ellipse(center: center, radii: CGSize(width: 1, height: 44), angleRadians: 0), .tooSmall)
        ]
        for (geometry, reason) in geometries {
            let plan = try Self.plan([Self.shape(geometry)])
            XCTAssertEqual(plan.shapes, [], "\(geometry)")
            XCTAssertEqual(plan.strokes.map(\.ink), [.monoline], "\(geometry)")
            XCTAssertEqual(plan.report, [.shapesDrawnAsInk(reason: reason, count: 1)], "\(geometry)")
        }
    }

    func testAHighlighterShapeStaysWithThePagesHighlighting() throws {
        let rectangle = GoodnotesShape.Geometry.rectangle(center: CGPoint(x: 110, y: 110), size: CGSize(width: 88, height: 44), angleRadians: 0)
        let plan = try Self.plan([Self.shape(rectangle, isHighlighter: true)])
        XCTAssertEqual(plan.shapes, [])
        XCTAssertEqual(plan.strokes.map(\.ink), [.highlighter])
        XCTAssertEqual(plan.report, [.shapesDrawnAsInk(reason: .highlighter, count: 1), .highlighterNotMultiplied(strokeCount: 1)])
    }

    func testAShapeWithValuesThatAreNotNumbersOrWithoutPointsIsLeftOut() throws {
        let geometries: [GoodnotesShape.Geometry] = [
            .rectangle(center: CGPoint(x: Double.nan, y: 0), size: CGSize(width: 88, height: 44), angleRadians: 0),
            .rectangle(center: .zero, size: CGSize(width: Double.infinity, height: 44), angleRadians: 0),
            .ellipse(center: .zero, radii: CGSize(width: 44, height: 44), angleRadians: .nan),
            .arcThroughThreePoints(.zero, CGPoint(x: Double.nan, y: 0), .zero), .polyline([])
        ]
        for geometry in geometries {
            let plan = try Self.plan([Self.shape(geometry)])
            XCTAssertEqual(plan.shapes, [], "\(geometry)")
            XCTAssertEqual(plan.strokes, [], "\(geometry)")
            XCTAssertEqual(plan.report, [.elementsNotYetConverted(kind: .shape, count: 1)], "\(geometry)")
        }
    }

    // MARK: Fills

    func testAFillOfTheSameBoxAsItsOutlineIsOneFilledShape() throws {
        let rectangle = GoodnotesShape.Geometry.rectangle(center: CGPoint(x: 110, y: 110), size: CGSize(width: 88, height: 44), angleRadians: 0)
        let plan = try Self.plan([Self.fill(rectangle, outlines: ["element-2"], counter: 1), Self.shape(rectangle, unitWidth: 5.5, counter: 2)])
        XCTAssertEqual(plan.shapes.count, 1)
        let shape = try XCTUnwrap(plan.shapes.first)
        Self.assertBox(shape, CGRect(x: 36, y: 48, width: 48, height: 24))
        XCTAssertEqual(shape.fillColor, Self.paleGreen)
        XCTAssertEqual(shape.lineColor, Self.blue)
        XCTAssertEqual(shape.lineWidth, 3, accuracy: Self.accuracy)
        XCTAssertEqual(plan.report, [])
    }

    func testAFillOfAnotherBoxOrOfSeveralOutlinesIsABoxWithoutABorder() throws {
        let ellipse = GoodnotesShape.Geometry.ellipse(center: CGPoint(x: 110, y: 110), radii: CGSize(width: 44, height: 22), angleRadians: 0)
        let moved = GoodnotesShape.Geometry.ellipse(center: CGPoint(x: 121, y: 110), radii: CGSize(width: 44, height: 22), angleRadians: 0)
        for elements in [[Self.shape(ellipse, counter: 1), Self.fill(moved, outlines: ["element-1"], counter: 2)],
                         [Self.shape(ellipse, counter: 1), Self.fill(ellipse, outlines: ["element-1", "element-9"], counter: 2)]] {
            let plan = try Self.plan(elements)
            XCTAssertEqual(plan.shapes.map(\.kind), [.oval, .oval])
            XCTAssertEqual(plan.shapes.map(\.fillColor), [nil, Self.paleGreen])
            XCTAssertEqual(plan.shapes.last?.lineWidth, 0)
            XCTAssertEqual(plan.report, [])
        }
    }

    func testAFillOfAnOvalAtAnAngleIsLeftOutAndItsOutlineStaysInk() throws {
        let turned = GoodnotesShape.Geometry.ellipse(center: CGPoint(x: 110, y: 110), radii: CGSize(width: 88, height: 44), angleRadians: 0.3)
        let plan = try Self.plan([Self.shape(turned, counter: 1), Self.fill(turned, outlines: ["element-1"], counter: 2)])
        XCTAssertEqual(plan.shapes, [])
        XCTAssertEqual(plan.strokes.count, 1)
        XCTAssertEqual(plan.report, [.shapesDrawnAsInk(reason: .turned, count: 1), .elementsNotYetConverted(kind: .shapeFill, count: 1)])
    }

    // MARK: From a notebook's bytes

    /// A whole notebook in Goodnotes' format, read and planned: a filled rectangle over writing, with writing on it.
    func testAShapeAndItsFillReadFromANotebookBecomeOneFilledShapeBetweenTheStrokes() throws {
        var builder = GoodnotesNotebookBuilder()
        builder.addAttachment("TEMPLATE", fileIdentifier: "TEMPLATEFILE", contents: Array("%PDF-".utf8), pdfPageCount: 1)
        builder.addPaper("PAPER", attachment: "TEMPLATE", width: 1_100, height: 1_650, template: "SYNTHETIC")
        builder.addPage("5E1F7E57-0000-0000-0000-0000000000B1", position: "a", paper: "PAPER")
        let rectangle = ProtocolBufferWriter.message { shape in
            shape.message(3, ProtocolBufferWriter.message { rectangle in
                rectangle.message(1, GoodnotesRecord.point(110, 110))
                rectangle.message(2, GoodnotesRecord.point(88, 44))
            })
            shape.float(15, 5.5)
        }
        let writing = { (height: Float) in
            GoodnotesRecord.constantWidthPath(width: 3, subpaths: [(start: (66, height), curves: [(110, height, 154, height)])])
        }
        builder.layers["5E1F7E57-0000-0000-0000-0000000000B2"] = [
            GoodnotesRecord.header("BELOW"), GoodnotesRecord.stroke("BELOW", path: writing(110), position: (1, 1)),
            GoodnotesRecord.header("SHAPE"), GoodnotesRecord.stroke("SHAPE", path: GoodnotesRecord.constantWidthPath(width: 5.5, subpaths: []),
                                                                    position: (2, 1)) { stroke in stroke.message(9, rectangle) },
            GoodnotesRecord.header("FILL"), GoodnotesRecord.body(kind: 9, ProtocolBufferWriter.message { fill in
                fill.string(1, "FILL")
                fill.message(3, GoodnotesRecord.position(counter: 3, replica: 1))
                fill.message(4, rectangle)
                fill.string(5, "SHAPE")
                fill.message(7, GoodnotesRecord.color(0, 1, 0, 0.5))
            })
        ]
        let page = try GoodnotesNotebookReader(archiveBytes: builder.archiveBytes(), limits: .standard).page(at: 0)
        guard case .planned(let plan) = GoodnotesPagePlanner.plan(page, pageNumber: 1) else { return XCTFail("the page was left out") }
        XCTAssertEqual(plan.objectsUnderInk, [])
        XCTAssertEqual(plan.objectsOverInk.count, 1, "The fill covers the writing drawn before it.")
        let shape = try XCTUnwrap(plan.shapes.first)
        XCTAssertEqual(shape.kind, .rectangle)
        XCTAssertEqual(shape.box.minX, 36, accuracy: 1e-4)
        XCTAssertEqual(shape.box.width, 48, accuracy: 1e-4)
        XCTAssertEqual(shape.fillColor?.alpha ?? 0, 0.5, accuracy: 1e-6)
        XCTAssertEqual(plan.strokes.count, 1)
        XCTAssertEqual(plan.report, [])
    }

    // MARK: Builders

    private static func plan(_ elements: [GoodnotesElement]) throws -> ImportedPagePlan {
        let attachment = GoodnotesAttachment(identifier: "attachment-1", file: .fixture("attachments/FILE-1"), byteCount: nil, pdfPageCount: nil)
        let paper = GoodnotesPaper(identifier: "paper-1", attachment: attachment, pdfPageNumber: 1, sizeInUnits: CGSize(width: 1_100, height: 1_650),
                                   template: nil)
        let descriptor = GoodnotesPageDescriptor(identifier: "page-1", layerIdentifier: nil, paper: paper, isBookmarked: false, isFlagged: false)
        let outcome = GoodnotesPagePlanner.plan(GoodnotesPage(descriptor: descriptor, elements: elements, issues: []), pageNumber: 1)
        guard case .planned(let plan) = outcome else { return try XCTUnwrap(nil as ImportedPagePlan?, "the page was left out") }
        return plan
    }

    private static func shape(_ geometry: GoodnotesShape.Geometry, unitWidth: Double = 11, offset: CGVector = .zero, dashPattern: [Double] = [],
                              isHighlighter: Bool = false, counter: UInt64 = 1) -> GoodnotesElement {
        let path = GoodnotesStrokePath.constantWidth(GoodnotesConstantWidthPath(width: unitWidth, subpaths: [], dashPattern: dashPattern))
        let stroke = GoodnotesStroke(ink: .ballPenOrHighlighter, color: blue, isHighlighter: isHighlighter, isTape: false, groupIdentifier: nil,
                                     offset: offset, shape: GoodnotesShape(geometry: geometry, width: unitWidth), path: path)
        return element(.stroke(stroke), counter: counter)
    }

    private static func fill(_ geometry: GoodnotesShape.Geometry, outlines: [String], counter: UInt64) -> GoodnotesElement {
        element(.shapeFill(GoodnotesShapeFill(color: paleGreen, shape: GoodnotesShape(geometry: geometry, width: nil),
                                              outlineStrokeIdentifiers: outlines, offset: .zero)), counter: counter)
    }

    private static func element(_ content: GoodnotesElementContent, counter: UInt64) -> GoodnotesElement {
        GoodnotesElement(identifier: "element-\(counter)", drawingPosition: GoodnotesDrawingPosition(counter: counter, replica: 0), content: content)
    }

    private static func assertCorners(_ shape: ImportedShape, _ expected: [CGPoint], line: UInt = #line) {
        XCTAssertEqual(shape.vertices.count, expected.count, line: line)
        for (corner, expectedCorner) in zip(shape.vertices, expected) {
            XCTAssertEqual(corner.x, expectedCorner.x, accuracy: accuracy, line: line)
            XCTAssertEqual(corner.y, expectedCorner.y, accuracy: accuracy, line: line)
        }
    }

    private static func assertBox(_ shape: ImportedShape, _ expected: CGRect, line: UInt = #line) {
        XCTAssertEqual(shape.box.minX, expected.minX, accuracy: accuracy, line: line)
        XCTAssertEqual(shape.box.minY, expected.minY, accuracy: accuracy, line: line)
        XCTAssertEqual(shape.box.width, expected.width, accuracy: accuracy, line: line)
        XCTAssertEqual(shape.box.height, expected.height, accuracy: accuracy, line: line)
    }
}
