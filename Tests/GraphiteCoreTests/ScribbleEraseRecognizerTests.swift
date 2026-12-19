/**
 * File: ScribbleEraseRecognizerTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Which strokes are scribbles that erase ink, at any zoom, and which strokes a scribble covers.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */
import XCTest
import CoreGraphics
@testable import GraphiteCore

final class ScribbleEraseRecognizerTests: XCTestCase {
    // MARK: Scribbles

    func testAZigzagBackAndForthAcrossAWordIsAScribbleThatCoversTheWord() throws {
        let scribble = Self.zigzag(from: CGPoint(x: 100, y: 100), passLength: 60, passCount: 6, advancePerPass: 3, angleDegrees: 0)
        let area = try XCTUnwrap(ScribbleEraseRecognizer.scribbleArea(strokePoints: scribble, screenPointsPerDrawingPoint: 1))
        let wordUnderScribble = Self.line(from: CGPoint(x: 110, y: 106), to: CGPoint(x: 150, y: 110))
        XCTAssertTrue(area.coversMostOf(wordUnderScribble))
        let wordBelow = Self.line(from: CGPoint(x: 110, y: 160), to: CGPoint(x: 150, y: 164))
        XCTAssertFalse(area.coversMostOf(wordBelow))
    }

    func testAnUpAndDownScratchOutMovingAlongAWordIsAScribble() {
        let scratchOut = Self.zigzag(from: CGPoint(x: 50, y: 50), passLength: 20, passCount: 14, advancePerPass: 5, angleDegrees: 90)
        XCTAssertNotNil(ScribbleEraseRecognizer.scribbleArea(strokePoints: scratchOut, screenPointsPerDrawingPoint: 1))
    }

    func testADiagonalScribbleIsAScribble() {
        let scribble = Self.zigzag(from: CGPoint(x: 50, y: 50), passLength: 40, passCount: 7, advancePerPass: 4, angleDegrees: 35)
        XCTAssertNotNil(ScribbleEraseRecognizer.scribbleArea(strokePoints: scribble, screenPointsPerDrawingPoint: 1))
    }

    func testAScribbleReadsTheSameOnTheScreenAtAnyZoom() throws {
        let onScreen = Self.zigzag(from: CGPoint(x: 80, y: 80), passLength: 40, passCount: 6, advancePerPass: 3, angleDegrees: 0)
        for zoom in [0.25, 0.5, 1, 2, 4] {
            let inDrawing = onScreen.map { point in CGPoint(x: point.x / zoom, y: point.y / zoom) }
            let area = try XCTUnwrap(ScribbleEraseRecognizer.scribbleArea(strokePoints: inDrawing, screenPointsPerDrawingPoint: zoom), "zoom \(zoom)")
            XCTAssertEqual(area.margin, ScribbleEraseRecognizer.coveredMarginOnScreen / zoom, accuracy: 1e-9)
            XCTAssertTrue(area.contains(CGPoint(x: 100 / zoom, y: 87 / zoom)), "zoom \(zoom)")
        }
        // The same strokes in the drawing are too small to be a scribble once zoomed far out.
        let tiny = onScreen.map { point in CGPoint(x: point.x / 8, y: point.y / 8) }
        XCTAssertNil(ScribbleEraseRecognizer.scribbleArea(strokePoints: tiny, screenPointsPerDrawingPoint: 1))
    }

    // MARK: Strokes that are not scribbles

    func testLinesCirclesSpiralsAndShortZigzagsAreNotScribbles() {
        let notScribbles: [(String, [CGPoint])] = [
            ("line", Self.line(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 200, y: 30))),
            ("circle", Self.circle(center: CGPoint(x: 100, y: 100), radius: 40, turns: 1)),
            ("spiral", Self.spiral(center: CGPoint(x: 100, y: 100), turns: 4)),
            ("check mark", Self.zigzag(from: CGPoint(x: 0, y: 0), passLength: 40, passCount: 2, advancePerPass: 20, angleDegrees: 60)),
            ("W", Self.zigzag(from: CGPoint(x: 0, y: 0), passLength: 40, passCount: 4, advancePerPass: 15, angleDegrees: 90)),
            ("tremor", Self.zigzag(from: CGPoint(x: 0, y: 0), passLength: 4, passCount: 10, advancePerPass: 0.5, angleDegrees: 0)),
            ("cursive loops", Self.cursiveLoops(from: CGPoint(x: 0, y: 100), loopCount: 6, height: 24)),
            ("wave", Self.wave(from: CGPoint(x: 0, y: 100), length: 300, amplitude: 15, wavelength: 40))
        ]
        for (name, points) in notScribbles {
            XCTAssertNil(ScribbleEraseRecognizer.scribbleArea(strokePoints: points, screenPointsPerDrawingPoint: 1), name)
        }
    }

    func testTooFewPointsOrNoZoomIsNoScribble() {
        XCTAssertNil(ScribbleEraseRecognizer.scribbleArea(strokePoints: [CGPoint(x: 1, y: 1)], screenPointsPerDrawingPoint: 1))
        let scribble = Self.zigzag(from: .zero, passLength: 60, passCount: 6, advancePerPass: 3, angleDegrees: 0)
        XCTAssertNil(ScribbleEraseRecognizer.scribbleArea(strokePoints: scribble, screenPointsPerDrawingPoint: 0))
    }

    // MARK: The area

    func testAStrokeIsCoveredWhenMostOfItLiesInsideTheArea() throws {
        let scribble = Self.zigzag(from: CGPoint(x: 0, y: 0), passLength: 100, passCount: 8, advancePerPass: 5, angleDegrees: 0)
        let area = try XCTUnwrap(ScribbleEraseRecognizer.scribbleArea(strokePoints: scribble, screenPointsPerDrawingPoint: 1))
        // The area spans x 0...100 and y 0...40; the margin adds 4 points.
        XCTAssertTrue(area.coversMostOf(Self.line(from: CGPoint(x: 20, y: 20), to: CGPoint(x: 140, y: 20))), "70 % inside")
        XCTAssertFalse(area.coversMostOf(Self.line(from: CGPoint(x: 60, y: 20), to: CGPoint(x: 160, y: 20))), "44 % inside")
        XCTAssertFalse(area.coversMostOf([]))
        XCTAssertTrue(area.contains(CGPoint(x: 102, y: 20)), "within the margin")
        XCTAssertFalse(area.contains(CGPoint(x: 106, y: 20)), "beyond the margin")
    }

    func testTheHullOfASquareWithPointsInsideIsItsFourCornersCounterclockwise() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 5, y: 5), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10), CGPoint(x: 3, y: 7)]
        XCTAssertEqual(ScribbleEraseRecognizer.convexHull(of: points),
                       [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10)])
    }

    func testAScribbleAlongOneLineCoversThatLineWithinItsMargin() {
        let area = ScribbleArea(hullCorners: [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 0)],
                                bounds: CGRect(x: 0, y: 0, width: 50, height: 0), margin: 3)
        XCTAssertTrue(area.contains(CGPoint(x: 25, y: 2)))
        XCTAssertFalse(area.contains(CGPoint(x: 25, y: 4)))
    }

    func testResamplingSpacesPointsEvenlyAlongTheLine() {
        let samples = ScribbleEraseRecognizer.resampled([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 5)], spacing: 2)
        XCTAssertEqual(samples.count, 9)
        for (sample, next) in zip(samples, samples.dropFirst()) {
            XCTAssertLessThanOrEqual(hypot(next.x - sample.x, next.y - sample.y), 2 + 1e-9)
        }
        XCTAssertEqual(samples.last, CGPoint(x: 10, y: 5))
    }

    // MARK: Strokes drawn for the tests, a point every point of their length

    /// Straight passes back and forth along `angleDegrees`, each one `advancePerPass` further across.
    static func zigzag(from start: CGPoint, passLength: Double, passCount: Int, advancePerPass: Double, angleDegrees: Double) -> [CGPoint] {
        let angle = angleDegrees * .pi / 180
        let along = CGVector(dx: cos(angle), dy: sin(angle))
        let across = CGVector(dx: -sin(angle), dy: cos(angle))
        var corners = [start]
        for passIndex in 1...passCount {
            let alongDistance = passIndex.isMultiple(of: 2) ? 0 : passLength
            let acrossDistance = Double(passIndex) * advancePerPass
            corners.append(CGPoint(x: start.x + along.dx * alongDistance + across.dx * acrossDistance,
                                   y: start.y + along.dy * alongDistance + across.dy * acrossDistance))
        }
        return zip(corners, corners.dropFirst()).flatMap { start, end in line(from: start, to: end).dropLast() } + [corners[corners.count - 1]]
    }

    static func line(from start: CGPoint, to end: CGPoint) -> [CGPoint] {
        let length = hypot(end.x - start.x, end.y - start.y)
        let stepCount = max(1, Int(length.rounded(.up)))
        return (0...stepCount).map { stepIndex in
            let fraction = Double(stepIndex) / Double(stepCount)
            return CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
        }
    }

    static func circle(center: CGPoint, radius: Double, turns: Double) -> [CGPoint] {
        let stepCount = Int(2 * .pi * radius * turns)
        return (0...stepCount).map { stepIndex in
            let angle = 2 * .pi * turns * Double(stepIndex) / Double(stepCount)
            return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }
    }

    static func spiral(center: CGPoint, turns: Double) -> [CGPoint] {
        (0...2000).map { stepIndex in
            let fraction = Double(stepIndex) / 2000
            let angle = 2 * .pi * turns * fraction
            let radius = 8 + 50 * fraction
            return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }
    }

    /// Joined loops, as a cursive "llll" or "eeee" is written: each a turn of a circle moving on.
    static func cursiveLoops(from start: CGPoint, loopCount: Int, height: Double) -> [CGPoint] {
        let radius = height / 2
        let stepCount = loopCount * 120
        return (0...stepCount).map { stepIndex in
            let angle = 2 * .pi * Double(stepIndex) / 120
            return CGPoint(x: start.x + Double(stepIndex) / 120 * height * 0.8 - radius * sin(angle),
                           y: start.y - radius + radius * cos(angle))
        }
    }

    static func wave(from start: CGPoint, length: Double, amplitude: Double, wavelength: Double) -> [CGPoint] {
        (0...Int(length)).map { step in
            CGPoint(x: start.x + Double(step), y: start.y + amplitude * sin(2 * .pi * Double(step) / wavelength))
        }
    }
}
