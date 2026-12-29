/**
 * File: SidebarSearchTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The sidebar's search runs, pages, refuses and forgets by itself, over an index alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// The search alone, over the index of a small folder: no workspace is made.
@MainActor
final class SidebarSearchTests: XCTestCase {
    /// More notes than the index gives in one page of results (50).
    private static let noteCount = 70

    private var preferences: GraphitePreferences!
    private var search: SidebarSearch!

    override func setUp() async throws {
        preferences = GraphitePreferences(defaults: try IsolatedDeviceState.make(prefix: "SidebarSearch", for: self).preferences)
        search = SidebarSearch(preferences: preferences, clock: ManualClock())
    }

    private func makeIndex(files: [String: String]) async throws -> VaultIndex {
        let vault = try TemporaryVault.make(prefix: "SidebarSearch", files: files, for: self)
        let indexFolder = try TemporaryVault.make(prefix: "SidebarSearchIndex", for: self)
        let index = try VaultIndex(databaseURL: indexFolder.location(of: "index.sqlite"))
        _ = try await index.reconcile(root: vault.root)
        return index
    }

    private func makeIndexOfManyNotes() async throws -> VaultIndex {
        let notes = (1...Self.noteCount).map { number in ("Lecture \(number).md", "About diodes.") }
        return try await makeIndex(files: Dictionary(uniqueKeysWithValues: notes))
    }

    func testTheNotesFoundAreShownWithTheIndexVersionTheyWereReadAt() async throws {
        let index = try await makeIndex(files: ["Diodes.md": "Forward bias.", "Resistors.md": "Ohm."])
        search.query = "bias"
        try await search.run(in: index, atIndexVersion: 7)
        XCTAssertEqual(search.results.map(\.path.rawValue), ["Diodes.md"])
        XCTAssertNil(search.continuation)
        XCTAssertEqual(search.searchedIndexVersion, 7)
    }

    func testAnInvalidPatternSaysWhyAndShowsNoResults() async throws {
        let index = try await makeIndex(files: ["Diodes.md": "Forward bias."])
        search.query = "bias"
        try await search.run(in: index, atIndexVersion: 1)
        search.query = "/(/"
        try await search.run(in: index, atIndexVersion: 2)
        XCTAssertEqual(search.queryProblem, "/(/ is not a valid regular expression.")
        XCTAssertEqual(search.results, [])
        XCTAssertEqual(search.searchedIndexVersion, 2)
    }

    func testTheResultsOfAnOlderQueryAreNotShown() async throws {
        let index = try await makeIndex(files: ["Diodes.md": "Forward bias."])
        let search: SidebarSearch = search
        search.query = "bias"
        // It runs at once, on the main actor, up to its read of the index, and resumes only when this test next waits.
        let olderSearch = Task.immediate { @MainActor in try await search.run(in: index, atIndexVersion: 1) }
        search.query = "something else"
        try await olderSearch.value
        XCTAssertEqual(search.results, [])
        XCTAssertNil(search.searchedIndexVersion, "The search for the older query ended as if it had never run.")
    }

    func testTheNextPageAddsEachRemainingNoteOnce() async throws {
        let index = try await makeIndexOfManyNotes()
        search.query = "diodes"
        try await search.run(in: index, atIndexVersion: 1)
        XCTAssertLessThan(search.results.count, Self.noteCount)
        XCTAssertNotNil(search.continuation)

        try await search.loadMore(from: index)
        XCTAssertEqual(search.results.count, Self.noteCount)
        XCTAssertEqual(Set(search.results.map(\.path)).count, Self.noteCount)
        XCTAssertFalse(search.isLoadingMore)
    }

    func testASearchThatFollowsChangesKeepsEveryPageShown() async throws {
        let index = try await makeIndexOfManyNotes()
        search.query = "diodes"
        try await search.run(in: index, atIndexVersion: 1)
        try await search.loadMore(from: index)

        try await search.run(in: index, atIndexVersion: 2, followsChanges: true)
        XCTAssertEqual(search.results.count, Self.noteCount, "The list does not jump back to its first page.")

        try await search.run(in: index, atIndexVersion: 2)
        XCTAssertLessThan(search.results.count, Self.noteCount, "A search asked for anew starts at its first page.")
    }

    func testClearingForgetsTheQueryItsResultsAndTheNextPage() async throws {
        let index = try await makeIndexOfManyNotes()
        search.query = "diodes"
        try await search.run(in: index, atIndexVersion: 1)
        search.clear()
        XCTAssertEqual(search.query, "")
        XCTAssertEqual(search.results, [])
        XCTAssertNil(search.continuation)
    }
}
