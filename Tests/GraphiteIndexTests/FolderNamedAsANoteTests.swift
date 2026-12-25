/**
 * File: FolderNamedAsANoteTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A folder called “Lectures.md” is looked into also when the system takes it for a package, as an app that
 *              claims “.md” has it do; a real package is not, and a named pipe is no note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import XCTest
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

final class FolderNamedAsANoteTests: XCTestCase {
    private func markAsPackage(_ location: URL) throws {
        var location = location, values = URLResourceValues()
        values.isPackage = true
        try location.setResourceValues(values)
        XCTAssertEqual(try URL(fileURLWithPath: location.path).resourceValues(forKeys: [.isPackageKey]).isPackage, true)
    }

    /// Its notes were gone from search, links and tags, and a rename of the folder left the links to them as they were.
    func testTheNotesOfAFolderNamedAsANoteAreIndexedRefreshedAndMoved() async throws {
        let vault = try TemporaryVault.make(prefix: "FolderNamedAsANote",
                                            files: ["Lectures.md/Week 1.md": "zebraword", "Game.app/Read me.md": "zebraword", "Links.md": "[[Lectures.md/Week 1]]"],
                                            for: self)
        for name in ["Lectures.md", "Game.app"] { try markAsPackage(vault.location(of: name)) }
        XCTAssertEqual(mkfifo(vault.location(of: "Pipe.md").path, 0o644), 0)
        let index = try VaultIndex(databaseURL: vault.root.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault.root)
        var found = try await index.search("zebraword").results.map(\.path.rawValue)
        XCTAssertEqual(found, ["Lectures.md/Week 1.md"])
        let pipeCount = try await index.fileCount(named: "Pipe.md")
        XCTAssertEqual(pipeCount, 0)

        let added = try VaultPath("Lectures.md/Week 2.md")
        try Data("okapiword".utf8).write(to: vault.location(of: added.rawValue))
        try await index.refresh(paths: [added], root: vault.root)
        found = try await index.search("okapiword").results.map(\.path.rawValue)
        XCTAssertEqual(found, [added.rawValue])

        let operations = VaultFileOperations(store: VaultStore(root: vault.root), index: index)
        let folder = try VaultPath("Lectures.md"), destination = try VaultPath("Talks.md")
        let plan = try await operations.linkUpdates(forMoving: folder, to: destination)
        let report = try await operations.move(folder, to: destination, applying: plan)
        XCTAssertEqual(Set(report.moves.keys.map(\.rawValue)), ["Lectures.md/Week 1.md", "Lectures.md/Week 2.md"])
        XCTAssertEqual(try String(contentsOf: vault.location(of: "Links.md"), encoding: .utf8), "[[Talks.md/Week 1]]")
    }

    /// The note stayed in search, links and tags, with a text no file has any more.
    func testANoteAnotherAppReplacedWithAFolderLeavesTheIndex() async throws {
        let vault = try TemporaryVault.make(prefix: "FolderInPlaceOfANote", files: ["Week 1.md": "zebraword", "Week 2.md": "zebraword"], for: self)
        let index = try VaultIndex(databaseURL: vault.root.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault.root)
        let note = try VaultPath("Week 1.md")
        try FileManager.default.removeItem(at: vault.location(of: note.rawValue))
        try vault.writeFile("Week 1.md/Inside.md", text: "zebraword")

        _ = try await index.reconcile(root: vault.root, inside: note)
        var found = try await index.search("zebraword").results.map(\.path.rawValue).sorted()
        XCTAssertEqual(found, ["Week 1.md/Inside.md", "Week 2.md"])

        // A note again before the folder is looked into: its row stays.
        try FileManager.default.removeItem(at: vault.location(of: note.rawValue))
        try vault.writeFile("Week 1.md", text: "zebraword")
        try await index.refresh(paths: [note, VaultPath("Week 1.md/Inside.md")], root: vault.root)
        _ = try await index.reconcile(root: vault.root, inside: note)
        found = try await index.search("zebraword").results.map(\.path.rawValue).sorted()
        XCTAssertEqual(found, ["Week 1.md", "Week 2.md"])
    }
}
