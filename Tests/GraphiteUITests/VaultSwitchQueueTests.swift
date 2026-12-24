/**
 * File: VaultSwitchQueueTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Vault switches take turns and only the latest pick opens its vault (HUNT-105).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class VaultSwitchQueueTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    /// Suspends a switch until the test lets it finish.
    @MainActor private final class Gate {
        private var continuation: CheckedContinuation<Void, Never>?
        private var isReleased = false

        func suspend() async {
            guard !isReleased else { return }
            await withCheckedContinuation { continuation in self.continuation = continuation }
        }

        func release() {
            isReleased = true
            continuation?.resume()
            continuation = nil
        }
    }

    func testASwitchWaitsForTheRunningOneAndRunsAfterIt() async throws {
        let queue = VaultSwitchQueue()
        let gate = Gate()
        var events: [String] = []

        let first = Task { @MainActor in
            guard await queue.begin() else { return }
            defer { queue.end() }
            events.append("first starts")
            await gate.suspend()
            events.append("first ends")
        }
        await Task.yield()
        XCTAssertTrue(queue.isBusy)
        let second = Task { @MainActor in
            guard await queue.begin() else { return }
            defer { queue.end() }
            events.append("second runs")
        }
        await Task.yield()
        XCTAssertEqual(events, ["first starts"], "The second switch does not start while the first runs.")

        gate.release()
        await first.value
        await second.value

        XCTAssertEqual(events, ["first starts", "first ends", "second runs"])
        XCTAssertFalse(queue.isBusy)
    }

    func testOnlyTheLatestOfSeveralWaitingSwitchesRuns() async throws {
        let queue = VaultSwitchQueue()
        let gate = Gate()
        var ranSwitches: [String] = []

        func switchTask(_ name: String, holding: Gate? = nil) -> Task<Void, Never> {
            Task { @MainActor in
                guard await queue.begin() else { return }
                defer { queue.end() }
                ranSwitches.append(name)
                await holding?.suspend()
            }
        }
        let first = switchTask("first", holding: gate)
        await Task.yield()
        let second = switchTask("second")
        await Task.yield()
        let third = switchTask("third")
        await Task.yield()

        gate.release()
        await first.value; await second.value; await third.value

        XCTAssertEqual(ranSwitches, ["first", "third"], "The middle pick was replaced by the later one before it began.")
        XCTAssertFalse(queue.isBusy)
    }

    func testTheQueueIsFreeAgainAfterAllSwitchesEnded() async throws {
        let queue = VaultSwitchQueue()
        let began = await queue.begin()
        XCTAssertTrue(began)
        queue.end()
        let beganAgain = await queue.begin()
        XCTAssertTrue(beganAgain)
        queue.end()
        XCTAssertFalse(queue.isBusy)
    }

    /// Two picks in a row: the vault picked last is the one the window ends on, and the one skipped is not
    /// recorded as opened. The vault picked first used to be able to finish last.
    func testTheVaultPickedLastIsTheOneTheWindowShows() async throws {
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        let firstVault = try testBed.makeVault(files: ["First.md": "First\n"])
        let skippedVault = try testBed.makeVault(files: ["Skipped.md": "Skipped\n"])
        let lastVault = try testBed.makeVault(files: ["Last.md": "Last\n"])

        let firstPick = Task { @MainActor in try await workspace.openFolderAsVault(firstVault) }
        let skippedPick = Task { @MainActor in try await workspace.openFolderAsVault(skippedVault) }
        let lastPick = Task { @MainActor in try await workspace.openFolderAsVault(lastVault) }
        try await firstPick.value; try await skippedPick.value; try await lastPick.value

        XCTAssertEqual(workspace.folderAccess.map { access in WorkspaceModel.comparablePath(of: access.root) }, WorkspaceModel.comparablePath(of: lastVault))
        let knownNames = workspace.vaultLibrary.list.vaults.map { vault in vault.name }
        XCTAssertFalse(knownNames.contains(skippedVault.lastPathComponent), "A pick replaced before it began is not opened.")
    }

    /// HUNT-676: A vault whose settings file iCloud still downloads held the turn until the download ended, so the
    /// vault picked next did not open.
    func testAVaultWaitingForItsSettingsDoesNotHoldUpTheNextPick() async throws {
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        let slowVault = try testBed.makeVault(files: ["Slow.md": "Slow\n"])
        let nextVault = try testBed.makeVault(files: ["Next.md": "Next\n"])
        let settingsFile = try FileThatWaitsToBeRead(at: slowVault.appendingPathComponent(".obsidian/app.json"))
        defer { settingsFile.stopWaiting() }
        func isShown(_ vault: URL) -> Bool {
            workspace.folderAccess.map { access in WorkspaceModel.comparablePath(of: access.root) } == WorkspaceModel.comparablePath(of: vault)
        }

        let slowPick = Task { @MainActor in try await workspace.openFolderAsVault(slowVault) }
        try await waitUntil("the slow vault shows") { isShown(slowVault) }
        let nextPick = Task { @MainActor in try await workspace.openFolderAsVault(nextVault) }

        try await waitUntil("the next vault shows while the first one's settings are still awaited") { isShown(nextVault) }
        try await slowPick.value
        try await nextPick.value
    }
}

/// Stands for a file that iCloud has not downloaded yet: a pipe nobody writes into, so reading it waits.
struct FileThatWaitsToBeRead {
    private let location: URL

    init(at location: URL) throws {
        self.location = location
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard mkfifo(location.path, 0o600) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// Lets the reading end, and leaves nothing for another one to wait for.
    ///
    /// The pipe only gets another name: a reader may have found it and not wait in `open` yet. With the pipe gone, or its
    /// writer closed, by the time it does, it waited for good, and its test with it. The thread waits in `open` for each
    /// reader, however late, and ends once the test removes the folder; without a reader it stays there, which costs nothing.
    func stopWaiting() {
        let movedPath = location.deletingLastPathComponent().appendingPathComponent(".let-go-\(UUID().uuidString)").path
        guard rename(location.path, movedPath) == 0 else { return }
        Thread.detachNewThread {
            while true {
                let writingEnd = open(movedPath, O_WRONLY)
                guard writingEnd >= 0 else {
                    if errno == EINTR { continue }
                    return
                }
                close(writingEnd)
                // The reader sees the end of the file while the pipe is closed, now or the next time round.
                sched_yield()
            }
        }
    }
}
