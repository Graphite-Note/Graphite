/**
 * File: HistoryCanvasScribbleEraseHostedTests.swift
 * -------------------------------------------------
 * Layer: Tests
 * Description: A canvas that reports a scribble over ink gives its owner one change that erases the ink, and shows it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */
#if os(iOS)
import XCTest
import PencilKit
import UIKit
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class HistoryCanvasScribbleEraseHostedTests: XCTestCase {
    func testAScribbleOverAWordIsRecordedAsOneChangeThatErasesTheWordAndUndoesWhole() throws {
        let canvas = HistoryCanvasView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        let word = Self.stroke(through: [CGPoint(x: 110, y: 110), CGPoint(x: 120, y: 100), CGPoint(x: 140, y: 110)])
        let otherLine = Self.stroke(through: [CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 300)])
        let before = PKDrawing(strokes: [word, otherLine])
        canvas.drawing = before
        canvas.recordedDrawing = before
        canvas.drawing = PKDrawing(strokes: before.strokes + [Self.scribble(from: CGPoint(x: 104, y: 94))])

        let recorded = canvas.drawingAfterShapeRecognition(shapeToolIsOn: true)

        XCTAssertEqual(recorded.strokes.map(\.renderBounds), [otherLine.renderBounds], "The word and the scribble go; the shape tool makes nothing of the scribble.")
        XCTAssertEqual(canvas.drawing.strokes.map(\.renderBounds), [otherLine.renderBounds], "The canvas shows what it recorded.")
        let change = try XCTUnwrap(canvas.changeSinceRecorded(to: recorded))
        XCTAssertNil(change.appendedStrokeIndex)
        XCTAssertEqual(change.reverting(recorded)?.strokes.map(\.renderBounds), before.strokes.map(\.renderBounds), "One Undo gives the word back, without the scribble.")
    }

    func testScribbleToEraseIsOnUntilTurnedOff() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "HistoryCanvasScribbleEraseHostedTests"))
        defaults.removePersistentDomain(forName: "HistoryCanvasScribbleEraseHostedTests")
        XCTAssertTrue(ScribbleErasePreference.isOn(in: defaults))
        GraphitePreferences(defaults: defaults).erasesByScribbling = false
        XCTAssertFalse(ScribbleErasePreference.isOn(in: defaults))
        defaults.removePersistentDomain(forName: "HistoryCanvasScribbleEraseHostedTests")
    }

    // MARK: Strokes drawn for the tests

    private static func stroke(through corners: [CGPoint]) -> PKStroke {
        let locations = zip(corners, corners.dropFirst()).flatMap { start, end in
            let stepCount = max(1, Int(hypot(end.x - start.x, end.y - start.y).rounded(.up)))
            return (0..<stepCount).map { stepIndex in
                let fraction = CGFloat(stepIndex) / CGFloat(stepCount)
                return CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
            }
        } + [corners[corners.count - 1]]
        let points = locations.enumerated().map { pointIndex, location in
            PKStrokePoint(location: location, timeOffset: Double(pointIndex) * 0.004, size: CGSize(width: 2, height: 2),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1)),
                        transform: .identity, mask: nil)
    }

    /// Eight passes back and forth, 52 points wide, each 3 points lower.
    private static func scribble(from start: CGPoint) -> PKStroke {
        stroke(through: [start] + (1...8).map { passIndex in
            CGPoint(x: start.x + (passIndex.isMultiple(of: 2) ? 0 : 52), y: start.y + CGFloat(passIndex) * 3)
        })
    }
}
#endif
