/**
 * File: CloudFileStatusTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The index asks the file provider only about files whose contents the file system does not show to be on the
 *              device (Docs/Snappiness-iPhone-and-iPad-todo.md section 26).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import XCTest
import Synchronization
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class CloudFileStatusTests: XCTestCase {
    /// On iOS 26 the provider takes 12 ms to answer for one file, so a vault of 1,000 notes had no index after a minute.
    func testAScanAndASaveAskTheProviderOnlyAboutTheNoteNotOnTheDisk() async throws {
        let vault = try TemporaryVault.make(prefix: "NotesOnTheDisk",
                                           files: ["Here.md": "Written on this device.\n", "Also here.md": "[[Here]]\n"], for: self).root
        // Without blocks on the disk, like a note whose contents are away. Only the system can set a placeholder's own mark.
        try Data().write(to: vault.appendingPathComponent("Elsewhere.md"))
        let handle = try FileHandle(forWritingTo: vault.appendingPathComponent("Elsewhere.md"))
        try handle.truncate(atOffset: 40)
        try handle.close()
        let questions = Mutex<[String]>([])
        let status = CloudFileStatus.lookingAtTheDiskFirst(isNotDownloadedForProvider: { location in
            questions.withLock { names in names.append(location.lastPathComponent) }
            return true
        })
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: status)

        let scan = try await index.reconcile(root: vault)

        XCTAssertEqual(questions.withLock { names in names }, ["Elsewhere.md"])
        XCTAssertEqual(scan.pendingContentFiles, 1, "The note the provider says is away waits; the two on the disk are read.")
        let found = try await index.search("Written").results
        XCTAssertEqual(found.map(\.path.rawValue), ["Here.md"])

        try Data("Written on this device, then changed.\n".utf8).write(to: vault.appendingPathComponent("Here.md"))
        try await index.refresh(paths: [VaultPath("Here.md")], root: vault)
        XCTAssertEqual(questions.withLock { names in names }, ["Elsewhere.md"], "Nor after a save.")
    }

    func testFilesOutsideICloudAreOnTheDeviceAsBefore() throws {
        let vault = try TemporaryVault.make(prefix: "OutsideICloud", files: ["Note.md": "Text.\n", "Empty.md": ""], for: self).root
        for name in ["Note.md", "Empty.md", "Missing.md"] {
            let location = vault.appendingPathComponent(name)
            XCTAssertFalse(CloudFileStatus.live.isNotDownloaded(location), name)
            XCTAssertFalse(CloudFileStatus.live.isDatalessPlaceholder(location), name)
        }
    }
}
