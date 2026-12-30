/**
 * File: LibraryPreviewLoaderTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Which files the library asks iCloud about before it draws their tiles.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteTestSupport
@testable import GraphiteApple

final class LibraryPreviewLoaderTests: XCTestCase {
    /// Asking took iOS 26 10 ms or more for each file, and four tiles are drawn at a time, so a folder filled slowly.
    func testOnlyAFileThatAProviderCanSyncIsAskedAbout() throws {
        let vault = try TemporaryVault.make(prefix: "LibraryTiles", files: ["Vault/Lecture.md": "Text", "Vault beside/Lecture.md": "Text"], for: self)
        let ownFolder = vault.root.appendingPathComponent("Vault")
        var askedAbout: [URL] = []
        func isOnThisDevice(_ location: URL, unsyncedFolder: URL?) -> Bool {
            LibraryPreviewLoader.isOnThisDevice(location, unsyncedFolder: unsyncedFolder, askingProvider: { asked in askedAbout.append(asked); return false })
        }

        XCTAssertTrue(isOnThisDevice(ownFolder.appendingPathComponent("Lecture.md"), unsyncedFolder: ownFolder))
        XCTAssertEqual(askedAbout, [], "A file in a folder no provider syncs is here.")

        let beside = vault.root.appendingPathComponent("Vault beside/Lecture.md")
        XCTAssertFalse(isOnThisDevice(beside, unsyncedFolder: ownFolder), "The provider's answer counts for a file elsewhere.")
        let linked = ownFolder.appendingPathComponent("Linked.md")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: beside)
        XCTAssertFalse(isOnThisDevice(linked, unsyncedFolder: ownFolder), "So it does for a link to one.")
        XCTAssertFalse(isOnThisDevice(beside, unsyncedFolder: nil), "And for every file on the Mac.")
        XCTAssertEqual(askedAbout, [beside, linked, beside])
    }
}
