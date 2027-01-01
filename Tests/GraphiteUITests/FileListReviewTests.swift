/**
 * File: FileListReviewTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The phone's file list after the review of 2026-12-02: the Undo bar's time, the one search field's names,
 *              the property values of the Properties list, the menus of its lists, the search field's clear button and
 *              the lists chosen while that field comes up.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 01/01/2027
 */

import XCTest
import SwiftUI
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class FileListReviewTests: XCTestCase {
    // MARK: Undo bar

    private func deletion() throws -> FileUndoAction {
        .deletion(path: try VaultPath("Review scratch.md"), removedFiles: [], trashedLocation: URL(fileURLWithPath: "/tmp/trash/Review scratch.md"))
    }

    func testTheUndoOfferLeavesAfterEightSecondsAndNotBefore() throws {
        let clock = ManualClock()
        let model = FileUndoModel(clock: clock)
        model.present(try deletion())
        XCTAssertEqual(model.remainingTime, .seconds(8))
        clock.advance(by: .seconds(7))
        model.leaveIfDue()
        XCTAssertNotNil(model.offer, "Seven seconds in, Undo is still offered.")
        clock.advance(by: .seconds(1))
        model.leaveIfDue()
        XCTAssertNil(model.offer)
    }

    func testTheBarsWaitEndsWithTheOfferGone() async throws {
        let clock = ManualClock()
        let model = FileUndoModel(clock: clock)
        model.present(try deletion())
        let waiting = Task { try await model.leaveWhenDue() }
        try await clock.awaitPendingSleepers()
        XCTAssertEqual(clock.pendingSleepDurations, [.seconds(8)])
        clock.advance(by: .seconds(8))
        try await waiting.value
        XCTAssertNil(model.offer)
    }

    func testAListThatComesBackLongAfterTheDeletionNoLongerOffersUndo() throws {
        let clock = ManualClock()
        let model = FileUndoModel(clock: clock)
        model.present(try deletion())
        clock.advance(by: .seconds(240))
        XCTAssertEqual(model.remainingTime, .zero)
        model.leaveIfDue()
        XCTAssertNil(model.offer)
    }

    func testANewOfferGetsItsOwnEightSeconds() throws {
        let clock = ManualClock()
        let model = FileUndoModel(clock: clock)
        model.present(try deletion())
        clock.advance(by: .seconds(6))
        model.present(.move(from: try VaultPath("A.md"), to: try VaultPath("B.md")))
        XCTAssertEqual(model.remainingTime, .seconds(8))
    }

    func testScrollingTheListTakesTheOfferAway() throws {
        let model = FileUndoModel(clock: ManualClock())
        model.present(try deletion())
        model.leaveBecauseTheListScrolled()
        XCTAssertNil(model.offer)
    }

    func testVoiceOverFocusKeepsTheOfferAndGivesItItsTimeAgainWhenItLeaves() throws {
        let clock = ManualClock()
        let model = FileUndoModel(clock: clock)
        model.present(try deletion())
        model.setHeldByAccessibilityFocus(true)
        clock.advance(by: .seconds(30))
        model.leaveIfDue()
        model.leaveBecauseTheListScrolled()
        XCTAssertNotNil(model.offer, "Neither the time nor a scroll takes the offer from under VoiceOver's focus.")
        XCTAssertNil(model.remainingTime)
        model.setHeldByAccessibilityFocus(false)
        XCTAssertEqual(model.remainingTime, .seconds(8))
    }

    // MARK: One search field

    func testTheSearchFieldsWordsMatchNamesUnlessTheyUseAnOperator() {
        XCTAssertEqual(SearchNames.nameText(for: " bread "), "bread")
        XCTAssertEqual(SearchNames.nameText(for: "moving in"), "moving in")
        XCTAssertEqual(SearchNames.nameText(for: "tag:#recipe"), "")
        XCTAssertEqual(SearchNames.nameText(for: "bread [cuisine:French]"), "")
        XCTAssertEqual(SearchNames.nameText(for: "bread -rye"), "")
        XCTAssertEqual(SearchNames.nameText(for: "bread OR rye"), "")
    }

    /// Any name with a hyphen between spaces was listed for its first word and gone from "-" on, though the text search
    /// takes a "-" for an exclusion only when a word follows it at once.
    func testAHyphenOnItsOwnIsAWordOfTheName() {
        XCTAssertEqual(SearchNames.nameText(for: "2024 - Budget"), "2024 - Budget")
        XCTAssertEqual(SearchNames.nameText(for: "Meeting -"), "Meeting -")
        XCTAssertEqual(SearchNames.nameText(for: "2024 - Budget -draft"), "")
    }

    func testTheXOfARestingFieldPutsTheKeyboardBackDownWhicheverComesFirst() {
        var clearedFirst = SearchClearButtonTap()
        XCTAssertFalse(clearedFirst.queryChanged(from: "[icon]", to: "", at: .seconds(10)))
        XCTAssertTrue(clearedFirst.focusChanged(to: true, at: .milliseconds(10_100)))

        var focusedFirst = SearchClearButtonTap()
        XCTAssertFalse(focusedFirst.focusChanged(to: true, at: .seconds(10)))
        XCTAssertTrue(focusedFirst.queryChanged(from: "[icon]", to: "", at: .milliseconds(10_050)))
    }

    func testEmptyingAFieldThatIsBeingTypedInKeepsTheKeyboard() {
        var tap = SearchClearButtonTap()
        _ = tap.focusChanged(to: true, at: .seconds(10))
        XCTAssertFalse(tap.queryChanged(from: "b", to: "", at: .seconds(14)), "The last letter deleted, or × while typing.")
        XCTAssertFalse(tap.queryChanged(from: "", to: "b", at: .seconds(15)))
        _ = tap.focusChanged(to: false, at: .seconds(20))
        XCTAssertFalse(tap.queryChanged(from: "bread", to: "", at: .seconds(30)))
        XCTAssertFalse(tap.focusChanged(to: true, at: .seconds(40)), "Tapping into the field long after it was emptied keeps the keyboard.")
    }

    // MARK: A list chosen while the search field comes up

    /// The search as iPhone Duo's closed display has it: it begins, and 0.6 seconds later it leaves and returns by itself.
    func testAListChosenWhileTheSearchFieldComesUpBesideTheButtonsWaitsForIt() async throws {
        let clock = ManualClock(startingAt: .seconds(10))
        let opening = PhoneSearchOpening()
        opening.hasButtonsBesideList = true
        var chosen: [String] = []
        opening.searchingChanged(to: true, clock: clock) {}
        clock.advance(by: .milliseconds(200))
        opening.choose(clock: clock) { chosen.append("Tags") }
        opening.choose(clock: clock) { chosen.append("Properties") }
        clock.advance(by: .milliseconds(400))
        opening.searchingChanged(to: false, clock: clock) {}
        clock.advance(by: .milliseconds(1))
        opening.searchingChanged(to: true, clock: clock) {}
        XCTAssertEqual(chosen, [], "The field has a moment to itself.")
        try await waitUntil("the choice waits for the field's rest alone") { clock.pendingSleepDurations == [PhoneSearchOpening.restAfterReturn] }
        clock.advance(by: PhoneSearchOpening.restAfterReturn)
        try await waitUntil("the last choice is made") { !chosen.isEmpty }
        XCTAssertEqual(chosen, ["Properties"])

        opening.choose(clock: clock) { chosen.append("Tags") }
        XCTAssertEqual(chosen, ["Properties", "Tags"], "The field is up: nothing waits any more.")
    }

    /// On a busy device the field took 1.6 seconds, and a list shown before it was up left it open (HUNT-1196).
    func testAListChosenOnABusyDeviceWaitsForASearchFieldThatIsSlowToComeUp() async throws {
        let clock = ManualClock(startingAt: .seconds(10))
        let opening = PhoneSearchOpening()
        opening.hasButtonsBesideList = true
        var isChosen = false
        opening.searchingChanged(to: true, clock: clock) {}
        opening.choose(clock: clock) { isChosen = true }
        try await clock.awaitPendingSleepers()
        clock.advance(by: .milliseconds(1600))
        opening.searchingChanged(to: false, clock: clock) {}
        opening.searchingChanged(to: true, clock: clock) {}
        try await waitUntil("the choice waits for the field's rest alone") { clock.pendingSleepDurations == [PhoneSearchOpening.restAfterReturn] }
        XCTAssertFalse(isChosen, "The field was not up yet.")
        clock.advance(by: PhoneSearchOpening.restAfterReturn)
        try await waitUntil("the choice is made") { isChosen }
    }

    func testAListChosenFromASearchThatEndsByItselfIsShownSoonAfterIt() async throws {
        let clock = ManualClock(startingAt: .seconds(10))
        let opening = PhoneSearchOpening()
        opening.hasButtonsBesideList = true
        var isChosen = false
        opening.searchingChanged(to: true, clock: clock) {}
        opening.choose(clock: clock) { isChosen = true }
        try await clock.awaitPendingSleepers()
        clock.advance(by: .milliseconds(700))
        opening.searchingChanged(to: false, clock: clock) {}
        try await waitUntil("the choice waits for the search's return") { clock.pendingSleepDurations == [PhoneSearchOpening.longestAbsence] }
        XCTAssertFalse(isChosen, "The search may be away for a moment only, as the field comes up.")
        clock.advance(by: PhoneSearchOpening.longestAbsence)
        try await waitUntil("the choice is made") { isChosen }
    }

    /// The system takes the field out of a bar that is still appearing, and the keyboard with it (HUNT-1196).
    func testASearchTheSystemEndsBeforeItsFieldIsUpIsOpenedAgainOnce() async throws {
        let clock = ManualClock(startingAt: .seconds(10))
        let opening = PhoneSearchOpening()
        opening.hasButtonsBesideList = true
        var reopeningCount = 0
        func searchingChanged(to isSearching: Bool) { opening.searchingChanged(to: isSearching, clock: clock) { reopeningCount += 1 } }
        searchingChanged(to: true)
        clock.advance(by: .milliseconds(700))
        searchingChanged(to: false)
        try await clock.awaitPendingSleepers()
        clock.advance(by: PhoneSearchOpening.restBeforeReopening)
        try await waitUntil("the search is opened again") { reopeningCount == 1 }
        searchingChanged(to: true)
        clock.advance(by: .milliseconds(700))
        searchingChanged(to: false)
        for _ in 0..<5 { await Task.yield() }
        XCTAssertEqual(clock.pendingSleepCount, 0, "Ended a second time, it stays closed.")

        // The next search has its own try. Its field comes up, and closing it closes it.
        clock.advance(by: .seconds(5))
        searchingChanged(to: true)
        clock.advance(by: .milliseconds(600))
        searchingChanged(to: false)
        searchingChanged(to: true)
        clock.advance(by: .milliseconds(300))
        searchingChanged(to: false)
        for _ in 0..<5 { await Task.yield() }
        XCTAssertEqual(clock.pendingSleepCount, 0)
        XCTAssertEqual(reopeningCount, 1)
    }

    func testASearchThatNeverReturnedIsNotOpenedAgainWhenItIsClosedLater() async {
        let clock = ManualClock(startingAt: .seconds(10))
        let opening = PhoneSearchOpening()
        opening.hasButtonsBesideList = true
        var isReopened = false
        opening.searchingChanged(to: true, clock: clock) { isReopened = true }
        clock.advance(by: PhoneSearchOpening.longestOpening)
        opening.searchingChanged(to: false, clock: clock) { isReopened = true }
        for _ in 0..<5 { await Task.yield() }
        XCTAssertEqual(clock.pendingSleepCount, 0)
        XCTAssertFalse(isReopened)
    }

    func testASearchIsNotOpenedAgainOnceSomethingElseWasAskedForOrWhereNoButtonsStandBesideTheList() async {
        for (hasButtonsBesideList, isLetEnd) in [(true, true), (false, false)] {
            let clock = ManualClock(startingAt: .seconds(10))
            let opening = PhoneSearchOpening()
            opening.hasButtonsBesideList = hasButtonsBesideList
            var isReopened = false
            opening.searchingChanged(to: true, clock: clock) { isReopened = true }
            clock.advance(by: .milliseconds(500))
            opening.searchingChanged(to: false, clock: clock) { isReopened = true }
            if isLetEnd { opening.letSearchEnd() }
            for _ in 0..<5 { await Task.yield() }
            XCTAssertEqual(clock.pendingSleepCount, 0)
            XCTAssertFalse(isReopened)
        }
    }

    /// The system ended the search and left its field on the screen, with the chosen list under it (HUNT-2164).
    func testAFieldLeftOnTheScreenAfterAListWasChosenIsPutAwayOnceTheBarRests() async throws {
        let clock = ManualClock(startingAt: .seconds(10))
        let opening = PhoneSearchOpening()
        opening.hasButtonsBesideList = true
        var checkCount = 0
        // The first time the field comes back.
        opening.putAwayLeftField = {
            checkCount += 1
            return checkCount < 3
        }
        var isChosen = false
        opening.searchingChanged(to: true, clock: clock) { XCTFail("A list was chosen.") }
        opening.choose(clock: clock) { isChosen = true }
        try await clock.awaitPendingSleepers()
        clock.advance(by: .milliseconds(1300))
        opening.searchingChanged(to: false, clock: clock) {}
        try await waitUntil("the choice and the check wait") {
            Set(clock.pendingSleepDurations) == [PhoneSearchOpening.longestAbsence, PhoneSearchOpening.restBeforeFieldCheck]
        }
        clock.advance(by: PhoneSearchOpening.longestAbsence)
        try await waitUntil("the choice is made") { isChosen }

        // The list shows, and the bar changes with it: the check waits afresh.
        clock.advance(by: .seconds(1))
        opening.letSearchEnd()
        try await waitUntil("the check waits afresh") { clock.pendingSleepDurations == [PhoneSearchOpening.restBeforeFieldCheck] }
        clock.advance(by: .seconds(1))
        for _ in 0..<5 { await Task.yield() }
        XCTAssertEqual(checkCount, 0, "The bar has just changed.")
        for count in 1...3 {
            clock.advance(by: PhoneSearchOpening.restBeforeFieldCheck)
            try await waitUntil("check \(count)") { checkCount == count }
            if count < 3 { try await clock.awaitPendingSleepers() }
        }
        for _ in 0..<5 { await Task.yield() }
        XCTAssertEqual(clock.pendingSleepCount, 0, "No field is left, so nothing is checked any more.")
    }

    func testAFieldThatComesBackEachTimeIsLetBeInTheEnd() async throws {
        let clock = ManualClock(startingAt: .seconds(10))
        let opening = PhoneSearchOpening()
        opening.hasButtonsBesideList = true
        var checkCount = 0
        opening.putAwayLeftField = {
            checkCount += 1
            return true
        }
        opening.searchingChanged(to: true, clock: clock) {}
        opening.letSearchEnd()
        opening.searchingChanged(to: false, clock: clock) {}
        for count in 1...PhoneSearchOpening.fieldCheckCount {
            try await clock.awaitPendingSleepers()
            clock.advance(by: PhoneSearchOpening.restBeforeFieldCheck)
            try await waitUntil("check \(count)") { checkCount == count }
        }
        for _ in 0..<5 { await Task.yield() }
        XCTAssertEqual(clock.pendingSleepCount, 0)
    }

    func testTheFieldOfASearchThatBeginsAgainIsNotPutAwayNorWhereNoButtonsStandBesideTheList() async throws {
        for hasButtonsBesideList in [true, false] {
            let clock = ManualClock(startingAt: .seconds(10))
            let opening = PhoneSearchOpening()
            opening.hasButtonsBesideList = hasButtonsBesideList
            opening.putAwayLeftField = {
                XCTFail("No field was left.")
                return true
            }
            opening.searchingChanged(to: true, clock: clock) {}
            opening.letSearchEnd()
            opening.searchingChanged(to: false, clock: clock) {}
            for _ in 0..<5 { await Task.yield() }
            XCTAssertEqual(clock.pendingSleepCount, hasButtonsBesideList ? 1 : 0)
            clock.advance(by: .milliseconds(1))
            opening.searchingChanged(to: true, clock: clock) {}
            clock.advance(by: PhoneSearchOpening.restBeforeFieldCheck)
            for _ in 0..<5 { await Task.yield() }
        }
    }

    func testAListChosenFromASearchThatNeverReturnsIsShownAllTheSame() async throws {
        let clock = ManualClock(startingAt: .seconds(10))
        let opening = PhoneSearchOpening()
        opening.hasButtonsBesideList = true
        var isChosen = false
        opening.searchingChanged(to: true, clock: clock) {}
        opening.choose(clock: clock) { isChosen = true }
        try await clock.awaitPendingSleepers()
        clock.advance(by: PhoneSearchOpening.longestOpening)
        try await waitUntil("the choice is made") { isChosen }
    }

    func testAListChosenFromTheSearchOfAnIPhoneWithoutButtonsBesideTheListIsShownAtOnce() {
        let clock = ManualClock(startingAt: .seconds(10))
        let opening = PhoneSearchOpening()
        var choiceCount = 0
        opening.choose(clock: clock) { choiceCount += 1 }
        opening.searchingChanged(to: true, clock: clock) {}
        opening.choose(clock: clock) { choiceCount += 1 }
        XCTAssertEqual(choiceCount, 2)
        XCTAssertEqual(clock.pendingSleepCount, 0)
    }

    // MARK: Properties tab

    func testAPhoneOpensAPropertyAsItsValuesAndTheIPadKeepsItsList() {
        let property = PropertySummary(key: "icon", fileCount: 42, type: .text)
        XCTAssertEqual(PropertiesTabContent(openedProperty: property, isPhone: true), .values(of: property))
        XCTAssertEqual(PropertiesTabContent(openedProperty: nil, isPhone: true), .properties)
        XCTAssertEqual(PropertiesTabContent(openedProperty: property, isPhone: false), .properties)
    }

    func testAValueShowsItsNotesWithTheSearchForThatValue() {
        let workspace = WorkspaceModel()
        workspace.searchForPropertyValue("cuisine", value: "French")
        XCTAssertEqual(workspace.sidebarSearch.query, "[cuisine:French]")
        workspace.searchForPropertyValue("stage", value: "in the ground")
        XCTAssertEqual(workspace.sidebarSearch.query, "[stage:\"in the ground\"]")
    }

    // MARK: Lists and Settings

    func testPropertiesHasAListSymbol() {
        XCTAssertEqual(SidebarPanel.properties.systemImage, "list.bullet", "The same plain list on every platform.")
    }

    /// Found in the review of 2026-12-03: Daily Notes' ••• menu had only Today, Tags' and Properties' only a sort order, so
    /// what the menu offered changed from list to list. On a phone every list's menu ends with New…, which the files' starts with.
    func testEveryPhoneListsOptionsMenuOffersTheNewPickerAfterItsOwnItems() {
        for panel in SidebarPanel.allCases {
            XCTAssertEqual(SidebarPanelMenu<EmptyView>.endsWithNewItemPicker(panel: panel, hasNewItemPicker: true), panel != .files,
                           "\(panel): the Files menu starts with New… and does not end with it again.")
            XCTAssertFalse(SidebarPanelMenu<EmptyView>.endsWithNewItemPicker(panel: panel, hasNewItemPicker: false), "\(panel): no picker beyond a phone.")
        }
    }

    func testThePhonesAppearancePageIsNamedApartFromItsAppearanceRow() {
        XCTAssertEqual(SettingsPage.appearancePageTitle(on: .phone), "Theme and Fonts")
        XCTAssertEqual(SettingsPage.appearancePageTitle(on: .pad), "Appearance")
        XCTAssertEqual(SettingsPage.appearancePageTitle(on: .mac), "Appearance")
    }

    func testAPropertyValueThatIsALinkShowsWithoutItsBrackets() {
        XCTAssertEqual(PropertyValueTally(value: "[[Signals and Sound]]", fileCount: 11).shownValue, "Signals and Sound")
        XCTAssertEqual(PropertyValueTally(value: "[[Recipes|All recipes]]", fileCount: 1).shownValue, "All recipes")
        XCTAssertEqual(PropertyValueTally(value: "Main", fileCount: 2).shownValue, "Main")
        XCTAssertEqual(PropertyValueTally(value: "[[a]] and [[b]]", fileCount: 1).shownValue, "[[a]] and [[b]]")
    }
}
