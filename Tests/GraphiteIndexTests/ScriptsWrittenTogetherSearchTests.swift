/**
 * File: ScriptsWrittenTogetherSearchTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: Searching for Latin words and numbers written against Chinese, Japanese, Korean or Thai.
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

final class ScriptsWrittenTogetherSearchTests: XCTestCase {
    private var directory: URL!
    private var index: VaultIndex!

    override func setUp() async throws {
        directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
    }

    private func note(_ path: String, _ markdown: String) throws -> IndexedFile {
        IndexedFile(path: try VaultPath(path), size: 1, modified: Date(timeIntervalSince1970: 100), markdown: markdown)
    }

    private func paths(_ query: String, in searchedIndex: VaultIndex? = nil) async throws -> [String] {
        try await (searchedIndex ?? index).search(query).results.map(\.path.rawValue).sorted()
    }

    private func rowCount(of searchedIndex: VaultIndex? = nil) async throws -> Int? {
        try await (searchedIndex ?? index).databasePool.read { database in
            try Int.fetchOne(database, sql: "SELECT count(*) FROM \(ScriptsWrittenTogetherSearch.table)")
        }
    }

    private func addNotes() async throws {
        try await index.update([
            note("Chinese.md", "我用Python写程序"), note("Date.md", "2026年12月22日に会う"), note("Korean.md", "나는 Swift로 만든다"),
            note("Thai.md", "ใช้Xcodeทุกวัน"), note("学Rust笔记.md", "空"), note("English.md", "Python and CPython in 1912"), note("Plain.md", "写程序"),
        ], generation: "test")
    }

    func testAWordWrittenAgainstChineseIsFoundAndLeftOut() async throws {
        try await addNotes()
        let expected: [String: [String]] = [
            "Python": ["Chinese.md", "English.md"], "pyth": ["Chinese.md", "English.md"], "\"python\"": ["Chinese.md", "English.md"],
            "ython": [], "content:Python": ["Chinese.md", "English.md"], "line:(python 程序)": ["Chinese.md"], "写程序": ["Chinese.md", "Plain.md"],
            "用Python写": ["Chinese.md"], "swift": ["Korean.md"], "xcode": ["Thai.md"], "rust": ["学Rust笔记.md"], "content:rust": [],
            "12": ["Date.md"], "2026": ["Date.md"], "\"2026 12\"": [], "-python": ["Date.md", "Korean.md", "Plain.md", "Thai.md", "学Rust笔记.md"],
        ]
        for (query, notes) in expected {
            let found = try await paths(query)
            XCTAssertEqual(found, notes, query)
        }
    }

    func testTheMatchIsPlacedOnTheWordWhereItStandsInTheNote() async throws {
        let text = "first line\n我用Python写程序"
        try await index.update([note("Chinese.md", text)], generation: "test")
        let page = try await index.search("python")
        let match = try XCTUnwrap(page.results.first?.matches.first)
        XCTAssertEqual((text as NSString).substring(with: NSRange(location: match.location, length: match.length)), "Python")
        XCTAssertEqual(match.excerpt, "我用Python写程序")
    }

    /// What the index holds follows the notes: a changed, removed or cleared note leaves no word behind.
    func testTheWordsFollowTheNotes() async throws {
        try await addNotes()
        let countWithNotes = try await rowCount()
        XCTAssertEqual(countWithNotes, 5, "Only the files with a word of two scripts have a row.")

        try await index.update([note("Chinese.md", "我用 Swift 写程序")], generation: "test")
        let afterChange = try await paths("python")
        XCTAssertEqual(afterChange, ["English.md"])

        // The note is not in the folder, so the index lets go of it.
        _ = try await index.refresh(paths: [VaultPath("Thai.md")], root: directory)
        let afterRemoval = try await paths("xcode")
        XCTAssertEqual(afterRemoval, [])
        let countAfterRemoval = try await rowCount()
        XCTAssertEqual(countAfterRemoval, 3)

        try await index.removeAllEntries()
        let countAfterClearing = try await rowCount()
        XCTAssertEqual(countAfterClearing, 0)
    }

    /// An index made by the version before gets the words from the text it holds; no note is read again.
    func testAnIndexFromTheVersionBeforeFindsTheWordsWithoutReadingANoteAgain() async throws {
        try await addNotes()
        try await index.databasePool.write { database in
            try database.execute(sql: "DROP TABLE \(ScriptsWrittenTogetherSearch.table)")
            try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'words-of-two-scripts-23'")
        }

        let migrated = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))

        let found = try await paths("Python", in: migrated)
        XCTAssertEqual(found, ["Chinese.md", "English.md"])
        let foundByName = try await paths("rust", in: migrated)
        XCTAssertEqual(foundByName, ["学Rust笔记.md"])
        let count = try await rowCount(of: migrated)
        XCTAssertEqual(count, 5)
        let filesToRead = try await migrated.databasePool.read { database in try Int.fetchOne(database, sql: "SELECT count(*) FROM files WHERE size = -1") }
        XCTAssertEqual(filesToRead, 0)
    }

    /// The index and `SearchMatcher` give the same answer for every query over words of two scripts.
    func testTheIndexAndTheMatcherAgree() async throws {
        let pieces = ["ab", "abc", "1", "é", "学", "习写", "ไม้", " ", "-", "Ab", "я"]
        var generator = SeededGenerator(state: 20_261_222)
        var texts: [String: String] = [:]
        for number in 0..<400 {
            texts["Note \(number).md"] = (0..<Int.random(in: 2...8, using: &generator)).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined()
        }
        try await index.update(texts.map { path, text in try note(path, text) }, generation: "test")
        for query in ["ab", "abc", "\"ab\"", "\"ab ab\"", "\"ab é\"", "é", "я", "\"1 ab\"", "\"я ab\""] {
            var matcher = SearchMatcher(expression: try XCTUnwrap(SearchQueryParser.parse("content:" + query)))
            let expected = try texts.filter { path, text in
                matcher.matches(SearchableFile(path: try VaultPath(path), content: text, tags: [], properties: []))
            }.keys.sorted()
            XCTAssertFalse(expected.isEmpty, query)
            var page = try await index.search("content:" + query, limit: 50)
            var found = page.results.map(\.path.rawValue)
            while let continuation = page.continuation {
                page = try await index.search("content:" + query, limit: 50, after: continuation)
                found += page.results.map(\.path.rawValue)
            }
            XCTAssertEqual(found.sorted(), expected, query)
        }
    }

    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }
}
