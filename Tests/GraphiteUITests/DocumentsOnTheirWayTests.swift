/**
 * File: DocumentsOnTheirWayTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A launch shows one wheel, once: the stand-ins for the vault and for its first file share one wait, and the
 *              file's name waits for the file. Of files loaded at once behind the tab in front, the last one asked for ends
 *              up in front.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class DocumentsOnTheirWayTests: XCTestCase {
    private let delay = Duration.seconds(DelayedAppearance.delaySeconds)

    func testTheSecondStandInGoesOnWithTheWaitOfTheFirst() {
        let clock = ManualClock()
        let documents = DocumentsOnTheirWay(clock: clock)
        XCTAssertEqual(documents.remainingDelay, delay, "Nothing waited yet.")
        documents.beginWait()
        clock.advance(by: delay / 2)
        documents.beginWait()
        XCTAssertEqual(documents.remainingDelay, delay - delay / 2, "The later stand-in did not begin again.")
        clock.advance(by: delay)
        XCTAssertEqual(documents.remainingDelay, .zero, "Its wheel is there from its first frame.")
        documents.waitForFile(ofRestoredTab: nil)
        XCTAssertEqual(documents.remainingDelay, delay, "The next file opened gets its own quiet moment.")
    }

    func testTheFileAVaultOpensOnIsBeingRestoredUntilItHasLoaded() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "DocumentsOnTheirWay", files: ["Left here.md": "Text."], for: self).root
        let before = device.makeWorkspace()
        try await before.openFolderAsVault(vault)
        await before.open(try VaultPath("Left here.md"))

        let relaunched = device.makeWorkspace()
        await relaunched.restoreVault()
        let tabID = relaunched.layout.activeTab.id
        XCTAssertEqual(relaunched.selection?.rawValue, "Left here.md")
        XCTAssertEqual(relaunched.documentsOnTheirWay.tabBeingRestored, tabID)
        XCTAssertTrue(relaunched.documentsOnTheirWay.isRestoringFile(ofTab: relaunched.activeTabID))
        relaunched.layout.addTab()
        XCTAssertFalse(relaunched.documentsOnTheirWay.isRestoringFile(ofTab: relaunched.activeTabID), "Another tab's title and bar show meanwhile.")

        await relaunched.loadDocumentIfNeeded(for: tabID)
        XCTAssertNil(relaunched.documentsOnTheirWay.tabBeingRestored)
    }

    func testTheFirstFileIsAwaitedUntilItIsDrawnAndOnlyOnce() async throws {
        let documents = DocumentsOnTheirWay(clock: ManualClock())
        let tabID = UUID()
        XCTAssertTrue(documents.isFirstFileAwaited, "Before the vault's tabs are there.")
        documents.waitForFile(ofRestoredTab: tabID)
        documents.documentShown(inTab: UUID())
        await Task.yield()
        XCTAssertTrue(documents.isFirstFileAwaited, "Another tab's file is not the one the window opens on.")
        documents.fileArrived(inTab: tabID)
        XCTAssertNil(documents.tabBeingRestored)
        XCTAssertTrue(documents.isFirstFileAwaited, "It is there and not drawn yet.")
        documents.documentShown(inTab: tabID)
        XCTAssertTrue(documents.isFirstFileAwaited, "The update that shows it is still under way.")
        try await waitUntil("the file has been drawn") { !documents.isFirstFileAwaited }
        documents.waitForFile(ofRestoredTab: tabID)
        XCTAssertFalse(documents.isFirstFileAwaited, "Another vault opened in the window leaves its toolbar as it is.")
    }

    func testTheWaitForAFirstFileThatDoesNotComeEnds() async throws {
        let clock = ManualClock()
        let documents = DocumentsOnTheirWay(clock: clock)
        documents.waitForFile(ofRestoredTab: UUID())
        try await waitUntil("the waits of the toolbar and the file list have begun") { clock.pendingSleepCount == 2 }
        XCTAssertTrue(documents.isFirstFileAwaited)
        clock.advance(by: DocumentsOnTheirWay.longestWaitForFirstFile)
        try await waitUntil("the wait is over") { !documents.isFirstFileAwaited }
        XCTAssertNotNil(documents.tabBeingRestored, "The file itself is still waited for.")
    }

    func testTheFileListWaitsUntilTheFirstFileShowsAndNeverAgain() async throws {
        let clock = ManualClock()
        let documents = DocumentsOnTheirWay(clock: clock)
        XCTAssertFalse(documents.isFileListHeldBack, "A window that waits for no file has its list at once.")
        let tabID = UUID()
        documents.waitForFile(ofRestoredTab: tabID)
        XCTAssertTrue(documents.isFileListHeldBack)
        try await waitUntil("the waits have begun") { clock.pendingSleepCount == 2 }
        documents.fileArrived(inTab: tabID)
        XCTAssertTrue(documents.isFileListHeldBack, "The file is laid out and drawn first.")
        try await waitUntil("the rest has begun") { clock.pendingSleepCount == 3 }
        clock.advance(by: DocumentsOnTheirWay.restBeforeFileList)
        try await waitUntil("the list is made") { !documents.isFileListHeldBack }
        documents.waitForFile(ofRestoredTab: UUID())
        XCTAssertFalse(documents.isFileListHeldBack, "Another vault opened in the window keeps the list.")
    }

    func testTheFileListDoesNotWaitForASlowFile() async throws {
        let clock = ManualClock()
        let documents = DocumentsOnTheirWay(clock: clock)
        documents.waitForFile(ofRestoredTab: UUID())
        try await waitUntil("the waits have begun") { clock.pendingSleepCount == 2 }
        clock.advance(by: DocumentsOnTheirWay.longestWaitForFileList)
        try await waitUntil("the list is made") { !documents.isFileListHeldBack }
        XCTAssertNotNil(documents.tabBeingRestored, "The file itself is still waited for.")
    }

    func testAFileListThatCameIntoSightIsNotTakenAwayAgain() {
        let documents = DocumentsOnTheirWay(clock: ManualClock())
        let tabID = UUID()
        documents.waitForFile(ofRestoredTab: tabID)
        documents.showFileList()
        documents.waitForFile(ofRestoredTab: tabID)
        XCTAssertFalse(documents.isFileListHeldBack)
    }

    func testALaterFileComesForwardInsteadOfATabThatCameForwardBeforeIt() throws {
        let documents = DocumentsOnTheirWay(clock: ManualClock())
        let front = UUID(), first = UUID(), second = UUID()
        let firstFilling = try XCTUnwrap(documents.beginFilling(first, whileInFront: front))
        let secondFilling = try XCTUnwrap(documents.beginFilling(second, whileInFront: front))
        XCTAssertEqual(documents.tabFilledBehindTheFront, second)

        XCTAssertTrue(documents.comesToFront(filling: firstFilling, insteadOf: front))
        XCTAssertFalse(documents.comesToFront(filling: secondFilling, insteadOf: front), "The tab left before was chosen again.")
        XCTAssertTrue(documents.comesToFront(filling: secondFilling, insteadOf: first))
        XCTAssertNil(documents.tabFilledBehindTheFront)
    }

    func testAnEarlierFileStaysBehindALaterOneThatCameFirst() throws {
        let documents = DocumentsOnTheirWay(clock: ManualClock())
        let front = UUID(), second = UUID()
        let firstFilling = try XCTUnwrap(documents.beginFilling(UUID(), whileInFront: front))
        let secondFilling = try XCTUnwrap(documents.beginFilling(second, whileInFront: front))

        XCTAssertTrue(documents.comesToFront(filling: secondFilling, insteadOf: front))
        XCTAssertFalse(documents.comesToFront(filling: firstFilling, insteadOf: second))
        XCTAssertNil(documents.tabFilledBehindTheFront, "The later file shows no progress of the earlier one.")
    }

    func testAFileOpenedInTheTabInFrontStaysThereWhenAnEarlierOneArrives() throws {
        let documents = DocumentsOnTheirWay(clock: ManualClock())
        let front = UUID()
        let filling = try XCTUnwrap(documents.beginFilling(UUID(), whileInFront: front))
        XCTAssertNil(documents.beginFilling(front, whileInFront: front))
        XCTAssertFalse(documents.comesToFront(filling: filling, insteadOf: front))
    }

    func testAVaultWithNothingOpenWaitsForNoFile() async throws {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "DocumentsOnTheirWay", files: ["A.md": "a"], for: self).root)
        XCTAssertNil(workspace.documentsOnTheirWay.tabBeingRestored)
    }
}
