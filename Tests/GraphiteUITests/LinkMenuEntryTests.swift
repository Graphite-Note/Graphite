/**
 * File: LinkMenuEntryTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The entries of the menu a long press or a right click on a link shows: the phone's two, the iPad's three with
 *              Open to the Right, and the Mac's four with Open in New Window.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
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

    private func titles(of entries: [LinkMenuEntry], otherSideTitle: String = "Open to the Right") -> [String] {
        entries.map { entry in entry.title(otherSideTitle: otherSideTitle) }
    }

    func testAPhoneOffersOpenAndOpenInNewTabAsBefore() {
        let entries = LinkMenuEntry.entries(offersOtherSide: false)
        XCTAssertEqual(titles(of: entries), [open, "Open in New Tab"])
        XCTAssertEqual(entries.map(\.placement), [.currentTab, .newTab])
    }

    func testAnIPadAlsoOffersOpenToTheRight() {
        let entries = LinkMenuEntry.entries(offersOtherSide: true)
        XCTAssertEqual(titles(of: entries), [open, "Open in New Tab", "Open to the Right"])
        XCTAssertEqual(entries.last?.placement, .otherGroup, "The other side of the split, created when needed.")
        XCTAssertEqual(titles(of: entries, otherSideTitle: "Open to the Left").last, "Open to the Left", "From a note on the right.")
    }

    func testTheMacAlsoOffersOpenInNewWindowAsObsidianDoes() {
        let entries = LinkMenuEntry.entries(offersOtherSide: true, offersNewWindow: true)
        XCTAssertEqual(titles(of: entries), [open, "Open in New Tab", "Open to the Right", "Open in New Window"])
        XCTAssertEqual(entries.last?.placement, .newWindow)
    }

    func testEveryEntryHasItsOwnSymbol() {
        let symbols = LinkMenuEntry.allCases.map(\.systemImage)
        XCTAssertEqual(Set(symbols).count, symbols.count)
        XCTAssertEqual(LinkMenuEntry.openOnOtherSide.systemImage, VaultEntryAction.openOnOtherSide.systemImage, "As the file menu names it.")
    }
}
