/**
 * File: SharedVaultIndexTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Two windows of one process on the same vault share its index (decision 12 of
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

/// Two windows of one process on the same vault share its index (decision 12 of
/// `Docs/solid/rewrite-foundations.md`). Each window used to open the vault's cache file
/// itself; two of them failed each other's writes ("database is locked") and pruned each
/// other's rows on rescan.
@MainActor
final class SharedVaultIndexTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var processServices: ProcessServices!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        processServices = device.makeServices()
    }

    private func makeVault(notes: [String: String]) throws -> URL {
        let vault = try TemporaryVault.make(prefix: "SharedIndexVault", for: self).root
        for (path, contents) in notes {
            let location = vault.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: location)
        }
        return vault.resolvingSymlinksInPath()
    }

    /// A window of this process: a workspace over the services every window shares.
    private func makeWindow() -> WorkspaceModel {
        WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
    }

    private func indexedWindow(on vault: URL) async throws -> WorkspaceModel {
        let window = makeWindow()
        try await window.openFolderAsVault(vault)
        try await waitUntil { window.indexScan.hasFinished && !window.indexScan.isRunning }
        return window
    }

    private func searchedPaths(_ query: String, in window: WorkspaceModel) async -> Set<String> {
        window.sidebarSearch.query = query
        await window.search()
        return Set(window.sidebarSearch.results.map(\.path.rawValue))
    }

    private static func manyNotes(count: Int) -> [String: String] {
        var notes: [String: String] = [:]
        for noteNumber in 1...count { notes["Notes/Note \(noteNumber).md"] = "shared word \(noteNumber) links [[Note \(noteNumber + 1)]]" }
        return notes
    }

    func testTwoWindowsOnOneVaultShareOneIndexAndBothFinishTheirScans() async throws {
        let vault = try makeVault(notes: Self.manyNotes(count: 120))
        let firstWindow = makeWindow()
        let secondWindow = makeWindow()

        // Both open while the first scan may still be running.
        try await firstWindow.openFolderAsVault(vault)
        try await secondWindow.openFolderAsVault(vault)
        try await waitUntil { firstWindow.indexScan.hasFinished && !firstWindow.indexScan.isRunning && secondWindow.indexScan.hasFinished && !secondWindow.indexScan.isRunning }

        XCTAssertEqual(firstWindow.currentVaultIdentifier, secondWindow.currentVaultIdentifier)
        XCTAssertIdentical(try XCTUnwrap(firstWindow.index), try XCTUnwrap(secondWindow.index))
        XCTAssertNil(firstWindow.errorMessage)
        XCTAssertNil(secondWindow.errorMessage, "A second scan of the same file used to fail while the first ran.")
        XCTAssertEqual(firstWindow.indexScan.message, "120 files")
        XCTAssertEqual(secondWindow.indexScan.message, "120 files")
    }

    func testARescanInOneWindowKeepsTheRowsTheOtherWindowWrote() async throws {
        let vault = try makeVault(notes: Self.manyNotes(count: 40))
        let firstWindow = try await indexedWindow(on: vault)
        let secondWindow = try await indexedWindow(on: vault)

        await firstWindow.createNote(named: "Written in the first window", in: .root)
        try await waitUntil { await self.searchedPaths("Written", in: secondWindow).contains("Written in the first window.md") }
        secondWindow.startIndexing()
        XCTAssertTrue(secondWindow.indexScan.isRunning, "From the asking on, so that its end is the end of this scan")
        // Not for a new index version: a scan that finds nothing changed gives none.
        try await waitUntil { !secondWindow.indexScan.isRunning }
        // The first window hears the scan the second asked for.
        try await waitUntil { !firstWindow.indexScan.isRunning }

        let fileCount = try await XCTUnwrap(firstWindow.index).fileCount()
        XCTAssertEqual(fileCount, 41)
        let foundInFirstWindow = await searchedPaths("shared", in: firstWindow)
        XCTAssertEqual(foundInFirstWindow.count, 40)
        XCTAssertNil(firstWindow.errorMessage)
        XCTAssertNil(secondWindow.errorMessage)
    }

    func testAScanAskedForWhileAnotherWindowsScanRunsFollowsIt() async throws {
        let vault = try makeVault(notes: Self.manyNotes(count: 200))
        let firstWindow = makeWindow()
        try await firstWindow.openFolderAsVault(vault)
        XCTAssertTrue(firstWindow.indexScan.isRunning)
        let secondWindow = makeWindow()
        try await secondWindow.openFolderAsVault(vault)
        let versionBeforeScans = secondWindow.indexVersion
        let index = try XCTUnwrap(secondWindow.index)

        secondWindow.startIndexing()
        // Written after the running scan may have passed it: only the scan that follows finds it.
        try Data("late".utf8).write(to: vault.appendingPathComponent("Late note.md"))
        try await waitUntil { !secondWindow.indexScan.isRunning && !firstWindow.indexScan.isRunning }

        let indexedFileCount = try await index.fileCount()
        XCTAssertEqual(indexedFileCount, 201, "The running scan, then the one asked for during it.")
        XCTAssertGreaterThanOrEqual(secondWindow.indexVersion - versionBeforeScans, 1)
        XCTAssertTrue(firstWindow.indexScan.hasFinished)
        XCTAssertNil(secondWindow.errorMessage)
    }

    func testAWindowOpeningAVaultAnotherWindowScannedDoesNotScanItAgain() async throws {
        let vault = try makeVault(notes: Self.manyNotes(count: 10))
        let firstWindow = try await indexedWindow(on: vault)
        let firstVersion = firstWindow.indexVersion

        let secondWindow = try await indexedWindow(on: vault)

        XCTAssertEqual(secondWindow.indexScan.message, "10 files")
        XCTAssertEqual(firstWindow.indexVersion, firstVersion, "No scan ran for the second window.")
    }

    /// The clock stands still, so no window looks at a reported change by itself.
    func testAChangeAClosingWindowHadNotLookedAtReachesTheIndexOfTheWindowThatStays() async throws {
        let vault = try makeVault(notes: Self.manyNotes(count: 5))
        let clock = ManualClock()
        let closingWindow = WorkspaceModel(processServices: processServices, clock: clock)
        try await closingWindow.openFolderAsVault(vault)
        try await waitUntil { closingWindow.indexScan.hasFinished && !closingWindow.indexScan.isRunning }
        let deletedNote = vault.appendingPathComponent("Notes/Note 3.md")
        try FileManager.default.removeItem(at: deletedNote)
        closingWindow.externalChanges.report([deletedNote])
        let stayingWindow = WorkspaceModel(processServices: processServices, clock: clock)
        try await stayingWindow.openFolderAsVault(vault)
        try await waitUntil { stayingWindow.indexScan.hasFinished && !stayingWindow.indexScan.isRunning }
        let index = try XCTUnwrap(stayingWindow.index)

        closingWindow.windowDidClose()

        try await waitUntil { try await index.fileCount() == 4 }
    }

    func testClosingOneWindowKeepsTheIndexOfTheOtherAndTheLastClosesIt() async throws {
        let vault = try makeVault(notes: Self.manyNotes(count: 5))
        let firstWindow = try await indexedWindow(on: vault)
        let secondWindow = try await indexedWindow(on: vault)
        let vaultIdentifier = try XCTUnwrap(firstWindow.currentVaultIdentifier)

        firstWindow.windowDidClose()

        XCTAssertTrue(processServices.vaultIndexes.isOpen(vaultIdentifier))
        let foundAfterClose = await searchedPaths("shared", in: secondWindow)
        XCTAssertEqual(foundAfterClose.count, 5)
        secondWindow.startIndexing()
        try await waitUntil { !secondWindow.indexScan.isRunning }
        XCTAssertNil(secondWindow.errorMessage)

        secondWindow.windowDidClose()

        XCTAssertFalse(processServices.vaultIndexes.isOpen(vaultIdentifier))
    }

    func testAWindowLetGoOfWithoutClosingStillLetsTheIndexClose() async throws {
        let vault = try makeVault(notes: Self.manyNotes(count: 3))
        var window: WorkspaceModel? = try await indexedWindow(on: vault)
        let vaultIdentifier = try XCTUnwrap(window?.currentVaultIdentifier)
        weak let weakWindow = window

        window = nil

        try await waitUntil { weakWindow == nil }
        XCTAssertFalse(processServices.vaultIndexes.isOpen(vaultIdentifier))
    }

    func testTwoVaultsInTwoWindowsKeepAnIndexEach() async throws {
        let firstVault = try makeVault(notes: ["First.md": "only in the first vault"])
        let secondVault = try makeVault(notes: ["Second.md": "only in the second vault"])

        let firstWindow = try await indexedWindow(on: firstVault)
        let secondWindow = try await indexedWindow(on: secondVault)

        XCTAssertNotIdentical(try XCTUnwrap(firstWindow.index), try XCTUnwrap(secondWindow.index))
        let foundInFirst = await searchedPaths("only", in: firstWindow)
        let foundInSecond = await searchedPaths("only", in: secondWindow)
        XCTAssertEqual(foundInFirst, ["First.md"])
        XCTAssertEqual(foundInSecond, ["Second.md"])
    }

    func testRebuildingInOneWindowRescansForTheOther() async throws {
        let vault = try makeVault(notes: Self.manyNotes(count: 30))
        let firstWindow = try await indexedWindow(on: vault)
        let secondWindow = try await indexedWindow(on: vault)
        let secondVersionBeforeRebuild = secondWindow.indexVersion

        await firstWindow.rebuildIndex()
        try await waitUntil { firstWindow.indexScan.hasFinished && !firstWindow.indexScan.isRunning && secondWindow.indexVersion > secondVersionBeforeRebuild && !secondWindow.indexScan.isRunning }

        XCTAssertTrue(secondWindow.indexScan.hasFinished)
        let found = await searchedPaths("shared", in: secondWindow)
        XCTAssertEqual(found.count, 30)
        XCTAssertNil(firstWindow.errorMessage)
        XCTAssertNil(secondWindow.errorMessage)
    }

    /// Every window on the vault hears that the index was emptied before the new scan
    /// ends, so none follows a link into a note it would create twice.
    func testEveryLeaseHearsTheIndexEmptiedBeforeTheRebuildsScanEnds() async throws {
        let vault = try makeVault(notes: Self.manyNotes(count: 5))
        let vaultIdentifier = UUID()
        let rebuildingLease = try await processServices.vaultIndexes.lease(forVault: vaultIdentifier, root: vault)
        let watchingLease = try await processServices.vaultIndexes.lease(forVault: vaultIdentifier, root: vault)
        XCTAssertIdentical(rebuildingLease.index, watchingLease.index)
        var heardEvents: [String] = []
        let listening = Task { @MainActor in
            for await event in watchingLease.events {
                switch event {
                case .scanStarted: heardEvents.append("started")
                case .scanProgress: break // Told only by a scan that runs long enough to say how far it is.
                case .scanFinished: heardEvents.append("finished")
                case .scanCancelled: heardEvents.append("cancelled")
                case .scanFailed: heardEvents.append("failed")
                case .emptied: heardEvents.append("emptied")
                }
            }
        }
        rebuildingLease.requestScan(.always)
        try await waitUntil { heardEvents.last == "finished" }

        try await rebuildingLease.rebuild()
        try await waitUntil { heardEvents.count == 5 }

        XCTAssertEqual(heardEvents, ["started", "finished", "emptied", "started", "finished"])
        rebuildingLease.end()
        watchingLease.end()
        await listening.value
        XCTAssertFalse(processServices.vaultIndexes.isOpen(vaultIdentifier))
    }

    /// HUNT-684: a scan started while the rebuild stopped the running one passed files as unchanged before their entries went.
    func testAScanAskedForWhileARebuildBeginsLeavesNoFileOutOfTheIndex() async throws {
        let noteCount = 400
        let vault = try makeVault(notes: Self.manyNotes(count: noteCount))
        let vaultIdentifier = UUID()
        let rebuildingLease = try await processServices.vaultIndexes.lease(forVault: vaultIdentifier, root: vault)
        let askingLease = try await processServices.vaultIndexes.lease(forVault: vaultIdentifier, root: vault)
        let index = rebuildingLease.index
        let listening = Task { @MainActor in
            for await event in askingLease.events {
                if case .emptied = event { askingLease.requestScan(.always) }
            }
        }
        rebuildingLease.requestScan(.always)
        try await waitUntil("the first scan took every note in") { try await index.fileCount() == noteCount }
        rebuildingLease.requestScan(.always)

        try await rebuildingLease.rebuild()

        try await waitUntil("the emptied index holds every note again") { try await index.fileCount() == noteCount }
        rebuildingLease.end()
        askingLease.end()
        await listening.value
    }

    func testAVaultOpenInAnotherWindowCannotBeRemovedFromTheList() async throws {
        let sharedVault = try makeVault(notes: ["Note.md": "text"])
        let otherVault = try makeVault(notes: ["Other.md": "text"])
        let firstWindow = try await indexedWindow(on: sharedVault)
        let vault = try XCTUnwrap(firstWindow.vaultLibrary.vault(withIdentifier: try XCTUnwrap(firstWindow.currentVaultIdentifier)))
        let secondWindow = try await indexedWindow(on: otherVault)

        XCTAssertThrowsError(try secondWindow.removeFromVaultList(vault)) { error in
            XCTAssertEqual(error as? VaultRemovalRefusal, .openInAnotherWindow)
        }
        XCTAssertNotNil(secondWindow.vaultLibrary.vault(withIdentifier: vault.id))
    }
}
