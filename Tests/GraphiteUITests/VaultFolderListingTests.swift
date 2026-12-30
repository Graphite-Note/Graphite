/**
 * File: VaultFolderListingTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The folder walk of the Move sheet lists visible folders and stops when its task is cancelled (HUNT-114).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

final class VaultFolderListingTests: XCTestCase {
    private var vault: URL!

    override func setUpWithError() throws {
        vault = try TemporaryVault.make(prefix: "VaultFolderListing", for: self).root
        for folder in ["Courses/Physics", "Courses/Mathematics", "Archive", ".obsidian/plugins", "Empty"] {
            try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try Data("# Note\n".utf8).write(to: vault.appendingPathComponent("Courses/Note.md"))
    }

    func testFoldersAreListedInNameOrderWithoutHiddenOnesOrFiles() throws {
        let folders = try VaultFolderListing.folders(in: vault)

        XCTAssertEqual(folders.map(\.rawValue), ["Archive", "Courses", "Courses/Mathematics", "Courses/Physics", "Empty"])
    }

    /// The folders are read from each folder's own list, which has every item in it: what the system hides, a link to a folder
    /// and what is inside a package are no folders to move a note into.
    func testLinksHiddenFoldersAndTheInsideOfPackagesAreLeftOut() throws {
        for folder in ["Été/Zürich 1", "Été/Zürich 10", "Été/Zürich 2", "Lectures.md/Week 1", "Letter.rtfd/Pictures", "Secret/Inside"] {
            try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("Link"), withDestinationURL: vault.appendingPathComponent("Courses"))
        var secret = vault.appendingPathComponent("Secret"), hidden = URLResourceValues()
        hidden.isHidden = true
        try secret.setResourceValues(hidden)

        let folders = try VaultFolderListing.folders(in: vault)

        XCTAssertEqual(folders.map(\.rawValue), ["Archive", "Courses", "Courses/Mathematics", "Courses/Physics", "Empty", "Été", "Été/Zürich 1", "Été/Zürich 2",
                                                 "Été/Zürich 10", "Lectures.md", "Lectures.md/Week 1", "Letter.rtfd"])
    }

    /// A walk nobody waits for any longer used to go on to its end, once for every time the sheet was opened.
    func testAWalkInACancelledTaskStops() async throws {
        let root = vault!
        let walk = Task<[VaultPath], Error> {
            while !Task.isCancelled { await Task.yield() }
            return try VaultFolderListing.folders(in: root)
        }
        walk.cancel()

        do {
            _ = try await walk.value
            XCTFail("The walk should have stopped.")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }
}
