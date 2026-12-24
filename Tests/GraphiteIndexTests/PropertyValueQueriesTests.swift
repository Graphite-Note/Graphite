/**
 * File: PropertyValueQueriesTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The values one property takes across the vault, for suggestions: counts, the limit, list and text values,
 *              capitals and accents, and the values read once filtered as the query would answer.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

final class PropertyValueQueriesTests: XCTestCase {
    private var index: VaultIndex!

    override func setUp() async throws {
        let directory = try TemporaryVault.make(prefix: "PropertyValues", for: self).root
        index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        try await index.update([
            IndexedFile(path: try VaultPath("One.md"), size: 1, modified: .now, markdown: "---\ncourse: VLSI 3\nteachers: [Ada, Grace]\n---\n"),
            IndexedFile(path: try VaultPath("Two.md"), size: 1, modified: .now, markdown: "---\nCourse: VLSI 3\nteachers:\n  - Ada\n---\n"),
            IndexedFile(path: try VaultPath("Three.md"), size: 1, modified: .now, markdown: "---\ncourse: Computer Architecture\n---\n"),
            IndexedFile(path: try VaultPath("Four.md"), size: 1, modified: .now, markdown: "---\ncourse: vlsi 3\nplace: Zürich\n---\n"),
            IndexedFile(path: try VaultPath("Five.md"), size: 1, modified: .now, markdown: "---\ncourse: Électronique\nplace: zurich\n---\n"),
        ], generation: "test")
    }

    func testAPropertysValuesAreCountedByNoteMostUsedFirstWhateverTheKeysCapitals() async throws {
        let values = try await index.propertyValues(of: "course", matching: "")
        XCTAssertEqual(values.map(\.value), ["VLSI 3", "Computer Architecture", "Électronique"],
                       "Spellings that differ in capitals are one value, written as most notes write it; then by name.")
        XCTAssertEqual(values.map(\.fileCount), [3, 1, 1])
    }

    func testEachItemOfAListIsAValue() async throws {
        let values = try await index.propertyValues(of: "teachers", matching: "")
        XCTAssertEqual(values.map(\.value), ["Ada", "Grace"])
        XCTAssertEqual(values.map(\.fileCount), [2, 1])
    }

    func testANoteWithAValueTwiceCountsOnce() async throws {
        try await index.update([
            IndexedFile(path: try VaultPath("Zero.md"), size: 1, modified: .now, markdown: "---\nmood: [calm, Calm, calm]\nMood: calm\n---\n"),
            IndexedFile(path: try VaultPath("Zest.md"), size: 1, modified: .now, markdown: "---\nmood: calm\n---\n"),
        ], generation: "test")
        let values = try await index.propertyValues(of: "mood", matching: "")
        XCTAssertEqual(values, [PropertyValueCount(value: "calm", fileCount: 2)])
    }

    func testAValueMostNotesWriteInQuotesIsTextAndNullIsNoValue() async throws {
        try await index.update([
            IndexedFile(path: try VaultPath("Ann.md"), size: 1, modified: .now, markdown: "---\nphone: \"0791\"\nyear: 2026\n---\n"),
            IndexedFile(path: try VaultPath("Bob.md"), size: 1, modified: .now, markdown: "---\nphone: [\"0791\", ~]\nyear: \"2026\"\n---\n"),
            IndexedFile(path: try VaultPath("Cleo.md"), size: 1, modified: .now, markdown: "---\nphone: 0791\nyear: null\n---\n"),
        ], generation: "test")
        let phones = try await index.propertyValues(of: "phone", matching: "")
        XCTAssertEqual(phones, [PropertyValueCount(value: "0791", fileCount: 3, isText: true)])
        let years = try await index.propertyValues(of: "year", matching: "")
        XCTAssertEqual(years, [PropertyValueCount(value: "2026", fileCount: 2, isText: false)], "As often a number as text: a number.")
    }

    func testTheQueryMatchesInsideIgnoringCapitalsAndAccents() async throws {
        let architecture = try await index.propertyValues(of: "course", matching: "arch")
        XCTAssertEqual(architecture.map(\.value), ["Computer Architecture"])
        let electronics = try await index.propertyValues(of: "course", matching: "electro")
        XCTAssertEqual(electronics.map(\.value), ["Électronique"])
        let places = try await index.propertyValues(of: "place", matching: "zur")
        XCTAssertEqual(places.map(\.fileCount), [1, 1], "Zürich and zurich differ in more than capitals, so they are two values.")
    }

    func testTheLimitKeepsTheMostUsed() async throws {
        let values = try await index.propertyValues(of: "course", matching: "", limit: 1)
        XCTAssertEqual(values.map(\.value), ["VLSI 3"])
        let missing = try await index.propertyValues(of: "missing", matching: "")
        XCTAssertTrue(missing.isEmpty)
    }

    func testFilteringTheValuesReadOnceAnswersAsTheQueryDoes() async throws {
        let all = try await index.propertyValues(of: "course", matching: "", limit: VaultIndex.maximumPropertyValuesKeptForSuggestions)
        for query in ["", "arch", "electro", "VLSI", "3", "nothing"] {
            let queried = try await index.propertyValues(of: "course", matching: query, limit: 2)
            XCTAssertEqual(VaultIndex.propertyValues(all, matching: query, limit: 2), queried, "The values for \"\(query)\"")
        }
    }
}
