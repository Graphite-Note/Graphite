/**
 * File: PropertyWrittenValueTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Verifies what the property controls write into a note: a typed number and checkbox in a property of that
 *              type, the first time of a date without one, text that becomes tags, and items a list has already.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PropertyWrittenValueTests: XCTestCase {
    private func writtenLine(_ value: PropertyValue) -> String {
        NoteProperties.replacingFrontmatter(in: "---\nrating:\n---\n", with: [NoteProperty(key: "rating", value: value)])
            .components(separatedBy: "\n")[1]
    }

    func testANumberTypedInAnEmptyNumberPropertyIsWrittenAsANumber() throws {
        let typed = try XCTUnwrap(PropertyDraftCommit.outcome(of: "5", for: .empty, linkBeforeChanging: nil, propertyType: .number).newValue)
        XCTAssertEqual(typed, .number(5))
        XCTAssertEqual(writtenLine(typed), "rating: 5")
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "7", for: .text("many"), linkBeforeChanging: nil, propertyType: .number).newValue, .number(7))
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "true", for: .empty, linkBeforeChanging: nil, propertyType: .checkbox).newValue, .checkbox(true))
        // Text elsewhere, where the text is no number, and where a number would lose digits.
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "5", for: .empty, linkBeforeChanging: nil, propertyType: .text).newValue, .text("5"))
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "5", for: .empty, linkBeforeChanging: nil).newValue, .text("5"))
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "many", for: .empty, linkBeforeChanging: nil, propertyType: .number).newValue, .text("many"))
        XCTAssertEqual(PropertyDraftCommit.value(ofTypedText: "0791234567", propertyType: .number), .text("0791234567"))
        XCTAssertEqual(PropertyDraftCommit.value(ofTypedText: "12345678901234567890", propertyType: .number), .text("12345678901234567890"))
        XCTAssertEqual(PropertyDraftCommit.value(ofTypedText: "0.25", propertyType: .number), .number(0.25))
        let arabicTelephoneNumber = "\u{0660}\u{0667}\u{0669}\u{0661}\u{0662}\u{0663}"
        XCTAssertEqual(PropertyDraftCommit.value(ofTypedText: arabicTelephoneNumber, propertyType: .number), .text(arabicTelephoneNumber))
    }

    /// The field of `version: "10"` was only opened and left: the quotes say it is text, whatever other notes hold.
    func testTextLeftAsItWasStaysTextInAPropertyOfAnotherType() {
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "10", for: .text("10"), linkBeforeChanging: nil, propertyType: .number), PropertyDraftOutcome())
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "true", for: .text("true"), linkBeforeChanging: nil, propertyType: .checkbox), PropertyDraftOutcome())
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "11", for: .text("10"), linkBeforeChanging: nil, propertyType: .number).newValue, .number(11))
    }

    func testATimePickedForADateWithoutOneIsWritten() throws {
        func day(_ dayOfMonth: Int, hour: Int = 0, minute: Int = 0) throws -> Date {
            try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: dayOfMonth, hour: hour, minute: minute)))
        }
        XCTAssertEqual(PropertyDateChipText.storedValue(for: try day(14, hour: 9, minute: 30), includesTime: true, replacing: "2027-03-14"),
                       .dateTime("2027-03-14T09:30"))
        // Another day alone keeps the date as it is written, and a date property never takes a time.
        XCTAssertEqual(PropertyDateChipText.storedValue(for: try day(15), includesTime: true, replacing: "2027-03-14"), .dateTime("2027-03-15"))
        XCTAssertEqual(PropertyDateChipText.storedValue(for: try day(15, hour: 9), includesTime: false, replacing: "2027-03-14"), .date("2027-03-15"))
    }

    func testTextThatBecomesTagsIsTheTagsItNames() {
        var committed: [PropertyValue] = []
        let change = PropertyKindChange(choices: nil, setVaultType: nil, vaultValues: nil)
        change.apply(NoteProperty(key: "topics", value: .text("fiction, classic")), to: .tags) { value in committed.append(value) }
        change.apply(NoteProperty(key: "topics", value: .text("fiction, classic")), to: .list) { value in committed.append(value) }
        XCTAssertEqual(committed, [.list(["fiction", "classic"]), .list(["fiction, classic"])])
    }

    func testAnItemTheListHasIsNotAddedAgainAndTagsEndAtAComma() {
        XCTAssertNil(PropertyDraftCommit.items(["Ann", "Rob"], adding: "Rob", isTagList: false))
        XCTAssertEqual(PropertyDraftCommit.items(["Ann"], adding: "Rob, Eve", isTagList: false), ["Ann", "Rob, Eve"])
        XCTAssertNil(PropertyDraftCommit.items(["fiction"], adding: "#fiction", isTagList: true))
        XCTAssertEqual(PropertyDraftCommit.items(["fiction"], adding: "classic, fiction, novel", isTagList: true), ["fiction", "classic", "novel"])
    }
}
