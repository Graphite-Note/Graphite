/**
 * File: VaultStoreSavingTogetherTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Saving several files with one flush of the drive's cache, as a rename's link updates are saved.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

/// `VaultStore.saveTogether`: each file is saved or refused as one save would be, in the order asked.
final class VaultStoreSavingTogetherTests: XCTestCase {
    func testEachFileIsSavedOrRefusedAsAloneAndTheResultsKeepTheirOrder() async throws {
        let vault = try TemporaryVault.make(files: ["First.md": "first", "Changed elsewhere.md": "before", "Folder/Third.md": "third"], for: self).root
        let store = VaultStore(root: vault)
        let first = try VaultPath("First.md"), changed = try VaultPath("Changed elsewhere.md")
        let third = try VaultPath("Folder/Third.md"), created = try VaultPath("Folder/Created.md")
        let firstRevision = try await store.read(first).revision
        let changedRevision = try await store.read(changed).revision
        let thirdRevision = try await store.read(third).revision
        // Another app writes one of them after the revisions were read.
        try Data("another app's text, longer".utf8).write(to: vault.appendingPathComponent("Changed elsewhere.md"))

        let results = await store.saveTogether([
            (data: Data("first rewritten".utf8), path: first, expecting: .revision(firstRevision)),
            (data: Data("must not land".utf8), path: changed, expecting: .revision(changedRevision)),
            (data: Data("third rewritten".utf8), path: third, expecting: .revision(thirdRevision)),
            (data: Data("new".utf8), path: created, expecting: .absent)
        ])

        XCTAssertEqual(results.count, 4)
        XCTAssertNoThrow(try results[0].get())
        XCTAssertThrowsError(try results[1].get()) { error in XCTAssertEqual(error as? GraphiteError, .conflict) }
        XCTAssertNoThrow(try results[2].get())
        XCTAssertNoThrow(try results[3].get())
        let firstText = String(decoding: try await store.read(first).data, as: UTF8.self)
        let changedText = String(decoding: try await store.read(changed).data, as: UTF8.self)
        let thirdText = String(decoding: try await store.read(third).data, as: UTF8.self)
        let createdText = String(decoding: try await store.read(created).data, as: UTF8.self)
        XCTAssertEqual([firstText, changedText, thirdText, createdText], ["first rewritten", "another app's text, longer", "third rewritten", "new"])
        // The revision reported is the one the file now has, so a later save can expect it.
        let firstRevisionNow = try await store.read(first).revision
        XCTAssertEqual(try results[0].get(), firstRevisionNow)
    }

    func testNothingToSaveReportsNothing() async throws {
        let store = VaultStore(root: try TemporaryVault.make(for: self).root)
        let results = await store.saveTogether([])
        XCTAssertTrue(results.isEmpty)
    }
}
