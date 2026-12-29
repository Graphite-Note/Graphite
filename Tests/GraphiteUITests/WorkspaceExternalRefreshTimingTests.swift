/**
 * File: WorkspaceExternalRefreshTimingTests.swift
 * -----------------------------------------------
 * Layer: Tests
 * Description: When the workspace refreshes after another app changes vault files: once reports pause
 *              for
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// When the workspace refreshes after another app changes vault files: once reports pause for
/// 500 ms, and no later than 2 s after the first report while more keep coming. Time moves on
/// a `ManualClock`, so each deadline is checked just before and at the moment it passes.
@MainActor
final class WorkspaceExternalRefreshTimingTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
        try await super.tearDown()
    }

    private func openedWorkspace(clock: ManualClock) async throws -> (workspace: WorkspaceModel, vault: URL) {
        let vault = try testBed.makeVault(files: ["Picture.png": "not really a picture"])
        let workspace = try testBed.isolatedDevice().makeWorkspace(clock: clock)
        try await workspace.openFolderAsVault(vault)
        return (workspace, vault)
    }

    func testAReportedChangeRefreshesTheVaultAfterReportsPauseForHalfASecond() async throws {
        let clock = ManualClock()
        let (workspace, vault) = try await openedWorkspace(clock: clock)
        let picturePath = try VaultPath("Picture.png")
        let versionBeforeTheChange = workspace.fileVersion(of: picturePath)

        workspace.externalChanges.report([vault.appendingPathComponent("Picture.png")])
        try await clock.awaitPendingSleepers()
        clock.advance(by: .milliseconds(499))
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(workspace.fileVersion(of: picturePath), versionBeforeTheChange)

        clock.advance(by: .milliseconds(1))
        try await waitUntil("the vault to be refreshed") { workspace.fileVersion(of: picturePath) == versionBeforeTheChange + 1 }
    }

    func testChangesThatKeepComingRefreshTheVaultTwoSecondsAfterTheFirstReport() async throws {
        let clock = ManualClock()
        let (workspace, vault) = try await openedWorkspace(clock: clock)
        let picturePath = try VaultPath("Picture.png")
        let versionBeforeTheChanges = workspace.fileVersion(of: picturePath)
        let picture = vault.appendingPathComponent("Picture.png")

        // A report every 400 ms keeps postponing the 500 ms pause until the 2 s cap.
        workspace.externalChanges.report([picture])
        for _ in 1...4 {
            try await clock.awaitPendingSleepers()
            clock.advance(by: .milliseconds(400))
            await ManualClock.letResumedTasksRun()
            workspace.externalChanges.report([picture])
        }
        try await clock.awaitPendingSleepers()
        XCTAssertEqual(clock.pendingSleepDurations, [.milliseconds(400)])
        clock.advance(by: .milliseconds(399))
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(workspace.fileVersion(of: picturePath), versionBeforeTheChanges)

        clock.advance(by: .milliseconds(1))
        try await waitUntil("the vault to be refreshed") { workspace.fileVersion(of: picturePath) == versionBeforeTheChanges + 1 }
    }

    /// HUNT-581: the later report cancelled the refresh under way, whose question to the index then went unanswered,
    /// and the open note kept showing the embedded note's old text.
    func testAReportThatComesWhileARefreshRunsDoesNotStopIt() async throws {
        let clock = ManualClock()
        let vault = try testBed.makeVault(files: ["Top.md": "![[Middle]]", "Middle.md": "![[Bottom]]", "Bottom.md": "text"])
        let workspace = try testBed.isolatedDevice().makeWorkspace(clock: clock)
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the index has read the vault") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        await workspace.open(try VaultPath("Top.md"))
        let versionBeforeTheChange = workspace.drawingVersion

        workspace.externalChanges.report([vault.appendingPathComponent("Bottom.md")])
        try await clock.awaitPendingSleepers()
        clock.advance(by: .milliseconds(500))
        await ManualClock.letResumedTasksRun()
        workspace.externalChanges.report([vault.appendingPathComponent(".obsidian/workspace.json")])
        try await clock.awaitPendingSleepers()
        clock.advance(by: .seconds(2))

        try await waitUntil("the open note is drawn again") { workspace.drawingVersion > versionBeforeTheChange }
    }
}
