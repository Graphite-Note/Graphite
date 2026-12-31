/**
 * File: VaultStoreSavingTogetherTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Saving several files with one flush of the drive's cache, as a rename's link updates are saved.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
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

    func testManyFilesSavedSideBySideKeepTheirOwnTextsAndResults() async throws {
        var files: [String: String] = [:]
        for number in 0..<40 { files["Note \(number).md"] = "before \(number)" }
        let vault = try TemporaryVault.make(files: files, for: self).root
        let store = VaultStore(root: vault)
        var saves: [(data: Data, path: VaultPath, expecting: WriteExpectation)] = []
        for number in 0..<40 {
            let path = try VaultPath("Note \(number).md")
            // Every seventh expects a text the file never had.
            let revision = number.isMultiple(of: 7) ? FileRevision.of(Data("other".utf8)) : try await store.read(path).revision
            saves.append((Data("after \(number)".utf8), path, .revision(revision)))
        }

        let results = await store.saveTogether(saves)

        for number in 0..<40 {
            let text = try String(contentsOf: vault.appendingPathComponent("Note \(number).md"), encoding: .utf8)
            if number.isMultiple(of: 7) {
                XCTAssertThrowsError(try results[number].get()) { error in XCTAssertEqual(error as? GraphiteError, .conflict) }
                XCTAssertEqual(text, "before \(number)")
            } else {
                XCTAssertEqual(try results[number].get(), FileRevision.of(Data("after \(number)".utf8)))
                XCTAssertEqual(text, "after \(number)")
            }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path).count, 40, "Nothing of the writing is left in the vault.")
    }

    /// Under one name, or under two that are one file where capitals and the way an accent is written do not count.
    func testAFileNamedTwiceIsSavedInTheOrderAsked() async throws {
        let vault = try TemporaryVault.make(files: ["Re\u{301}sume\u{301}.md": "0"], for: self).root
        // A volume where capitals or accents count holds only the first of them.
        let names = ["Re\u{301}sume\u{301}.md", "R\u{E9}sum\u{E9}.md", "r\u{E9}sum\u{E9}.md"].filter { name in
            FileManager.default.fileExists(atPath: vault.appendingPathComponent(name).path)
        }
        let store = VaultStore(root: vault)
        let results = await store.saveTogether(try (1...24).map { number in
            (data: Data("\(number)".utf8), path: try VaultPath(names[number % names.count]), expecting: .revision(FileRevision.of(Data("\(number - 1)".utf8))))
        })
        XCTAssertNoThrow(try results.map { result in try result.get() })
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent(names[0]), encoding: .utf8), "24")
    }

    func testAPathOutsideTheVaultFailsAloneAmongOthers() async throws {
        let outside = try TemporaryVault.make(for: self).root
        let vault = try TemporaryVault.make(files: ["First.md": "1", "Last.md": "3"], for: self).root
        try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("Elsewhere"), withDestinationURL: outside)
        let results = await VaultStore(root: vault).saveTogether([
            (data: Data("one".utf8), path: try VaultPath("First.md"), expecting: .revision(FileRevision.of(Data("1".utf8)))),
            (data: Data("two".utf8), path: try VaultPath("Elsewhere/Second.md"), expecting: .absent),
            (data: Data("three".utf8), path: try VaultPath("Last.md"), expecting: .revision(FileRevision.of(Data("3".utf8))))
        ])
        XCTAssertEqual(try results[0].get(), FileRevision.of(Data("one".utf8)))
        XCTAssertThrowsError(try results[1].get())
        XCTAssertEqual(try results[2].get(), FileRevision.of(Data("three".utf8)))
    }

    func testNothingToSaveReportsNothing() async throws {
        let store = VaultStore(root: try TemporaryVault.make(for: self).root)
        let results = await store.saveTogether([])
        XCTAssertTrue(results.isEmpty)
    }
}
