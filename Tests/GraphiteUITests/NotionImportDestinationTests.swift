/**
 * File: NotionImportDestinationTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: What the open vault answers the Importer about the folders it holds.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 01/01/2027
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
        let destination = NoteAppImportDestination(store: VaultStore(root: vault), pause: NoteAppImportPause(),
                                                  filesWritten: NoteAppImportWrittenFiles(root: vault) { _ in })

        let namesInTheVault = try await destination.names(inFolderAt: .vaultFolder)
        let course = try XCTUnwrap(ImporterCore.VaultPath(components: ["Course"]))
        let namesInTheCourse = try await destination.names(inFolderAt: course)
        let link = try XCTUnwrap(ImporterCore.VaultPath(components: ["Course", "Again"]))
        let namesBehindTheLink = try await destination.names(inFolderAt: link)

        XCTAssertEqual(namesInTheVault, ["Course"])
        XCTAssertEqual(namesInTheCourse.sorted(), ["Again", "Week 1.md"])
        XCTAssertEqual(namesBehindTheLink, [])
    }

    /// The report shows only the message of a `ReportedError`; the Importer tells its own errors apart by their type.
    func testARefusedWriteIsWordedAndTheImportersOwnErrorsStay() async throws {
        let vault = try TemporaryVault.make(prefix: "NotionImportDestination", files: ["Taken.md": "Notes"], for: self).root
        let destination = NoteAppImportWordedDestination(destination: NoteAppImportDestination(
            store: VaultStore(root: vault), pause: NoteAppImportPause(), filesWritten: NoteAppImportWrittenFiles(root: vault) { _ in }))
        let insideAFile = try XCTUnwrap(ImporterCore.VaultPath(components: ["Taken.md", "Folder"]))
        let taken = try XCTUnwrap(ImporterCore.VaultPath(components: ["Taken.md"]))

        do {
            try await destination.createFolder(at: insideAFile)
            XCTFail("A folder was made inside a file")
        } catch {
            let reported = try XCTUnwrap(error as? ReportedError)
            XCTAssertFalse(reported.message.contains("Domain"), reported.message)
            XCTAssertFalse(reported.message.hasSuffix("."), "the report ends the sentence")
        }
        do {
            try await destination.writeNewFile(Array("New".utf8), at: taken)
            XCTFail("A note was replaced")
        } catch {
            XCTAssertEqual(error as? ImportDestinationError, .fileAlreadyExists(taken))
        }
        XCTAssertTrue(NoteAppImportWordedErrors.worded(CancellationError()) is CancellationError)
        XCTAssertEqual(NoteAppImportRun.failureMessage(for: ReportedError("the disk is full")), "The import could not be finished (the disk is full).")
    }
}
