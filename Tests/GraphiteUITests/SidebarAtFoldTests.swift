/**
 * File: SidebarAtFoldTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The sidebar making way for two documents on a half-open display, and coming back once it is flat.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI
import XCTest
@testable import GraphiteUI

final class SidebarAtFoldTests: XCTestCase {
    func testTheSidebarMakesWayAndComesBack() {
        var sidebar = SidebarAtFold()
        XCTAssertEqual(sidebar.documentsTookBothHalves(isSidebarBesideDocuments: true), .detailOnly)
        sidebar.visibilityChanged(to: .detailOnly)
        XCTAssertTrue(sidebar.isPutAway)
        XCTAssertEqual(sidebar.documentsLeftTheHalves(), .all)
        XCTAssertFalse(sidebar.isPutAway)
        XCTAssertNil(sidebar.documentsLeftTheHalves(), "It comes back once.")
    }

    func testTheSidebarDoesNotComeBackToAWindowThatIsNowWithoutIt() {
        var sidebar = SidebarAtFold()
        _ = sidebar.documentsTookBothHalves(isSidebarBesideDocuments: true)
        XCTAssertNil(sidebar.documentsLeftTheHalves(isSidebarUnwanted: true), "Focus, the library or Links and Outline came in between.")
        XCTAssertNil(sidebar.documentsLeftTheHalves(), "Nor later: what came in between decides from then on.")
    }

    func testASidebarAlreadyAwayStaysAway() {
        var sidebar = SidebarAtFold()
        XCTAssertNil(sidebar.documentsTookBothHalves(isSidebarBesideDocuments: false))
        XCTAssertNil(sidebar.documentsLeftTheHalves(), "The person had put it away before the display folded.")
    }

    func testASidebarShownOnTheFoldedDisplayIsThePersonsChoice() {
        var sidebar = SidebarAtFold()
        _ = sidebar.documentsTookBothHalves(isSidebarBesideDocuments: true)
        sidebar.visibilityChanged(to: .all)
        XCTAssertFalse(sidebar.isPutAway)
        sidebar.visibilityChanged(to: .detailOnly)
        XCTAssertNil(sidebar.documentsLeftTheHalves(), "Put away by hand, it stays away.")
    }
}
