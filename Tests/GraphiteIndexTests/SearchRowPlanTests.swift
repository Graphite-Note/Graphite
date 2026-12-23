/**
 * File: SearchRowPlanTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Searches answered by sets of rows find what the search's SQL condition finds, in the same order, page by page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GRDB
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

/// Searches answered by sets of rows (`SearchRowPlan`) against the SQL condition they stand for.
final class SearchRowPlanTests: XCTestCase {
    private var directory: URL!
    private var index: VaultIndex!

    override func setUp() async throws {
        directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
    }

    private func note(_ path: String, _ markdown: String?, modified: Double = 100) throws -> IndexedFile {
        IndexedFile(path: try VaultPath(path), size: 1, modified: Date(timeIntervalSince1970: modified), markdown: markdown)
    }

    private func fillWithAMixedVault() async throws {
        try await index.update([
            try note("Signals/Sampling theorem.md", "Quantization and aliasing. #signals"),
            try note("Signals/Aliasing.md", "What the sampling theorem forbids.\n\nQuantization is another matter."),
            try note("Signals/100% of_it.md", "Percent and underscore"),
            try note("Élan vital.md", "Crème brûlée and STRASSE"),
            try note("Straße.md", "Die Straße ist lang"),
            try note("markdown guide.md", "How to write md files"),
            try note("Unread.md", nil),
            try note("Empty.md", ""),
            try note("Pictures/sampling.png", nil),
            try note("Board.canvas", nil),
            try note("東京.md", "私は東京都に行く sampling"),
            try note("学Swift.md", "我用Python写程序"),
        ], generation: "test")
    }

    /// Every search a plan answers, over names, words and text that differ in accents, capitals and SQL's special characters.
    func testAPlanFindsTheRowsOfTheSearchsCondition() async throws {
        try await fillWithAMixedVault()
        let queries = [
            "sampling", "SAMPLING theorem", "\"sampling theorem\"", "sampling OR élan", "-sampling", "sampling -quantization", "-(sampling OR lang)",
            "file:sampling", "file:élan", "file:ÉLAN", "file:.md", "file:100%", "file:of_it", "-file:sampling", "content:sampling", "-content:sampling",
            "straße", "strasse", "creme", "md", "sam", "nowhere", "file:nowhere", "match-case:Sampling", "ignore-case:Sampling",
            "line:(quantization aliasing)", "section:(sampling theorem)", "sampling theorem quantization aliasing", "🙂",
            "python", "-python", "content:python", "swift python", "swift OR sampling",
        ]
        for query in queries {
            let (planned, selected, isExact, conditionIsExact) = try await index.readOnAReader { database in
                let expression = try XCTUnwrap(SearchQueryParser.parse(query), query)
                let answer = try XCTUnwrap(SearchRowPlan.plan(for: expression), "\(query) needs only words and names.")
                let condition = SearchSQLCompiler.condition(for: expression)
                let names = try XCTUnwrap(SearchedNames(holding: answer.plan.nameTexts, in: database))
                let planned = try answer.plan.rows(names: names, in: database).rowIdentifiers
                let selected = try Int64.fetchAll(database, sql: "SELECT rowid FROM files WHERE \(condition.sql) ORDER BY rowid",
                                                  arguments: StatementArguments(condition.arguments))
                return (planned, selected, answer.isExact, condition.isExact)
            }
            XCTAssertEqual(planned, selected, query)
            XCTAssertEqual(isExact, conditionIsExact, query)
        }
    }

    func testSearchesThatNeedMoreThanWordsAndNamesHaveNoPlan() throws {
        let queries = [
            "/samp.*/", "tag:signals", "path:Signals", "folder:Signals", "[status]", "東京", "€", "-md", "line:(-sampling)", "sampling tag:signals",
            "one two three four five",
        ]
        for query in queries {
            XCTAssertNil(SearchRowPlan.plan(for: try XCTUnwrap(SearchQueryParser.parse(query), query)), query)
        }
    }

    /// More files than are given to SQLite one by one, so the results come from reading the names in order.
    func testAWordOfMostNotesIsPagedInEveryOrderWithoutGapsOrRepeats() async throws {
        let count = SearchedNames.maximumListedRows + 300
        let files = try (0..<count).map { number in
            try note(String(format: "Folder %d/Item %04d.md", number % 3, number / 2), number.isMultiple(of: 10) ? "other" : "common text", modified: Double(number / 4))
        }
        try await index.update(files, generation: "bulk")
        let matchingPaths = Set(files.indices.filter { number in !number.isMultiple(of: 10) }.map { number in files[number].path.rawValue })

        for sortOrder in SearchSortOrder.allCases {
            let found = try await allPages("common", sortOrder: sortOrder)
            let excluded = try await allPages("-other", sortOrder: sortOrder)
            let checked = try await allPages("line:(common text)", sortOrder: sortOrder)
            XCTAssertEqual(Set(found), matchingPaths, "\(sortOrder)")
            XCTAssertEqual(found.count, matchingPaths.count, "\(sortOrder)")
            XCTAssertEqual(excluded, found, "\(sortOrder)")
            XCTAssertEqual(checked, found, "\(sortOrder)")
        }
        let byName = try await allPages("common", sortOrder: .fileNameAscending)
        let byNameBackwards = try await allPages("common", sortOrder: .fileNameDescending)
        XCTAssertEqual(byNameBackwards, byName.reversed())
    }

    private func allPages(_ query: String, sortOrder: SearchSortOrder) async throws -> [String] {
        var paths: [String] = []
        var continuation: SearchContinuation?
        repeat {
            let page = try await index.search(query, sortOrder: sortOrder, limit: 200, after: continuation)
            paths += page.results.map(\.path.rawValue)
            continuation = page.continuation
        } while continuation != nil && paths.count < 10_000
        return paths
    }

    /// Files that share a name with most of the vault lead by their paths, after shorter names.
    func testTheShortestOfVeryManyMatchingNamesLeadAndFilesWithOneNameFollowTheirPaths() async throws {
        var files = try (0..<(SearchedNames.maximumListedRows + 50)).map { number in try note(String(format: "Folder %04d/Readme.md", number), "text") }
        files.append(try note("Z/Read.md", "text"))
        files.append(try note("A/Read.png", nil))
        files.append(try note("A/Readme first.md", "text"))
        try await index.update(files.reversed(), generation: "bulk")

        let page = try await index.search("read")

        let expectedLead = ["Z/Read.md"] + (0..<19).map { number in String(format: "Folder %04d/Readme.md", number) }
        XCTAssertEqual(page.results.prefix(VaultIndex.maximumNameMatches).map(\.path.rawValue), expectedLead)
        XCTAssertEqual(Set(page.results.map(\.path)).count, page.results.count, "A file that leads is not listed again.")
    }

    func testRowSetsJoinAsSets() {
        func rowSet(_ identifiers: [Int64]) -> SearchRowSet {
            identifiers.reduce(into: SearchRowSet(maximumRowIdentifier: 200)) { set, identifier in set.insert(identifier) }
        }
        let first = rowSet([0, 1, 63, 64, 200]), second = rowSet([1, 64, 65])
        XCTAssertEqual(first.rowIdentifiers, [0, 1, 63, 64, 200])
        XCTAssertEqual(first.count, 5)
        var union = first, intersection = first, difference = first
        union.formUnion(second)
        intersection.formIntersection(second)
        difference.subtract(second)
        XCTAssertEqual(union.rowIdentifiers, [0, 1, 63, 64, 65, 200])
        XCTAssertEqual(intersection.rowIdentifiers, [1, 64])
        XCTAssertEqual(difference.rowIdentifiers, [0, 63, 200])
        var changed = first
        changed.remove(63)
        changed.insert(201)
        changed.insert(-1)
        XCTAssertEqual(changed.rowIdentifiers, [0, 1, 64, 200], "Rows outside the index belong to no file.")
        XCTAssertFalse(changed.contains(201))
        XCTAssertFalse(changed.contains(63))
    }
}
