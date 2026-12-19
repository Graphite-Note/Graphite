/**
 * File: MenuBarRefusedGroups.swift
 * --------------------------------
 * Layer: UI
 * Description: Puts back the menu bar groups UIKit refused on iOS because one of their shortcuts was already on one of
 *              UIKit's own items (HUNT-444): the item gives up its shortcut and the group goes in.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */
#if os(iOS)
import UIKit

/// The application delegate on iOS. SwiftUI's own delegate builds the menu bar from `GraphiteCommands`, then asks this
/// one, which puts back what UIKit refused of that build (`MenuBarRefusedGroups`).
public final class GraphiteApplicationDelegate: UIResponder, UIApplicationDelegate {
    private let menuBarRefusedGroups = MenuBarRefusedGroups()

    public override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .main else { return }
        menuBarRefusedGroups.placeRefusedGroups(in: builder)
    }
}

/// UIKit refuses a whole group of the menu bar (a `CommandGroup` or a `CommandMenu`) when one of its shortcuts is
/// already on an item of the menu bar, and SwiftUI puts Graphite's groups in after UIKit's own items. On iPadOS 27 that
/// dropped File's new items (Open Quick Switcher ⌘O against UIKit's Open…, then Close Tab ⌘W against Close), View's
/// modes (Reading ⌘E against Use Selection for Find) and the Go menu (Graph View ⇧⌘G against Find Previous), and with
/// them every shortcut of those groups. A vault's or a plugin's hotkey on one of UIKit's shortcuts dropped its group the
/// same way.
///
/// SwiftUI's build cannot be put after UIKit's items' shortcuts are taken through public interfaces: SwiftUI's
/// delegate builds Graphite's menus and only then asks Graphite's. So this delegate has SwiftUI's build made a second
/// time into a builder that only records it, takes the shortcut off each of UIKit's items that has one of Graphite's
/// (the item stays, without a key), and makes the recorded changes UIKit refused. A change UIKit took the first time
/// is not made again, so nothing is in the menu bar twice, but its key commands are swapped for the second build's:
/// SwiftUI runs a key command through a table each build makes anew, which knows only the last build's key commands
/// (with the first build's, ⌘, no longer opened Settings). A shortcut of two of Graphite's own items is still refused.
@MainActor final class MenuBarRefusedGroups {
    /// Whether SwiftUI's build is being made again, during which its call to this delegate does nothing.
    private var isRecordingSwiftUIBuild = false

    func placeRefusedGroups(in builder: any UIMenuBuilder) {
        guard !isRecordingSwiftUIBuild, let swiftUIDelegate = UIApplication.shared.delegate as? UIResponder,
              !(swiftUIDelegate is GraphiteApplicationDelegate) else { return }
        isRecordingSwiftUIBuild = true
        let recorder = RecordingMenuBuilder(builder: builder)
        swiftUIDelegate.buildMenu(with: recorder)
        isRecordingSwiftUIBuild = false
        Self.place(recorder.changes, in: builder)
    }

    /// Makes the recorded changes that UIKit refused, after taking their shortcuts off the items not made by them, then
    /// swaps the first build's key commands for the recorded ones.
    static func place(_ changes: [RecordedMenuChange], in builder: any UIMenuBuilder) {
        makeRefusedChanges(changes, in: builder)
        swapKeyCommandsOfTheFirstBuild(for: changes.flatMap(\.addedKeyCommands), in: builder)
    }

    private static func makeRefusedChanges(_ changes: [RecordedMenuChange], in builder: any UIMenuBuilder) {
        let menuBarKeyCommands = builder.menu(for: .root).map { rootMenu in MenuBarKeyboardShortcut.keyCommands(in: rootMenu.children) } ?? []
        let menuBarItems = Set(menuBarKeyCommands.compactMap(MenuBarItem.init(keyCommand:)))
        let refusedChanges = changes.filter { change in
            change.addedItems.contains { addedItem in !menuBarItems.contains(addedItem) }
        }
        guard !refusedChanges.isEmpty else { return }
        let recordedItems = Set(changes.flatMap(\.addedItems))
        let refusedShortcuts = Set(refusedChanges.flatMap(\.addedItems).map(\.shortcut))
        var copiesWithoutShortcut: [ObjectIdentifier: UIMenuElement] = [:]
        for keyCommand in menuBarKeyCommands {
            guard let item = MenuBarItem(keyCommand: keyCommand), refusedShortcuts.contains(item.shortcut),
                  !recordedItems.contains(item), let action = keyCommand.action else { continue }
            let copyWithoutShortcut = UICommand(title: keyCommand.title, image: keyCommand.image, action: action,
                                                propertyList: keyCommand.propertyList, alternates: keyCommand.alternates,
                                                discoverabilityTitle: keyCommand.discoverabilityTitle,
                                                attributes: keyCommand.attributes, state: keyCommand.state)
            builder.replace(command: action, propertyList: keyCommand.propertyList, with: [copyWithoutShortcut])
            copiesWithoutShortcut[ObjectIdentifier(keyCommand)] = copyWithoutShortcut
        }
        for change in refusedChanges {
            change.make(builder, copiesWithoutShortcut)
        }
    }

    /// Swaps each of SwiftUI's key commands in the menu bar that is not one of `recordedKeyCommands` for the recorded
    /// one with its title and shortcut, a top-level menu at a time.
    private static func swapKeyCommandsOfTheFirstBuild(for recordedKeyCommands: [UIKeyCommand], in builder: any UIMenuBuilder) {
        let swiftUIActions = Set(recordedKeyCommands.compactMap(\.action))
        let recordedIdentities = Set(recordedKeyCommands.map(ObjectIdentifier.init))
        var recordedByItem: [MenuBarItem: UIKeyCommand] = [:]
        for keyCommand in recordedKeyCommands {
            guard let item = MenuBarItem(keyCommand: keyCommand) else { continue }
            recordedByItem[item] = recordedByItem[item] ?? keyCommand
        }
        let topLevelMenus = builder.menu(for: .root)?.children.compactMap { element in element as? UIMenu } ?? []
        for topLevelMenu in topLevelMenus {
            var menuSwaps: [ObjectIdentifier: UIMenuElement] = [:]
            for keyCommand in MenuBarKeyboardShortcut.keyCommands(in: topLevelMenu.children) {
                guard let action = keyCommand.action, swiftUIActions.contains(action),
                      !recordedIdentities.contains(ObjectIdentifier(keyCommand)),
                      let item = MenuBarItem(keyCommand: keyCommand), let recorded = recordedByItem[item] else { continue }
                menuSwaps[ObjectIdentifier(keyCommand)] = recorded
            }
            guard !menuSwaps.isEmpty else { continue }
            builder.replaceChildren(ofMenu: topLevelMenu.identifier) { children in
                RecordedMenuChange.elements(children, swapping: menuSwaps)
            }
        }
    }
}

/// A keyboard shortcut as the menu builder compares them: the key and its modifiers.
struct MenuBarKeyboardShortcut: Hashable {
    let input: String
    let modifierFlags: UIKeyModifierFlags

    init(input: String, modifierFlags: UIKeyModifierFlags) {
        self.input = input.lowercased()
        self.modifierFlags = modifierFlags
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(input)
        hasher.combine(modifierFlags.rawValue)
    }

    /// The key commands among `elements` and in their submenus.
    @MainActor static func keyCommands(in elements: [UIMenuElement]) -> [UIKeyCommand] {
        elements.flatMap { element -> [UIKeyCommand] in
            if let keyCommand = element as? UIKeyCommand { return [keyCommand] }
            if let menu = element as? UIMenu { return keyCommands(in: menu.children) }
            return []
        }
    }

    @MainActor init?(keyCommand: UIKeyCommand) {
        guard let input = keyCommand.input, !input.isEmpty else { return nil }
        self.init(input: input, modifierFlags: keyCommand.modifierFlags)
    }
}

/// An item of the menu bar with a shortcut, as two builds of the same menus both make it: its title and its shortcut.
struct MenuBarItem: Hashable {
    let title: String
    let shortcut: MenuBarKeyboardShortcut

    @MainActor init?(keyCommand: UIKeyCommand) {
        guard let shortcut = MenuBarKeyboardShortcut(keyCommand: keyCommand) else { return nil }
        title = keyCommand.title
        self.shortcut = shortcut
    }
}

/// One change a build asked of the menu builder, kept to be made later: the items with a shortcut it puts in, and how
/// to make it, given the copies without a shortcut that stand for UIKit's items (by the item they replace).
struct RecordedMenuChange {
    let addedKeyCommands: [UIKeyCommand]
    let addedItems: [MenuBarItem]
    let make: @MainActor (any UIMenuBuilder, [ObjectIdentifier: UIMenuElement]) -> Void

    @MainActor init(adding elements: [UIMenuElement], make: @escaping @MainActor (any UIMenuBuilder, [ObjectIdentifier: UIMenuElement]) -> Void) {
        addedKeyCommands = MenuBarKeyboardShortcut.keyCommands(in: elements)
        addedItems = addedKeyCommands.compactMap(MenuBarItem.init(keyCommand:))
        self.make = make
    }

    /// `elements` with each element that has a copy in `copies`, or contains one, swapped for it.
    @MainActor static func elements(_ elements: [UIMenuElement], swapping copies: [ObjectIdentifier: UIMenuElement]) -> [UIMenuElement] {
        guard !copies.isEmpty else { return elements }
        return elements.map { element in
            if let copy = copies[ObjectIdentifier(element)] { return copy }
            guard let menu = element as? UIMenu else { return element }
            let children = Self.elements(menu.children, swapping: copies)
            return zip(children, menu.children).allSatisfy { child, original in child === original } ? menu : menu.replacingChildren(children)
        }
    }
}

/// A menu builder that answers questions from UIKit's builder and records each change instead of making it
/// (`RecordedMenuChange`). Removals are left out: UIKit refuses none, so the first build already made them.
final class RecordingMenuBuilder: NSObject, UIMenuBuilder {
    private let builder: any UIMenuBuilder
    private(set) var changes: [RecordedMenuChange] = []

    init(builder: any UIMenuBuilder) {
        self.builder = builder
    }

    private func record(_ elements: [UIMenuElement], _ make: @escaping @MainActor (any UIMenuBuilder, [UIMenuElement]) -> Void) {
        changes.append(RecordedMenuChange(adding: elements) { builder, copies in
            make(builder, RecordedMenuChange.elements(elements, swapping: copies))
        })
    }

    // MARK: Questions, answered by UIKit's builder

    var system: UIMenuSystem { builder.system }

    func menu(for identifier: UIMenu.Identifier) -> UIMenu? { builder.menu(for: identifier) }

    func action(for identifier: UIAction.Identifier) -> UIAction? { builder.action(for: identifier) }

    func __command(forAction action: Selector, propertyList: Any?) -> UICommand? { builder.command(for: action, propertyList: propertyList) }

    // MARK: Changes, recorded

    func replace(menu replacedIdentifier: UIMenu.Identifier, with replacementMenu: UIMenu) {
        record([replacementMenu]) { builder, elements in
            guard let menu = elements.first as? UIMenu else { return }
            builder.replace(menu: replacedIdentifier, with: menu)
        }
    }

    func replace(menu replacedIdentifier: UIMenu.Identifier, with replacementElements: [UIMenuElement]) {
        record(replacementElements) { builder, elements in builder.replace(menu: replacedIdentifier, with: elements) }
    }

    /// The new children are made now, from the menu's children as they are; the children kept from those are not
    /// counted as added.
    func replaceChildren(ofMenu parentIdentifier: UIMenu.Identifier, from childrenBlock: ([UIMenuElement]) -> [UIMenuElement]) {
        let currentChildren = builder.menu(for: parentIdentifier)?.children ?? []
        let replacementChildren = childrenBlock(currentChildren)
        let addedChildren = replacementChildren.filter { child in !currentChildren.contains { current in current === child } }
        changes.append(RecordedMenuChange(adding: addedChildren) { builder, copies in
            let children = RecordedMenuChange.elements(replacementChildren, swapping: copies)
            builder.replaceChildren(ofMenu: parentIdentifier) { _ in children }
        })
    }

    func replace(action replacedIdentifier: UIAction.Identifier, with replacementElements: [UIMenuElement]) {
        record(replacementElements) { builder, elements in builder.replace(action: replacedIdentifier, with: elements) }
    }

    func __replaceCommand(forAction replacedAction: Selector, propertyList replacedPropertyList: Any?, with replacementElements: [UIMenuElement]) {
        record(replacementElements) { builder, elements in
            builder.replace(command: replacedAction, propertyList: replacedPropertyList, with: elements)
        }
    }

    func insertSibling(_ siblingMenu: UIMenu, beforeMenu siblingIdentifier: UIMenu.Identifier) {
        record([siblingMenu]) { builder, elements in
            guard let menu = elements.first as? UIMenu else { return }
            builder.insertSibling(menu, beforeMenu: siblingIdentifier)
        }
    }

    func insertSibling(_ siblingMenu: UIMenu, afterMenu siblingIdentifier: UIMenu.Identifier) {
        record([siblingMenu]) { builder, elements in
            guard let menu = elements.first as? UIMenu else { return }
            builder.insertSibling(menu, afterMenu: siblingIdentifier)
        }
    }

    func insertElements(_ insertedElements: [UIMenuElement], beforeMenu siblingIdentifier: UIMenu.Identifier) {
        record(insertedElements) { builder, elements in builder.insertElements(elements, beforeMenu: siblingIdentifier) }
    }

    func insertElements(_ insertedElements: [UIMenuElement], afterMenu siblingIdentifier: UIMenu.Identifier) {
        record(insertedElements) { builder, elements in builder.insertElements(elements, afterMenu: siblingIdentifier) }
    }

    func insertChild(_ childMenu: UIMenu, atStartOfMenu parentIdentifier: UIMenu.Identifier) {
        record([childMenu]) { builder, elements in
            guard let menu = elements.first as? UIMenu else { return }
            builder.insertChild(menu, atStartOfMenu: parentIdentifier)
        }
    }

    func insertChild(_ childMenu: UIMenu, atEndOfMenu parentIdentifier: UIMenu.Identifier) {
        record([childMenu]) { builder, elements in
            guard let menu = elements.first as? UIMenu else { return }
            builder.insertChild(menu, atEndOfMenu: parentIdentifier)
        }
    }

    func insertElements(_ childElements: [UIMenuElement], atStartOfMenu parentIdentifier: UIMenu.Identifier) {
        record(childElements) { builder, elements in builder.insertElements(elements, atStartOfMenu: parentIdentifier) }
    }

    func insertElements(_ childElements: [UIMenuElement], atEndOfMenu parentIdentifier: UIMenu.Identifier) {
        record(childElements) { builder, elements in builder.insertElements(elements, atEndOfMenu: parentIdentifier) }
    }

    func insertElements(_ insertedElements: [UIMenuElement], beforeAction siblingIdentifier: UIAction.Identifier) {
        record(insertedElements) { builder, elements in builder.insertElements(elements, beforeAction: siblingIdentifier) }
    }

    func insertElements(_ insertedElements: [UIMenuElement], afterAction siblingIdentifier: UIAction.Identifier) {
        record(insertedElements) { builder, elements in builder.insertElements(elements, afterAction: siblingIdentifier) }
    }

    func __insert(_ insertedElements: [UIMenuElement], beforeCommandForAction siblingAction: Selector, propertyList siblingPropertyList: Any?) {
        record(insertedElements) { builder, elements in
            builder.insertElements(elements, beforeCommand: siblingAction, propertyList: siblingPropertyList)
        }
    }

    func __insert(_ insertedElements: [UIMenuElement], afterCommandForAction siblingAction: Selector, propertyList siblingPropertyList: Any?) {
        record(insertedElements) { builder, elements in
            builder.insertElements(elements, afterCommand: siblingAction, propertyList: siblingPropertyList)
        }
    }

    // MARK: Removals, left out

    func remove(menu removedIdentifier: UIMenu.Identifier) {}

    func remove(action removedIdentifier: UIAction.Identifier) {}

    func __removeCommand(forAction removedAction: Selector, propertyList removedPropertyList: Any?) {}
}
#endif
