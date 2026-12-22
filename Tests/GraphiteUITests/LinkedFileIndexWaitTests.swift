/**
 * File: LinkedFileIndexWaitTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A link that arrives before the vault is read opens its note as soon as the scan has found it, and says the
 *              note is missing once the scan ended or a person would no longer wait.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteIndex
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class LinkedFileIndexWaitTests: XCTestCase {
    private let clock = ManualClock()

    /// A workspace whose vault has a note its index has not read.
    private func makeUnreadWorkspace(files: [String: String] = ["Target.md": "The linked note."]) throws -> (WorkspaceModel, VaultIndex, URL) {
        let vault = try TemporaryVault.make(prefix: "LinkedFileWait", files: files, for: self).root.resolvingSymlinksInPath()
        let indexFolder = try TemporaryVault.make(prefix: "LinkedFileWaitIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace(clock: clock)
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        workspace.index = index
        return (workspace, index, vault)
    }

    func testTheNoteOpensAsTheScanFindsItWithoutWaitingForATimer() async throws {
        let (workspace, index, vault) = try makeUnreadWorkspace()
        let opening = Task { await workspace.openLinkedFile("Target") }
        try await waitUntil("the link waits for the scan") { self.clock.pendingSleepDurations.contains(.seconds(10)) }

        _ = try await index.reconcile(root: vault)
        workspace.hasCompletedIndexScan = true

        let opened = await opening.value
        XCTAssertEqual(opened, try VaultPath("Target.md"))
        XCTAssertEqual(clock.now, .zero, "No time had to pass.")
    }

    /// The link that starts the app made a second note at the vault's top.
    func testALinksTextWaitsForTheScanToFindTheNoteItIsAddedTo() async throws {
        let (workspace, index, vault) = try makeUnreadWorkspace(files: ["Journal/Log.md": "First"])
        let link = try XCTUnwrap(URL(string: "obsidian://new?name=Log&content=Second&append=true&silent=true"))
        let adding = Task { await workspace.handle(link) }
        try await waitUntil("the link waits for the scan") { self.clock.pendingSleepDurations.contains(.seconds(10)) }

        _ = try await index.reconcile(root: vault)
        workspace.hasCompletedIndexScan = true

        await adding.value
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(try String(contentsOf: vault.appendingPathComponent("Journal/Log.md"), encoding: .utf8).contains("Second"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Log.md").path), "No second note.")
    }

    func testAMissingNoteIsReportedOnceTheScanEnds() async throws {
        let (workspace, _, _) = try makeUnreadWorkspace()
        let opening = Task { await workspace.openLinkedFile("Nowhere") }
        try await waitUntil("the link waits for the scan") { self.clock.pendingSleepDurations.contains(.seconds(10)) }
        workspace.hasCompletedIndexScan = true
        let opened = await opening.value
        XCTAssertNil(opened)
        XCTAssertNotNil(workspace.errorMessage)
    }

    func testAScanThatTakesTooLongIsNotWaitedFor() async throws {
        let (workspace, _, _) = try makeUnreadWorkspace()
        let opening = Task { await workspace.openLinkedFile("Target") }
        try await waitUntil("the link waits for the scan") { self.clock.pendingSleepDurations.contains(.seconds(10)) }
        clock.advance(by: .seconds(10))
        let opened = await opening.value
        XCTAssertNil(opened)
        XCTAssertNotNil(workspace.errorMessage)
    }
}
