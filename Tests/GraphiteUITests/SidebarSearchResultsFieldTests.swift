/**
 * File: SidebarSearchResultsFieldTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Where the Mac's search query field stands: over the sidebar's results while a search shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
@testable import GraphiteUI

final class SidebarSearchResultsFieldTests: XCTestCase {
    func testTheMacsSearchFieldStandsOverTheResultsWhileASearchIsTyped() {
        XCTAssertTrue(SidebarSearchResultsFieldPlace.isShown(isMac: true, hasVault: true, query: "nyquist"))
        XCTAssertFalse(SidebarSearchResultsFieldPlace.isShown(isMac: true, hasVault: true, query: ""), "The file tree's own filter field stands there.")
        XCTAssertFalse(SidebarSearchResultsFieldPlace.isShown(isMac: false, hasVault: true, query: "nyquist"), "The iPad and the iPhone have their field in the sidebar.")
        XCTAssertFalse(SidebarSearchResultsFieldPlace.isShown(isMac: true, hasVault: false, query: "nyquist"))
    }
}
