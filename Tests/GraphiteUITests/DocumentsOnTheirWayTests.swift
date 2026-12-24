/**
 * File: DocumentsOnTheirWayTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A launch shows one wheel, once: the stand-ins for the vault and for its first file share one wait, and the
 *              file's name waits for the file. Of files loaded at once behind the tab in front, the last one asked for ends
 *              up in front.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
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
