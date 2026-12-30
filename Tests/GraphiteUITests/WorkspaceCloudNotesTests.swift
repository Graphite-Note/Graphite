/**
 * File: WorkspaceCloudNotesTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The window's pass over notes in the cloud: which files it asks for, when it reads those that arrived, and
 *              that bases hear of them without the note being opened.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import XCTest
import Synchronization
import GraphiteApple
import GraphiteCore
@testable import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class WorkspaceCloudNotesTests: XCTestCase {
    /// Files standing in for ones iCloud has not downloaded, and the downloads asked for.
    private final class CloudFiles: Sendable {
        private let namesInTheCloud: Mutex<Set<String>>
        private let askedForNames = Mutex<[String]>([])
        private let wasAskedOnTheMainThread = Mutex(false)

        init(_ names: Set<String>) { namesInTheCloud = Mutex(names) }

        var askedFor: [String] { askedForNames.withLock { names in names } }
        var askedOnTheMainThread: Bool { wasAskedOnTheMainThread.withLock { wasAsked in wasAsked } }

        func arrive(_ name: String) { namesInTheCloud.withLock { names in _ = names.remove(name) } }

        var status: CloudFileStatus {
            CloudFileStatus(isNotDownloaded: { [self] location in isInTheCloud(location) }, isDatalessPlaceholder: { [self] location in isInTheCloud(location) },
                            requestDownload: { [self] location in
                                if Thread.isMainThread { wasAskedOnTheMainThread.withLock { wasAsked in wasAsked = true } }
                                askedForNames.withLock { names in names.append(location.lastPathComponent) }
                            })
        }

        private func isInTheCloud(_ location: URL) -> Bool { namesInTheCloud.withLock { names in names.contains(location.lastPathComponent) } }
    }

    private struct OpenedVault {
        let workspace: WorkspaceModel
        let index: VaultIndex
        let root: URL
        let clock: ManualClock

        /// The notes a base filtering on `type` can show.
        func notesWithAType() async throws -> [String] {
            try await index.baseRecords(matching: BaseRecordPrefilter(requirements: [.hasAnyProperty(["type"])])).records.map(\.path.rawValue)
        }
    }

    private static let restaurant = "---\ntype: restaurant\n---\nText.\n"

    private func openVault(files: [String: String], cloud: CloudFiles) async throws -> OpenedVault {
        let root = try TemporaryVault.make(prefix: "WorkspaceCloudNotes", for: self).root.resolvingSymlinksInPath()
        for (name, text) in files { try Data(text.utf8).write(to: root.appendingPathComponent(name)) }
        let indexFolder = try TemporaryVault.make(prefix: "WorkspaceCloudNotesIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"), cloudFileStatus: cloud.status)
        _ = try await index.reconcile(root: root)
        let clock = ManualClock()
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace(clock: clock)
        workspace.folderAccess = FolderAccess(root: root)
        workspace.store = VaultStore(root: root)
        workspace.index = index
        workspace.indexScan.hasFinished = true
        return OpenedVault(workspace: workspace, index: index, root: root, clock: clock)
    }

    /// Moves time to the pass's next look, which comes `wait` after the one before it.
    private func reachNextLook(after wait: Duration, in vault: OpenedVault) async throws {
        try await waitUntil("the pass waits \(wait) for its next look") { vault.clock.pendingSleepDurations.contains(wait) }
        vault.clock.advance(by: wait)
    }

    func testNotesInTheCloudAreReadAsTheyArriveAndEachLookThatFindsSomeIsOneChange() async throws {
        let cloud = CloudFiles(["Ramen.md", "Sushi.md", "Menu.pdf"])
        let vault = try await openVault(files: ["Pizza.md": Self.restaurant, "Ramen.md": Self.restaurant, "Sushi.md": Self.restaurant, "Menu.pdf": "%PDF-1.4\n"], cloud: cloud)
        let versionBefore = vault.workspace.indexVersion

        vault.workspace.startReadingNotesInTheCloud(asksAgain: true)
        try await reachNextLook(after: .seconds(2), in: vault)
        try await waitUntil("nothing arrived, so the pass waits longer") { vault.clock.pendingSleepDurations.contains(.seconds(5)) }
        XCTAssertEqual(cloud.askedFor, ["Ramen.md", "Sushi.md"], "Notes are asked for once each, and a PDF never.")
        XCTAssertEqual(vault.workspace.indexVersion, versionBefore, "A look that finds nothing runs no base again.")

        cloud.arrive("Sushi.md")
        try await reachNextLook(after: .seconds(5), in: vault)
        try await waitUntil("the note that arrived is recorded") { vault.workspace.indexVersion == versionBefore + 1 }
        XCTAssertEqual(vault.workspace.lastIndexChange?.paths, [try VaultPath("Sushi.md")])
        XCTAssertEqual(vault.workspace.lastIndexChange?.version, vault.workspace.indexVersion, "Open bases take the change as naming its files.")
        let notesAfterTheFirst = try await vault.notesWithAType()
        XCTAssertEqual(notesAfterTheFirst, ["Pizza.md", "Sushi.md"])

        cloud.arrive("Ramen.md")
        try await reachNextLook(after: .seconds(10), in: vault)
        try await waitUntil("the last note is recorded") { vault.workspace.indexVersion == versionBefore + 2 }
        await vault.workspace.cloudNoteReading?.value
        let notesAfterAll = try await vault.notesWithAType()
        XCTAssertEqual(notesAfterAll, ["Pizza.md", "Ramen.md", "Sushi.md"], "Every note arrived, so the pass ended.")
    }

    /// A note that shows a base still in the cloud waited for its download, also when every note was there.
    func testABaseInTheCloudIsAskedForWithNoNoteToRead() async throws {
        let cloud = CloudFiles(["Places.base"])
        let vault = try await openVault(files: ["Pizza.md": Self.restaurant, "Places.base": "views:\n  - type: table\n    name: Table\n"], cloud: cloud)

        vault.workspace.startReadingNotesInTheCloud(asksAgain: true)
        await vault.workspace.cloudNoteReading?.value

        XCTAssertEqual(cloud.askedFor, ["Places.base"])
    }

    func testANoteAnotherDeviceMadeIsAskedForAndReadOnceItArrives() async throws {
        let cloud = CloudFiles(["Sushi.md"])
        let vault = try await openVault(files: ["Pizza.md": Self.restaurant], cloud: cloud)
        let newNote = vault.root.appendingPathComponent("Sushi.md")
        try Data(Self.restaurant.utf8).write(to: newNote)

        await vault.workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: [newNote], root: vault.root, maximumFileCount: 200))
        try await waitUntil("the note is asked for") { cloud.askedFor == ["Sushi.md"] }
        let notesWhileInTheCloud = try await vault.notesWithAType()
        XCTAssertEqual(notesWhileInTheCloud, ["Pizza.md"])

        cloud.arrive("Sushi.md")
        let versionBefore = vault.workspace.indexVersion
        try await reachNextLook(after: .seconds(2), in: vault)
        try await waitUntil("the note that arrived is recorded") { vault.workspace.indexVersion > versionBefore }
        let notesOnceArrived = try await vault.notesWithAType()
        XCTAssertEqual(notesOnceArrived, ["Pizza.md", "Sushi.md"])
    }

    /// Each asking is a call to the file provider, for up to 5,000 notes one after another.
    func testNotesAndBasesAreAskedForAwayFromTheMainThread() async throws {
        let cloud = CloudFiles(["Ramen.md", "Places.base"])
        let vault = try await openVault(files: ["Ramen.md": Self.restaurant, "Places.base": "views:\n  - type: table\n    name: Table\n"], cloud: cloud)
        vault.workspace.startReadingNotesInTheCloud(asksAgain: true)
        try await waitUntil("both are asked for") { cloud.askedFor.sorted() == ["Places.base", "Ramen.md"] }
        XCTAssertFalse(cloud.askedOnTheMainThread)
    }

    /// While a vault downloads, changes come every few seconds: each asked again for every note still in the cloud.
    func testAChangeAsksOnlyForWhatWasNotAskedForSinceTheLastScan() async throws {
        let cloud = CloudFiles(["Ramen.md", "Sushi.md", "Tofu.md"])
        let vault = try await openVault(files: ["Ramen.md": Self.restaurant, "Sushi.md": Self.restaurant], cloud: cloud)
        vault.workspace.startReadingNotesInTheCloud(asksAgain: true)
        try await waitUntil("the pass waits for its first look") { vault.clock.pendingSleepDurations.contains(.seconds(2)) }
        XCTAssertEqual(cloud.askedFor, ["Ramen.md", "Sushi.md"])

        let newNote = vault.root.appendingPathComponent("Tofu.md")
        try Data(Self.restaurant.utf8).write(to: newNote)
        cloud.arrive("Sushi.md")
        await vault.workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: [newNote, vault.root.appendingPathComponent("Sushi.md")],
                                                                         root: vault.root, maximumFileCount: 200))
        try await waitUntil("the new note is asked for") { cloud.askedFor.contains("Tofu.md") }
        XCTAssertEqual(cloud.askedFor, ["Ramen.md", "Sushi.md", "Tofu.md"], "Ramen.md was asked for already.")
        let stillInTheCloud: Set = [try VaultPath("Ramen.md"), try VaultPath("Tofu.md")]
        try await waitUntil("what arrived is asked for again if it goes") { vault.workspace.filesAskedOfTheCloud == stillInTheCloud }

        vault.workspace.startReadingNotesInTheCloud(asksAgain: true)
        try await waitUntil("a scan asks for every note still there") { cloud.askedFor.count == 5 }
        XCTAssertEqual(cloud.askedFor.suffix(2), ["Ramen.md", "Tofu.md"])
    }

    func testClosingTheVaultEndsThePass() async throws {
        let cloud = CloudFiles(["Sushi.md"])
        let vault = try await openVault(files: ["Sushi.md": Self.restaurant], cloud: cloud)
        vault.workspace.startReadingNotesInTheCloud(asksAgain: true)
        try await waitUntil("the pass waits for its first look") { vault.clock.pendingSleepDurations.contains(.seconds(2)) }

        vault.workspace.windowDidClose()

        try await waitUntil("the pass ended") { !vault.clock.pendingSleepDurations.contains(.seconds(2)) }
    }
}
