/**
 * File: ScanBatchesTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: Checks that a scan that prepares one batch of notes while it writes another leaves every note in the index
 *              with its own text and links, and SQLite's log as it found it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import GRDB
import XCTest
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

final class ScanBatchesTests: XCTestCase {
    func testAScanOfManyBatchesKeepsEachNotesOwnTextAndLinks() async throws {
        let vault = try TemporaryVault.make(prefix: "ScanBatches", for: self).root
        let noteCount = VaultIndex.maximumBatchFileCount * 5 + 3, brokenNote = VaultIndex.maximumBatchFileCount * 2 + 2
        for number in 0..<noteCount {
            let text = number == brokenNote ? Data([0xFF, 0xFE, 0x00]) : Data("---\naliases: [Alias \(number)]\n---\n# Title \(number)\nword\(number) [[Note \((number + 1) % noteCount)]]".utf8)
            try text.write(to: vault.appendingPathComponent("Note \(number).md"))
        }
        let index = try VaultIndex(databaseURL: try TemporaryVault.make(prefix: "ScanBatchesIndex", for: self).root.appendingPathComponent("index.sqlite"))

        let report = try await index.reconcile(root: vault)

        XCTAssertEqual(report.updatedFiles, noteCount)
        XCTAssertEqual(report.failedPaths.count, 1, "The note that is not text, and no other: \(report.failedPaths)")
        XCTAssertEqual(report.pendingContentFiles, 1)
        let rows = try await index.databasePool.read { database in
            try Row.fetchAll(database, sql: """
                SELECT files.path, files.title, aliases.alias, links.target, search.body FROM files
                JOIN aliases ON aliases.path = files.path JOIN links ON links.source = files.path JOIN search ON search.rowid = files.rowid
                """).map { row in [row[0] as String, row[1], row[2], row[3], row[4]] }
        }
        XCTAssertEqual(rows.count, noteCount - 1)
        for row in rows {
            let number = try XCTUnwrap(Int(row[0].dropFirst("Note ".count).dropLast(".md".count)))
            XCTAssertEqual(row[1...3].map { text in text.lowercased() }, ["title \(number)", "alias \(number)", "note \((number + 1) % noteCount)"])
            XCTAssertTrue(row[4].contains("word\(number) "), "The note's own text.")
        }
        let checkpointPageCount = try await index.databasePool.writeWithoutTransaction { database in try Int.fetchOne(database, sql: "PRAGMA wal_autocheckpoint") }
        XCTAssertEqual(checkpointPageCount, 1_000, "The scan's own number does not outlive it.")
        let secondReport = try await index.reconcile(root: vault)
        XCTAssertEqual(secondReport.updatedFiles, 0, "Every note was written.")
    }
}
