/**
 * File: VaultUnreadNotesTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The notes whose text is not in the index are counted and listed without reading the row of every file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import GRDB
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class VaultUnreadNotesTests: XCTestCase {
    func testUnreadNotesAreFoundThroughTheirOwnIndex() async throws {
        let directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let queries: [(String, StatementArguments)] = [(VaultIndex.unreadNoteCountQuery, []), (VaultIndex.notesInTheCloudQuery, [4, 1_000, 10])]
        for (query, arguments) in queries {
            let plan = try await index.databasePool.read { database in
                try Row.fetchAll(database, sql: "EXPLAIN QUERY PLAN " + query, arguments: arguments).map { row -> String in row["detail"] }
            }
            XCTAssertTrue(plan.contains { step in step.contains("USING COVERING INDEX files_unread_notes") }, plan.joined(separator: "; "))
            XCTAssertFalse(plan.contains { step in step.contains("TEMP B-TREE") }, plan.joined(separator: "; "))
        }
    }

    /// A folder's scan ends with the counts of the whole vault, which are those the scan of the vault gave.
    func testAFoldersScanCountsTheUnreadNotesOfTheWholeVault() async throws {
        let vault = try TemporaryVault.make(prefix: "UnreadNotesVault", for: self).root
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Folder"), withIntermediateDirectories: true)
        let notText = Data([0xFF, 0xFE, 0x00, 0xD8])
        for name in ["Broken.md", "Broken too.markdown", "Broken picture.png", "Folder/Broken.MD"] { try notText.write(to: vault.appendingPathComponent(name)) }
        for name in ["Read.md", "Folder/Read.markdown"] { try Data("Text\n".utf8).write(to: vault.appendingPathComponent(name)) }
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))

        let ofTheVault = try await index.reconcile(root: vault)
        let ofTheFolder = try await index.reconcile(root: vault, inside: VaultPath("Folder"))

        XCTAssertEqual(ofTheVault.pendingContentFiles, 3)
        XCTAssertEqual(ofTheFolder.pendingContentFiles, 3)
        XCTAssertEqual(ofTheFolder.discoveredFiles, 6)
        XCTAssertEqual(ofTheFolder.examinedFiles, 2)
    }
}
