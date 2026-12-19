/**
 * File: MenuBarRefusedGroupsHostedTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: `MenuBarRefusedGroups` over a menu builder made for the test: a group UIKit refused goes in once UIKit's
 *              item gives up the shortcut, a group already in is not put in twice, and the first build's key commands
 *              are swapped for the recorded build's (HUNT-444).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteUI

@MainActor
final class MenuBarRefusedGroupsHostedTests: XCTestCase {
    @objc private func runGraphiteCommand(_ sender: Any?) {}
    @objc private func openDocument(_ sender: Any?) {}

    private static let graphiteAction = #selector(MenuBarRefusedGroupsHostedTests.runGraphiteCommand(_:))
    private static let openAction = #selector(MenuBarRefusedGroupsHostedTests.openDocument(_:))
    private static let goMenuIdentifier = UIMenu.Identifier("graphite.test.go")

    private func graphiteKeyCommand(_ title: String, _ input: String, _ modifierFlags: UIKeyModifierFlags = .command) -> UIKeyCommand {
        UIKeyCommand(title: title, action: Self.graphiteAction, input: input, modifierFlags: modifierFlags)
    }

    /// A menu bar as the first build leaves it on iPadOS 27: File's new items refused (UIKit's Open… has ⌘O), Settings
    /// and the Go menu put in by the first build.
    private func menuBarAfterTheFirstBuild(firstBuildSettings: UIKeyCommand, firstBuildGoItem: UIKeyCommand) -> TestMenuBuilder {
        let openItem = UIKeyCommand(title: "Open…", action: Self.openAction, input: "o", modifierFlags: .command)
        let fileMenu = UIMenu(title: "File", identifier: .file, children: [
            UIMenu(identifier: .newItem, options: .displayInline, children: []),
            UIMenu(identifier: .open, options: .displayInline, children: [openItem]),
        ])
        let applicationMenu = UIMenu(title: "Graphite", identifier: .application, children: [
            UIMenu(identifier: .preferences, options: .displayInline, children: [firstBuildSettings]),
        ])
        let goMenu = UIMenu(title: "Go", identifier: Self.goMenuIdentifier, children: [firstBuildGoItem])
        return TestMenuBuilder(root: UIMenu(identifier: .root, children: [applicationMenu, fileMenu, goMenu]))
    }

    /// What SwiftUI's build asks of the builder for these menus, made into the recording builder.
    private func recordSwiftUIBuild(into builder: TestMenuBuilder) -> (changes: [RecordedMenuChange], settings: UIKeyCommand, goItem: UIKeyCommand) {
        let recorder = RecordingMenuBuilder(builder: builder)
        let settings = graphiteKeyCommand("Settings…", ",")
        let goItem = graphiteKeyCommand("Back", "[")
        recorder.replaceChildren(ofMenu: .preferences) { _ in [settings] }
        recorder.replaceChildren(ofMenu: .newItem) { _ in
            [graphiteKeyCommand("New Tab", "t"), graphiteKeyCommand("Open Quick Switcher…", "o")]
        }
        recorder.insertSibling(UIMenu(title: "Go", identifier: Self.goMenuIdentifier, children: [goItem]), beforeMenu: .window)
        return (recorder.changes, settings, goItem)
    }

    func testARefusedGroupGoesInAndUIKitsItemKeepsItsPlaceWithoutTheShortcut() throws {
        let builder = menuBarAfterTheFirstBuild(firstBuildSettings: graphiteKeyCommand("Settings…", ","), firstBuildGoItem: graphiteKeyCommand("Back", "["))
        let recorded = recordSwiftUIBuild(into: builder)
        XCTAssertEqual(builder.changeCount, 0, "Recording changes nothing.")

        MenuBarRefusedGroups.place(recorded.changes, in: builder)

        let newItems = try XCTUnwrap(builder.menu(for: .newItem)).children
        XCTAssertEqual(newItems.map(\.title), ["New Tab", "Open Quick Switcher…"])
        let open = try XCTUnwrap(builder.menu(for: .open)?.children.first)
        XCTAssertEqual(open.title, "Open…")
        XCTAssertFalse(open is UIKeyCommand, "Open… keeps its place without ⌘O.")
        XCTAssertEqual((open as? UICommand)?.action, Self.openAction)
        let commandO = builder.keyCommands().filter { keyCommand in keyCommand.input == "o" && keyCommand.modifierFlags == .command }
        XCTAssertEqual(commandO.map(\.title), ["Open Quick Switcher…"])
    }

    func testAGroupAlreadyInIsNotPutInTwiceAndItsKeyCommandsAreTheRecordedOnes() throws {
        let firstBuildSettings = graphiteKeyCommand("Settings…", ",")
        let firstBuildGoItem = graphiteKeyCommand("Back", "[")
        let builder = menuBarAfterTheFirstBuild(firstBuildSettings: firstBuildSettings, firstBuildGoItem: firstBuildGoItem)
        let recorded = recordSwiftUIBuild(into: builder)

        MenuBarRefusedGroups.place(recorded.changes, in: builder)

        XCTAssertEqual(builder.root.children.filter { element in element.title == "Go" }.count, 1, "The Go menu is in once.")
        let settings = try XCTUnwrap(builder.menu(for: .preferences)?.children.first as? UIKeyCommand)
        XCTAssertTrue(settings === recorded.settings, "Settings is the recorded build's key command, which SwiftUI's table knows.")
        let goItem = try XCTUnwrap(builder.menu(for: Self.goMenuIdentifier)?.children.first as? UIKeyCommand)
        XCTAssertTrue(goItem === recorded.goItem, "A menu the first build put in has the recorded key commands too.")
        XCTAssertTrue(builder.keyCommands().allSatisfy { keyCommand in keyCommand !== firstBuildSettings && keyCommand !== firstBuildGoItem })
    }

    func testNothingRefusedChangesOnlyTheKeyCommandsObjects() throws {
        let builder = menuBarAfterTheFirstBuild(firstBuildSettings: graphiteKeyCommand("Settings…", ","), firstBuildGoItem: graphiteKeyCommand("Back", "["))
        let recorder = RecordingMenuBuilder(builder: builder)
        let settings = graphiteKeyCommand("Settings…", ",")
        recorder.replaceChildren(ofMenu: .preferences) { _ in [settings] }

        MenuBarRefusedGroups.place(recorder.changes, in: builder)

        XCTAssertTrue(builder.menu(for: .open)?.children.first is UIKeyCommand, "Open… keeps ⌘O while nothing needs it.")
        XCTAssertTrue(builder.menu(for: .preferences)?.children.first === settings)
        XCTAssertEqual(builder.menu(for: .newItem)?.children.count, 0)
    }
}

/// A menu builder over a menu bar held in memory, with the changes `MenuBarRefusedGroups` and the test make.
@MainActor
private final class TestMenuBuilder: NSObject, UIMenuBuilder {
    private(set) var root: UIMenu
    private(set) var changeCount = 0

    init(root: UIMenu) {
        self.root = root
    }

    func keyCommands() -> [UIKeyCommand] { MenuBarKeyboardShortcut.keyCommands(in: root.children) }

    private static func find(_ identifier: UIMenu.Identifier, in menu: UIMenu) -> UIMenu? {
        if menu.identifier == identifier { return menu }
        for child in menu.children {
            if let childMenu = child as? UIMenu, let found = find(identifier, in: childMenu) { return found }
        }
        return nil
    }

    /// `menu` with each element passed through `transform`, which gives the elements to put in its place.
    private static func rebuilt(_ menu: UIMenu, _ transform: (UIMenuElement) -> [UIMenuElement]) -> UIMenu {
        menu.replacingChildren(menu.children.flatMap { child -> [UIMenuElement] in
            let transformed = transform(child)
            guard transformed.count == 1, transformed[0] === child, let childMenu = child as? UIMenu else { return transformed }
            return [rebuilt(childMenu, transform)]
        })
    }

    private func change(_ transform: (UIMenuElement) -> [UIMenuElement]) {
        changeCount += 1
        root = Self.rebuilt(root, transform)
    }

    var system: UIMenuSystem { .main }

    func menu(for identifier: UIMenu.Identifier) -> UIMenu? { Self.find(identifier, in: root) }

    func action(for identifier: UIAction.Identifier) -> UIAction? { nil }

    func __command(forAction action: Selector, propertyList: Any?) -> UICommand? { nil }

    func replace(menu replacedIdentifier: UIMenu.Identifier, with replacementMenu: UIMenu) {
        change { element in (element as? UIMenu)?.identifier == replacedIdentifier ? [replacementMenu] : [element] }
    }

    func replace(menu replacedIdentifier: UIMenu.Identifier, with replacementElements: [UIMenuElement]) {
        change { element in (element as? UIMenu)?.identifier == replacedIdentifier ? replacementElements : [element] }
    }

    func replaceChildren(ofMenu parentIdentifier: UIMenu.Identifier, from childrenBlock: ([UIMenuElement]) -> [UIMenuElement]) {
        change { element in
            guard let menu = element as? UIMenu, menu.identifier == parentIdentifier else { return [element] }
            return [menu.replacingChildren(childrenBlock(menu.children))]
        }
    }

    func replace(action replacedIdentifier: UIAction.Identifier, with replacementElements: [UIMenuElement]) {}

    func __replaceCommand(forAction replacedAction: Selector, propertyList replacedPropertyList: Any?, with replacementElements: [UIMenuElement]) {
        change { element in
            guard let command = element as? UICommand, command.action == replacedAction else { return [element] }
            return replacementElements
        }
    }

    func insertSibling(_ siblingMenu: UIMenu, beforeMenu siblingIdentifier: UIMenu.Identifier) {
        change { element in (element as? UIMenu)?.identifier == siblingIdentifier ? [siblingMenu, element] : [element] }
        if menu(for: siblingMenu.identifier) == nil { root = root.replacingChildren(root.children + [siblingMenu]) }
    }

    func insertSibling(_ siblingMenu: UIMenu, afterMenu siblingIdentifier: UIMenu.Identifier) {
        change { element in (element as? UIMenu)?.identifier == siblingIdentifier ? [element, siblingMenu] : [element] }
    }

    func insertElements(_ insertedElements: [UIMenuElement], beforeMenu siblingIdentifier: UIMenu.Identifier) {}
    func insertElements(_ insertedElements: [UIMenuElement], afterMenu siblingIdentifier: UIMenu.Identifier) {}
    func insertChild(_ childMenu: UIMenu, atStartOfMenu parentIdentifier: UIMenu.Identifier) {}
    func insertChild(_ childMenu: UIMenu, atEndOfMenu parentIdentifier: UIMenu.Identifier) {}
    func insertElements(_ childElements: [UIMenuElement], atStartOfMenu parentIdentifier: UIMenu.Identifier) {}
    func insertElements(_ childElements: [UIMenuElement], atEndOfMenu parentIdentifier: UIMenu.Identifier) {}
    func insertElements(_ insertedElements: [UIMenuElement], beforeAction siblingIdentifier: UIAction.Identifier) {}
    func insertElements(_ insertedElements: [UIMenuElement], afterAction siblingIdentifier: UIAction.Identifier) {}
    func __insert(_ insertedElements: [UIMenuElement], beforeCommandForAction siblingAction: Selector, propertyList siblingPropertyList: Any?) {}
    func __insert(_ insertedElements: [UIMenuElement], afterCommandForAction siblingAction: Selector, propertyList siblingPropertyList: Any?) {}
    func remove(menu removedIdentifier: UIMenu.Identifier) {}
    func remove(action removedIdentifier: UIAction.Identifier) {}
    func __removeCommand(forAction removedAction: Selector, propertyList removedPropertyList: Any?) {}
}
#endif
