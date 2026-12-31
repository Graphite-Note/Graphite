/**
 * File: IndexOpeningAheadTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The index opened while a launch's window is drawn: there with the tabs, late, not to be had, and let go of
 *              when the vault does not show after all.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class IndexOpeningAheadTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var folder: URL!
    private var vault: KnownVault!

    /// A vault that was open with `Lecture.md` in front, read to its end once, and closed again.
    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        folder = try TemporaryVault.make(prefix: "IndexOpeningAhead", for: self).root.resolvingSymlinksInPath()
        try Data("A lecture.\n\n![[Figure.png]]\n".utf8).write(to: folder.appendingPathComponent("Lecture.md"))
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(folder)
        await workspace.open(try VaultPath("Lecture.md"))
        try await waitUntil { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        workspace.windowDidClose()
        vault = try XCTUnwrap(workspace.vaultLibrary.list.mostRecentlyOpened)
    }

    /// The vault and its note as read at a start on the Mac.
    private func readVault(_ services: ProcessServices) async -> LastVaultReading {
        let reading = LastVaultReading(vaultIdentifier: vault.id, isForFirstFrame: false)
        await reading.read(vault, updatesLinksWhenKeyIsAbsent: false)
        await reading.readFrontNote(of: vault, layoutData: services.defaults.data(forKey: WorkspaceModel.tabLayoutKey(for: vault.id)),
                                    drafts: services.unsavedDrafts)
        return reading
    }

    private func window(_ services: ProcessServices, _ reading: LastVaultReading, clock: any ApplicationClock = LiveApplicationClock()) -> WorkspaceModel {
        WorkspaceModel(processServices: services, clock: clock, vaultAtFirst: LastVaultReading.InWindow(reading: reading, tabs: .vaultsLast))
    }

    /// A window that waits for a reading that has its vault but does not end until `end` is finished.
    private func windowOfALateReading(_ services: ProcessServices, clock: ManualClock) async -> (WorkspaceModel, end: AsyncStream<Void>.Continuation) {
        let reading = await readVault(services)
        let (ends, end) = AsyncStream.makeStream(of: Void.self)
        reading.begin { for await _ in ends {} }
        return (window(services, reading, clock: clock), end)
    }

    func testTheIndexAndItsLastScanAreThereInTheTurnTheTabsAppear() async throws {
        let services = device.makeServices()
        let workspace = window(services, await readVault(services))
        let goesOn = await workspace.waitForWindowBeforeVaultReadAtStart()
        XCTAssertTrue(goesOn)
        XCTAssertNil(workspace.store, "The window comes to the screen first.")
        XCTAssertNil(workspace.index)
        workspace.showVaultReadAtStart()

        XCTAssertEqual(workspace.markdownSession?.text, "A lecture.\n\n![[Figure.png]]\n")
        XCTAssertNotNil(workspace.index)
        XCTAssertTrue(workspace.indexScan.isIndexUsable, "Without it the note says that the vault is still being read.")
        await workspace.restoreVault()
        try await waitUntil { workspace.indexScan.hasFinished }
        XCTAssertNil(workspace.errorMessage)
        workspace.windowDidClose()
        XCTAssertFalse(services.vaultIndexes.isOpen(vault.id), "The window had the one lease.")
    }

    func testALateIndexIsWaitedFor150MillisecondsAndThenTakenBehindTheNote() async throws {
        let services = device.makeServices(), clock = ManualClock()
        let (workspace, end) = await windowOfALateReading(services, clock: clock)
        let wait = Task { await workspace.waitForWindowBeforeVaultReadAtStart() }
        try await clock.awaitPendingSleepers()
        XCTAssertEqual(clock.pendingSleepDurations, [.milliseconds(150)], "One wait for the reading, the index and its last scan.")
        clock.advance(by: .milliseconds(150))
        let goesOn = await wait.value
        XCTAssertTrue(goesOn)
        workspace.showVaultReadAtStart()
        XCTAssertEqual(workspace.selection?.rawValue, "Lecture.md")
        XCTAssertNil(workspace.index)

        let restoring = Task { await workspace.restoreVault() }
        end.finish()
        await restoring.value
        XCTAssertNotNil(workspace.index)
        XCTAssertNil(workspace.errorMessage)
        workspace.windowDidClose()
        XCTAssertFalse(services.vaultIndexes.isOpen(vault.id), "The index was not asked for a second time.")
    }

    func testAnIndexThatCannotBeOpenedIsToldAndTheNoteStaysOpen() async throws {
        let caches = try XCTUnwrap(device.applicationFolders.cachesFolder)
        try? FileManager.default.removeItem(at: caches) // Not there when nothing was kept yet.
        try Data().write(to: caches)
        let services = device.makeServices()
        let workspace = window(services, await readVault(services))
        _ = await workspace.waitForWindowBeforeVaultReadAtStart()
        workspace.showVaultReadAtStart()
        XCTAssertNil(workspace.index)
        await workspace.restoreVault()

        XCTAssertNotNil(workspace.markdownSession)
        XCTAssertTrue(try XCTUnwrap(workspace.errorMessage).contains("index"))
        XCTAssertFalse(services.vaultIndexes.isOpen(vault.id))
    }

    func testAVaultChosenDuringTheWaitWins() async throws {
        let services = device.makeServices(), clock = ManualClock()
        let otherFolder = try TemporaryVault.make(prefix: "IndexOpeningAheadOther", for: self).root
        try Data("Other.\n".utf8).write(to: otherFolder.appendingPathComponent("Other.md"))
        let (workspace, end) = await windowOfALateReading(services, clock: clock)
        let wait = Task { await workspace.waitForWindowBeforeVaultReadAtStart() }
        try await clock.awaitPendingSleepers()
        let choosing = Task { try await workspace.openFolderAsVault(otherFolder) }
        try await waitUntil { workspace.folderAccess != nil }
        end.finish()
        let goesOn = await wait.value
        XCTAssertFalse(goesOn)
        clock.advance(by: .seconds(1))
        try await choosing.value

        XCTAssertNotEqual(workspace.currentVaultIdentifier, vault.id)
        XCTAssertFalse(services.vaultIndexes.isOpen(vault.id))
        workspace.windowDidClose()
    }

    func testAWindowClosedDuringTheWaitLetsGoOfTheIndex() async throws {
        let services = device.makeServices(), clock = ManualClock()
        let (workspace, end) = await windowOfALateReading(services, clock: clock)
        let wait = Task { await workspace.waitForWindowBeforeVaultReadAtStart() }
        try await clock.awaitPendingSleepers()
        workspace.windowDidClose()
        end.finish()
        let goesOn = await wait.value

        XCTAssertFalse(goesOn, "A closed window opens no vault.")
        XCTAssertNil(workspace.store)
        XCTAssertFalse(services.vaultIndexes.isOpen(vault.id))
    }

    func testAnIndexThatWasOpenAlreadyIsLetGoOfWithTheWindow() async throws {
        let services = device.makeServices()
        let workspace = window(services, await readVault(services))
        let goesOn = await workspace.waitForWindowBeforeVaultReadAtStart()
        XCTAssertTrue(goesOn)
        XCTAssertTrue(services.vaultIndexes.isOpen(vault.id))
        workspace.windowDidClose()
        XCTAssertFalse(services.vaultIndexes.isOpen(vault.id))
    }

    func testTwoWindowsOnTheVaultHearTheSameScan() async throws {
        let services = device.makeServices()
        let first = window(services, await readVault(services))
        _ = await first.waitForWindowBeforeVaultReadAtStart()
        let second = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        try await second.openFolderAsVault(folder)
        first.showVaultReadAtStart()
        await first.restoreVault()
        try await waitUntil { first.indexScan.hasFinished && !first.indexScan.isRunning && second.indexScan.hasFinished && !second.indexScan.isRunning }

        XCTAssertIdentical(try XCTUnwrap(first.index), try XCTUnwrap(second.index))
        XCTAssertEqual(first.indexScan.message, second.indexScan.message)
        XCTAssertNil(first.errorMessage); XCTAssertNil(second.errorMessage)
        first.windowDidClose(); second.windowDidClose()
        XCTAssertFalse(services.vaultIndexes.isOpen(vault.id))
    }

    func testAVaultWithoutAnIndexSaysThatItIsBeingReadUntilItIs() async throws {
        try FileManager.default.removeItem(at: try XCTUnwrap(device.applicationFolders.cachesFolder))
        let services = device.makeServices()
        let workspace = window(services, await readVault(services))
        _ = await workspace.waitForWindowBeforeVaultReadAtStart()
        workspace.showVaultReadAtStart()
        XCTAssertNotNil(workspace.index)
        XCTAssertFalse(workspace.indexScan.isIndexUsable)
        await workspace.restoreVault()
        try await waitUntil { workspace.indexScan.isIndexUsable }
        workspace.windowDidClose()
    }
}
