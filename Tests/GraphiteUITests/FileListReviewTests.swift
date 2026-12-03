/**
 * File: FileListReviewTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The phone's file list after the review of 2026-12-02: the Undo bar's time, the one search field's names,
 *              the property values of the Properties tab, the labelled tabs and the search field's clear button.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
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
        XCTAssertEqual(PhoneSearchNames.nameText(for: " bread "), "bread")
        XCTAssertEqual(PhoneSearchNames.nameText(for: "moving in"), "moving in")
        XCTAssertEqual(PhoneSearchNames.nameText(for: "tag:#recipe"), "")
        XCTAssertEqual(PhoneSearchNames.nameText(for: "bread [cuisine:French]"), "")
        XCTAssertEqual(PhoneSearchNames.nameText(for: "bread -rye"), "")
        XCTAssertEqual(PhoneSearchNames.nameText(for: "bread OR rye"), "")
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
        XCTAssertEqual(workspace.searchQuery, "[cuisine:French]")
        workspace.searchForPropertyValue("stage", value: "in the ground")
        XCTAssertEqual(workspace.searchQuery, "[stage:\"in the ground\"]")
    }

    // MARK: Tabs and Settings

    func testThePhoneNamesItsTabsAndGivesPropertiesAListSymbol() {
        XCTAssertEqual(SidebarPanel.calendar.phoneTabTitle, "Daily Notes")
        XCTAssertEqual(SidebarPanel.calendar.phoneTabShortTitle, "Daily")
        XCTAssertEqual(SidebarPanel.properties.phoneTabTitle, "Properties")
        XCTAssertEqual(SidebarPanel.properties.phoneTabShortTitle, "Properties")
        XCTAssertEqual(SidebarPanel.properties.phoneTabSystemImage, "list.bullet")
        XCTAssertEqual(SidebarPanel.files.phoneTabSystemImage, SidebarPanel.files.systemImage)
    }

    /// Found in the review of 2026-12-03: Daily Notes' ••• menu had only Today, Tags' and Properties' only a sort order, so
    /// what the menu offered changed from tab to tab. On a phone every tab's menu ends with New…, which the Files tab's starts with.
    func testEveryPhoneTabsOptionsMenuOffersTheNewPickerAfterItsOwnItems() {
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
