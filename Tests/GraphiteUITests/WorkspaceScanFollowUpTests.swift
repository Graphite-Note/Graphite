/**
 * File: WorkspaceScanFollowUpTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: No change in a folder another app reported goes undrawn, in whichever order reports and scans come.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteUI

final class WorkspaceScanFollowUpTests: XCTestCase {
    func testAReportWaitsForItsScan() {
        var followUp = WorkspaceScanFollowUp()
        XCTAssertTrue(followUp.waitToRedraw())
        XCTAssertTrue(followUp.scanFoundChanges(isAnotherScanQueued: false) == (listsRoot: false, redraws: true))
        XCTAssertTrue(followUp.scanFoundChanges(isAnotherScanQueued: false) == (listsRoot: false, redraws: false), "Drawn already.")
    }

    /// The scan of the vault ran before the report came, or another window's report had the folder scanned.
    func testAReportOfWhatAScanFoundBeforeDoesNotWait() {
        var followUp = WorkspaceScanFollowUp()
        XCTAssertTrue(followUp.scanFoundChanges(isAnotherScanQueued: false) == (listsRoot: false, redraws: false))
        XCTAssertFalse(followUp.waitToRedraw())
        XCTAssertTrue(followUp.waitToRedraw(), "Those are drawn now.")
    }

    /// The scan that ends first may have passed the folder before it changed.
    func testAReportGoesOnWaitingWhileAnotherScanIsQueued() {
        var followUp = WorkspaceScanFollowUp()
        followUp.isRefreshWaiting = true
        XCTAssertTrue(followUp.scanFoundChanges(isAnotherScanQueued: true) == (listsRoot: true, redraws: true))
        XCTAssertTrue(followUp.scanFoundChanges(isAnotherScanQueued: false) == (listsRoot: true, redraws: true))
        XCTAssertFalse(followUp.isRefreshWaiting)
    }
}
