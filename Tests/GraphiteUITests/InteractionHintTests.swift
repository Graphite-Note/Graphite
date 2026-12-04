/**
 * File: InteractionHintTests.swift
 * --------------------------------
 * Layer: UI tests
 * Description: The rules of the iPad's hints: once ever, one a session, none while Apple Pencil writes or a key is
 *              typed, iPad only, shown again from Settings; the hints' words; and where a hint's card goes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class InteractionHintTests: XCTestCase {
    private let clock = ManualClock(startingAt: .seconds(1_000))

    private func makeCoordinator(isIPad: Bool = true) throws -> InteractionHintCoordinator {
        let state = try IsolatedDeviceState.make(prefix: "InteractionHintTests", for: self)
        return InteractionHintCoordinator(defaults: state.preferences, isIPad: isIPad, clock: clock)
    }

    // MARK: Once, one a session, iPad only

    func testEachHintShowsOnceEver() throws {
        let coordinator = try makeCoordinator()
        XCTAssertTrue(coordinator.canShow(.pencilDrawsHere))
        coordinator.didShow(.pencilDrawsHere)
        XCTAssertFalse(coordinator.canShow(.pencilDrawsHere))
        XCTAssertEqual(coordinator.shownHints, [.pencilDrawsHere])
    }

    func testTheShownHintsOutliveTheApp() throws {
        let state = try IsolatedDeviceState.make(prefix: "InteractionHintTests", for: self)
        InteractionHintCoordinator(defaults: state.preferences, isIPad: true).didShow(.keyboardShortcuts)
        let nextLaunch = InteractionHintCoordinator(defaults: state.preferences, isIPad: true)
        XCTAssertEqual(nextLaunch.shownHints, [.keyboardShortcuts])
        XCTAssertNil(nextLaunch.hintShownThisSession, "A new session: another hint may show.")
        XCTAssertTrue(nextLaunch.canShow(.pencilWritesOnPages))
        XCTAssertFalse(nextLaunch.canShow(.keyboardShortcuts))
    }

    func testOnlyOneHintShowsInASession() throws {
        let coordinator = try makeCoordinator()
        coordinator.didShow(.pencilDrawsHere)
        for hint in InteractionHint.allCases { XCTAssertFalse(coordinator.canShow(hint), "\(hint) waits for the next session.") }
    }

    func testAHintTheNextSessionShowsStillHasItsTurn() throws {
        let state = try IsolatedDeviceState.make(prefix: "InteractionHintTests", for: self)
        let first = InteractionHintCoordinator(defaults: state.preferences, isIPad: true)
        first.didShow(.pencilDrawsHere)
        XCTAssertFalse(first.canShow(.pointerPreviewsLinks))
        let second = InteractionHintCoordinator(defaults: state.preferences, isIPad: true)
        XCTAssertTrue(second.canShow(.pointerPreviewsLinks))
    }

    func testAPhoneAndTheMacShowNoHint() throws {
        let coordinator = try makeCoordinator(isIPad: false)
        for hint in InteractionHint.allCases { XCTAssertFalse(coordinator.canShow(hint)) }
    }

    func testAPersonWhoUsedWhatAHintTeachesNeverSeesIt() throws {
        let coordinator = try makeCoordinator()
        coordinator.didLearn(.pointerPreviewsLinks)
        XCTAssertFalse(coordinator.canShow(.pointerPreviewsLinks))
        XCTAssertNil(coordinator.hintShownThisSession, "Learning shows nothing, so the session's one hint is still free.")
        XCTAssertTrue(coordinator.canShow(.keyboardShortcuts))
    }

    func testShowHintsAgainBringsEveryHintBackTheFirstAtOnce() throws {
        let coordinator = try makeCoordinator()
        coordinator.didShow(.pencilDrawsHere)
        coordinator.didLearn(.keyboardShortcuts)
        coordinator.showAgain()
        XCTAssertTrue(coordinator.shownHints.isEmpty)
        for hint in InteractionHint.allCases { XCTAssertTrue(coordinator.canShow(hint), "\(hint) may show once more, with no wait for another session.") }
    }

    // MARK: Never while writing or typing

    func testNoHintWhileThePencilIsDownOrJustLifted() throws {
        let coordinator = try makeCoordinator()
        coordinator.pencilDidTouch()
        XCTAssertFalse(coordinator.canShow(.pencilWritesOnPages), "A stroke is down.")
        coordinator.pencilDidLift()
        clock.advance(by: .seconds(InteractionHintActivity.pencilLingeringSeconds - 0.1))
        XCTAssertFalse(coordinator.canShow(.pencilWritesOnPages), "The next word of the same line is coming.")
        clock.advance(by: .seconds(0.2))
        XCTAssertTrue(coordinator.canShow(.pencilWritesOnPages))
    }

    func testNoHintWhileAKeyboardTypes() throws {
        let coordinator = try makeCoordinator()
        coordinator.typingDidHappen()
        XCTAssertFalse(coordinator.canShow(.keyboardShortcuts))
        XCTAssertTrue(coordinator.isPending(.keyboardShortcuts), "It waits for the quiet and tries again.")
        clock.advance(by: .seconds(InteractionHintActivity.typingLingeringSeconds - 0.1))
        XCTAssertFalse(coordinator.canShow(.keyboardShortcuts))
        clock.advance(by: .seconds(0.2))
        XCTAssertTrue(coordinator.canShow(.keyboardShortcuts))
    }

    func testThePencilTouchingMarksThePencilSeenForTheFirstPDF() throws {
        let coordinator = try makeCoordinator()
        XCTAssertFalse(coordinator.hasSeenPencil)
        coordinator.pencilDidTouch()
        XCTAssertTrue(coordinator.hasSeenPencil)
    }

    // MARK: The hints' words

    func testTheFourHintsHaveAShortTitleAndOneSentence() {
        XCTAssertEqual(InteractionHint.allCases.count, 4)
        for hint in InteractionHint.allCases {
            XCTAssertFalse(hint.title.isEmpty)
            XCTAssertLessThanOrEqual(hint.title.count, 24, "\(hint) is a title, not a sentence.")
            let message = hint.message()
            XCTAssertTrue(message.hasSuffix("."), "\(hint) is one sentence.")
            XCTAssertEqual(message.filter { $0 == "." }.count, 1, "\(hint) is one sentence.")
        }
    }

    func testThePencilHintNamesTheSqueezeOnlyWhileSqueezeDraws() {
        let both = InteractionHint.pencilDrawsHere.message(pencilActions: InteractionHintPencilActions(doubleTapStartsDrawing: true, squeezeStartsDrawing: true))
        let tapOnly = InteractionHint.pencilDrawsHere.message(pencilActions: InteractionHintPencilActions(doubleTapStartsDrawing: true, squeezeStartsDrawing: false))
        XCTAssertTrue(both.contains("squeeze"))
        XCTAssertFalse(tapOnly.contains("queeze"))
        XCTAssertTrue(tapOnly.contains("Double-tap"))
        XCTAssertFalse(InteractionHintPencilActions(doubleTapStartsDrawing: false, squeezeStartsDrawing: true).hasGesture,
                       "A Pencil whose double tap is ignored has nothing to teach.")
    }

    // MARK: The passing pointer and the resting Pencil

    func testAPointerThatLeavesALinkBeforeItsCardShowedIsToldAboutResting() {
        var passOver = InteractionHintLinkPassOver()
        let link = CGRect(x: 100, y: 200, width: 80, height: 20)
        XCTAssertNil(passOver.pointerMoved(overLinkAt: link, isCardShown: false))
        XCTAssertEqual(passOver.pointerMoved(overLinkAt: nil, isCardShown: false), .passedOver(frame: link))
        XCTAssertNil(passOver.pointerMoved(overLinkAt: nil, isCardShown: false), "Once per pass.")
    }

    func testAPointerThatSawTheCardNeedsNoHint() {
        var passOver = InteractionHintLinkPassOver()
        let link = CGRect(x: 100, y: 200, width: 80, height: 20)
        XCTAssertNil(passOver.pointerMoved(overLinkAt: link, isCardShown: true))
        XCTAssertEqual(passOver.pointerMoved(overLinkAt: nil, isCardShown: true), .sawPreview)
        var restedThenLeft = InteractionHintLinkPassOver()
        _ = restedThenLeft.pointerMoved(overLinkAt: link, isCardShown: false)
        XCTAssertEqual(restedThenLeft.pointerMoved(overLinkAt: nil, isCardShown: true), .sawPreview, "The card showed while the pointer rested, then it moved away.")
    }

    func testThePencilRestsWhenItDriftsLessThanTheToleranceOnly() {
        var detector = InteractionHintRestDetector()
        XCTAssertTrue(detector.hover(to: CGPoint(x: 100, y: 100)), "A first hover starts the wait.")
        XCTAssertFalse(detector.hover(to: CGPoint(x: 104, y: 103)), "A tremor does not start it again.")
        XCTAssertTrue(detector.hover(to: CGPoint(x: 140, y: 100)), "A move across the page does.")
        detector.reset()
        XCTAssertTrue(detector.hover(to: CGPoint(x: 140, y: 101)))
        XCTAssertEqual(InteractionHintRestDetector.restSeconds, 0.6)
    }

    // MARK: Where the card goes

    private let page = CGRect(x: 0, y: 0, width: 820, height: 1_180)
    private let cardSize = CGSize(width: 320, height: 130)

    private func assertWellPlaced(_ frame: CGRect, anchor: CGRect, in container: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(container.contains(frame), "Inside the page: \(frame)", file: file, line: line)
        XCTAssertFalse(frame.intersects(anchor), "Never over the point: \(frame) \(anchor)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minY, container.minY + InteractionHintPlacement.reservedTopHeight,
                                    "Never over the page's top lines: \(frame)", file: file, line: line)
    }

    func testTheCardGoesBelowThePointWhenThereIsRoom() {
        let anchor = CGRect(x: 380, y: 400, width: 44, height: 44)
        let frame = InteractionHintPlacement.frame(for: cardSize, anchor: anchor, in: page)
        assertWellPlaced(frame, anchor: anchor, in: page)
        XCTAssertGreaterThan(frame.minY, anchor.maxY)
    }

    func testTheCardNeverCoversTheTopLinesOrThePointWhereverThePencilRests() {
        for y in stride(from: CGFloat(0), through: 1_136, by: 40) {
            for x in stride(from: CGFloat(0), through: 776, by: 80) {
                let anchor = CGRect(x: x, y: y, width: 44, height: 44)
                let frame = InteractionHintPlacement.frame(for: cardSize, anchor: anchor, in: page)
                XCTAssertGreaterThanOrEqual(frame.minY, page.minY + InteractionHintPlacement.reservedTopHeight, "At \(anchor): \(frame)")
                XCTAssertTrue(page.contains(frame), "At \(anchor): \(frame)")
                // Resting in the top lines is the one case where the point itself sits under the reserved band.
                XCTAssertFalse(frame.intersects(anchor), "At \(anchor): \(frame)")
            }
        }
    }

    func testTheCardGoesBesideOrAboveNearTheBottomEdge() {
        let anchor = CGRect(x: 380, y: 1_100, width: 44, height: 44)
        let frame = InteractionHintPlacement.frame(for: cardSize, anchor: anchor, in: page)
        assertWellPlaced(frame, anchor: anchor, in: page)
    }

    func testAHintAboutNoPointSitsAtTheBottomCenter() {
        let frame = InteractionHintPlacement.bottomFrame(for: cardSize, in: page, bottomInset: 20)
        XCTAssertEqual(frame.midX, page.midX)
        XCTAssertEqual(frame.maxY, page.maxY - 20 - InteractionHintPlacement.gap)
        XCTAssertGreaterThan(frame.minY, page.minY + InteractionHintPlacement.reservedTopHeight)
    }

    func testTheCardIsNarrowerInANarrowWindow() {
        XCTAssertEqual(InteractionHintPlacement.width(in: page), InteractionHintPlacement.maximumWidth)
        XCTAssertEqual(InteractionHintPlacement.width(in: CGRect(x: 0, y: 0, width: 300, height: 600)), 276)
    }
}
