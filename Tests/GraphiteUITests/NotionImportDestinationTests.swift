/**
 * File: NotionImportDestinationTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: What the open vault answers the Importer about the folders it holds.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
import ImporterCore
@testable import GraphiteUI

/// The Importer reads the names of the whole vault before it plans its links.
final class NotionImportDestinationTests: XCTestCase {
    /// A link back to the vault's own folder would be read again and again, each time one folder deeper.
    func testALinkToAFolderIsNoFolderToRead() async throws {
        let vault = try TemporaryVault.make(prefix: "NotionImportDestination", files: ["Course/Week 1.md": "Notes"], for: self).root
        try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("Course/Again"), withDestinationURL: vault)
        let destination = NotionImportDestination(store: VaultStore(root: vault), pause: NotionImportPause(),
                                                  filesWritten: NotionImportWrittenFiles { _ in })

        let namesInTheVault = try await destination.names(inFolderAt: .vaultFolder)
        let course = try XCTUnwrap(ImporterCore.VaultPath(components: ["Course"]))
        let namesInTheCourse = try await destination.names(inFolderAt: course)
        let link = try XCTUnwrap(ImporterCore.VaultPath(components: ["Course", "Again"]))
        let namesBehindTheLink = try await destination.names(inFolderAt: link)

        XCTAssertEqual(namesInTheVault, ["Course"])
        XCTAssertEqual(namesInTheCourse.sorted(), ["Again", "Week 1.md"])
        XCTAssertEqual(namesBehindTheLink, [])
    }
}
