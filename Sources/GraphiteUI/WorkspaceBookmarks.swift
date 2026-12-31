/**
 * File: WorkspaceBookmarks.swift
 * ------------------------------
 * Layer: UI
 * Description: Bookmarks of the workspace: reading, changing and opening them.
 *
 * Authors: Bahey Shalash
 * Version: 0.12
 * Date: 31/12/2026
 */

import Foundation
import SwiftUI
import GraphiteApple
import GraphiteCore

/// Obsidian's Bookmarks core plugin, kept in the vault's `.obsidian/bookmarks.json` so the
/// same bookmarks show in Obsidian.
extension WorkspaceModel {
    func reloadBookmarks() async {
        guard let store else { bookmarks = BookmarkList(); return }
        do {
            let storedBookmarks = try await store.bookmarks()
            guard store === self.store else { return } // Another vault opened meanwhile.
            bookmarks = storedBookmarks
            reportSettingsProblem(.bookmarks, message: nil)
        } catch {
            var message: String?
            message.report(error)
            if store === self.store, let message { reportSettingsProblem(.bookmarks, message: message) }
        }
    }

    /// Changes the bookmarks as they are in the file now, then shows the result.
    func updateBookmarks(_ change: @escaping @Sendable (inout BookmarkList) -> Void) async {
        guard let store else { return }
        do {
            let changedBookmarks = try await store.updateBookmarks(change)
            // Animated, so a row that goes or comes back closes or opens its gap.
            // Else another vault opened meanwhile.
            if store === self.store { withAnimation(GraphiteMotion.commandAnimation(for: .control)) { bookmarks = changedBookmarks } }
        } catch { errorMessage.report(error) }
    }

    /// Whether a file or folder is bookmarked. Only the bookmarks are asked: a path is a file
    /// or a folder, never both, so the file system need not say which. Every library tile and
    /// file row asks at each drawing; asking whether the path was a folder resolved it on disk
    /// one component at a time, which made switching to the library take up to two seconds.
    func isBookmarked(_ path: VaultPath) -> Bool {
        bookmarks.fileBookmark(for: path) != nil || bookmarks.folderBookmark(for: path) != nil
    }

    /// Bookmarks a file or folder, or removes its bookmark, as Obsidian's "Bookmark" does.
    func toggleBookmark(_ path: VaultPath) async {
        let wasBookmarked = isBookmarked(path)
        defer { if isBookmarked(path) != wasBookmarked { commitFeedback.play() } }
        let isFolder = isDirectory(path)
        if let existing = isFolder ? bookmarks.folderBookmark(for: path) : bookmarks.fileBookmark(for: path) {
            let id = existing.id
            await updateBookmarks { bookmarks in bookmarks.remove(id: id) }
        } else {
            let bookmark = isFolder ? Bookmark.folder(path) : Bookmark.file(path)
            // The file may have it already, when it has not been read yet or changed since.
            await updateBookmarks { bookmarks in
                if (isFolder ? bookmarks.folderBookmark(for: path) : bookmarks.fileBookmark(for: path)) == nil { bookmarks.add(bookmark) }
            }
        }
    }

    /// Obsidian's "Bookmark current search".
    func bookmarkSearch(_ query: String) async {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        guard !trimmedQuery.isEmpty, bookmarks.searchBookmark(for: trimmedQuery) == nil else { return }
        await updateBookmarks { bookmarks in
            if bookmarks.searchBookmark(for: trimmedQuery) == nil { bookmarks.add(.search(trimmedQuery)) }
        }
    }

    /// Bookmark This Search, nil while the Bookmarks core plugin is off or the search is bookmarked already.
    var bookmarkSearchAction: (() -> Void)? {
        let query = sidebarSearch.query
        guard preferences.isEnabled(.bookmarks), bookmarks.searchBookmark(for: query.trimmingCharacters(in: .whitespaces)) == nil else { return nil }
        return { Task { await self.bookmarkSearch(query) } }
    }

    /// Removes a bookmark. A group goes with all the bookmarks in it, so its removal can be taken back, and so can a
    /// bookmark swiped away (`offersUndo`).
    func removeBookmark(_ bookmark: Bookmark, offersUndo: Bool = false) async {
        let id = bookmark.id, place = bookmarks.place(of: id)
        await updateBookmarks { bookmarks in bookmarks.remove(id: id) }
        if let place, offersUndo || !bookmark.children.isEmpty, bookmarks.place(of: id) == nil {
            fileUndo.present(.bookmarkRemoval(bookmark, place: place))
        }
    }

    /// A row swiped away: the Undo bar brings the bookmark back, so the keyboard leaves the note and Command-Z is the bar's.
    func swipeBookmarkAway(_ bookmark: Bookmark) {
        takeKeyboardFromNote(forUndoOf: .delete)
        Task { await removeBookmark(bookmark, offersUndo: true) }
    }

    func renameBookmark(_ bookmark: Bookmark, to title: String) async {
        let id = bookmark.id
        await updateBookmarks { bookmarks in bookmarks.rename(id: id, to: title) }
    }

    func addBookmarkGroup(named title: String) async {
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        guard !trimmedTitle.isEmpty else { errorMessage = "A group needs a name."; return }
        await updateBookmarks { bookmarks in bookmarks.add(.group(trimmedTitle)) }
    }

    /// Opens what a bookmark points to: a note at its heading or block, a folder in the
    /// file list, or a search in the sidebar.
    func open(_ bookmark: Bookmark, placement: TabPlacement = .currentTab) async {
        switch bookmark.type {
        case "file":
            guard let path = bookmark.vaultPath else { return }
            guard isInVault(path) else { errorMessage = "“\(bookmark.displayTitle)” is no longer in this vault."; return }
            // The subpath as Obsidian writes it: `#^block`, `#Section`, `#Chapter#Section` (the section inside that chapter), or for
            // a link dragged into Obsidian's Bookmarks a PDF's `#page=3` or the view of a base.
            let fragment = bookmark.subpath.map { subpath in String(subpath.drop { character in character == "#" }) }
            await open(path, atFragment: fragment, placement: placement)
        case "folder":
            guard let path = bookmark.vaultPath else { return }
            guard isInVault(path) else { errorMessage = "The folder “\(bookmark.displayTitle)” is no longer in this vault."; return }
            reveal(folder: path)
        case "search":
            sidebarSearch.query = bookmark.query ?? ""
        case "graph":
            showGraph()
        default:
            break
        }
    }

    /// Shows a folder, open, in the sidebar's file list.
    func reveal(folder: VaultPath) {
        showFileTree()
        var folderToOpen = folder
        while !folderToOpen.rawValue.isEmpty {
            expandedFolders.insert(folderToOpen)
            folderToOpen = folderToOpen.parent
        }
    }

    /// Bookmarks on renamed or moved files and folders follow them, as in Obsidian.
    func followMoveInBookmarks(from oldPath: VaultPath, to newPath: VaultPath) {
        Task { await updateBookmarksFollowingMove(from: oldPath, to: newPath) }
    }

    /// The file's own bookmarks are changed, not the copy in memory, which is stale until the Bookmarks
    /// panel has been shown: Obsidian may have added a bookmark to the moved file since the vault opened.
    /// A file with nothing to change is left as it is.
    func updateBookmarksFollowingMove(from oldPath: VaultPath, to newPath: VaultPath) async {
        await updateBookmarks { bookmarks in bookmarks.followMove(from: oldPath, to: newPath) }
    }
}
