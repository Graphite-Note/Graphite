/**
 * File: VaultSuggestionListsTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The lists behind suggestions are read once per version of the index, and none that changed meanwhile is kept.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

/// The lists alone, over reads that are counted: no index and no workspace is made.
@MainActor
final class VaultSuggestionListsTests: XCTestCase {
    private var indexVersion = 1
    private var propertyTypesVersion = 1
    private var readCount = 0
    /// Runs while a list is read, as a save of another note may.
    private var duringRead: () -> Void = {}
    /// Whether the vault has an index that answers.
    private var answers = true
    private var lists: VaultSuggestionLists!

    override func setUp() async throws {
        lists = VaultSuggestionLists(currentState: { [unowned self] in
            VaultSuggestionLists.NamesState(index: VaultSuggestionLists.IndexState(index: ObjectIdentifier(self), version: indexVersion),
                                            propertyTypesVersion: propertyTypesVersion)
        }, reads: VaultSuggestionLists.Reads(
            propertySummaries: { [unowned self] in answer([PropertySummary(key: "status", fileCount: 1, type: .text)]) },
            propertyValues: { [unowned self] key in answer([PropertyValueCount(value: "a value of " + key, fileCount: 1)]) },
            tagCounts: { [unowned self] in answer([TagCount(tag: "diodes", fileCount: 1)]) }))
    }

    private func answer<Answer>(_ list: Answer) -> Answer? {
        readCount += 1
        duringRead()
        return answers ? list : nil
    }

    func testTagsAreReadOnceForEachVersionOfTheIndex() async {
        for _ in 1...2 {
            let tags = await lists.tagCounts()
            XCTAssertEqual(tags.map(\.tag), ["diodes"])
        }
        XCTAssertEqual(readCount, 1)
        propertyTypesVersion += 1
        _ = await lists.tagCounts()
        XCTAssertEqual(readCount, 1, "A property's type changes no tag.")
        indexVersion += 1
        _ = await lists.tagCounts()
        XCTAssertEqual(readCount, 2)
    }

    func testEachPropertysValuesAreReadOnceHoweverItsNameIsWritten() async {
        let values = await lists.propertyValues(of: "status")
        XCTAssertEqual(values.map(\.value), ["a value of status"])
        _ = await lists.propertyValues(of: "Status")
        XCTAssertEqual(readCount, 1)
        _ = await lists.propertyValues(of: "course")
        XCTAssertEqual(readCount, 2)
        _ = await lists.propertyValues(of: "status")
        XCTAssertEqual(readCount, 2, "The values of one property do not take the place of another's.")
        indexVersion += 1
        _ = await lists.propertyValues(of: "status")
        XCTAssertEqual(readCount, 3)
    }

    func testNamesAreReadAgainForANewIndexVersionOrANewType() async {
        for _ in 1...2 { _ = await lists.propertySummaries() }
        XCTAssertEqual(readCount, 1)
        propertyTypesVersion += 1
        _ = await lists.propertySummaries()
        XCTAssertEqual(readCount, 2)
        indexVersion += 1
        _ = await lists.propertySummaries()
        XCTAssertEqual(readCount, 3)
    }

    func testAListWhoseIndexChangedWhileItWasReadIsGivenAndNotKept() async {
        duringRead = { [unowned self] in indexVersion += 1 }
        let names = await lists.propertySummaries(), tags = await lists.tagCounts(), values = await lists.propertyValues(of: "status")
        XCTAssertEqual([names.count, tags.count, values.count], [1, 1, 1])
        duringRead = {}
        _ = await lists.propertySummaries()
        _ = await lists.tagCounts()
        _ = await lists.propertyValues(of: "status")
        XCTAssertEqual(readCount, 6)
    }

    func testWithoutAnAnswerNothingIsSuggestedAndTheNextKeystrokeAsksAgain() async {
        answers = false
        let noTags = await lists.tagCounts()
        XCTAssertEqual(noTags, [])
        answers = true
        let tags = await lists.tagCounts()
        XCTAssertEqual(tags.map(\.tag), ["diodes"])
    }
}
