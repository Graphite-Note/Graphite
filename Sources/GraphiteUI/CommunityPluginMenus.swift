/**
 * File: CommunityPluginMenus.swift
 * --------------------------------
 * Layer: UI
 * Description: Plugins' items in Graphite's file and editor menus, and the menus plugins show.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit

/// Runs a plugin's menu item chosen in an AppKit menu. Its method is not named `perform(_:)`: that is NSObject's
/// `performSelector:`, which takes the menu item for a selector.
@MainActor
final class CommunityPluginMenuItemAction: NSObject, NSMenuItemValidation {
    private let isEnabled: Bool
    private let run: () -> Void

    private init(isEnabled: Bool, run: @escaping () -> Void) {
        self.isEnabled = isEnabled
        self.run = run
    }

    static func menuItem(for item: CommunityPluginMenuRequest.Item, run: @escaping () -> Void) -> NSMenuItem {
        let action = CommunityPluginMenuItemAction(isEnabled: !item.isDisabled, run: run)
        let menuItem = NSMenuItem(title: item.title, action: #selector(runPluginMenuItem(_:)), keyEquivalent: "")
        menuItem.target = action
        // The item keeps its action alive; a menu item holds its target weakly.
        menuItem.representedObject = action
        menuItem.isEnabled = !item.isDisabled
        menuItem.state = item.isChecked ? .on : .off
        return menuItem
    }

    @objc func runPluginMenuItem(_ sender: Any?) { run() }

    /// The text view's menu enables its items itself, by asking their targets.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { isEnabled }
}
#endif

/// A plugin's `Menu`, waiting for the person to choose an item.
@MainActor
final class CommunityPluginMenuRequest: Identifiable {
    struct Item: Identifiable, Equatable {
        let id: Int
        let title: String
        let isDisabled: Bool
        let isWarning: Bool
        let isChecked: Bool
    }

    let id = UUID()
    /// What the menu is for, such as a file's name; empty for a plugin's own menus.
    let title: String
    let items: [Item]
    private var continuation: CheckedContinuation<Int?, Never>?

    init(title: String = "", items: [Item], continuation: CheckedContinuation<Int?, Never>) {
        self.title = title
        self.items = items
        self.continuation = continuation
    }

    /// Answers the plugin once; later answers (a dismissal after a choice) are ignored.
    func finish(choosing position: Int?) {
        continuation?.resume(returning: position)
        continuation = nil
    }
}

/// Plugins' items in Graphite's own menus, as Obsidian gives plugins its file and editor
/// menus (`file-menu`, `files-menu`, `editor-menu`). Graphite asks the plugins for the items
/// of one menu at a time, shows them, and has the chosen one run; a menu is closed in the
/// runtime when it goes away without a choice.
extension CommunityPluginHost {
    /// How long Graphite waits for plugins to fill a menu before showing it without them.
    static let menuTimeout: Duration = .seconds(2)

    /// Shows a menu's items as a native dialog and returns the position of the one chosen.
    func showMenu(_ items: [[String: Any]], title: String = "") async -> Int? {
        pendingMenu?.finish(choosing: nil)
        let menuItems = Self.menuItems(items)
        guard !menuItems.isEmpty else { return nil }
        showInterfaceInFrontWindow()
        return await withCheckedContinuation { continuation in
            pendingMenu = CommunityPluginMenuRequest(title: title, items: menuItems, continuation: continuation)
        }
    }

    /// A menu's items as the runtime sends them; an item without a position is left out.
    static func menuItems(_ items: [[String: Any]]) -> [CommunityPluginMenuRequest.Item] {
        items.compactMap { item -> CommunityPluginMenuRequest.Item? in
            guard let position = item["position"] as? Int else { return nil }
            return CommunityPluginMenuRequest.Item(id: position, title: item["title"] as? String ?? "", isDisabled: item["isDisabled"] as? Bool == true,
                                                   isWarning: item["isWarning"] as? Bool == true, isChecked: item["isChecked"] as? Bool == true)
        }
    }

    /// A menu's items, kept in the runtime until one is chosen or the menu is dismissed.
    struct PluginMenu {
        let identifier: String
        let items: [CommunityPluginMenuRequest.Item]
    }

    /// The items plugins add to the menu of files or folders.
    func fileMenu(for paths: [VaultPath], source: String = "file-explorer-context-menu") async -> PluginMenu? {
        guard isRuntimeRunning, hasFileMenuItems, !paths.isEmpty else { return nil }
        let identifier = UUID().uuidString
        let message: [String: Any] = ["operation": "menu.file", "menuIdentifier": identifier, "paths": paths.map(\.rawValue), "source": source]
        return await pluginMenu(identifier, message)
    }

    /// The items plugins add to the note editor's menu at the cursor.
    func editorMenu() async -> PluginMenu? {
        guard isRuntimeRunning, hasEditorMenuItems else { return nil }
        let identifier = UUID().uuidString
        let message: [String: Any] = ["operation": "menu.editor", "menuIdentifier": identifier, "activeDocument": activeDocumentDescription(includingEditor: true)]
        return await pluginMenu(identifier, message)
    }

    private func pluginMenu(_ identifier: String, _ message: [String: Any]) async -> PluginMenu? {
        guard let answer = try? await send(message, timeout: Self.menuTimeout) else {
            dismiss(identifier)
            return nil
        }
        let items = Self.menuItems(answer["items"] as? [[String: Any]] ?? [])
        return items.isEmpty ? nil : PluginMenu(identifier: identifier, items: items)
    }

    /// Runs the chosen item of a menu the runtime is keeping.
    func choose(_ item: CommunityPluginMenuRequest.Item, in menu: PluginMenu) {
        Task {
            await saveFocusedNote()
            guard let answer = try? await send(["operation": "menu.choose", "menuIdentifier": menu.identifier, "position": item.id], timeout: .seconds(5)) else { return }
            if answer["outcome"] as? String == "failed" { showNotice("“\(item.title)” failed: \(answer["message"] as? String ?? "")", pluginIdentifier: nil) }
        }
    }

    func dismiss(_ menu: PluginMenu) { dismiss(menu.identifier) }

    private func dismiss(_ identifier: String) {
        Task { _ = try? await send(["operation": "menu.dismiss", "menuIdentifier": identifier], timeout: .seconds(5)) }
    }

    /// The plugins' actions for a file or folder, from its menu in the file list: Graphite's
    /// list menus cannot wait for plugins, so their items open in a dialog of their own.
    func showFileActions(for path: VaultPath, source: String = "file-explorer-context-menu") async {
        await showFileActions(for: [path], source: source)
    }

    /// The plugins' actions for several files picked together in the file list (`files-menu`),
    /// or for one (`file-menu`).
    func showFileActions(for paths: [VaultPath], source: String = "file-explorer-context-menu") async {
        let title = paths.count == 1 ? paths[0].name : "\(paths.count) Files"
        guard let menu = await fileMenu(for: paths, source: source) else {
            showNotice(paths.count == 1 ? "No plugin has an action for “\(title)”." : "No plugin has an action for these \(paths.count) files.", pluginIdentifier: nil)
            return
        }
        let itemDescriptions: [[String: Any]] = menu.items.map { item in
            ["position": item.id, "title": item.title, "isDisabled": item.isDisabled, "isWarning": item.isWarning, "isChecked": item.isChecked]
        }
        guard let position = await showMenu(itemDescriptions, title: title), let item = menu.items.first(where: { candidate in candidate.id == position }) else {
            dismiss(menu)
            return
        }
        choose(item, in: menu)
    }

    #if canImport(UIKit)
    /// The plugins' items for the note editor's menu, filled in when the menu opens; UIKit
    /// shows the menu at once and adds them when the plugins answer.
    func editorMenuElement() -> UIMenuElement {
        UIDeferredMenuElement.uncached { [weak self] completion in
            guard let self else { return completion([]) }
            Task { @MainActor [weak self] in
                guard let self, let menu = await self.editorMenu() else { return completion([]) }
                let actions: [UIMenuElement] = menu.items.map { item in
                    var attributes: UIMenuElement.Attributes = []
                    if item.isDisabled { attributes.insert(.disabled) }
                    if item.isWarning { attributes.insert(.destructive) }
                    return UIAction(title: item.title, attributes: attributes, state: item.isChecked ? .on : .off) { [weak self] _ in
                        self?.choose(item, in: menu)
                    }
                }
                completion([UIMenu(title: "", options: .displayInline, children: actions)])
            }
        }
    }
    #elseif canImport(AppKit)
    /// The plugins' items for the note editor's context menu, asked for as the menu opens.
    func editorMenuItems() async -> [NSMenuItem] {
        guard let menu = await editorMenu() else { return [] }
        return menu.items.map { item in
            CommunityPluginMenuItemAction.menuItem(for: item) { [weak self] in self?.choose(item, in: menu) }
        }
    }
    #endif
}

/// "Plugin Actions…" in a file's or folder's menu, while plugins offer some.
struct CommunityPluginFileActionsButton: View {
    let host: CommunityPluginHost
    let path: VaultPath
    /// Where the menu is, in Obsidian's words: the file list's menu, a note's More menu
    /// (`more-options`) or a tab's (`tab-header`). Plugins may offer different items.
    var source = "file-explorer-context-menu"
    /// Makes the plugins act on the window the menu is in, where the actions show; the phone has one alone.
    var actInWindow: (() -> Void)?

    var body: some View {
        if Self.offersActions(of: host) {
            Button(Self.title, systemImage: Self.symbol) {
                actInWindow?()
                Task { await host.showFileActions(for: path, source: source) }
            }
        }
    }

    static func offersActions(of host: CommunityPluginHost) -> Bool { host.isRuntimeRunning && host.hasFileMenuItems }

    static let title = "Plugin Actions…"
    static let symbol = "puzzlepiece.extension"
}
