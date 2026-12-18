/**
 * File: VaultComparisonKeyTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The quick switcher's comparison keys: folded and normalized names and paths,
 *              stored only where they differ from the raw bytes, found either way.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import XCTest
import GRDB
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteIndex

final class VaultComparisonKeyTests: XCTestCase {
    func testSparseKeysKeepTheExactNormalizedBytesForBothSwitcherColumns() async throws {
        let vault = try TemporaryVault.make(for: self)
        let index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
        let paths = try ["Course/Plan.md", "Cafe\u{301}/Plan.md", "Course/E\u{301}tude.md"].map { try VaultPath($0) }
        let files = paths.map { path in IndexedFile(path: path, size: 1, modified: .distantPast, markdown: "A") }
        for generation in ["insert", "update"] {
            try await index.update(files, generation: generation)
            let correctKeys = try await index.databasePool.read { database in
                try paths.allSatisfy { path in
                    let statement = """
                        SELECT path_key, name_key, coalesce(path_key, path) AS lookup_path,
                               coalesce(name_key, basename) AS lookup_name FROM files WHERE path = ?
                        """
                    guard let row = try Row.fetchOne(database, sql: statement, arguments: [path.rawValue]) else { return false }
                    let pathKey = WikiLinkResolver.comparisonKey(path.rawValue)
                    let nameKey = WikiLinkResolver.comparisonKey(path.name)
                    let storedPath: String? = row["path_key"]
                    let storedName: String? = row["name_key"]
                    return (storedPath == nil) == pathKey.utf8.elementsEqual(path.rawValue.utf8)
                        && (storedName == nil) == nameKey.utf8.elementsEqual(path.name.utf8)
                        && (row["lookup_path"] as String).utf8.elementsEqual(pathKey.utf8)
                        && (row["lookup_name"] as String).utf8.elementsEqual(nameKey.utf8)
                }
            }
            XCTAssertTrue(correctKeys, generation)
            let matches = try await index.quickSwitcherMatches(for: "etude")
            XCTAssertEqual(matches.map(\.path), [paths[2]])
        }
    }
}
