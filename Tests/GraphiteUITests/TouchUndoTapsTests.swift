/**
 * File: TouchUndoTapsTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Undo by touch: which finger touches are a two-finger or three-finger tap (not a short scroll, a quick
 *              pinch, a slow press or a tap while the Pencil is down), the redo that waits for iPadOS's three-finger
 *              double tap, the setting's default and where it is offered.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import XCTest
import CoreGraphics
import GraphiteTestSupport
@testable import GraphiteUI

final class TouchUndoTapsTests: XCTestCase {
    private let first = 1, second = 2, third = 3

    /// Fingers that land together at `points`, follow `moves` (one list of points per step, 16 ms
    /// apart), and lift where they are after `durationSeconds` in all.
    private func observation(landingAt points: [CGPoint], moves: [[CGPoint]] = [], durationSeconds: TimeInterval = 0.12,
                             isWritingHand: Bool = false, writingHandAtLift: Bool = false,
                             isPageMoving: Bool = false) -> FingerTapObservation? {
        var tracker = FingerTapTracker<Int>()
        let start: TimeInterval = 100
        for (fingerIndex, point) in points.enumerated() {
            tracker.fingerDidLand(fingerIndex, at: point, seconds: start, isWritingHand: isWritingHand, isPageMoving: isPageMoving)
        }
        var last = points
        for step in moves {
            for (fingerIndex, point) in step.enumerated() { tracker.fingerDidMove(fingerIndex, to: point) }
            last = step
        }
        for (fingerIndex, point) in last.enumerated() {
            tracker.fingerDidLift(fingerIndex, at: point, seconds: start + durationSeconds, isWritingHand: writingHandAtLift)
        }
        return tracker.observation
    }

    private func command(landingAt points: [CGPoint], moves: [[CGPoint]] = [], durationSeconds: TimeInterval = 0.12,
                         isWritingHand: Bool = false, writingHandAtLift: Bool = false, isPageMoving: Bool = false) -> TouchUndoCommand? {
        observation(landingAt: points, moves: moves, durationSeconds: durationSeconds, isWritingHand: isWritingHand,
                    writingHandAtLift: writingHandAtLift, isPageMoving: isPageMoving).flatMap(TouchUndoTapRule.command(for:))
    }

    private let twoFingers = [CGPoint(x: 300, y: 400), CGPoint(x: 370, y: 410)]
    private let threeFingers = [CGPoint(x: 300, y: 400), CGPoint(x: 360, y: 390), CGPoint(x: 420, y: 405)]

    // MARK: What is a tap

    func testTwoFingersTappingUndoAndThreeRedo() {
        XCTAssertEqual(command(landingAt: twoFingers), .undo)
        XCTAssertEqual(command(landingAt: threeFingers), .redo)
        // A real tap drifts a point or two.
        let drifted = twoFingers.map { point in CGPoint(x: point.x + 2, y: point.y - 1.5) }
        XCTAssertEqual(command(landingAt: twoFingers, moves: [drifted]), .undo)
    }

    func testOneOrFourFingersDoNothing() {
        XCTAssertNil(command(landingAt: [CGPoint(x: 300, y: 400)]), "One finger taps the page or draws.")
        XCTAssertNil(command(landingAt: threeFingers + [CGPoint(x: 480, y: 420)]))
    }

    func testAShortTwoFingerScrollDoesNotUndo() {
        // Both fingers slide 30 points up within the time of a tap, as a quick flick of the page.
        let steps = (1...6).map { step in twoFingers.map { point in CGPoint(x: point.x, y: point.y - CGFloat(step) * 5) } }
        XCTAssertNil(command(landingAt: twoFingers, moves: steps, durationSeconds: 0.1))
        // Even a scroll of 12 points, a little past a tap's drift.
        let small = [twoFingers.map { point in CGPoint(x: point.x, y: point.y - 12) }]
        XCTAssertNil(command(landingAt: twoFingers, moves: small, durationSeconds: 0.1))
    }

    func testAQuickPinchDoesNotUndo() {
        // The fingers open 4 points each, under a tap's drift for either finger, but 8 points apart: a pinch.
        let opened = [CGPoint(x: twoFingers[0].x - 4, y: twoFingers[0].y), CGPoint(x: twoFingers[1].x + 4, y: twoFingers[1].y)]
        let observed = observation(landingAt: twoFingers, moves: [opened], durationSeconds: 0.15)
        XCTAssertNotNil(observed)
        XCTAssertLessThanOrEqual(observed?.largestFingerMovement ?? .infinity, TouchUndoTapRule.maximumFingerMovement)
        XCTAssertNil(observed.flatMap(TouchUndoTapRule.command(for:)), "A pinch that ends quickly is not a tap.")
        // Closing a little is the same.
        let closed = [CGPoint(x: twoFingers[0].x + 4, y: twoFingers[0].y), CGPoint(x: twoFingers[1].x - 4, y: twoFingers[1].y)]
        XCTAssertNil(command(landingAt: twoFingers, moves: [closed], durationSeconds: 0.15))
    }

    func testTheHandWritingWithThePencilDoesNotUndo() {
        XCTAssertNil(command(landingAt: twoFingers, isWritingHand: true), "The Pencil writing in one hand, a hand resting in the other.")
        XCTAssertNil(command(landingAt: twoFingers, writingHandAtLift: true), "The Pencil came down before the fingers lifted.")
        XCTAssertNil(command(landingAt: threeFingers, isWritingHand: true))
    }

    /// HUNT-422: a palm landing between two strokes, with the Pencil just lifted, tapped with two fingers and undid
    /// the writing. With palm rejection on, the fingers are the writing hand whenever palm rejection takes them for it.
    func testFingersAreTheWritingHandWheneverPalmRejectionTakesThemForIt() {
        XCTAssertTrue(TouchUndoTapRule.isWritingHand(isPencilTouching: true, isPalmRejectionOn: false, isPencilActive: true),
                      "The Pencil on the screen: always.")
        XCTAssertTrue(TouchUndoTapRule.isWritingHand(isPencilTouching: false, isPalmRejectionOn: true, isPencilActive: true),
                      "The Pencil hovering or just lifted, with palm rejection on: a hand resting to write.")
        XCTAssertFalse(TouchUndoTapRule.isWritingHand(isPencilTouching: false, isPalmRejectionOn: false, isPencilActive: true),
                       "With palm rejection off, a hand is fingers.")
        XCTAssertFalse(TouchUndoTapRule.isWritingHand(isPencilTouching: false, isPalmRejectionOn: true, isPencilActive: false),
                       "The Pencil away: the other hand taps.")
    }

    func testFingersStoppingAMovingPageDoNotUndo() {
        XCTAssertNil(command(landingAt: twoFingers, isPageMoving: true))
    }

    func testAPressLongerThanATapDoesNotUndo() {
        XCTAssertNil(command(landingAt: twoFingers, durationSeconds: TouchUndoTapRule.maximumDurationSeconds + 0.05))
        XCTAssertEqual(command(landingAt: twoFingers, durationSeconds: TouchUndoTapRule.maximumDurationSeconds), .undo)
    }

    func testFingersThatDoNotOverlapAreNotATwoFingerTap() {
        var tracker = FingerTapTracker<Int>()
        tracker.fingerDidLand(first, at: twoFingers[0], seconds: 10, isWritingHand: false, isPageMoving: false)
        tracker.fingerDidLift(first, at: twoFingers[0], seconds: 10.05, isWritingHand: false)
        XCTAssertTrue(tracker.hasEnded, "The first finger lifted before the second landed: two taps of one finger.")
        XCTAssertNil(tracker.observation.flatMap(TouchUndoTapRule.command(for:)))
    }

    func testTheTrackerGivesUpAsSoonAsTheFingersMoveOrPinch() {
        var tracker = FingerTapTracker<Int>()
        tracker.fingerDidLand(first, at: twoFingers[0], seconds: 10, isWritingHand: false, isPageMoving: false)
        tracker.fingerDidLand(second, at: twoFingers[1], seconds: 10.02, isWritingHand: false, isPageMoving: false)
        XCTAssertTrue(tracker.couldStillBeATap)
        tracker.fingerDidMove(first, to: CGPoint(x: twoFingers[0].x - 4, y: twoFingers[0].y))
        tracker.fingerDidMove(second, to: CGPoint(x: twoFingers[1].x + 4, y: twoFingers[1].y))
        XCTAssertFalse(tracker.couldStillBeATap, "Opening 8 points is a pinch, decided before the lift.")

        var scrolling = FingerTapTracker<Int>()
        scrolling.fingerDidLand(first, at: twoFingers[0], seconds: 10, isWritingHand: false, isPageMoving: false)
        scrolling.fingerDidLand(second, at: twoFingers[1], seconds: 10, isWritingHand: false, isPageMoving: false)
        scrolling.fingerDidMove(first, to: CGPoint(x: twoFingers[0].x, y: twoFingers[0].y - 11))
        XCTAssertFalse(scrolling.couldStillBeATap)

        var withPencil = FingerTapTracker<Int>()
        withPencil.fingerDidLand(first, at: twoFingers[0], seconds: 10, isWritingHand: true, isPageMoving: false)
        XCTAssertFalse(withPencil.couldStillBeATap)

        var fourFingers = FingerTapTracker<Int>()
        for (fingerIndex, point) in (threeFingers + [CGPoint(x: 480, y: 420)]).enumerated() {
            fourFingers.fingerDidLand(fingerIndex, at: point, seconds: 10, isWritingHand: false, isPageMoving: false)
        }
        XCTAssertFalse(fourFingers.couldStillBeATap)
    }

    func testFingersLandingOneAfterAnotherStillTap() {
        var tracker = FingerTapTracker<Int>()
        tracker.fingerDidLand(first, at: threeFingers[0], seconds: 10, isWritingHand: false, isPageMoving: false)
        tracker.fingerDidLand(second, at: threeFingers[1], seconds: 10.03, isWritingHand: false, isPageMoving: false)
        tracker.fingerDidLand(third, at: threeFingers[2], seconds: 10.05, isWritingHand: false, isPageMoving: false)
        tracker.fingerDidLift(second, at: threeFingers[1], seconds: 10.15, isWritingHand: false)
        XCTAssertFalse(tracker.hasEnded)
        XCTAssertNil(tracker.observation)
        tracker.fingerDidLift(first, at: threeFingers[0], seconds: 10.16, isWritingHand: false)
        tracker.fingerDidLift(third, at: threeFingers[2], seconds: 10.18, isWritingHand: false)
        XCTAssertEqual(tracker.observation?.peakFingerCount, 3)
        XCTAssertEqual(tracker.observation?.durationSeconds ?? 0, 0.18, accuracy: 0.0001)
        XCTAssertEqual(tracker.observation.flatMap(TouchUndoTapRule.command(for:)), .redo)
    }

    // MARK: Redo and the system's three-finger double tap

    func testARedoWaitsForASecondTapAndIsDoneAfterTheWait() {
        var hold = TouchUndoRedoHold()
        XCTAssertTrue(hold.threeFingerTapDidEnd(atSeconds: 50))
        XCTAssertFalse(hold.waitDidEnd(atSeconds: 50.1), "Too early.")
        XCTAssertTrue(hold.waitDidEnd(atSeconds: 50 + TouchUndoRedoHold.waitSeconds))
        XCTAssertFalse(hold.isHolding)
    }

    func testTheSystemsThreeFingerDoubleTapRedoesNothing() {
        var hold = TouchUndoRedoHold()
        XCTAssertTrue(hold.threeFingerTapDidEnd(atSeconds: 50))
        hold.fingersDidLand(atSeconds: 50.12)
        XCTAssertFalse(hold.waitDidEnd(atSeconds: 50.3), "The second tap took the redo back; iPadOS undoes.")
        XCTAssertFalse(hold.threeFingerTapDidEnd(atSeconds: 50.22), "The second tap of the double tap is not a redo.")
        // A three-finger tap a while later redoes again.
        XCTAssertTrue(hold.threeFingerTapDidEnd(atSeconds: 52))
        XCTAssertTrue(hold.waitDidEnd(atSeconds: 52.3))
    }

    func testFingersLandingAfterTheWaitLeaveTheNextRedoAlone() {
        var hold = TouchUndoRedoHold()
        XCTAssertTrue(hold.threeFingerTapDidEnd(atSeconds: 50))
        hold.fingersDidLand(atSeconds: 50.5)
        XCTAssertTrue(hold.threeFingerTapDidEnd(atSeconds: 50.6))
    }

    // MARK: Words and the setting

    func testTheBannerNamesTheStepWithTheToolbarsSymbols() {
        XCTAssertEqual(TouchUndoCommand.undo.title(actionName: "Drawing"), "Undo Drawing")
        XCTAssertEqual(TouchUndoCommand.redo.title(actionName: ""), "Redo")
        XCTAssertEqual(TouchUndoCommand.undo.nothingToDoTitle, "Nothing to Undo")
        XCTAssertEqual(TouchUndoCommand.undo.symbolName, "arrow.uturn.backward")
        XCTAssertEqual(TouchUndoCommand.redo.symbolName, "arrow.uturn.forward")
    }

    func testTheSettingIsOnByDefaultAndOnlyOnTheIPad() throws {
        let defaults = try IsolatedDeviceState.make(prefix: "TouchUndoTapsTests", for: self).preferences
        XCTAssertTrue(TouchUndoPreference.isOn(in: defaults, takesApplePencil: true), "On unless turned off.")
        XCTAssertFalse(TouchUndoPreference.isOn(in: defaults, takesApplePencil: false), "A phone and the Mac keep their own ways to undo.")
        defaults.set(false, forKey: TouchUndoPreference.key)
        XCTAssertFalse(TouchUndoPreference.isOn(in: defaults, takesApplePencil: true))
        defaults.set(true, forKey: TouchUndoPreference.key)
        XCTAssertTrue(TouchUndoPreference.isOn(in: defaults, takesApplePencil: true))
        XCTAssertEqual(TouchUndoPreference.key, "GraphiteTwoFingerTapUndo")
    }
}
