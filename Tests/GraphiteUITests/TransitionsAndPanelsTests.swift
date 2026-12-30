/**
 * File: TransitionsAndPanelsTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The arithmetic of the flights between places (a tab's card, a pane), of swipes that dismiss or turn a
 *              calendar page, of what gives past its limits, and of when the phone's bar names the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class TransitionsAndPanelsTests: XCTestCase {
    func testAPageShrinksIntoItsCardAndACardGrowsBackIntoThePage() {
        let page = CGRect(x: 0, y: 50, width: 400, height: 700)
        let card = CGRect(x: 20, y: 100, width: 160, height: 200)
        var flight = TabCardFlight(tabID: UUID(), direction: .intoCard, pageFrame: page, cardFrame: card, keepsLeadingEdge: false)
        XCTAssertEqual(flight.frame, page)
        XCTAssertEqual(flight.cornerRadius, 0)
        flight.hasSetOff = true
        XCTAssertEqual(flight.frame, card)
        XCTAssertEqual(flight.cornerRadius, TabCardFlight.cardCornerRadius)

        var flightBack = TabCardFlight(tabID: UUID(), direction: .intoPage, pageFrame: page, cardFrame: card, keepsLeadingEdge: true)
        XCTAssertEqual(flightBack.frame, card)
        flightBack.hasSetOff = true
        XCTAssertEqual(flightBack.frame, page)
    }

    func testAnEmbeddedPictureGrowsToThePanesWidthKeepingItsShape() {
        let pane = CGRect(x: 100, y: 60, width: 600, height: 800)
        XCTAssertEqual(PaneFlightGeometry.destination(of: CGRect(x: 150, y: 300, width: 300, height: 200), in: pane),
                       CGRect(x: 100, y: 60, width: 600, height: 400))
        XCTAssertEqual(PaneFlightGeometry.destination(of: CGRect(x: 0, y: 0, width: 100, height: 400), in: pane).height, 800,
                       "never taller than the pane")
    }

    func testABannerLeavesByWhereItWasGoingAndGivesALittleTheOtherWay() {
        XCTAssertEqual(SwipeDismissal.followedDistance(translation: 40), 40)
        XCTAssertGreaterThan(SwipeDismissal.followedDistance(translation: -200), -SwipeDismissal.givingPoints)
        XCTAssertTrue(SwipeDismissal.dismisses(translation: 40, velocity: 0, heightPoints: 60))
        XCTAssertTrue(SwipeDismissal.dismisses(translation: 10, velocity: 800, heightPoints: 60), "a flick")
        XCTAssertFalse(SwipeDismissal.dismisses(translation: 12, velocity: 0, heightPoints: 60))
        XCTAssertFalse(SwipeDismissal.dismisses(translation: -40, velocity: -900, heightPoints: 60))
    }

    func testACalendarTurnsToWhereTheSwipeWasGoing() {
        XCTAssertEqual(PeriodSwipe.step(translation: -200, velocity: 0, width: 360), 1)
        XCTAssertEqual(PeriodSwipe.step(translation: 200, velocity: 0, width: 360), -1)
        XCTAssertEqual(PeriodSwipe.step(translation: -40, velocity: -900, width: 360), 1, "a flick")
        XCTAssertEqual(PeriodSwipe.step(translation: -60, velocity: 0, width: 360), 0)
        XCTAssertEqual(PeriodSwipe.step(translation: -200, velocity: 900, width: 360), 0, "flicked back")
    }

    func testEachLaterMonthAndWeekCountsOneMore() {
        let calendar = Calendar(identifier: .gregorian)
        let december = BaseCalendarView.periodPosition(of: CalendarDay(year: 2026, month: 12, day: 31), scope: .month, calendar: calendar)
        let january = BaseCalendarView.periodPosition(of: CalendarDay(year: 2027, month: 1, day: 1), scope: .month, calendar: calendar)
        XCTAssertEqual(january, december + 1)
        let firstWeek = BaseCalendarView.periodPosition(of: CalendarDay(year: 2026, month: 12, day: 30), scope: .week, calendar: calendar)
        let nextWeek = BaseCalendarView.periodPosition(of: CalendarDay(year: 2027, month: 1, day: 6), scope: .week, calendar: calendar)
        XCTAssertEqual(nextWeek, firstWeek + 1)
    }

    func testPicturesGiveALittlePastTheirLimits() {
        XCTAssertEqual(EmbeddedImageResizeHandle.stretch(requestedWidth: 300, clampedWidth: 300), 0)
        let stretch = EmbeddedImageResizeHandle.stretch(requestedWidth: 900, clampedWidth: 700)
        XCTAssertGreaterThan(stretch, 0)
        XCTAssertLessThan(stretch, EmbeddedImageResizeHandle.maximumStretchPoints)
        XCTAssertLessThan(EmbeddedImageResizeHandle.stretch(requestedWidth: 10, clampedWidth: 48), 0)

        XCTAssertEqual(CoverPosition.pullPoints(0.5, movedDownBy: 10, hiddenHeight: 200), 0)
        XCTAssertGreaterThan(CoverPosition.pullPoints(0, movedDownBy: 60, hiddenHeight: 200), 0, "pulled past its top")
        XCTAssertLessThan(CoverPosition.pullPoints(1, movedDownBy: -60, hiddenHeight: 200), 0, "pulled past its bottom")
        XCTAssertEqual(CoverPosition.pullPoints(0, movedDownBy: 60, hiddenHeight: 0), 0)
    }

    func testTheBarNamesTheNoteOnlyOnceItsTitleHasScrolledAway() throws {
        let titleInBar = NoteTitleInBar()
        let note = try VaultPath("Long walk.md")
        titleInBar.followReading(note: note, visibleTop: 500)
        XCTAssertNil(titleInBar.scrolledAwayNote, "nothing is known before the title is laid out")
        titleInBar.recordReadingTitle(bottom: 80, of: note)
        titleInBar.followReading(note: note, visibleTop: 40)
        XCTAssertNil(titleInBar.scrolledAwayNote)
        titleInBar.followReading(note: note, visibleTop: 90)
        XCTAssertEqual(titleInBar.scrolledAwayNote, note)
        titleInBar.follow(note: note, visibleTop: 0, titleBottom: 80)
        XCTAssertNil(titleInBar.scrolledAwayNote)
    }

    func testThePaletteLeavesBelowItsOwnHeight() {
        XCTAssertEqual(PaletteSwipeToClose.exitDistance(panelHeight: 300), 340)
    }
}
