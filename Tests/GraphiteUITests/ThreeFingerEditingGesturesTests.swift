/**
 * File: ThreeFingerEditingGesturesTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: When iPadOS's three-finger editing gestures may begin in notes, PDFs and drawings: the setting, and a
 *              hand resting while Apple Pencil writes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */
import XCTest
@testable import GraphiteUI

/// HUNT-422: a hand resting while Apple Pencil writes double-tapped with three fingers and undid the writing.
final class ThreeFingerEditingGesturesTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName = ""

    override func setUp() {
        suiteName = "ThreeFingerEditingGesturesTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testTheGesturesAreOnUntilTurnedOffInSettingsUnderAKeyThatStays() {
        XCTAssertEqual(ThreeFingerEditingGestures.preferenceKey, "GraphiteThreeFingerEditingGestures", "A renamed key loses the choice made.")
        XCTAssertTrue(ThreeFingerEditingGestures.isTurnedOn(in: defaults), "On by default, as in every app.")
        defaults.set(false, forKey: ThreeFingerEditingGestures.preferenceKey)
        XCTAssertFalse(ThreeFingerEditingGestures.isTurnedOn(in: defaults))
        defaults.set(true, forKey: ThreeFingerEditingGestures.preferenceKey)
        XCTAssertTrue(ThreeFingerEditingGestures.isTurnedOn(in: defaults))
    }

    func testTurnedOffNoViewOfANotePDFOrDrawingLetsThemBegin() {
        for isFirstResponder in [true, false] {
            for isHandResting in [true, false] {
                XCTAssertFalse(ThreeFingerEditingGestures.allowsGestures(isTurnedOn: false, isFirstResponder: isFirstResponder,
                                                                         isHandResting: isHandResting))
            }
        }
    }

    func testWhileThePencilWritesTheViewsAroundTheFocusedOneRefuseAHand() {
        XCTAssertFalse(ThreeFingerEditingGestures.allowsGestures(isTurnedOn: true, isFirstResponder: false, isHandResting: true),
                       "A hand resting while the Pencil writes never undoes.")
        XCTAssertTrue(ThreeFingerEditingGestures.allowsGestures(isTurnedOn: true, isFirstResponder: false, isHandResting: false),
                      "With the Pencil away, three fingers undo.")
    }

    func testTheFocusedViewAnswersOnlyTheSettingWhichTheSystemKeeps() {
        // UIKit hands the first responder's own answer to the system when the first responder changes, as the Pencil
        // begins a stroke; the Pencil's moment must not stay there.
        XCTAssertTrue(ThreeFingerEditingGestures.allowsGestures(isTurnedOn: true, isFirstResponder: true, isHandResting: true))
    }

    func testAHandIsTheWritingOneByPalmRejectionsOwnRule() {
        // The views ask palm rejection's rule, which a page's taps, scrolling and zooming follow too.
        XCTAssertTrue(PalmRejection.isHandResting(isPalmRejectionOn: true, isWriting: true, isPencilActive: true))
        XCTAssertFalse(PalmRejection.isHandResting(isPalmRejectionOn: false, isWriting: true, isPencilActive: true),
                       "With palm rejection off, a hand is fingers.")
        var activity = PencilActivityState()
        activity.pencilDidTouch(at: 50)
        activity.pencilDidLift(at: 51)
        XCTAssertTrue(activity.isActive(at: 51.5), "A palm landing between two strokes is the writing hand.")
    }
}
