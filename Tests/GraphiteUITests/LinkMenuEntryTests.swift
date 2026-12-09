/**
 * File: LinkMenuEntryTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The entries of the menu a long press or a right click on a link shows: the phone's two, the iPad's three with
 *              Open to the Right, and the Mac's four with Open in New Window.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import XCTest
@testable import GraphiteUI

final class LinkMenuEntryTests: XCTestCase {
    /// Open Link on the Mac, as Obsidian's menu says, and Open on the iPad and the phone.
    #if os(macOS)
    private let open = "Open Link"
    #else
    private let open = "Open"
    #endif

    func testAPhoneOffersOpenAndOpenInNewTabAsBefore() {
        let entries = LinkMenuEntry.entries(offersOtherSide: false)
        XCTAssertEqual(entries.map(\.title), [open, "Open in New Tab"])
        XCTAssertEqual(entries.map(\.placement), [.currentTab, .newTab])
    }

    func testAnIPadAlsoOffersOpenToTheRight() {
        let entries = LinkMenuEntry.entries(offersOtherSide: true)
        XCTAssertEqual(entries.map(\.title), [open, "Open in New Tab", "Open to the Right"])
        XCTAssertEqual(entries.last?.placement, .otherGroup, "The other side of the split, created when needed.")
    }

    func testTheMacAlsoOffersOpenInNewWindowAsObsidianDoes() {
        let entries = LinkMenuEntry.entries(offersOtherSide: true, offersNewWindow: true)
        XCTAssertEqual(entries.map(\.title), [open, "Open in New Tab", "Open to the Right", "Open in New Window"])
        XCTAssertEqual(entries.last?.placement, .newWindow)
    }

    func testEveryEntryHasItsOwnSymbol() {
        let symbols = LinkMenuEntry.allCases.map(\.systemImage)
        XCTAssertEqual(Set(symbols).count, symbols.count)
        XCTAssertEqual(LinkMenuEntry.openToTheRight.systemImage, VaultEntryAction.openOnOtherSide.systemImage, "As the file menu names it.")
    }
}
