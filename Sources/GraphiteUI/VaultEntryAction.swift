/**
 * File: VaultEntryAction.swift
 * ----------------------------
 * Layer: UI
 * Description: The commands a file or folder offers in its menus, and their wording.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 07/12/2026
 */

import Foundation
import GraphiteCore

/// One action on a file or folder that the tree's menu, the library's menu and VoiceOver's
/// custom actions all offer, declared once here (`FR-23`).
enum VaultEntryAction: Hashable, Identifiable, CaseIterable {
    case openInNewTab
    case openOnOtherSide
    case rename
    case moveTo
    case makeCopy
    case bookmark
    case removeBookmark
    case delete

    var id: Self { self }

    /// `otherSideTitle` is the workspace's own wording for the other side of a split window.
    func title(otherSideTitle: String) -> String {
        switch self {
        case .openInNewTab: "Open in New Tab"
        case .openOnOtherSide: otherSideTitle
        case .rename: "Rename…"
        case .moveTo: "Move to…"
        case .makeCopy: Self.copyTitle
        case .bookmark: Self.bookmarkTitle(isBookmarked: false)
        case .removeBookmark: Self.bookmarkTitle(isBookmarked: true)
        case .delete: "Delete"
        }
    }

    /// Make a Copy's wording: the Mac's menus say Duplicate, as its File menu does (and Finder), the touch devices Make a Copy.
    static var copyTitle: String {
        #if os(macOS)
        "Duplicate"
        #else
        "Make a Copy"
        #endif
    }

    /// Delete's wording in the menus of a device: the Mac's File menu and tree menu say Move to Trash (or Delete
    /// Immediately…), as Finder does; the touch devices say Delete.
    static func deletionTitle(method: DeletionMethod) -> String {
        #if os(macOS)
        macDeletionTitle(method: method)
        #else
        VaultEntryAction.delete.title(otherSideTitle: "")
        #endif
    }

    /// The one wording of the command in every menu: the file menu, a note's, canvas's and PDF's More menu,
    /// and a PDF page's menu.
    static func bookmarkTitle(isBookmarked: Bool) -> String { isBookmarked ? "Remove Bookmark" : "Bookmark" }

    /// Delete's wording in the Mac's menus, after Finder's: Move to Trash where the vault deletes into a trash, Delete
    /// Immediately… where it deletes for good and asks first.
    static func macDeletionTitle(method: DeletionMethod) -> String {
        method == .permanent ? "Delete Immediately…" : "Move to Trash"
    }

    var systemImage: String {
        switch self {
        case .openInNewTab: "plus.rectangle.on.rectangle"
        case .openOnOtherSide: "rectangle.split.2x1"
        case .rename: "pencil"
        case .moveTo: "folder"
        case .makeCopy: "plus.square.on.square"
        case .bookmark: "bookmark"
        case .removeBookmark: "bookmark.slash"
        case .delete: "trash"
        }
    }

    var isDestructive: Bool { self == .delete }

    /// The actions an item offers, in menu order: files open in tabs, folders do not; bookmarks only while that core plugin is on;
    /// the other side of a split only where there is one (`offersOtherSide`, false on a phone).
    static func offered(isDirectory: Bool, bookmarksAreEnabled: Bool, isBookmarked: Bool, offersOtherSide: Bool = true) -> [VaultEntryAction] {
        var actions: [VaultEntryAction] = isDirectory ? [] : (offersOtherSide ? [.openInNewTab, .openOnOtherSide] : [.openInNewTab])
        actions += [.rename, .moveTo, .makeCopy]
        if bookmarksAreEnabled { actions.append(isBookmarked ? .removeBookmark : .bookmark) }
        actions.append(.delete)
        return actions
    }
}

extension WorkspaceModel {
    func entryActions(for entry: VaultEntry) -> [VaultEntryAction] {
        VaultEntryAction.offered(isDirectory: entry.isDirectory, bookmarksAreEnabled: preferences.isEnabled(.bookmarks), isBookmarked: isBookmarked(entry.path),
                                 offersOtherSide: offersOtherSide)
    }

    /// - Parameter fromFileList: True when the file list's own controls ask (its menu, a swipe, VoiceOver's actions on a
    ///   row), where the Undo bar of a deletion is on screen.
    func perform(_ action: VaultEntryAction, on path: VaultPath, fromFileList: Bool = false) {
        switch action {
        case .openInNewTab: Task { await open(path, placement: .newTab) }
        case .openOnOtherSide: Task { await open(path, placement: .otherGroup) }
        case .rename: requestRename(path)
        case .moveTo: fileSheet = .move(path)
        case .makeCopy: Task { await duplicate(path) }
        case .bookmark, .removeBookmark: Task { await toggleBookmark(path) }
        case .delete: Task { await requestDeletion(of: path, undoIsVisible: fromFileList) }
        }
    }
}
