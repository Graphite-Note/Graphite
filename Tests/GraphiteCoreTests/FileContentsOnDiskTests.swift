/**
 * File: FileContentsOnDiskTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Which files the file system shows to be on the device, and that a plugin's background read asks the file
 *              provider only about the others.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import XCTest
import Synchronization
@testable import GraphiteCore
import GraphiteTestSupport

final class FileContentsOnDiskTests: XCTestCase {
    private func fileStatus(mode: mode_t = S_IFREG, flags: UInt32 = 0, blocks: Int64 = 8) -> stat {
        var fileStatus = stat()
        fileStatus.st_mode = mode | 0o644
        fileStatus.st_flags = flags
        fileStatus.st_blocks = blocks
        return fileStatus
    }

    func testOnlyAFileWithItsContentsOnTheDiskIsHereForCertain() {
        XCTAssertTrue(FileContentsOnDisk.areHere(fileStatus()))
        XCTAssertTrue(FileContentsOnDisk.areHere(fileStatus(flags: UInt32(UF_HIDDEN))), "Another mark says nothing of the contents.")
        XCTAssertFalse(FileContentsOnDisk.areHere(fileStatus(flags: UInt32(SF_DATALESS))), "Marked as a placeholder.")
        XCTAssertFalse(FileContentsOnDisk.areHere(fileStatus(blocks: 0)), "No blocks, as an empty file.")
        XCTAssertFalse(FileContentsOnDisk.areHere(fileStatus(mode: S_IFLNK)), "A link.")
        XCTAssertFalse(FileContentsOnDisk.areHere(fileStatus(mode: S_IFDIR)), "A folder.")
        XCTAssertFalse(FileContentsOnDisk.areHere(nil), "The file system cannot say.")
    }

    /// The plugin runtime reads a whole vault in the background, and the provider takes 10 ms or more for each file on iOS 26.5.
    func testABackgroundReadOfAPluginAsksTheProviderOnlyAboutTheNoteNotOnTheDisk() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginNotesOnTheDisk", files: ["Here.md": "Written on this device.\n"], for: self).root
        try makeFileWithoutBlocks(vault.appendingPathComponent("Elsewhere.md"))
        let questions = Mutex<[String]>([])
        let bridge = CommunityPluginVaultBridge(store: VaultStore(root: vault), isNotDownloadedForProvider: { location in
            questions.withLock { names in names.append(location.lastPathComponent) }
            return true
        }, deletionMethod: { .permanent })

        let here = try await read("Here.md", isSkippingCloudFiles: true, through: bridge)
        XCTAssertEqual(here["text"] as? String, "Written on this device.\n", "The provider's answer is not asked for, so it cannot keep the note away.")
        XCTAssertEqual(questions.withLock { names in names }, [])

        let elsewhere = try await read("Elsewhere.md", isSkippingCloudFiles: true, through: bridge)
        XCTAssertEqual(elsewhere["isNotDownloaded"] as? Bool, true)
        XCTAssertNil(elsewhere["text"])
        XCTAssertEqual(questions.withLock { names in names }, ["Elsewhere.md"])

        // A read that a plugin asks for downloads the note, so nothing is asked beforehand.
        let askedFor = try await read("Elsewhere.md", isSkippingCloudFiles: false, through: bridge)
        XCTAssertNotNil(askedFor["text"])
        XCTAssertEqual(questions.withLock { names in names }, ["Elsewhere.md"])
    }

    /// Like a note whose contents are away: a size, and no blocks. Only the system can set a placeholder's own mark.
    private func makeFileWithoutBlocks(_ location: URL) throws {
        try Data().write(to: location)
        let handle = try FileHandle(forWritingTo: location)
        try handle.truncate(atOffset: 40)
        try handle.close()
    }

    private func read(_ path: String, isSkippingCloudFiles: Bool, through bridge: CommunityPluginVaultBridge) async throws -> [String: Any] {
        let message: [String: Any] = ["operation": "vault.read", "path": path, "encoding": "utf8", "isSkippingCloudFiles": isSkippingCloudFiles]
        let answer = await bridge.respond(to: try JSONSerialization.data(withJSONObject: message))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: answer) as? [String: Any])
    }
}
