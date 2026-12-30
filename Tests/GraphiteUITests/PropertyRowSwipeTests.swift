/**
 * File: PropertyRowSwipeTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: What a swipe on a property's row does when the finger lifts, and that one row is open at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PropertyRowSwipeTests: XCTestCase {
    private let phoneRowWidth = 360.0

    func testAShortSwipeShowsRemoveAndASmallerOneGoesBack() {
        XCTAssertEqual(PropertyRowSwipeMotion.rest(position: -60, velocity: 0, rowWidth: phoneRowWidth), .open)
        XCTAssertEqual(PropertyRowSwipeMotion.rest(position: -20, velocity: 0, rowWidth: phoneRowWidth), .closed)
        XCTAssertEqual(PropertyRowSwipeMotion.rest(position: -60, velocity: 400, rowWidth: phoneRowWidth), .closed, "On its way back.")
    }

    func testAFlickOnlyShowsRemoveHoweverFastItIs() {
        XCTAssertEqual(PropertyRowSwipeMotion.rest(position: -40, velocity: -5_000, rowWidth: phoneRowWidth), .open)
    }

    func testASwipeAcrossMostOfTheRowRemoves() {
        XCTAssertEqual(PropertyRowSwipeMotion.rest(position: -230, velocity: 0, rowWidth: phoneRowWidth), .removed)
        XCTAssertEqual(PropertyRowSwipeMotion.rest(position: -200, velocity: 0, rowWidth: phoneRowWidth), .open)
        XCTAssertFalse(PropertyRowSwipeMotion.removes(position: -100, rowWidth: 120), "In a narrow row the button shows before the property goes.")
        XCTAssertFalse(PropertyRowSwipeMotion.removes(position: -100, rowWidth: 0), "Before the row was laid out.")
    }

    func testTheRowFollowsTheFingerToItsOwnWidthAndHardlyTheOtherWay() {
        XCTAssertEqual(PropertyRowSwipeMotion.followedPosition(-150, rowWidth: phoneRowWidth), -150)
        XCTAssertEqual(PropertyRowSwipeMotion.followedPosition(-900, rowWidth: phoneRowWidth), -phoneRowWidth)
        XCTAssertLessThan(PropertyRowSwipeMotion.followedPosition(300, rowWidth: phoneRowWidth), 12)
    }

    func testOneRowIsSwipedOpenAtATimeAndATouchOnTheNoteClosesIt() {
        let entry = PropertyEntryRequest()
        entry.activateRow("tags")
        entry.openSwipedRow("status")
        XCTAssertEqual(entry.rowsMode.swipedOpenKey, "status")
        XCTAssertEqual(entry.rowsMode.presentation(of: "tags"), .calm, "The row edited before is calm.")
        entry.openSwipedRow("due")
        XCTAssertEqual(entry.rowsMode.swipedOpenKey, "due")
        entry.calmRows()
        XCTAssertNil(entry.rowsMode.swipedOpenKey)
    }

    func testATapInThePanelClosesTheOpenRowAndKeepsARowBeingEdited() {
        let entry = PropertyEntryRequest()
        entry.openSwipedRow("status")
        entry.closeSwipedRow()
        XCTAssertEqual(entry.rowsMode, .calm)
        entry.openSwipedRow("status")
        entry.activateRow("tags")
        entry.closeSwipedRow()
        XCTAssertEqual(entry.rowsMode, .editing(key: "tags"))
    }

    /// Two long swipes, the second let go before the panel was drawn without the first's property: the second's row still
    /// holds the list with it, and wrote it back.
    func testASecondLongSwipeDoesNotBringTheFirstPropertyBack() {
        let drawn = ["status", "source", "count"].map { key in NoteProperty(key: key, value: .text(key)) }
        var editing = PropertyListEditing()
        let withoutStatus = editing.removing("status", parsedProperties: drawn)
        editing.parsedPropertiesChanged(to: withoutStatus)
        XCTAssertEqual(editing.removing("source", parsedProperties: drawn).map(\.key), ["count"])
    }
}
