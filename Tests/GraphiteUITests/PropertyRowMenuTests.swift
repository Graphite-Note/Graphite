/**
 * File: PropertyRowMenuTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The property menu every device shares (the type icon's tap, the Mac's right click) and what it acts on:
 *              Clear Value for each kind of value, an emptied date keeping its chip and its icon on every device, and
 *              the menu's moves to the shown neighbours' places.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PropertyRowMenuTests: XCTestCase {
    func testClearValueEmptiesTextNumbersDatesAndListsButNotCheckboxesOrValuesAlreadyEmpty() {
        XCTAssertEqual(PropertyValue.text("Lecture").cleared, .empty)
        XCTAssertEqual(PropertyValue.number(3).cleared, .empty)
        XCTAssertEqual(PropertyValue.date("2026-12-20").cleared, .empty)
        XCTAssertEqual(PropertyValue.dateTime("2026-12-20T09:30").cleared, .empty)
        XCTAssertEqual(PropertyValue.list(["course", "week-3"]).cleared, .list([]), "A list stays a list, with no items.")
        XCTAssertNil(PropertyValue.list([]).cleared, "Nothing to clear: the menu has no Clear Value.")
        XCTAssertNil(PropertyValue.text("").cleared)
        XCTAssertNil(PropertyValue.empty.cleared)
        XCTAssertNil(PropertyValue.checkbox(true).cleared, "A checkbox has no empty form; it is unticked instead.")
        XCTAssertNil(PropertyValue.unsupported("a: 1").cleared, "Nested YAML is fixed in the source.")
    }

    func testAnEmptiedDateKeepsItsChipAndItsIconOnEveryDevice() {
        let emptiedDate = NoteProperty(key: "due", value: .empty)
        XCTAssertNotNil(PropertyRow.emptyDateEditor(for: emptiedDate, declaredType: .date, commit: { _ in }),
                        "Add Date opens a calendar, on the iPad and the Mac too, rather than a field to type a date into.")
        XCTAssertNotNil(PropertyRow.emptyDateEditor(for: emptiedDate, declaredType: .datetime, commit: { _ in }))
        XCTAssertNil(PropertyRow.emptyDateEditor(for: emptiedDate, declaredType: .text, commit: { _ in }))
        XCTAssertNil(PropertyRow.emptyDateEditor(for: NoteProperty(key: "due", value: .date("2026-12-20")), declaredType: .date, commit: { _ in }),
                     "A date that is written keeps its picker.")
        XCTAssertEqual(row(emptiedDate, declaredType: .date).typeImage, "calendar")
        XCTAssertEqual(row(emptiedDate, declaredType: .datetime).typeImage, "clock")
        XCTAssertEqual(row(emptiedDate, declaredType: nil).typeImage, "text.alignleft")
    }

    func testMoveUpAndMoveDownGoToTheShownNeighboursPlaces() {
        let shown = ["course", "due", "tags"]
        let first = PropertyListEditing.shownNeighbours(of: "course", in: shown)
        XCTAssertNil(first.above, "The first property has no Move Up.")
        XCTAssertEqual(first.below, "due")
        let middle = PropertyListEditing.shownNeighbours(of: "due", in: shown)
        XCTAssertEqual(middle.above, "course")
        XCTAssertEqual(middle.below, "tags")
    }

    private func row(_ property: NoteProperty, declaredType: PropertyType?) -> PropertyRow {
        PropertyRow(property: property, declaredType: declaredType, isEditable: true, keyColumnWidth: 120, follow: nil, suggestions: nil,
                    commit: { _ in }, remove: {})
    }
}
