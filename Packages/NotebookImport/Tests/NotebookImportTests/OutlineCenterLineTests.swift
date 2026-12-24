/**
 * File: OutlineCenterLineTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The middle line and widths of ink stored only as an outline, and Goodnotes' older ink planned from it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import CoreGraphics
import Foundation
import XCTest
@testable import NotebookImport

/// Measuring a pen stroke back from its outline, on outlines made from strokes whose middle and width are known.
final class OutlineCenterLineTests: XCTestCase {
    private static let ink = NotebookImportColor(red: 0.2, green: 0.3, blue: 0.4, alpha: 1)

    func testAStraightPieceWithRoundEndsHasItsMiddleAndWidth() throws {
        let outline = Self.capsule(from: CGPoint(x: 20, y: 30), to: CGPoint(x: 80, y: 30), startWidth: 4, endWidth: 4)
        let strokes = try XCTUnwrap(OutlineCenterLine.strokes(outlining: [outline], color: Self.ink))
        XCTAssertEqual(strokes.count, 1)
        let stroke = try XCTUnwrap(strokes.first)
        XCTAssertEqual(stroke.ink, .fountainPen)
        XCTAssertEqual(stroke.color, Self.ink)
        XCTAssertEqual(stroke.outline, [outline], "The outline stays the stroke's look in the PDF.")
        for sample in stroke.samples {
            XCTAssertEqual(sample.location.y, 30, accuracy: 0.3)
            XCTAssertEqual(sample.width, 4, accuracy: 0.4)
        }
        let places = stroke.samples.map(\.location.x)
        XCTAssertEqual(try XCTUnwrap(places.min()), 20, accuracy: 1.5)
        XCTAssertEqual(try XCTUnwrap(places.max()), 80, accuracy: 1.5)
        XCTAssertTrue(places == places.sorted() || places == places.sorted(by: >), "The points follow the line.")
    }

    func testAPieceThatGrowsHasItsWidthAtEachPlace() throws {
        let outline = Self.capsule(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: 100), startWidth: 2, endWidth: 8)
        let stroke = try XCTUnwrap(OutlineCenterLine.strokes(outlining: [outline], color: Self.ink)?.first)
        for sample in stroke.samples {
            XCTAssertEqual(sample.location.x, 0, accuracy: 0.3)
            XCTAssertEqual(sample.width, 2 + 6 * sample.location.y / 100, accuracy: 0.6)
        }
    }

    func testPiecesWhoseEndsMeetAreOneStrokeInOrderAndAnotherPieceIsItsOwn() throws {
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 0), CGPoint(x: 40, y: 30), CGPoint(x: 90, y: 60)]
        var outlines = zip(corners, corners.dropFirst()).map { start, end in Self.capsule(from: start, to: end, startWidth: 3, endWidth: 3) }
        outlines.append(Self.capsule(from: CGPoint(x: 200, y: 200), to: CGPoint(x: 260, y: 200), startWidth: 3, endWidth: 3))
        let strokes = try XCTUnwrap(OutlineCenterLine.strokes(outlining: outlines, color: Self.ink))
        XCTAssertEqual(strokes.map { stroke in stroke.outline?.count }, [3, 1])
        let points = strokes[0].samples.map(\.location)
        Self.assertNear(try XCTUnwrap(points.first), corners[0])
        Self.assertNear(try XCTUnwrap(points.last), corners[3])
        for (start, end) in zip(points, points.dropFirst()) {
            XCTAssertLessThan(hypot(end.x - start.x, end.y - start.y), 4, "The stroke does not jump back: \(start) \(end)")
        }
    }

    func testADotIsOnePointAsWideAsItIs() throws {
        let circle = BezierFlattening.arcPoints(center: CGPoint(x: 10, y: 10), radius: 3, startAngle: 0, endAngle: 2 * .pi, tolerance: 0.05)
        let stroke = try XCTUnwrap(OutlineCenterLine.strokes(outlining: [circle], color: Self.ink)?.first)
        for sample in stroke.samples {
            XCTAssertEqual(sample.location.x, 10, accuracy: 1)
            XCTAssertEqual(sample.location.y, 10, accuracy: 1)
        }
        XCTAssertEqual(try XCTUnwrap(stroke.samples.map(\.width).max()), 6, accuracy: 0.5)
    }

    func testAnOutlineThatIsNotAPensIsNotTraced() {
        XCTAssertNil(OutlineCenterLine.strokes(outlining: [], color: Self.ink))
        XCTAssertNil(OutlineCenterLine.strokes(outlining: [[.zero, CGPoint(x: Double.nan, y: 1), CGPoint(x: 1, y: 1)]], color: Self.ink))
        // A figure of eight, whose two halves cancel in the area it encloses.
        let crossing = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 60), CGPoint(x: 100, y: 0), CGPoint(x: 0, y: 60)]
        XCTAssertNil(OutlineCenterLine.strokes(outlining: [crossing], color: Self.ink))
    }

    // MARK: Goodnotes' older ink

    /// The older layout in bytes: a width, center-line codes the reader does not know, and an outline of a move and cubics.
    func testOlderInkReadFromANotebookIsPlannedFromItsOutlineAndReported() throws {
        // A bar of 88 × 11 units from (11, 22), its four sides as straight cubics.
        let corners: [(Float, Float)] = [(11, 22), (99, 22), (99, 33), (11, 33), (11, 22)]
        var image = TplImageWriter(formatString: "vuA(v)A(u)A(u)A(v)A(v)A(u)A(u)A(u)A(u)A(v)")
        image.uint16(2)
        image.float(11)
        image.uint16Array([0, 3])
        image.floatArray([11, 27.5, 11], elementCount: 3)
        image.floatArray([], elementCount: 0)
        image.uint16Array([5])
        image.uint16Array([2, 4, 4, 4, 4])
        image.floatArray([corners[0].0, corners[0].1], elementCount: 2)
        image.floatArray([], elementCount: 0)
        let cubics = zip(corners, corners.dropFirst()).flatMap { start, end in [start.0, start.1, end.0, end.1, end.0, end.1] }
        image.floatArray(cubics, elementCount: cubics.count)
        image.floatArray([], elementCount: 0)
        image.uint16Array([])
        var builder = GoodnotesNotebookBuilder()
        builder.addAttachment("TEMPLATE", fileIdentifier: "TEMPLATEFILE", contents: Array("%PDF-".utf8), pdfPageCount: 1)
        builder.addPaper("PAPER", attachment: "TEMPLATE", width: 1_100, height: 1_650, template: "SYNTHETIC")
        builder.addPage("5E1F7E57-0000-0000-0000-0000000000C1", position: "a", paper: "PAPER")
        builder.layers["5E1F7E57-0000-0000-0000-0000000000C2"] = [
            GoodnotesRecord.header("OLDER"),
            GoodnotesRecord.stroke("OLDER", path: image.bytes, position: (1, 1)) { stroke in stroke.varint(3, 4) }
        ]
        let page = try GoodnotesNotebookReader(archiveBytes: builder.archiveBytes(), limits: .standard).page(at: 0)
        guard case .planned(let plan) = GoodnotesPagePlanner.plan(page, pageNumber: 1) else { return XCTFail("the page was left out") }
        XCTAssertEqual(plan.report, [.olderVaryingWidthInkTraced(strokeCount: 1)])
        let stroke = try XCTUnwrap(plan.strokes.first)
        XCTAssertEqual(plan.strokes.count, 1)
        XCTAssertEqual(stroke.ink, .fountainPen)
        // 6 to 54 points across, 12 to 18 down.
        for sample in stroke.samples {
            XCTAssertEqual(sample.location.y, 15, accuracy: 0.5)
            XCTAssertEqual(sample.width, 6, accuracy: 0.8)
            XCTAssertTrue((8...52).contains(sample.location.x), "\(sample.location)")
        }
        XCTAssertGreaterThan(stroke.samples.count, 20)
        XCTAssertEqual(stroke.outline?.count, 1)
    }

    // MARK: Builders

    /// The outline of a pen's straight piece: a side, half a circle around its end, the other side, half a circle around its start.
    private static func capsule(from start: CGPoint, to end: CGPoint, startWidth: Double, endWidth: Double) -> [CGPoint] {
        let direction = atan2(end.y - start.y, end.x - start.x)
        func point(_ center: CGPoint, _ width: Double, _ angle: Double) -> CGPoint {
            CGPoint(x: center.x + width / 2 * cos(angle), y: center.y + width / 2 * sin(angle))
        }
        let quarter = Double.pi / 2
        return [point(start, startWidth, direction - quarter), point(end, endWidth, direction - quarter)]
            + BezierFlattening.arcPoints(center: end, radius: endWidth / 2, startAngle: direction - quarter, endAngle: direction + quarter, tolerance: 0.05)
            + [point(start, startWidth, direction + quarter)]
            + BezierFlattening.arcPoints(center: start, radius: startWidth / 2, startAngle: direction + quarter, endAngle: direction + 3 * quarter,
                                         tolerance: 0.05)
    }

    private static func assertNear(_ point: CGPoint, _ expected: CGPoint, line: UInt = #line) {
        XCTAssertLessThan(hypot(point.x - expected.x, point.y - expected.y), 2, "\(point) \(expected)", line: line)
    }
}
