/**
 * File: VaultIndexScanTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: What a window says of its vault's index as a scan starts, advances and ends, and who waits for it, without a
 *              window or an index.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class VaultIndexScanTests: XCTestCase {
    private let clock = ManualClock()

    private func makeScan() -> VaultIndexScan { VaultIndexScan(clock: clock) }

    // MARK: Steps

    func testAScanSaysHowFarItIsAndThenHowManyFilesThereAre() {
        let scan = makeScan()
        XCTAssertEqual(scan.message, "")
        scan.start()
        XCTAssertTrue(scan.isRunning)
        XCTAssertEqual(scan.message, "Indexing…")
        scan.advance(to: IndexingProgress(examinedFiles: 30, expectedFiles: 120))
        XCTAssertEqual(scan.message, "Indexing 30 of 120 files…")
        scan.finish(fileCount: 120, unreadFileCount: 0)
        XCTAssertTrue(scan.hasFinished)
        XCTAssertTrue(scan.isRunning, "What it changed shows before it ends.")
        scan.end()
        XCTAssertFalse(scan.isRunning)
        XCTAssertNil(scan.progress)
        XCTAssertEqual(scan.message, "120 files")
    }

    func testFilesNotReadYetAreNamedUntilAScanReadsThem() {
        let scan = makeScan()
        scan.finish(fileCount: 1, unreadFileCount: 2)
        scan.end()
        XCTAssertEqual(scan.message, "1 file · 2 not yet searchable")
        scan.fileCountDidChange(to: 3)
        XCTAssertEqual(scan.message, "3 files · 2 not yet searchable")
        scan.finish(fileCount: 3, unreadFileCount: 0)
        XCTAssertEqual(scan.message, "3 files")
    }

    func testALateWordOfAScanThatEndedAndOneThatGoesBackAreNotTaken() {
        let scan = makeScan()
        let far = IndexingProgress(examinedFiles: 50, expectedFiles: nil), near = IndexingProgress(examinedFiles: 20, expectedFiles: nil)
        scan.advance(to: far)
        XCTAssertNil(scan.progress, "No scan runs.")
        scan.start()
        scan.advance(to: far)
        scan.advance(to: near)
        XCTAssertEqual(scan.progress, far)
        scan.start()
        XCTAssertNil(scan.progress, "The next scan begins anew.")
    }

    func testASavedFileDoesNotChangeWhatARunningScanSays() {
        let scan = makeScan()
        scan.fileCountDidChange(to: 5)
        XCTAssertEqual(scan.message, "", "No scan has counted the files.")
        scan.finish(fileCount: 4, unreadFileCount: 0)
        scan.end()
        scan.start()
        scan.fileCountDidChange(to: 5)
        XCTAssertEqual(scan.message, "Indexing…")
    }

    func testAnIndexBeingEmptiedIsNotUsable() {
        let scan = makeScan()
        scan.hasFinishedOnAnEarlierLaunch = true
        XCTAssertTrue(scan.isIndexUsable)
        XCTAssertFalse(scan.hasFinished)
        scan.finish(fileCount: 4, unreadFileCount: 0)
        scan.forgetFinishedScans()
        XCTAssertFalse(scan.isIndexUsable)
    }

    /// The bar of a vault left while it was indexed stayed over the next one, for good when that one's index did not open.
    func testNothingSaidOfAVaultLeftDuringItsScanStays() {
        let scan = makeScan()
        scan.hasFinishedOnAnEarlierLaunch = true
        scan.start()
        scan.advance(to: IndexingProgress(examinedFiles: 30, expectedFiles: 120))
        scan.forgetVault()
        XCTAssertFalse(scan.isRunning)
        XCTAssertNil(scan.progress)
        XCTAssertEqual(scan.message, "")
        XCTAssertFalse(scan.isIndexUsable)
    }

    // MARK: Waiting

    func testNobodyWaitsForAScanThatDoesNotRunOrOnceOneHasFinished() async throws {
        let scan = makeScan()
        try await assertEnds { await scan.waitForFirst() }
        scan.finish(fileCount: 1, unreadFileCount: 0)
        scan.willStart()
        try await assertEnds { await scan.waitForFirst() }
        try await assertEnds { await scan.waitForAdvance(atMost: .seconds(10)) }
    }

    func testAWaitGoesOnThroughAQueuedScanAndEndsWithTheLast() async throws {
        let scan = makeScan()
        scan.start()
        try await assertEnds({ await scan.waitForFirst() }, after: { scan.pause() }, andNotBefore: { scan.end(isAnotherQueued: true) })
        XCTAssertEqual(scan.message, "Indexing paused")
    }

    func testAWaitEndsWithTheVault() async throws {
        let scan = makeScan()
        scan.start()
        try await assertEnds({ await scan.waitForFirst() }, after: { scan.forgetVault() })
    }

    func testAWaitForMoreEndsWhenTheScanAdvancesAndWhenItFinishes() async throws {
        let scan = makeScan()
        scan.start()
        try await assertEnds({ await scan.waitForAdvance(atMost: .seconds(10)) },
                             after: { scan.advance(to: IndexingProgress(examinedFiles: 1, expectedFiles: nil)) })
        try await assertEnds({ await scan.waitForAdvance(atMost: .seconds(10)) }, after: { scan.finish(fileCount: 1, unreadFileCount: 0) })
    }

    /// The clock stands still, so only what the test does ends the wait.
    private func assertEnds(_ wait: @escaping @MainActor () async -> Void, after end: () -> Void = {}, andNotBefore step: (() -> Void)? = nil) async throws {
        var hasWaited = false
        let waiting = Task { await wait(); hasWaited = true }
        defer { waiting.cancel() }
        if let step {
            await ManualClock.letResumedTasksRun()
            step()
            await ManualClock.letResumedTasksRun()
            XCTAssertFalse(hasWaited)
        }
        await ManualClock.letResumedTasksRun()
        end()
        try await waitUntil("the wait ends") { hasWaited }
    }

    func testAWaitForAScanThatDoesNotEndIsGivenUp() async throws {
        let scan = makeScan()
        scan.start()
        let wait = Task { await scan.waitForFirst() }
        try await waitUntil("the wait has begun") { self.clock.pendingSleepDurations.contains(.seconds(10)) }
        clock.advance(by: .seconds(10))
        await wait.value
        XCTAssertTrue(scan.isRunning)
    }

    // MARK: Events

    /// The scan of a vault just left had told more than the window had taken in: the next vault said "Indexing…", or counted as
    /// read before it was, which the calendar copy and the mirror go by.
    func testWhatAVaultLeftHadStillToTellIsNotTaken() async throws {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        let (events, told) = AsyncStream.makeStream(of: VaultIndexEvent.self)
        told.yield(.scanStarted)
        told.yield(.scanProgress(IndexingProgress(examinedFiles: 30, expectedFiles: 120)))
        let hearing = Task { await WorkspaceModel.tell({ workspace }, of: events) }
        hearing.cancel() // Before it takes the first: the main actor runs what was asked of it in turn.
        told.finish()
        await hearing.value
        XCTAssertFalse(workspace.indexScan.isRunning)
        XCTAssertNil(workspace.indexScan.progress)
    }

    func testWhatTheOpenVaultTellsIsTaken() async throws {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        let (events, told) = AsyncStream.makeStream(of: VaultIndexEvent.self)
        told.yield(.scanStarted)
        told.yield(.scanProgress(IndexingProgress(examinedFiles: 30, expectedFiles: 120)))
        told.finish()
        await WorkspaceModel.tell({ workspace }, of: events)
        XCTAssertEqual(workspace.indexScan.message, "Indexing 30 of 120 files…")
    }
}
