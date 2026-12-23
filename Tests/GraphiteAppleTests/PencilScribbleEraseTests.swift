/**
 * File: PencilScribbleEraseTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Scribble to Erase on a PencilKit drawing: the strokes a scribble covers go with it, the others stay in order.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */
import XCTest
import PencilKit
@testable import GraphiteApple

#if canImport(UIKit)
private typealias PlatformBezierPath = UIBezierPath
#else
private typealias PlatformBezierPath = NSBezierPath
#endif

final class PencilScribbleEraseTests: XCTestCase {
    /// A short word's strokes between x 110 and 150, around y 100 to 110.
    private let wordStrokes = [
        PencilScribbleEraseTests.stroke(through: [CGPoint(x: 110, y: 110), CGPoint(x: 120, y: 100), CGPoint(x: 128, y: 110)]),
        PencilScribbleEraseTests.stroke(through: [CGPoint(x: 132, y: 100), CGPoint(x: 140, y: 110), CGPoint(x: 150, y: 102)]),
        PencilScribbleEraseTests.stroke(through: [CGPoint(x: 145, y: 96)])
    ]
    private let strokeBelow = PencilScribbleEraseTests.stroke(through: [CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 300)])
    private let strokeAbove = PencilScribbleEraseTests.stroke(through: [CGPoint(x: 100, y: 20), CGPoint(x: 200, y: 25)])

    func testAScribbleOverAWordErasesTheWordAndItselfAndKeepsTheOtherStrokesInOrder() throws {
        let before = PKDrawing(strokes: [strokeAbove] + wordStrokes + [strokeBelow])
        let scribble = Self.zigzagStroke(from: CGPoint(x: 104, y: 94), passLength: 52, passCount: 8, advancePerPass: 3)
        let after = PKDrawing(strokes: before.strokes + [scribble])
        let erased = try XCTUnwrap(PencilScribbleErase.drawingErasingScribble(in: after, previousDrawing: before, screenPointsPerDrawingPoint: 1))
        XCTAssertEqual(erased.strokes.map(\.renderBounds), [strokeAbove.renderBounds, strokeBelow.renderBounds])
        // One change of the history, which gives the word back on undo.
        let change = try XCTUnwrap(PencilDrawingChange(from: before, to: erased))
        XCTAssertEqual(change.reverting(erased)?.strokes.map(\.renderBounds), before.strokes.map(\.renderBounds))
    }

    func testAScribbleBesideAWordOrOnEmptyPaperStaysAsDrawn() {
        let before = PKDrawing(strokes: wordStrokes)
        let besideTheWord = Self.zigzagStroke(from: CGPoint(x: 200, y: 94), passLength: 52, passCount: 8, advancePerPass: 3)
        XCTAssertNil(PencilScribbleErase.drawingErasingScribble(in: PKDrawing(strokes: wordStrokes + [besideTheWord]), previousDrawing: before,
                                                                screenPointsPerDrawingPoint: 1))
        XCTAssertNil(PencilScribbleErase.drawingErasingScribble(in: PKDrawing(strokes: [besideTheWord]), previousDrawing: PKDrawing(),
                                                                screenPointsPerDrawingPoint: 1))
    }

    func testAHighlighterScribbleHighlightsInsteadOfErasing() {
        let before = PKDrawing(strokes: wordStrokes)
        let highlight = Self.zigzagStroke(from: CGPoint(x: 104, y: 94), passLength: 52, passCount: 8, advancePerPass: 3, ink: PKInk(.marker, color: .yellow))
        XCTAssertNil(PencilScribbleErase.drawingErasingScribble(in: PKDrawing(strokes: wordStrokes + [highlight]), previousDrawing: before,
                                                                screenPointsPerDrawingPoint: 1))
    }

    func testOnlyAStrokeJustAddedAfterTheOthersCanErase() {
        let scribble = Self.zigzagStroke(from: CGPoint(x: 104, y: 94), passLength: 52, passCount: 8, advancePerPass: 3)
        // The drawing changed otherwise as well: the history replaced it, or the lasso moved strokes.
        let before = PKDrawing(strokes: [strokeAbove] + wordStrokes)
        let notAppended = PKDrawing(strokes: wordStrokes + [scribble])
        XCTAssertNil(PencilScribbleErase.drawingErasingScribble(in: notAppended, previousDrawing: before, screenPointsPerDrawingPoint: 1))
        XCTAssertNil(PencilScribbleErase.drawingErasingScribble(in: PKDrawing(strokes: wordStrokes + [scribble]), previousDrawing: PKDrawing(strokes: wordStrokes),
                                                                screenPointsPerDrawingPoint: 0))
    }

    func testAStrokeMovedByItsTransformIsErasedWhereItShows() throws {
        // Drawn far away, then moved onto the word by the lasso: it shows under the scribble.
        let movedStroke = PKStroke(ink: PKInk(.pen, color: .black),
                                   path: PKStrokePath(controlPoints: Self.controlPoints(through: [CGPoint(x: 500, y: 500), CGPoint(x: 530, y: 505)]),
                                                      creationDate: Date(timeIntervalSince1970: 1)),
                                   transform: CGAffineTransform(translationX: -385, y: -400), mask: nil)
        let before = PKDrawing(strokes: [movedStroke, strokeBelow])
        let scribble = Self.zigzagStroke(from: CGPoint(x: 104, y: 94), passLength: 52, passCount: 8, advancePerPass: 3)
        let erased = try XCTUnwrap(PencilScribbleErase.drawingErasingScribble(in: PKDrawing(strokes: before.strokes + [scribble]), previousDrawing: before,
                                                                              screenPointsPerDrawingPoint: 1))
        XCTAssertEqual(erased.strokes.map(\.renderBounds), [strokeBelow.renderBounds])
    }

    /// The pixel eraser leaves a stroke's whole path with a mask: only what still shows counts.
    func testAScribbleTakesAStrokeCutByThePixelEraserOnlyWhereItStillShows() throws {
        // A line from x 104 to 304 of which the eraser took all but the last 60 points and a crumb at the start.
        let line = Self.stroke(through: [CGPoint(x: 104, y: 105), CGPoint(x: 304, y: 105)])
        let visibleArea = PlatformBezierPath(rect: CGRect(x: 240, y: 90, width: 80, height: 30))
        visibleArea.append(PlatformBezierPath(rect: CGRect(x: 90, y: 90, width: 20, height: 30)))
        let cutLine = PKStroke(ink: line.ink, path: line.path, transform: .identity, mask: visibleArea)
        let word = Self.stroke(through: [CGPoint(x: 130, y: 110), CGPoint(x: 150, y: 100), CGPoint(x: 170, y: 110)])
        let before = PKDrawing(strokes: [cutLine, word])

        let overTheErasedPart = Self.zigzagStroke(from: CGPoint(x: 106, y: 94), passLength: 130, passCount: 8, advancePerPass: 3)
        let withoutTheWord = try XCTUnwrap(PencilScribbleErase.drawingErasingScribble(
            in: PKDrawing(strokes: before.strokes + [overTheErasedPart]), previousDrawing: before, screenPointsPerDrawingPoint: 1))
        XCTAssertEqual(withoutTheWord.strokes.map(\.renderBounds), [cutLine.renderBounds], "The rest of the line is not under the scribble.")

        let overTheRest = Self.zigzagStroke(from: CGPoint(x: 236, y: 94), passLength: 76, passCount: 8, advancePerPass: 3)
        let withoutTheLine = try XCTUnwrap(PencilScribbleErase.drawingErasingScribble(
            in: PKDrawing(strokes: before.strokes + [overTheRest]), previousDrawing: before, screenPointsPerDrawingPoint: 1),
            "What still shows of the line is under the scribble.")
        XCTAssertEqual(withoutTheLine.strokes.map(\.renderBounds), [word.renderBounds])
    }

    /// A crumb the eraser left can be shorter than the points looked at are apart: seen from far away, those are 8 points apart.
    func testAScribbleTakesACrumbLeftByThePixelEraser() throws {
        let line = Self.stroke(through: [CGPoint(x: 104, y: 105), CGPoint(x: 304, y: 105)])
        let crumb = PKStroke(ink: line.ink, path: line.path, transform: .identity, mask: PlatformBezierPath(rect: CGRect(x: 147, y: 90, width: 3, height: 30)))
        let before = PKDrawing(strokes: [crumb])
        let overTheCrumb = Self.zigzagStroke(from: CGPoint(x: 100, y: 89), passLength: 100, passCount: 8, advancePerPass: 12)
        let without = try XCTUnwrap(PencilScribbleErase.drawingErasingScribble(in: PKDrawing(strokes: before.strokes + [overTheCrumb]), previousDrawing: before,
                                                                               screenPointsPerDrawingPoint: 0.25), "The crumb is under the scribble.")
        XCTAssertTrue(without.strokes.isEmpty)
        let overThePaper = Self.zigzagStroke(from: CGPoint(x: 170, y: 89), passLength: 132, passCount: 8, advancePerPass: 12)
        XCTAssertNil(PencilScribbleErase.drawingErasingScribble(in: PKDrawing(strokes: before.strokes + [overThePaper]), previousDrawing: before,
                                                                screenPointsPerDrawingPoint: 0.25), "Nothing shows there.")
    }

    func testAZoomedInScribbleErasesASmallWordInTheDrawing() throws {
        // At 4x, a word 5 points wide in the drawing is 20 on the screen, scribbled out by a zigzag 8 points wide in the drawing.
        let smallWord = Self.stroke(through: [CGPoint(x: 10, y: 12), CGPoint(x: 12, y: 10), CGPoint(x: 15, y: 12)])
        let before = PKDrawing(strokes: [smallWord, strokeBelow])
        let scribble = Self.zigzagStroke(from: CGPoint(x: 9, y: 9), passLength: 8, passCount: 8, advancePerPass: 0.5)
        let after = PKDrawing(strokes: before.strokes + [scribble])
        XCTAssertNil(PencilScribbleErase.drawingErasingScribble(in: after, previousDrawing: before, screenPointsPerDrawingPoint: 1),
                     "At 1x the zigzag is a tremor 8 points wide, not a scribble.")
        let erased = try XCTUnwrap(PencilScribbleErase.drawingErasingScribble(in: after, previousDrawing: before, screenPointsPerDrawingPoint: 4))
        XCTAssertEqual(erased.strokes.map(\.renderBounds), [strokeBelow.renderBounds])
    }

    /// Asked at every pen-up: a stroke that is no scribble looks at itself only, and a scribble
    /// looks closely only at the strokes its area's bounds reach (`FR-104`).
    func testOnAPageOfTwoThousandStrokesAScribbleErasesItsWordQuickly() throws {
        let pageStrokes = (0..<2000).map { strokeIndex in
            let origin = CGPoint(x: 20 + CGFloat(strokeIndex % 40) * 14, y: 200 + CGFloat(strokeIndex / 40) * 16)
            return Self.stroke(through: [origin, CGPoint(x: origin.x + 5, y: origin.y - 8), CGPoint(x: origin.x + 10, y: origin.y)])
        }
        let before = PKDrawing(strokes: pageStrokes + wordStrokes)
        let ordinaryStroke = Self.stroke(through: [CGPoint(x: 20, y: 50), CGPoint(x: 300, y: 60)])
        let scribble = Self.zigzagStroke(from: CGPoint(x: 104, y: 94), passLength: 52, passCount: 8, advancePerPass: 3)
        let withScribble = PKDrawing(strokes: before.strokes + [scribble])
        let withOrdinaryStroke = PKDrawing(strokes: before.strokes + [ordinaryStroke])
        let clock = ContinuousClock()
        var erased: PKDrawing?
        var ordinaryResult: PKDrawing?
        let scribbleDuration = clock.measure {
            erased = PencilScribbleErase.drawingErasingScribble(in: withScribble, previousDrawing: before, screenPointsPerDrawingPoint: 1)
        }
        let ordinaryDuration = clock.measure {
            ordinaryResult = PencilScribbleErase.drawingErasingScribble(in: withOrdinaryStroke, previousDrawing: before, screenPointsPerDrawingPoint: 1)
        }
        let readingStrokesDuration = clock.measure { _ = withOrdinaryStroke.strokes.last }
        XCTAssertNil(ordinaryResult)
        XCTAssertEqual(try XCTUnwrap(erased).strokes.count, 2000)
        print("SCRIBBLE-ERASE 2,000 strokes: scribble \(scribbleDuration), ordinary stroke \(ordinaryDuration), reading the strokes \(readingStrokesDuration)")
        // Limits far above the times measured (15 ms and 0.24 ms in a debug build on a loaded Mac), so that a busy machine does not fail them.
        XCTAssertLessThan(scribbleDuration, .milliseconds(250))
        XCTAssertLessThan(ordinaryDuration, .milliseconds(50))
    }

    // MARK: Strokes drawn for the tests

    private static func controlPoints(through corners: [CGPoint]) -> [PKStrokePoint] {
        let locations = corners.count == 1 ? corners : zip(corners, corners.dropFirst()).flatMap { start, end in
            let stepCount = max(1, Int(hypot(end.x - start.x, end.y - start.y).rounded(.up)))
            return (0..<stepCount).map { stepIndex in
                let fraction = CGFloat(stepIndex) / CGFloat(stepCount)
                return CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
            }
        } + [corners[corners.count - 1]]
        return locations.enumerated().map { pointIndex, location in
            PKStrokePoint(location: location, timeOffset: Double(pointIndex) * 0.004, size: CGSize(width: 2, height: 2),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
    }

    private static func stroke(through corners: [CGPoint], ink: PKInk = PKInk(.pen, color: .black)) -> PKStroke {
        PKStroke(ink: ink, path: PKStrokePath(controlPoints: controlPoints(through: corners), creationDate: Date(timeIntervalSince1970: 1)),
                 transform: .identity, mask: nil)
    }

    /// Straight passes back and forth along x, each `advancePerPass` lower.
    private static func zigzagStroke(from start: CGPoint, passLength: CGFloat, passCount: Int, advancePerPass: CGFloat,
                                     ink: PKInk = PKInk(.pen, color: .black)) -> PKStroke {
        let corners = [start] + (1...passCount).map { passIndex in
            CGPoint(x: start.x + (passIndex.isMultiple(of: 2) ? 0 : passLength), y: start.y + CGFloat(passIndex) * advancePerPass)
        }
        return stroke(through: corners, ink: ink)
    }
}
