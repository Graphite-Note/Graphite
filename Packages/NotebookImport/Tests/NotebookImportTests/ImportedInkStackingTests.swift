/**
 * File: ImportedInkStackingTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Pictures, shapes and text boxes put under a page's ink or over it, where the least ink is on the wrong side.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation
import XCTest
@testable import NotebookImport

/// Stacking pictures and shapes with a page's ink, which is one layer in Graphite.
final class ImportedInkStackingTests: XCTestCase {
    private static let black = NotebookImportColor(red: 0, green: 0, blue: 0, alpha: 1)
    private static let box = CGRect(x: 100, y: 100, width: 100, height: 50)

    func testAPictureDrawnOverWritingGoesOverTheInkAndOneWrittenOnStaysUnderIt() {
        let (over, overReport) = Self.stack([.stroke(Self.line(y: 120, from: 110, to: 160)), .object(Self.picture(Self.box))])
        XCTAssertEqual(over.objectsOverInk.count, 1)
        XCTAssertEqual(over.objectsUnderInk, [])
        XCTAssertEqual(overReport, [])
        let (under, underReport) = Self.stack([.object(Self.picture(Self.box)), .stroke(Self.line(y: 120, from: 110, to: 160))])
        XCTAssertEqual(under.objectsUnderInk.count, 1)
        XCTAssertEqual(under.objectsOverInk, [])
        XCTAssertEqual(underReport, [])
    }

    /// It looks the same on both sides, and what is written on it later in Graphite shows only when it is under the ink.
    func testAPictureThatCoversNoInkStaysUnderIt() {
        let (stacked, report) = Self.stack([.stroke(Self.line(y: 20, from: 0, to: 300)), .object(Self.picture(Self.box))])
        XCTAssertEqual(stacked.objectsUnderInk.count, 1)
        XCTAssertEqual(report, [])
    }

    func testAPictureBetweenStrokesGoesWhereLessInkIsWrongAndIsReported() {
        let long = Self.line(y: 120, from: 110, to: 190), short = Self.line(y: 130, from: 110, to: 130)
        let (over, overReport) = Self.stack([.stroke(long), .object(Self.picture(Self.box)), .stroke(short)])
        XCTAssertEqual(over.objectsOverInk.count, 1)
        XCTAssertEqual(overReport, [.stackedOverInk(kind: .picture, count: 1)])
        XCTAssertEqual([over.countedPositionsUnderInk, over.countedPositionsOverInk], [[], [0]])
        let (under, underReport) = Self.stack([.stroke(short), .object(Self.picture(Self.box)), .stroke(long)])
        XCTAssertEqual(under.objectsUnderInk.count, 1)
        XCTAssertEqual(underReport, [.stackedUnderInk(kind: .picture, count: 1)])
        XCTAssertEqual([under.countedPositionsUnderInk, under.countedPositionsOverInk], [[0], []])
    }

    /// Goodnotes draws highlighters after everything else, so a picture over the ink would hide them wherever they were drawn.
    func testHighlightingIsDrawnAfterEveryPicture() {
        let highlighter = Self.line(y: 120, from: 110, to: 190, ink: .highlighter)
        let (stacked, report) = Self.stack([.highlighter(highlighter), .object(Self.picture(Self.box)), .stroke(Self.line(y: 10, from: 0, to: 9))])
        XCTAssertEqual(stacked.objectsUnderInk.count, 1)
        XCTAssertEqual(stacked.strokes.map(\.ink), [.monoline, .highlighter])
        XCTAssertEqual(report, [])
    }

    func testObjectsThatTouchKeepTheirOrderAcrossTheInk() {
        // Alone, the lower picture would go over the ink and the upper one under it, which would exchange them.
        let lower = Self.picture(Self.box, named: "lower"), upper = Self.picture(Self.box.offsetBy(dx: 0, dy: 40), named: "upper")
        let (stacked, report) = Self.stack([
            .stroke(Self.line(y: 110, from: 110, to: 130)), .object(lower), .object(upper), .stroke(Self.line(y: 180, from: 110, to: 190))
        ])
        XCTAssertEqual(stacked.objectsUnderInk, [lower, upper])
        XCTAssertEqual(stacked.objectsOverInk, [])
        XCTAssertEqual(report, [.stackedUnderInk(kind: .picture, count: 1)])
        XCTAssertEqual(stacked.countedPositionsUnderInk, [0], "Only the lower picture has ink on its wrong side.")
        // Apart, each has its own side.
        let away = Self.picture(Self.box.offsetBy(dx: 0, dy: 100), named: "away")
        let (apart, apartReport) = Self.stack([
            .stroke(Self.line(y: 110, from: 110, to: 130)), .object(lower), .object(away), .stroke(Self.line(y: 220, from: 110, to: 190))
        ])
        XCTAssertEqual(apart.objectsOverInk, [lower])
        XCTAssertEqual(apart.objectsUnderInk, [away])
        XCTAssertEqual(apartReport, [])
    }

    func testAGroupIsPartedBetweenTheObjectsWrittenOnAndThoseOverTheWriting() {
        let lower = Self.picture(Self.box, named: "lower"), upper = Self.picture(Self.box.offsetBy(dx: 0, dy: 40), named: "upper")
        let (stacked, report) = Self.stack([.object(lower), .stroke(Self.line(y: 145, from: 110, to: 190)), .object(upper)])
        XCTAssertEqual(stacked.objectsUnderInk, [lower])
        XCTAssertEqual(stacked.objectsOverInk, [upper])
        XCTAssertEqual(report, [])
    }

    func testATurnedPictureCoversOnlyItsTurnedFrame() {
        let frame = CGRect(x: 100, y: 145, width: 100, height: 10)
        let turned = ImportedPageObject.picture(ImportedPicture(file: Self.file("turned"), frame: frame, rotationRadiansClockwise: .pi / 2,
                                                                cropRectangleInPixels: nil, isFlippedHorizontally: false, isFlippedVertically: false))
        // Upright the frame would cover this line, a quarter turned it only crosses it for ten points.
        let area = ImportedObjectArea(turned)
        XCTAssertEqual(area.inkLength(of: Self.line(y: 150, from: 100, to: 200)), 10, accuracy: 1)
        XCTAssertEqual(area.inkLength(of: Self.line(x: 150, from: 100, to: 200)), 100, accuracy: 1)
        XCTAssertEqual(area.bounds.width, 10, accuracy: 1e-9)
        XCTAssertEqual(area.bounds.height, 100, accuracy: 1e-9)
    }

    func testAnOutlineCoversInkOnlyUnderItsLineAndAFilledShapeUnderAllOfIt() {
        func rectangle(_ fill: NotebookImportColor?, kind: ImportedShape.Kind = .rectangle) -> ImportedObjectArea {
            ImportedObjectArea(.shape(ImportedShape(kind: kind, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 200, y: 150), lineColor: Self.black,
                                                    lineWidth: 4, fillColor: fill)))
        }
        let across = Self.line(y: 125, from: 50, to: 250)
        XCTAssertEqual(rectangle(nil).inkLength(of: across), 8, accuracy: 1)
        XCTAssertEqual(rectangle(nil, kind: .oval).inkLength(of: across), 8, accuracy: 1)
        XCTAssertEqual(rectangle(Self.black).inkLength(of: across), 104, accuracy: 1)
        XCTAssertEqual(rectangle(Self.black, kind: .oval).inkLength(of: across), 104, accuracy: 1)
        XCTAssertEqual(rectangle(nil, kind: .line).inkLength(of: Self.line(x: 150, from: 0, to: 300)), 4.5, accuracy: 1)
        XCTAssertFalse(rectangle(nil).isFilled)
        XCTAssertTrue(rectangle(Self.black).isFilled)
    }

    /// A text box is turned about its top-left corner, and one without a height of its own covers what its source said.
    func testATextBoxCoversItsTurnedFrameAndOnlyAFilledOneHidesInk() {
        func textBox(fillColor: NotebookImportColor?) -> ImportedPageObject {
            .textBox(ImportedTextBox(content: .runs([]), origin: CGPoint(x: 100, y: 100), width: 100, height: nil,
                                     rotationRadiansClockwise: .pi / 2, padding: 0, fillColor: fillColor, heightInSource: 20))
        }
        let area = ImportedObjectArea(textBox(fillColor: Self.black))
        XCTAssertEqual(area.bounds.minX, 80, accuracy: 1e-9)
        XCTAssertEqual(area.bounds.height, 100, accuracy: 1e-9)
        XCTAssertEqual(area.inkLength(of: Self.line(y: 150, from: 0, to: 300)), 20, accuracy: 1)
        XCTAssertEqual(area.inkLength(of: Self.line(y: 210, from: 0, to: 300)), 0)
        XCTAssertTrue(area.isFilled)
        XCTAssertFalse(ImportedObjectArea(textBox(fillColor: nil)).isFilled)
    }

    func testADotCountsAsLongAsItIsWide() {
        let dot = ImportedStroke(ink: .monoline, color: Self.black, samples: [Self.sample(150, 125, width: 6)], outline: nil)
        XCTAssertEqual(ImportedObjectArea(Self.picture(Self.box)).inkLength(of: dot), 6)
        XCTAssertEqual(ImportedObjectArea(Self.picture(Self.box.offsetBy(dx: 0, dy: 90))).inkLength(of: dot), 0)
    }

    /// Lines that only cross are a line's width of ink on the wrong side, which a report would drown in.
    func testAnOutlineBetweenStrokesIsNotReported() {
        let outline = ImportedPageObject.shape(ImportedShape(kind: .rectangle, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 200, y: 150),
                                                             lineColor: Self.black, lineWidth: 4))
        let (stacked, report) = Self.stack([
            .stroke(Self.line(y: 110, from: 50, to: 250)), .stroke(Self.line(y: 120, from: 50, to: 250)), .object(outline),
            .stroke(Self.line(y: 130, from: 50, to: 250))
        ])
        XCTAssertEqual(stacked.objectsOverInk, [outline])
        XCTAssertEqual(report, [])
    }

    // MARK: Builders

    private enum Drawn {
        case stroke(ImportedStroke), highlighter(ImportedStroke), object(ImportedPageObject)
    }

    private static func stack(_ drawn: [Drawn]) -> (ImportedInkStacking.Stacked, [ImportReportEntry]) {
        var stacking = ImportedInkStacking(), tally = ImportReportTally()
        for element in drawn {
            switch element {
            case .stroke(let stroke): stacking.add(stroke)
            case .highlighter(let stroke): stacking.add(stroke, isOverAllOtherInk: true)
            case .object(let object): stacking.add(object)
            }
        }
        let stacked = stacking.stacked(tally: &tally)
        return (stacked, tally.report)
    }

    private static func file(_ name: String) -> ImportedSourceFile { ImportedSourceFile(path: .fixture("attachments/" + name)) }

    private static func picture(_ frame: CGRect, named name: String = "picture") -> ImportedPageObject {
        .picture(ImportedPicture(file: file(name), frame: frame, rotationRadiansClockwise: 0, cropRectangleInPixels: nil, isFlippedHorizontally: false,
                                 isFlippedVertically: false))
    }

    private static func sample(_ x: Double, _ y: Double, width: Double = 2) -> ImportedStrokeSample {
        ImportedStrokeSample(location: CGPoint(x: x, y: y), width: width, force: nil, azimuthRadians: nil, altitudeRadians: nil)
    }

    private static func line(y: Double, from left: Double, to right: Double, ink: ImportedStroke.Ink = .monoline) -> ImportedStroke {
        ImportedStroke(ink: ink, color: black, samples: [sample(left, y), sample(right, y)], outline: nil)
    }

    private static func line(x: Double, from top: Double, to bottom: Double) -> ImportedStroke {
        ImportedStroke(ink: .monoline, color: black, samples: [sample(x, top), sample(x, bottom)], outline: nil)
    }
}
