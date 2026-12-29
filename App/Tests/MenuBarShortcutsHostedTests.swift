/**
 * File: MenuBarShortcutsHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The iPad's menu bar as UIKit built it in the app, with the groups UIKit refused put back
 *              (`MenuBarRefusedGroups`): File's new items with their shortcuts, each of Graphite's shortcuts that
 *              UIKit's items had on Graphite's item alone, the View and Go menus' items, and no shortcut twice (HUNT-444).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 28/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteUI

@MainActor
final class MenuBarShortcutsHostedTests: XCTestCase {
    /// The menu bar UIKit built for the running app. UIKit gives no public way to read it, so the test reads the main
    /// menu system's root menu by its private name, as it was read with lldb when HUNT-444 was found.
    private func builtMenuBar() throws -> UIMenu {
        let system = UIMainMenuSystem.shared
        system.setNeedsRebuild()
        return try XCTUnwrap(system.value(forKey: "_rootMenu") as? UIMenu, "UIKit no longer answers _rootMenu.")
    }

    private func keyCommands(in menu: UIMenu) -> [UIKeyCommand] { MenuBarShortcutsHostedTests.keyCommands(in: menu.children) }

    private static func keyCommands(in elements: [UIMenuElement]) -> [UIKeyCommand] {
        elements.flatMap { element -> [UIKeyCommand] in
            if let keyCommand = element as? UIKeyCommand { return [keyCommand] }
            if let menu = element as? UIMenu { return keyCommands(in: menu.children) }
            return []
        }
    }

    private func keyCommand(titled title: String, in menu: UIMenu, file: StaticString = #filePath, line: UInt = #line) throws -> UIKeyCommand {
        try XCTUnwrap(keyCommands(in: menu).first { keyCommand in keyCommand.title == title },
                      "\(menu.title) has no item \(title) with a shortcut: \(keyCommands(in: menu).map(\.title))", file: file, line: line)
    }

    private func assertShortcut(of keyCommand: UIKeyCommand, input: String, modifierFlags: UIKeyModifierFlags,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(keyCommand.input?.lowercased(), input, keyCommand.title, file: file, line: line)
        XCTAssertEqual(keyCommand.modifierFlags, modifierFlags, keyCommand.title, file: file, line: line)
    }

    /// File's new items were refused whole: Open Quick Switcher's ⌘O was UIKit's Open…, so New Note, New Tab, Close Tab
    /// and the rest never reached the menu bar, and ⌘W did not close the tab.
    func testFileMenuHasTheNewItemsAndCloseTabHasCommandW() throws {
        let menuBar = try builtMenuBar()
        let newItems = try XCTUnwrap(menuBar.children.compactMap { element in element as? UIMenu }.first { menu in menu.identifier == .file }
            .flatMap { fileMenu in fileMenu.children.compactMap { element in element as? UIMenu }.first { menu in menu.identifier == .newItem } },
                                     "The File menu has no new-item group.")

        assertShortcut(of: try keyCommand(titled: "New Note", in: newItems), input: "n", modifierFlags: .command)
        assertShortcut(of: try keyCommand(titled: "New Tab", in: newItems), input: "t", modifierFlags: .command)
        assertShortcut(of: try keyCommand(titled: "Open Quick Switcher…", in: newItems), input: "o", modifierFlags: .command)
        assertShortcut(of: try keyCommand(titled: "Close Tab", in: newItems), input: "w", modifierFlags: .command)
        assertShortcut(of: try keyCommand(titled: "Reopen Closed Tab", in: newItems), input: "t", modifierFlags: [.command, .shift])

        let commandW = keyCommands(in: menuBar).filter { keyCommand in keyCommand.input?.lowercased() == "w" && keyCommand.modifierFlags == .command }
        XCTAssertEqual(commandW.map(\.title), ["Close Tab"], "⌘W is Close Tab's alone, not UIKit's Close.")
    }

    /// The shortcuts UIKit's own items had (Open… ⌘O, Close ⌘W, Use Selection for Find ⌘E, Find Previous ⇧⌘G) and New
    /// Note's and New Tab's are each on Graphite's item, once in the whole menu bar.
    func testEachTakenShortcutIsOnGraphitesItemAlone() throws {
        let menuBar = try builtMenuBar()
        var expectedTitles: [(input: String, modifierFlags: UIKeyModifierFlags, title: String)] = [
            ("n", .command, "New Note"), ("t", .command, "New Tab"), ("w", .command, "Close Tab"),
            ("o", .command, "Open Quick Switcher…"), ("e", .command, "Reading"),
        ]
        // Graph View is there while a vault with the Graph core plugin is open.
        if Self.titles(in: menuBar.children).contains("Graph View") { expectedTitles.append(("g", [.command, .shift], "Graph View")) }
        for expected in expectedTitles {
            let titles = keyCommands(in: menuBar).filter { keyCommand in
                keyCommand.input?.lowercased() == expected.input && keyCommand.modifierFlags == expected.modifierFlags
            }.map(\.title)
            XCTAssertEqual(titles, [expected.title], "\(expected.modifierFlags.rawValue)-\(expected.input)")
        }
    }

    /// View's note modes (⌘E against Find › Use Selection for Find) and the Go menu (Graph View's ⇧⌘G against
    /// Find › Find Previous) were refused the same way.
    func testViewAndGoMenusHaveTheirItems() throws {
        let menuBar = try builtMenuBar()
        let viewMenu = try XCTUnwrap(menuBar.children.compactMap { element in element as? UIMenu }.first { menu in menu.identifier == .view })
        assertShortcut(of: try keyCommand(titled: "Reading", in: viewMenu), input: "e", modifierFlags: .command)
        XCTAssertTrue(menuBar.children.contains { element in element.title == "Go" }, "The menu bar has no Go menu.")
    }

    /// The first build of a start has no item of Graphite's, as no window has anything for one to act on yet; a window's
    /// actions bring every group.
    func testEveryGroupIsInTheMenuBarOnceAWindowHasItsActions() async throws {
        XCTAssertFalse(FirstWindowActions().haveCome(with: nil), "No window has had its actions, so the menus are built without items.")

        try await waitUntil("the window's actions brought the items") {
            Self.titles(in: try self.builtMenuBar().children).contains("Save")
        }
        let titles = Set(Self.titles(in: try builtMenuBar().children))
        for title in ["New Note", "Save", "Export as PDF…", "Print…", "Settings…", "Search in All Files", "Reading", "Command Palette…", "Go"] {
            XCTAssertTrue(titles.contains(title), "The menu bar has no \(title).")
        }
    }

    /// UIKit refuses a group with a shortcut already in the menu bar, so no shortcut may appear twice; UIKit's items keep
    /// their place when a Graphite command takes their shortcut.
    func testNoShortcutIsInTheMenuBarTwiceAndUIKitsItemsStay() throws {
        let menuBar = try builtMenuBar()
        let shortcuts = keyCommands(in: menuBar).compactMap { keyCommand in
            keyCommand.input.map { input in "\(keyCommand.modifierFlags.rawValue)-\(input.lowercased())" }
        }
        let repeatedShortcuts = Set(shortcuts.filter { shortcut in shortcuts.filter { other in other == shortcut }.count > 1 })
        XCTAssertTrue(repeatedShortcuts.isEmpty, "Shortcuts in the menu bar twice: \(repeatedShortcuts.sorted())")

        let titles = Set(Self.titles(in: menuBar.children))
        // UIKit adds Open… for the document browser from iOS 27 on.
        let documentTitles = if #available(iOS 27, *) { ["Open…"] } else { [String]() }
        for title in documentTitles + ["Find Previous", "Use Selection for Find"] {
            XCTAssertTrue(titles.contains(title), "UIKit's \(title) is gone from the menu bar.")
        }
    }

    private static func titles(in elements: [UIMenuElement]) -> [String] {
        elements.flatMap { element -> [String] in
            if let menu = element as? UIMenu { return [menu.title] + titles(in: menu.children) }
            return [element.title]
        }
    }
}
#endif
