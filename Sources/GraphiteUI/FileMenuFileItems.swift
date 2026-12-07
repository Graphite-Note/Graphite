/**
 * File: FileMenuFileItems.swift
 * -----------------------------
 * Layer: UI
 * Description: The File menu's commands on one file or folder (New Folder, Rename, Move to, Duplicate, Move to Trash,
 *              Reveal in Finder, Copy Graphite URL, Bookmark), on the Mac file tree's selected row while the tree has the
 *              keyboard, as in Finder, or else on the file in front.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the File menu's file commands act on.
struct FileMenuTarget: Equatable {
    let path: VaultPath
    let isDirectory: Bool
    /// True while the Mac's file tree has the keyboard: the menu then answers the tree's own keys, ⌘D and ⌘⌫.
    let isTreeRow: Bool

    /// The shortcut a command shows: the tree's own key while the tree has the keyboard, or else the vault's shortcut.
    /// Finder's ⌘D and ⌘⌫ are kept to the tree, since a canvas duplicates its selection with ⌘D and text deletes to the
    /// start of its line with ⌘⌫.
    static func shortcut(_ treeKey: KeyboardShortcut, while target: FileMenuTarget?, orElse vaultShortcut: KeyboardShortcut?) -> KeyboardShortcut? {
        target?.isTreeRow == true ? treeKey : vaultShortcut
    }
}

/// What the File menu's file commands show, and what they do, read from the window's workspace as the menu is drawn.
struct FileMenuFileActions {
    let target: FileMenuTarget?
    let deletionMethod: DeletionMethod
    /// Whether the target is bookmarked; nil while the Bookmarks core plugin is off, which leaves Bookmark out.
    let isBookmarked: Bool?
    let newFolder: () -> Void
    let perform: (VaultEntryAction) -> Void
    let revealInFinder: () -> Void
    let copyURL: () -> Void
    let toggleBookmark: () -> Void
}

extension WorkspaceModel {
    /// The tree's selected row while it has the keyboard, or else the file in front; nil when there is neither.
    var fileMenuTarget: FileMenuTarget? {
        if let row = fileTreeKeyboardSelection { return FileMenuTarget(path: row.path, isDirectory: row.isDirectory, isTreeRow: true) }
        return selection.map { path in FileMenuTarget(path: path, isDirectory: false, isTreeRow: false) }
    }

    /// Each command reads the target again when chosen. On the Mac, Edit › Undo takes a file action back wherever it was
    /// asked for, so the menu deletes into a trash at once, as Finder's does; the iPad's menu asks first, as its command
    /// palette does (`FileDeletionPolicy`).
    var fileMenuActions: FileMenuFileActions {
        let target = fileMenuTarget
        return FileMenuFileActions(
            target: target, deletionMethod: vaultSettings.deletionMethod,
            isBookmarked: preferences.isEnabled(.bookmarks) ? target.map { target in isBookmarked(target.path) } ?? false : nil,
            newFolder: { [weak self] in
                // In the tree's selected folder, or the folder of its selected file, or else where new files go.
                guard let self else { return }
                let row = fileTreeKeyboardSelection
                requestNewFolder(in: newFileDirectory(row.map { row in row.isDirectory ? row.path : row.path.parent }))
            },
            perform: { [weak self] action in
                guard let self, let target = fileMenuTarget else { return }
                perform(action, on: target.path, fromFileList: target.isTreeRow || SettingsDevice.current == .mac)
            },
            revealInFinder: { [weak self] in
                #if os(macOS)
                guard let self, let target = fileMenuTarget else { return }
                RevealInFinderButton.reveal(target.path, in: folderAccess?.root)
                #endif
            },
            copyURL: { [weak self] in
                guard let self, let target = fileMenuTarget else { return }
                Pasteboard.copy(openingLink(to: target.path))
            },
            toggleBookmark: { [weak self] in
                guard let self, let target = fileMenuTarget else { return }
                Task { await self.toggleBookmark(target.path) }
            })
    }
}

/// New Folder, beside New Note (`WorkspaceModel.fileMenuActions`).
struct FileMenuNewFolderButton: View {
    let actions: FileMenuFileActions?
    let shortcut: KeyboardShortcut?

    var body: some View {
        Button("New Folder") { actions?.newFolder() }
            .keyboardShortcut(shortcut)
    }
}

/// The File menu's commands on the target (`FileMenuTarget`), as the tree's right-click menu words them on the Mac.
struct FileMenuFileItems: View {
    let actions: FileMenuFileActions?
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        let target = actions?.target
        Group {
            Button("Rename…") { actions?.perform(.rename) }
                .keyboardShortcut(shortcut(.renameFile))
            Button("Move to…") { actions?.perform(.moveTo) }
                .keyboardShortcut(shortcut(.moveFile))
            Button("Duplicate") { actions?.perform(.makeCopy) }
                .keyboardShortcut(FileMenuTarget.shortcut(KeyboardShortcut("d", modifiers: .command), while: target, orElse: shortcut(.duplicateFile)))
            Button(deletionTitle) { actions?.perform(.delete) }
                .keyboardShortcut(FileMenuTarget.shortcut(KeyboardShortcut(.delete, modifiers: .command), while: target, orElse: shortcut(.deleteFile)))
        }
        .disabled(target == nil)
        Divider()
        #if os(macOS)
        Button("Reveal in Finder") { actions?.revealInFinder() }
            .keyboardShortcut(shortcut(.revealInFinder))
            .disabled(target == nil)
        #endif
        Button("Copy Graphite URL") { actions?.copyURL() }
            .keyboardShortcut(shortcut(.copyURL))
            .disabled(target == nil || target?.isDirectory == true)
        if let isBookmarked = actions?.isBookmarked {
            Button(VaultEntryAction.bookmarkTitle(isBookmarked: isBookmarked)) { actions?.toggleBookmark() }
                .keyboardShortcut(shortcut(.bookmarkCurrentFile))
                .disabled(target == nil)
        }
    }

    private var deletionTitle: String {
        #if os(macOS)
        VaultEntryAction.macDeletionTitle(method: actions?.deletionMethod ?? .systemTrash)
        #else
        VaultEntryAction.delete.title(otherSideTitle: "")
        #endif
    }
}
