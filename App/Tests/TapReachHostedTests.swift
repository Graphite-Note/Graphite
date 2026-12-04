/**
 * File: TapReachHostedTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The iPad's note takes a finger's tap a little outside a task's checkbox and a heading's fold chevron, as the
 *              phone's does, and holds a Pencil or pointer to the exact target.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteCore
@testable import GraphiteUI

/// Docs/iPad-interaction-todo.md, section 2, in the hosted workspace's own text view, with touches sent through UIKit's event
/// path as the screen sends them.
@MainActor
final class TapReachHostedTests: XCTestCase {
    private static let note = "# Tasks\n\nText before the list.\n\n- [ ] first task\n- [ ] second task\n"
    /// How far left of the drawn checkbox the tap lands: in the margin, inside the phone's reach of 20 points.
    private static let pointsLeftOfTheCheckbox: CGFloat = 15

    private struct SynthesizedTouchesUnavailable: Error {}

    /// Touches are made through IOKit's digitizer events, which the simulator has.
    private func requireTouches() throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { throw SynthesizedTouchesUnavailable() }
    }

    /// A point `pointsLeft` left of the first task's drawn checkbox, in the window.
    private func pointBesideTheFirstCheckbox(of note: HostedNoteEditor, pointsLeft: CGFloat) throws -> CGPoint {
        let source = note.editor.text as NSString
        let marker = source.range(of: "[ ]")
        let drawn = PhoneTapTargets.drawnCheckbox(inMarkup: try note.rect(of: marker))
        return note.windowPoint(CGPoint(x: drawn.minX - pointsLeft, y: drawn.midY))
    }

    private func tap(at point: CGPoint, in window: UIWindow, touchType: UITouch.TouchType) async {
        await SynthesizedTouches(window: window, touchType: touchType).move(paths: [(point, point)], steps: 1, stepSeconds: 0.03, holdSeconds: 0.05)
    }

    func testAFingersTapInTheMarginBesideACheckboxTicksItOnTheIPad() async throws {
        try requireTouches()
        let note = try await HostedNoteEditor.open(Self.note, for: self)
        let point = try pointBesideTheFirstCheckbox(of: note, pointsLeft: Self.pointsLeftOfTheCheckbox)
        await tap(at: point, in: note.window, touchType: .direct)
        try await waitUntil("the first task is ticked") { note.session.text.contains("- [x] first task") }
        XCTAssertTrue(note.session.text.contains("- [ ] second task"), "Only the task beside the tap.")
    }

    func testAPencilsTapInTheSameMarginTicksNothing() async throws {
        try requireTouches()
        XCTAssertTrue(SynthesizedTouches.canMakePencilTouches, "UIKit lets a made touch be marked as Apple Pencil's.")
        let note = try await HostedNoteEditor.open(Self.note, for: self)
        let point = try pointBesideTheFirstCheckbox(of: note, pointsLeft: Self.pointsLeftOfTheCheckbox)
        await tap(at: point, in: note.window, touchType: .pencil)
        // A tap that ticks a task replaces its characters before the touch ends, so there is nothing to wait for.
        XCTAssertEqual(note.session.text, Self.note, "A Pencil names its point exactly.")
    }

    func testAFingersTapOnTheCheckboxItselfStillTicksItAndAPencilsToo() async throws {
        try requireTouches()
        XCTAssertTrue(SynthesizedTouches.canMakePencilTouches, "UIKit lets a made touch be marked as Apple Pencil's.")
        let note = try await HostedNoteEditor.open(Self.note, for: self)
        await tap(at: try pointBesideTheFirstCheckbox(of: note, pointsLeft: -4), in: note.window, touchType: .pencil)
        try await waitUntil("the first task is ticked by the Pencil on its box") { note.session.text.contains("- [x] first task") }
    }

    func testTheTrackerTakesTheLastTouchAndOnlyAFingerReachesPastTheDrawingOnAnIPad() async throws {
        let tracker = TapInputTracker(isPhone: false)
        XCTAssertFalse(tracker.usesFingertipAreas, "No touch yet.")
        tracker.record(.finger)
        XCTAssertTrue(tracker.usesFingertipAreas)
        tracker.record(.pencil)
        XCTAssertFalse(tracker.usesFingertipAreas)
        tracker.record(.pointer)
        XCTAssertFalse(tracker.usesFingertipAreas)
        let phone = TapInputTracker(isPhone: true)
        phone.record(.pencil)
        XCTAssertTrue(phone.usesFingertipAreas, "A phone gives every tap its reach.")
    }

    func testTheEditorsTrackerFollowsTheLastTouch() async throws {
        let note = try await HostedNoteEditor.open(Self.note, for: self)
        let coordinator = try XCTUnwrap(note.coordinator)
        XCTAssertEqual(coordinator.tapInput.usesFingertipAreas, UIDevice.current.userInterfaceIdiom == .phone, "Before any touch.")
        let point = try pointBesideTheFirstCheckbox(of: note, pointsLeft: Self.pointsLeftOfTheCheckbox)
        try requireTouches()
        await tap(at: point, in: note.window, touchType: .direct)
        XCTAssertEqual(coordinator.tapInput.lastInput, .finger)
    }

    func testAFoldChevronTakesAFingerOutsideItsFrameAndHoldsAPencilOrPointerToIt() {
        let button = OutsetHitButton(frame: CGRect(x: 0, y: 0, width: 28, height: 28))
        button.hitOutset = UIEdgeInsets(top: PhoneTapTargets.chevronVerticalReach, left: PhoneTapTargets.chevronLeadingReach,
                                        bottom: PhoneTapTargets.chevronVerticalReach, right: PhoneTapTargets.chevronTrailingReach)
        let inTheMargin = CGPoint(x: -10, y: -6)
        button.keepsExactFrameForPrecisionInputs = true
        XCTAssertTrue(button.contains(inTheMargin, touchedBy: .finger), "On an iPad a finger reaches the margin.")
        XCTAssertTrue(button.contains(inTheMargin, touchedBy: nil), "An unknown touch is taken for a finger's.")
        XCTAssertFalse(button.contains(inTheMargin, touchedBy: .pencil))
        XCTAssertFalse(button.contains(inTheMargin, touchedBy: .pointer))
        XCTAssertTrue(button.contains(CGPoint(x: 14, y: 14), touchedBy: .pencil), "Its own frame is its target for every touch.")
        button.keepsExactFrameForPrecisionInputs = false
        XCTAssertTrue(button.contains(inTheMargin, touchedBy: .pencil), "A phone gives every touch the reach.")
    }
}
#endif
