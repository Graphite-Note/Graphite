/**
 * File: FileMenuFileItems.swift
 * -----------------------------
 * Layer: UI
 * Description: The File menu's commands on one file or folder (New Folder, Rename, Move to, Duplicate, Move to Trash,
 *              Reveal in Finder, Copy Graphite URL, Bookmark), on the Mac file tree's selected row while the tree has the
 *              keyboard, as in Finder, or else on the file in front.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the File menu's file commands act on: one item, or the rows chosen together in the Mac's file tree.
struct FileMenuTarget: Equatable {
    /// Never empty. A folder chosen with items inside it is listed alone (`WorkspaceModel.outermost(_:)`).
    let paths: [VaultPath]
    /// Whether the one item is a folder; false for several.
    let isDirectory: Bool
    /// True while the Mac's file tree has the keyboard: the menu then answers the tree's own keys, ⌘D and ⌘⌫.
    let isTreeRow: Bool

    /// The one item, nil for several: Rename, Copy Graphite URL and Bookmark act on one item only.
    var path: VaultPath? { paths.count == 1 ? paths[0] : nil }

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
    /// Whether the library covers the focused side, whose document stays open under it. The window's title does not name
    /// that document, and no command acts on it or on its tab, which the row of tabs does not mark.
    var isFocusedSideUnderLibrary: Bool { isLibraryOverFirstSide && layout.focusedGroup.id == layout.groups.first?.id }

    /// The focused tab's file while it is on screen, which commands may rename, move or delete.
    var fileInFront: VaultPath? { isFocusedSideUnderLibrary ? nil : selection }

    /// The focused tab's note while it is on screen, which commands may write in.
    var noteInFront: MarkdownSession? { isFocusedSideUnderLibrary ? nil : markdownSession }

    /// The tree's or the library's selected rows while it has the keyboard, or else the file in front; nil when there is
    /// neither.
    var fileMenuTarget: FileMenuTarget? {
        if !fileTreeKeyboardSelection.isEmpty {
            let paths = Self.outermost(fileTreeKeyboardSelection.map(\.path))
            let isDirectory = paths.count == 1 && fileTreeKeyboardSelection.contains { row in row.path == paths[0] && row.isDirectory }
            return FileMenuTarget(paths: paths, isDirectory: isDirectory, isTreeRow: true)
        }
        return fileInFront.map { path in FileMenuTarget(paths: [path], isDirectory: false, isTreeRow: false) }
    }

    /// Each command reads the target again when chosen. On the Mac, Edit › Undo takes a file action back wherever it was
    /// asked for, so the menu deletes into a trash at once, as Finder's does; the iPad's menu asks first, as its command
    /// palette does (`FileDeletionPolicy`).
    var fileMenuActions: FileMenuFileActions {
        let target = fileMenuTarget
        return FileMenuFileActions(
            target: target, deletionMethod: vaultSettings.deletionMethod,
            isBookmarked: preferences.isEnabled(.bookmarks) ? target?.path.map { path in isBookmarked(path) } ?? false : nil,
            newFolder: { [weak self] in
                // In the tree's selected folder, or the folder of its selected file, or else where new files go.
                guard let self else { return }
                let row = fileTreeKeyboardSelection.count == 1 ? fileTreeKeyboardSelection.first : nil
                requestNewFolder(in: newFileDirectory(row.map { row in row.isDirectory ? row.path : row.path.parent }))
            },
            perform: { [weak self] action in
                guard let self, let targetNow = fileMenuTarget else { return }
                #if os(macOS)
                if action == .delete, FileTreeKey.isRepeat(NSApp.currentEvent) { return }
                #endif
                // A second ⌘⌫ can come before the menu is drawn again without the row the first one deleted: it was meant
                // for the list, not for the file in front.
                if action == .delete, target?.isTreeRow == true, !targetNow.isTreeRow { return }
                if action == .makeCopy, !targetNow.isTreeRow, let path = targetNow.path {
                    Task { await self.duplicateFileInFront(path) }
                    return
                }
                performOnChosenItems(action, paths: targetNow.paths, undoIsVisible: targetNow.isTreeRow || SettingsDevice.current == .mac)
            },
            revealInFinder: { [weak self] in
                #if os(macOS)
                guard let self, let target = fileMenuTarget else { return }
                RevealInFinderButton.reveal(target.paths, in: folderAccess?.root)
                #endif
            },
            copyURL: { [weak self] in
                guard let self, let path = fileMenuTarget?.path else { return }
                Pasteboard.copy(openingLink(to: path))
            },
            toggleBookmark: { [weak self] in
                guard let self, let path = fileMenuTarget?.path else { return }
                Task { await self.toggleBookmark(path) }
            })
    }

    /// An action on one item, as its menu does, or on several chosen together: Move to, Duplicate and Delete act on all of
    /// them with one Undo, the others on one item only.
    func performOnChosenItems(_ action: VaultEntryAction, paths: [VaultPath], undoIsVisible: Bool) {
        if paths.count == 1 { return perform(action, on: paths[0], fromFileList: undoIsVisible) }
        switch action {
        case .moveTo: fileSheet = .moveItems(paths)
        case .makeCopy: Task { await duplicate(paths) }
        case .delete: Task { await requestDeletion(of: paths, undoIsVisible: undoIsVisible) }
        case .openInNewTab, .openOnOtherSide, .rename, .bookmark, .removeBookmark: break
        }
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
    /// False while the Bookmarks core plugin is off, which leaves Bookmark out.
    let offersBookmarks: Bool
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        let target = actions?.target
        Group {
            Button("Rename…") { actions?.perform(.rename) }
                .keyboardShortcut(shortcut(.renameFile))
                .disabled(target?.path == nil)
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
            .disabled(target?.path == nil || target?.isDirectory == true)
        if offersBookmarks {
            Button(VaultEntryAction.bookmarkTitle(isBookmarked: actions?.isBookmarked == true)) { actions?.toggleBookmark() }
                .keyboardShortcut(shortcut(.bookmarkCurrentFile))
                .disabled(target?.path == nil)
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
