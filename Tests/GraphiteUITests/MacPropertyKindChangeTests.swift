/**
 * File: MacPropertyKindChangeTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The kind a property is given, as the phone's name menu and the Mac's name menu and name field give it: the vault's type, the value's conversion and the kinds a value can take.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class MacPropertyKindChangeTests: XCTestCase {
    func testGivingANewNameAKindWritesTheVaultTypeAndConvertsTheValue() {
        var written: [(String, PropertyType)] = []
        let change = PropertyKindChange(choices: nil, setVaultType: { name, type in written.append((name, type)) }, vaultValues: nil)
        var committed: [PropertyValue] = []
        change.apply(NoteProperty(key: "due", value: .empty), to: .date) { value in committed.append(value) }
        XCTAssertEqual(written.map(\.0), ["due"])
        XCTAssertEqual(written.map(\.1), [PropertyKind.date.vaultType])
        // A value is written only when the kind changes it.
        let converted = PropertyValueKind.converted(.empty, to: PropertyKind.date.valueKind)
        XCTAssertEqual(committed, converted.flatMap { value in value == .empty ? nil : [value] } ?? [])
    }

    func testANameWithAKindOfItsOwnKeepsItsVaultType() {
        var written = 0
        let change = PropertyKindChange(choices: nil, setVaultType: { _, _ in written += 1 }, vaultValues: nil)
        change.apply(NoteProperty(key: "tags", value: .empty), to: .list) { _ in }
        XCTAssertEqual(written, 0, "tags is Obsidian's own type by name")
    }

    /// The note keeps `007` as its number becomes text: a choice "7" beside it would be no note's.
    func testANumberMadeASelectOffersTheDigitsTheVaultWrites() async {
        let isSaved = expectation(description: "The choices are saved")
        var savedValues: [String] = []
        let access = PropertyChoiceAccess(choices: { _ in nil }, save: { _, set in
            savedValues = set?.choices.map(\.value) ?? []
            isSaved.fulfill()
        }, copy: { _, _ in }, reload: {})
        let change = PropertyKindChange(choices: access, setVaultType: nil, vaultValues: { _, _, _ in
            [PropertySuggestions.Suggestion(text: "007", fileCount: 1, systemImage: "number"), PropertySuggestions.Suggestion(text: "12", fileCount: 1, systemImage: "number")]
        })
        change.apply(NoteProperty(key: "code", value: .number(7)), to: .select) { _ in }
        await fulfillment(of: [isSaved], timeout: 10)
        XCTAssertEqual(savedValues, ["007", "12"])
    }

    func testEveryKindOfThePhonesSheetIsOfferedForANewName() {
        XCTAssertEqual(PropertyKind.allCases.map(\.title),
                       ["Text", "List", "Tags", "Number", "Checkbox", "Date", "Date & Time", "Link", "Select", "Status"])
    }

    func testTheTypeMenuListsNoSelectOrStatusWhereTheVaultKeepsNoChoices() {
        let change = PropertyKindChange(choices: nil, setVaultType: nil, vaultValues: nil)
        let kinds = change.kinds(of: NoteProperty(key: "status", value: .empty), currentKind: .text)
        XCTAssertTrue(kinds.contains(.text))
        XCTAssertFalse(kinds.contains(.select))
        XCTAssertFalse(kinds.contains(.status))
        XCTAssertFalse(kinds.contains(.link), "A link is text written as a link")
    }
}
