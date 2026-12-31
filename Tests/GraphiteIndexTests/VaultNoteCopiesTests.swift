/**
 * File: VaultNoteCopiesTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: What the index gives a copy of the vault kept elsewhere: notes with their aliases and revisions, and when
 *              links have to be resolved again. The app itself has no such copy, so nothing else here would notice a change.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class VaultNoteCopiesTests: XCTestCase {
    func testNotesAreReadInTheOrderAskedForWithTheirAliasesAndRevisions() async throws {
        let vault = try TemporaryVault.make(prefix: "CopiedNotesVault", files: [
            "Paris.md": "---\naliases: [City of Light, Lutetia]\npopulation: 2100000\n---\n",
            "Lyon.md": "Lyon"
        ], for: self).root
        let index = try await readIndex(of: vault)

        let notes = try await index.indexedNotes(atPaths: ["Paris.md", "Missing.md", "Lyon.md"])

        XCTAssertEqual(notes.map(\.record.path.rawValue), ["Paris.md", "Lyon.md"])
        XCTAssertEqual(notes.map(\.aliases), [["City of Light", "Lutetia"], []])
        XCTAssertEqual(notes.first?.record.properties.map(\.key).contains("population"), true)
        let revisions = try await index.noteRevisions()
        XCTAssertEqual(notes.map(\.revision), [revisions["Paris.md"], revisions["Lyon.md"]])
    }

    func testLinksResolveAsBeforeUntilAPathOrAnAliasChanges() async throws {
        let vault = try TemporaryVault.make(prefix: "CopiedNotesVault", files: ["Paris.md": "[[Lyon]]", "Marseille.md": "Marseille"], for: self).root
        let index = try await readIndex(of: vault)
        let stateAtFirst = try await index.linkResolutionState()
        let linksAtFirst = try await index.resolvedLinks(ofNotesAt: ["Paris.md"])
        XCTAssertEqual(linksAtFirst["Paris.md"]?.map(\.destination), [nil])

        try Data("[[Lyon]] and more".utf8).write(to: vault.appendingPathComponent("Paris.md"))
        _ = try await index.reconcile(root: vault)
        let stateAfterTyping = try await index.linkResolutionState()
        XCTAssertEqual(stateAfterTyping, stateAtFirst, "The text of a note changes no destination.")

        try Data("---\naliases: Lyon\n---\n".utf8).write(to: vault.appendingPathComponent("Marseille.md"))
        _ = try await index.reconcile(root: vault)
        let stateAfterAnAlias = try await index.linkResolutionState()
        XCTAssertNotEqual(stateAfterAnAlias, stateAtFirst)

        try Data("Lyon".utf8).write(to: vault.appendingPathComponent("Lyon.md"))
        _ = try await index.reconcile(root: vault)
        let stateAfterAFile = try await index.linkResolutionState()
        XCTAssertNotEqual(stateAfterAFile, stateAfterAnAlias)
        let links = try await index.resolvedLinks(ofNotesAt: ["Paris.md"])
        XCTAssertEqual(links["Paris.md"]?.map(\.destination), [try VaultPath("Lyon.md")])
    }

    private func readIndex(of vault: URL) async throws -> VaultIndex {
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        return index
    }
}
