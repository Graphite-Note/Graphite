/**
 * File: ControlExplanationTests.swift
 * -----------------------------------
 * Layer: UI tests
 * Description: The words that explain the main buttons, where a button's bubble goes, and the steps of the
 *              getting-started tour on each device.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteUI

final class ControlExplanationTests: XCTestCase {
    // MARK: The words

    func testEveryExplanationHasANameAndOneSentenceThatEndsWithAFullStop() {
        for explanation in ControlExplanation.all {
            XCTAssertFalse(explanation.title.isEmpty)
            XCTAssertTrue(explanation.detail.hasSuffix("."), explanation.title)
            XCTAssertLessThanOrEqual(explanation.detail.count, 110, "\(explanation.title) is too long to read under a finger")
            XCTAssertTrue(explanation.helpText.hasPrefix(explanation.title), explanation.title)
        }
        XCTAssertEqual(Set(ControlExplanation.all.map(\.title)).count, ControlExplanation.all.count, "two buttons share a name")
    }

    func testTheThreeViewsAreExplainedByTheirNames() {
        XCTAssertEqual(ControlExplanation.viewMode(.reading).title, "Reading")
        XCTAssertEqual(ControlExplanation.viewMode(.livePreview).title, "Live Preview")
        XCTAssertEqual(ControlExplanation.viewMode(.source).title, "Source")
        for segment in NoteViewModeSegment.all {
            XCTAssertEqual(ControlExplanation.viewMode(segment.mode).title, segment.title, "the bubble names the segment as VoiceOver does")
        }
    }

    // MARK: Where the bubble goes

    private let phoneSafeArea = CGRect(x: 0, y: 62, width: 402, height: 874 - 62 - 34)
    private let bodySize = CGSize(width: 260, height: 70)

    func testABubbleForATopBarButtonGoesBelowItWithItsArrowAtTheButton() {
        let button = CGRect(x: 300, y: 66, width: 44, height: 44)
        let layout = ControlExplanationPlacement.layout(bodySize: bodySize, anchor: button, safeArea: phoneSafeArea)
        XCTAssertTrue(layout.pointsUp)
        XCTAssertGreaterThanOrEqual(layout.frame.minY, button.maxY)
        XCTAssertFalse(layout.frame.intersects(button))
        XCTAssertEqual(layout.frame.minX + layout.arrowMidX, button.midX, accuracy: 0.5, "the arrow points at the button's middle")
    }

    func testABubbleForABottomBarButtonGoesAboveIt() {
        let button = CGRect(x: 338, y: 790, width: 48, height: 48)
        let layout = ControlExplanationPlacement.layout(bodySize: bodySize, anchor: button, safeArea: phoneSafeArea)
        XCTAssertFalse(layout.pointsUp)
        XCTAssertLessThanOrEqual(layout.frame.maxY, button.minY)
        XCTAssertFalse(layout.frame.intersects(button))
    }

    func testABubbleNeverLeavesTheScreenAndItsArrowStaysOffTheRoundedCorners() {
        let safeArea = phoneSafeArea
        for x in stride(from: CGFloat(0), through: 402 - 44, by: 22) {
            for y in [CGFloat(66), 400, 790] {
                let button = CGRect(x: x, y: y, width: 44, height: 44)
                let layout = ControlExplanationPlacement.layout(bodySize: bodySize, anchor: button, safeArea: safeArea)
                XCTAssertTrue(safeArea.insetBy(dx: ControlExplanationPlacement.margin - 0.5, dy: 0).contains(layout.frame), "\(button)")
                XCTAssertGreaterThanOrEqual(layout.arrowMidX, ControlExplanationPlacement.cornerKeepOut)
                XCTAssertLessThanOrEqual(layout.arrowMidX, layout.frame.width - ControlExplanationPlacement.cornerKeepOut)
                XCTAssertFalse(layout.frame.intersects(button), "\(button)")
            }
        }
    }

    func testABubbleIsNoWiderThanANarrowScreen() {
        XCTAssertEqual(ControlExplanationPlacement.width(in: CGRect(x: 0, y: 0, width: 320, height: 500)), 296)
        XCTAssertEqual(ControlExplanationPlacement.width(in: CGRect(x: 0, y: 0, width: 1024, height: 700)), ControlExplanationPlacement.maximumWidth)
    }

    // MARK: The tour's steps

    private let phone = GettingStartedScreen(device: .phone, isCompactWidth: true)
    private let pad = GettingStartedScreen(device: .pad, isCompactWidth: false)
    private let mac = GettingStartedScreen(device: .mac, isCompactWidth: false)
    private let duoClosed = GettingStartedScreen(device: .phone, isCompactWidth: true, barsStandOnSide: true)
    private let duoOpen = GettingStartedScreen(device: .phone, isCompactWidth: false, barsStandOnSide: true)
    private let duoOpenUpright = GettingStartedScreen(device: .phone, isCompactWidth: false)
    private var allScreens: [GettingStartedScreen] { [phone, pad, mac, duoClosed, duoOpen, duoOpenUpright] }

    func testThePhoneTourNamesTheThreeViewsThenFindAndNewNoteAndEndsWithHoldingAButton() {
        XCTAssertEqual(GettingStartedStep.steps(for: phone), [.reading, .livePreview, .source, .findNote, .newNote, .holdForHelp])
        XCTAssertEqual(GettingStartedStep.steps(for: pad), [.reading, .livePreview, .source, .holdForHelp])
        XCTAssertEqual(GettingStartedStep.steps(for: mac), GettingStartedStep.steps(for: pad))
        XCTAssertEqual(GettingStartedStep.steps(for: GettingStartedScreen(device: .pad, isCompactWidth: true)), GettingStartedStep.steps(for: pad),
                       "An iPad's narrow window has no phone bar.")
    }

    /// Open, iPhone Duo has no Find Note and no New Note at the bottom: the tour waited for them and never ended.
    func testTheTourOfAFoldingPhoneNamesOnlyWhatTheDisplayInUseShows() {
        XCTAssertEqual(GettingStartedStep.steps(for: duoClosed), [.reading, .livePreview, .source, .findNote, .newNote])
        XCTAssertEqual(GettingStartedStep.steps(for: duoOpen), [.reading, .livePreview, .source])
        XCTAssertEqual(GettingStartedStep.steps(for: duoOpenUpright), GettingStartedStep.steps(for: pad))
    }

    func testAFoldingPhoneOpenedDuringTheTourGoesOnToAStepItHasOrEndsTheTour() {
        let findNote = GettingStartedStep.findNote.number
        XCTAssertEqual(GettingStartedStep.resolvedNumber(findNote, on: duoClosed), findNote)
        XCTAssertEqual(GettingStartedStep.resolvedNumber(findNote, on: duoOpen), GettingStartedStep.finished)
        XCTAssertEqual(GettingStartedStep.resolvedNumber(findNote, on: duoOpenUpright), GettingStartedStep.holdForHelp.number)
        XCTAssertEqual(GettingStartedStep.resolvedNumber(GettingStartedStep.source.number, on: duoOpen), GettingStartedStep.source.number)
    }

    /// Beside the column of buttons the three views are one button, which has the symbol of the view in use.
    func testBesideASideColumnTheViewsStepsNameTheMenuAndShowTheButtonsSymbol() {
        for step in [GettingStartedStep.reading, .livePreview, .source] {
            XCTAssertTrue(step.message(on: duoClosed).contains("Choose \(step.title)"), "\(step)")
            XCTAssertEqual(step.systemImage(on: duoClosed, shownView: .livePreview), "long.text.page.and.pencil", "\(step)")
            XCTAssertNotEqual(step.message(on: phone), step.message(on: duoClosed), "\(step)")
        }
        XCTAssertEqual(GettingStartedStep.reading.systemImage(on: phone, shownView: .livePreview), "book", "The arrow is at the book itself.")
        XCTAssertEqual(GettingStartedStep.findNote.systemImage(on: duoClosed, shownView: .livePreview), "magnifyingglass")
    }

    func testNextGoesThroughTheScreensStepsInOrderAndEndsAfterTheLast() {
        for screen in allScreens {
            let steps = GettingStartedStep.steps(for: screen)
            XCTAssertEqual(steps.first, GettingStartedStep.first, "\(screen)")
            var number = GettingStartedStep.first.number
            var visited: [GettingStartedStep] = []
            while let step = GettingStartedStep.step(numbered: number) {
                visited.append(step)
                number = step.nextNumber(on: screen)
            }
            XCTAssertEqual(visited, steps, "\(screen)")
            XCTAssertEqual(number, GettingStartedStep.finished)
            XCTAssertTrue(steps.last?.isLast(on: screen) == true)
        }
    }

    func testAStepKeptFromBeforeThatThisScreenHasNotGoesOnToItsNextStep() {
        XCTAssertEqual(GettingStartedStep.resolvedNumber(GettingStartedStep.findNote.number, on: pad), GettingStartedStep.holdForHelp.number)
        XCTAssertEqual(GettingStartedStep.resolvedNumber(GettingStartedStep.source.number, on: pad), GettingStartedStep.source.number)
        XCTAssertEqual(GettingStartedStep.resolvedNumber(GettingStartedStep.notStarted, on: phone), GettingStartedStep.notStarted)
        XCTAssertEqual(GettingStartedStep.resolvedNumber(GettingStartedStep.finished, on: mac), GettingStartedStep.finished)
        XCTAssertEqual(GettingStartedStep.resolvedNumber(57, on: phone), GettingStartedStep.finished)
    }

    func testSkipTourAndDoneEndTheTourFromAnyStep() {
        for screen in allScreens {
            for step in GettingStartedStep.steps(for: screen) {
                XCTAssertEqual(step.numberAfter(GettingStartedStep.skipAction, on: screen), GettingStartedStep.finished, "\(step) on \(screen)")
                XCTAssertEqual(step.numberAfter(GettingStartedStep.nextAction, on: screen), step.nextNumber(on: screen))
            }
        }
    }

    func testNotStartedAndFinishedNameNoStep() {
        XCTAssertNil(GettingStartedStep.step(numbered: GettingStartedStep.notStarted))
        XCTAssertNil(GettingStartedStep.step(numbered: GettingStartedStep.finished))
    }

    func testTheMacSaysClickAndRestThePointerWhereTheTouchScreensSayTapAndHold() {
        XCTAssertTrue(GettingStartedStep.reading.message(on: mac).hasPrefix("Click the book"))
        XCTAssertTrue(GettingStartedStep.reading.message(on: phone).hasPrefix("Tap the book"))
        XCTAssertTrue(GettingStartedStep.holdForHelp.message(on: mac).contains("pointer"))
        XCTAssertTrue(GettingStartedStep.holdForHelp.message(on: pad).hasPrefix("Hold any button"))
        XCTAssertEqual(GettingStartedStep.holdForHelp.systemImage(on: mac), "cursorarrow", "The Mac's step speaks of the pointer and draws one.")
        XCTAssertEqual(GettingStartedStep.holdForHelp.systemImage(on: pad), "hand.point.up.left")
    }

    /// The first launch after an update opens What's New over the note: the tour's popover showed on top of it.
    func testTheTourLeavesTheFirstLaunchAfterAnUpdateToWhatsNew() {
        func leavesLaunch(_ currentBuild: String?, lastShown: String?, hasSeenWelcomeTour: Bool = true) -> Bool {
            GettingStartedTour.leavesThisLaunchToWhatsNew(currentBuild: currentBuild, lastShownBuild: lastShown, hasSeenWelcomeTour: hasSeenWelcomeTour)
        }
        XCTAssertTrue(leavesLaunch("20261221.2200", lastShown: "20261219.1905"), "An update.")
        XCTAssertTrue(leavesLaunch("20261221.2200", lastShown: nil), "An update from a build without What's New.")
        XCTAssertFalse(leavesLaunch("20261221.2200", lastShown: "20261221.2200"), "The launch after it.")
        XCTAssertFalse(leavesLaunch("20261221.2200", lastShown: nil, hasSeenWelcomeTour: false), "A new install, whose welcome tour comes first.")
        XCTAssertFalse(leavesLaunch(nil, lastShown: nil), "A build without a number opens no What's New.")
    }

    /// A tour left at a step showed that step's popover in the launch after an update too, and What's New could not open.
    func testATourLeftAtAStepShowsNoPopoverInTheLaunchThatBelongsToWhatsNew() {
        for screen in allScreens {
            for step in GettingStartedStep.steps(for: screen) {
                let tip = GettingStartedTip(step: step, round: 0, screen: screen)
                XCTAssertNil(tip.shown(inThisLaunch: false), "\(step) on \(screen)")
                XCTAssertEqual(tip.shown(inThisLaunch: true)?.id, tip.id, "\(step) on \(screen)")
            }
        }
    }
}
