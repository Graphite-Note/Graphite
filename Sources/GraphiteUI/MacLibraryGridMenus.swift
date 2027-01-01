/**
 * File: MacLibraryGridMenus.swift
 * -------------------------------
 * Layer: UI
 * Description: The menus of the library's grid on the Mac: a tile's own, the one of several chosen tiles, and the one beside
 *              the tiles.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

extension MacLibraryGridView {
    /// A right-click beside the tiles makes something new in the folder shown, as in the Finder.
    override func menu(for event: NSEvent) -> NSMenu? {
        inputs.map { inputs in Self.menu(of: [inputs.actions.creationMenu()]) }
    }

    /// The menu of a tile: the file tree's own, with Customize Folder… for a folder; for one of several chosen tiles, what can
    /// be done with all of them.
    func menu(of entry: VaultEntry) -> NSMenu? {
        guard let inputs else { return nil }
        if let chosenItems = inputs.actions.chosenItemsMenu(entry) { return Self.menu(of: [chosenItems]) }
        var sections = inputs.entries.menu(entry).sections(in: inputs.menuSurroundings).map(\.items)
        if entry.isDirectory {
            let customizing = VaultEntryMenuItem(.customizeFolder, "Customize Folder…", systemImage: "paintpalette") { [weak self] in
                self?.customizeFolder(entry)
            }
            sections.insert([customizing], at: 0)
        }
        return Self.menu(of: sections)
    }

    private static func menu(of sections: [[VaultEntryMenuItem]]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for section in sections {
            if menu.numberOfItems > 0 { menu.addItem(.separator()) }
            for item in section { menu.addItem(MacLibraryMenuItem(item)) }
        }
        return menu
    }
}

/// An entry of a file's or folder's menu, which runs its own action.
private final class MacLibraryMenuItem: NSMenuItem {
    private let perform: @MainActor () -> Void

    init(_ item: VaultEntryMenuItem) {
        perform = item.perform
        super.init(title: item.title, action: #selector(runAction), keyEquivalent: "")
        target = self
        isEnabled = item.isEnabled
        toolTip = item.unavailableReason
        image = NSImage(systemSymbolName: item.systemImage, accessibilityDescription: nil)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Made in code only.") }

    @MainActor @objc private func runAction() { perform() }
}
#endif
