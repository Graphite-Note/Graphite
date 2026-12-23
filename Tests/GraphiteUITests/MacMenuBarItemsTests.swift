/**
 * File: MacMenuBarItemsTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The Mac's menus get their items after the first window, and are filled for the first press that may be a shortcut.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI

@MainActor
final class MacMenuBarItemsTests: XCTestCase {
    /// Stands in for SwiftUI, which adds a menu's items when the menu asks for them.
    private final class ItemMaker: NSObject, NSMenuDelegate {
        private(set) var askedCount = 0
        private(set) var ranCount = 0

        func menuNeedsUpdate(_ menu: NSMenu) {
            askedCount += 1
            guard menu.items.count == 1 else { return }
            let item = NSMenuItem(title: "New Note", action: #selector(run), keyEquivalent: "n")
            item.target = self
            menu.addItem(item)
        }

        @objc private func run() { ranCount += 1 }
    }

    override func setUp() async throws {
        // A key press finds its item without an application, but runs no action; each class may have a process of its own.
        _ = NSApplication.shared
    }

    private func menuBar(filledBy itemMaker: ItemMaker) -> NSMenu {
        let menuBar = NSMenu(title: "Main")
        for title in ["File", "Go"] {
            let menu = NSMenu(title: title)
            menu.autoenablesItems = false
            menu.addItem(NSMenuItem(title: "Opening Graphite…", action: nil, keyEquivalent: ""))
            menu.delegate = itemMaker
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = menu
            menuBar.addItem(item)
        }
        menuBar.addItem(NSMenuItem(title: "No menu", action: nil, keyEquivalent: ""))
        return menuBar
    }

    private func press(_ character: String, _ modifiers: NSEvent.ModifierFlags = [], keyCode: UInt16 = 45,
                       type: NSEvent.EventType = .keyDown) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                       characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode))
    }

    func testTheMenusAreFilledOnceAndOnlyAfterTheyOfferTheirItems() throws {
        let itemMaker = ItemMaker()
        let menuBar = menuBar(filledBy: itemMaker)
        let menuBarItems = MacMenuBarItems()
        XCTAssertFalse(menuBarItems.areOffered, "Before the application has finished launching the menus hold one item each.")

        menuBarItems.makeAll(in: menuBar)
        XCTAssertEqual(itemMaker.askedCount, 0, "Filled now, the menus would keep their one item.")
        XCTAssertFalse(menuBarItems.areMade)

        menuBarItems.offer()
        XCTAssertTrue(menuBarItems.areOffered)
        XCTAssertEqual(itemMaker.askedCount, 0, "The items are made when they are needed.")
        menuBarItems.makeAll(in: nil)
        XCTAssertFalse(menuBarItems.areMade, "Without a menu bar there is nothing to fill.")

        XCTAssertFalse(try menuBar.performKeyEquivalent(with: press("n", .command)), "A menu that was never filled answers no shortcut.")
        menuBarItems.makeAll(in: menuBar)
        XCTAssertTrue(menuBarItems.areMade)
        XCTAssertEqual(itemMaker.askedCount, 2, "Each menu once.")
        XCTAssertTrue(try menuBar.performKeyEquivalent(with: press("n", .command)))
        XCTAssertEqual(itemMaker.ranCount, 1)

        let askedCount = itemMaker.askedCount
        menuBarItems.makeAll(in: menuBar)
        XCTAssertEqual(itemMaker.askedCount, askedCount, "Later presses fill nothing again.")
    }

    func testOnlyAPressThatAMenuItemMayAnswerFillsTheMenus() throws {
        XCTAssertTrue(try MacMenuBarItems.mayBeShortcut(press("", .command, keyCode: 55, type: .flagsChanged)), "⌘ goes down before the key it is held with.")
        XCTAssertTrue(try MacMenuBarItems.mayBeShortcut(press("", .control, keyCode: 59, type: .flagsChanged)))
        XCTAssertFalse(try MacMenuBarItems.mayBeShortcut(press("", .shift, keyCode: 56, type: .flagsChanged)), "⇧ types capitals.")
        XCTAssertFalse(try MacMenuBarItems.mayBeShortcut(press("", .option, keyCode: 58, type: .flagsChanged)), "⌥ types other characters.")
        XCTAssertFalse(try MacMenuBarItems.mayBeShortcut(press("", [], keyCode: 55, type: .flagsChanged)), "⌘ goes up.")

        XCTAssertTrue(try MacMenuBarItems.mayBeShortcut(press("n", .command)))
        XCTAssertTrue(try MacMenuBarItems.mayBeShortcut(press("n", .option)))
        XCTAssertFalse(try MacMenuBarItems.mayBeShortcut(press("n")), "Typing.")
        XCTAssertFalse(try MacMenuBarItems.mayBeShortcut(press("N", .shift)))
        let functionKey = String(UnicodeScalar(UInt16(NSF5FunctionKey)).map(Character.init) ?? " ")
        XCTAssertTrue(try MacMenuBarItems.mayBeShortcut(press(functionKey, .function, keyCode: 96)), "F5 can be a shortcut by itself.")
        let downArrow = String(UnicodeScalar(UInt16(NSDownArrowFunctionKey)).map(Character.init) ?? " ")
        XCTAssertFalse(try MacMenuBarItems.mayBeShortcut(press(downArrow, [.function, .numericPad], keyCode: 125)), "The arrows move the insertion point.")
    }
}
#endif
