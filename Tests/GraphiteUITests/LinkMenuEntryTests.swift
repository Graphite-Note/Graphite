/**
 * File: LinkMenuEntryTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The entries of the menu a long press on a link shows: the phone's two, and the iPad's three with Open to the Right.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import XCTest
@testable import GraphiteUI

final class LinkMenuEntryTests: XCTestCase {
    func testAPhoneOffersOpenAndOpenInNewTabAsBefore() {
        let entries = LinkMenuEntry.entries(offersOtherSide: false)
        XCTAssertEqual(entries.map(\.title), ["Open", "Open in New Tab"])
        XCTAssertEqual(entries.map(\.placement), [.currentTab, .newTab])
    }

    func testAnIPadAlsoOffersOpenToTheRight() {
        let entries = LinkMenuEntry.entries(offersOtherSide: true)
        XCTAssertEqual(entries.map(\.title), ["Open", "Open in New Tab", "Open to the Right"])
        XCTAssertEqual(entries.last?.placement, .otherGroup, "The other side of the split, created when needed.")
    }

    func testEveryEntryHasItsOwnSymbol() {
        let symbols = LinkMenuEntry.allCases.map(\.systemImage)
        XCTAssertEqual(Set(symbols).count, symbols.count)
        XCTAssertEqual(LinkMenuEntry.openToTheRight.systemImage, VaultEntryAction.openOnOtherSide.systemImage, "As the file menu names it.")
    }
}
