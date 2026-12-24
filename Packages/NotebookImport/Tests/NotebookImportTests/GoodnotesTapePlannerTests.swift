import CoreGraphics
import Foundation
import XCTest
@testable import NotebookImport

/// Goodnotes tape planned as Graphite's: one straight strip of one width, and what is left out and counted.
final class GoodnotesTapePlannerTests: XCTestCase {
    private static let color = NotebookImportColor(red: 0.9, green: 0.8, blue: 0.2, alpha: 1)

    /// Tape through points in Goodnotes' units (11 of them are 6 points), a curve's control and end after the start.
    private static func tape(_ points: [(x: Double, y: Double)], widths: [Double]? = nil, offset: CGVector = .zero) -> GoodnotesStroke {
        let widthPoints = points.enumerated().map { index, point in
            GoodnotesWidthPoint(point: CGPoint(x: point.x, y: point.y), width: widths?[index] ?? 44)
        }
        let curves = stride(from: 1, to: widthPoints.count - 1, by: 2).map { index in
            GoodnotesWidthCurve(control: widthPoints[index], end: widthPoints[index + 1])
        }
        let path = GoodnotesVaryingWidthPath(centerLine: GoodnotesCenterLine(start: widthPoints[0], curves: curves), outline: [])
        return stroke(.varyingWidth(path), offset: offset)
    }

    private static func stroke(_ path: GoodnotesStrokePath, isTape: Bool = true, offset: CGVector = .zero) -> GoodnotesStroke {
        GoodnotesStroke(ink: .fountainPenBrushPenOrTape, color: color, isHighlighter: false, isTape: isTape, groupIdentifier: nil, offset: offset, shape: nil,
                        path: path)
    }

    func testAStraightTapeIsOneStripWithItsOffset() throws {
        let stroke = Self.tape([(0, 0), (55, 0), (110, 0), (165, 0), (220, 0)], offset: CGVector(dx: 110, dy: 220))
        let strip = try XCTUnwrap(GoodnotesTapePlanner.tape(for: stroke))
        XCTAssertEqual(strip.start.x, 60, accuracy: 1e-9)
        XCTAssertEqual(strip.start.y, 120, accuracy: 1e-9)
        XCTAssertEqual(strip.end.x, 180, accuracy: 1e-9)
        XCTAssertEqual(strip.end.y, 120, accuracy: 1e-9)
        XCTAssertEqual(strip.thickness, 24, accuracy: 1e-9)
        XCTAssertEqual(strip.color, Self.color)
    }

    func testASlantedTapeAndOneThatHardlyTremblesFit() {
        XCTAssertNotNil(GoodnotesTapePlanner.tape(for: Self.tape([(0, 0), (55, 30), (110, 60)])))
        XCTAssertNotNil(GoodnotesTapePlanner.tape(for: Self.tape([(0, 0), (55, 1), (110, 0)], widths: [44, 42, 44])))
    }

    func testTapeThatIsNotOneStraightStripDoesNotFit() {
        XCTAssertNil(GoodnotesTapePlanner.tape(for: Self.tape([(0, 0), (55, 40), (110, 0)])), "Curved.")
        XCTAssertNil(GoodnotesTapePlanner.tape(for: Self.tape([(0, 0), (110, 0), (55, 0)])), "Goes back over itself.")
        XCTAssertNil(GoodnotesTapePlanner.tape(for: Self.tape([(0, 0), (55, 0), (110, 0)], widths: [44, 30, 44])), "Of several widths.")
        XCTAssertNil(GoodnotesTapePlanner.tape(for: Self.tape([(0, 0), (0.5, 0), (1, 0)])), "Too short to see.")
        XCTAssertNil(GoodnotesTapePlanner.tape(for: Self.tape([(0, 0), (55, .nan), (110, 0)])), "A damaged point.")
        let older = GoodnotesStrokePath.olderVaryingWidth(GoodnotesOlderVaryingWidthPath(width: 44, outline: []))
        XCTAssertNil(GoodnotesTapePlanner.tape(for: Self.stroke(older)), "Another layout.")
        XCTAssertNil(GoodnotesTapePlanner.tape(for: Self.stroke(Self.tape([(0, 0), (55, 0), (110, 0)]).path, isTape: false)), "A brush stroke.")
    }

    func testAPagesTapeIsPlannedApartFromItsInkAndOnlyWhatDoesNotFitIsReported() throws {
        let elements = [Self.tape([(0, 0), (55, 0), (110, 0)]), Self.tape([(0, 0), (55, 40), (110, 0)])].enumerated().map { index, stroke in
            GoodnotesElement(identifier: "tape-\(index)", drawingPosition: GoodnotesDrawingPosition(counter: UInt64(index), replica: 0), content: .stroke(stroke))
        }
        let paper = GoodnotesPaper(identifier: "paper", attachment: nil, pdfPageNumber: 1, sizeInUnits: CGSize(width: 1100, height: 1650), template: nil)
        let page = GoodnotesPage(descriptor: GoodnotesPageDescriptor(identifier: "page", layerIdentifier: nil, paper: paper, isBookmarked: false, isFlagged: false),
                                 elements: elements, issues: [])
        guard case .planned(let plan) = GoodnotesPagePlanner.plan(page, pageNumber: 1) else { return XCTFail("The page is planned.") }
        XCTAssertEqual(plan.tapes.count, 1)
        XCTAssertEqual(plan.strokes, [], "Tape never arrives as ink.")
        XCTAssertTrue(plan.report.contains(.tapeLeftOut(strokeCount: 1)))
    }
}
