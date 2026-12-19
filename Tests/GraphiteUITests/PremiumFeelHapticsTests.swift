/**
 * File: PremiumFeelHapticsTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: When the premium feel haptics play: the warning as a message alert appears, and the tick of the note's
 *              view control only for a segment the person chose (Docs/Premium-feel-todo.md IOS-05 and IOS-10).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import XCTest
@testable import GraphiteUI

final class PremiumFeelHapticsTests: XCTestCase {
    func testAMessageAppearingPlaysTheWarning() {
        XCTAssertTrue(MessageAlert.playsWarning(from: nil, to: "The note could not be saved."))
    }

    func testAMessageReplacedByAnotherPlaysTheWarningAgain() {
        XCTAssertTrue(MessageAlert.playsWarning(from: "First problem.", to: "Second problem."))
    }

    func testADismissedMessageAndAnUnchangedOneStaySilent() {
        XCTAssertFalse(MessageAlert.playsWarning(from: "A problem.", to: nil))
        XCTAssertFalse(MessageAlert.playsWarning(from: "A problem.", to: "A problem."))
        XCTAssertFalse(MessageAlert.playsWarning(from: nil, to: nil))
    }

    func testTheWarningIsTheSystemsWarningFeedback() {
        XCTAssertEqual(HapticMoment.warning.feedbackKind(onPhone: true), .warning)
    }

    func testChoosingAnotherSegmentTicksAndChoosingTheMarkedOneDoesNot() {
        XCTAssertTrue(NoteViewModeControl.isChoice(of: .source, whileShowing: .livePreview))
        XCTAssertTrue(NoteViewModeControl.isChoice(of: .reading, whileShowing: .source))
        XCTAssertFalse(NoteViewModeControl.isChoice(of: .livePreview, whileShowing: .livePreview))
    }
}
