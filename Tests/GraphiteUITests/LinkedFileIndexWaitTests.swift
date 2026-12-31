/**
 * File: LinkedFileIndexWaitTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A link that arrives before the vault is read opens a note at the path it writes at once and any other as
 *              soon as the scan has found it, and says the note is missing once the scan ended or a person would no longer wait.
 *
 * Authors: Bahey Shalash
 * Version: 0.04
 * Date: 29/12/2026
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

    /// A workspace whose vault has a note its index has not read, in a folder the link does not name.
    private func makeUnreadWorkspace(files: [String: String] = ["Notes/Target.md": "The linked note."]) throws -> (WorkspaceModel, VaultIndex, URL) {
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
        workspace.indexScan.hasFinished = true

        let opened = await opening.value
        XCTAssertEqual(opened, try VaultPath("Notes/Target.md"))
        XCTAssertEqual(clock.now, .zero, "No time had to pass.")
    }

    /// The Guide vault's first opening said "No file in “Graphite Guide” matches “Start here”" when the scan of the new
    /// folder took more than ten seconds, with the note there (2026-12-22).
    func testANoteAtThePathTheLinkWritesOpensBeforeTheScanFindsIt() async throws {
        let (workspace, _, _) = try makeUnreadWorkspace(files: ["Start here.md": "Welcome.", "1 Learn/Lesson 1.md": "## First\n\nA lesson."])
        let start = await workspace.openLinkedFile("Start here")
        XCTAssertEqual(start, try VaultPath("Start here.md"))
        let lesson = await workspace.openLinkedFile("1 Learn/Lesson 1#First")
        XCTAssertEqual(lesson, try VaultPath("1 Learn/Lesson 1.md"))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(clock.pendingSleepDurations, [], "Nothing was waited for.")
    }

    /// The link that starts the app made a second note at the vault's top.
    func testALinksTextWaitsForTheScanToFindTheNoteItIsAddedTo() async throws {
        let (workspace, index, vault) = try makeUnreadWorkspace(files: ["Journal/Log.md": "First"])
        let link = try XCTUnwrap(URL(string: "obsidian://new?name=Log&content=Second&append=true&silent=true"))
        let adding = Task { await workspace.handle(link) }
        try await waitUntil("the link waits for the scan") { self.clock.pendingSleepDurations.contains(.seconds(10)) }

        _ = try await index.reconcile(root: vault)
        workspace.indexScan.hasFinished = true

        await adding.value
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(try String(contentsOf: vault.appendingPathComponent("Journal/Log.md"), encoding: .utf8).contains("Second"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Log.md").path), "No second note.")
    }

    func testAMissingNoteIsReportedOnceTheScanEnds() async throws {
        let (workspace, _, _) = try makeUnreadWorkspace()
        let opening = Task { await workspace.openLinkedFile("Nowhere") }
        try await waitUntil("the link waits for the scan") { self.clock.pendingSleepDurations.contains(.seconds(10)) }
        workspace.indexScan.hasFinished = true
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

    /// The pictures of a note's properties stayed bare names when the note was shown before the vault was read (2026-12-29).
    func testAPropertysPictureWaitsForTheScanToFindIt() async throws {
        let (workspace, index, vault) = try makeUnreadWorkspace(files: ["Trip.md": "Text.", "Attachments/Photo.png": "A picture."])
        let findPicture = try XCTUnwrap(workspace.propertySuggestionLookup(linkingFrom: try VaultPath("Trip.md")).pictureLocation)
        let finding = Task { await findPicture("Photo.png") }
        try await waitUntil("the picture waits for the scan") { self.clock.pendingSleepDurations.contains(.seconds(10)) }

        _ = try await index.reconcile(root: vault)
        workspace.indexScan.hasFinished = true

        let location = await finding.value
        XCTAssertEqual(location, try VaultPath("Attachments/Photo.png").url(in: vault))
    }

    /// The cover of the first note shown in a new vault stayed "Banner not found" (2026-12-22).
    func testACoverWaitsForTheScanToFindItsPicture() async throws {
        let (workspace, index, vault) = try makeUnreadWorkspace(files: ["Start here.md": "Welcome.", "Attachments/Cover.png": "A picture."])
        let note = try VaultPath("Start here.md")
        let finding = Task { await workspace.notePicture(.vaultFile(linkTarget: "Cover.png"), from: note) }
        try await waitUntil("the cover waits for the scan") { self.clock.pendingSleepDurations.contains(.seconds(10)) }

        _ = try await index.reconcile(root: vault)
        workspace.indexScan.hasFinished = true

        let picture = await finding.value
        let path = try VaultPath("Attachments/Cover.png")
        XCTAssertEqual(picture, .vaultFile(path: path, location: try path.url(in: vault)))
        let missing = await workspace.notePicture(.vaultFile(linkTarget: "Nowhere.png"), from: note)
        XCTAssertNil(missing, "Once the scan has ended, a missing picture is said to be missing.")
    }
}
