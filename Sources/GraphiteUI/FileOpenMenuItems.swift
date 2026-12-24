/**
 * File: FileOpenMenuItems.swift
 * -----------------------------
 * Layer: UI
 * Description: The context menu of a file listed outside the file tree (a search result, a note that links here, a
 *              canvas's file card): where to open it, Reveal in Sidebar, Copy Graphite URL and Bookmark; and of a note's
 *              link listed in the links panel: where to open it and Copy Link.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a listed file's menu does, made by the workspace (`WorkspaceModel.listedFileMenuActions(for:)`).
struct ListedFileMenuActions {
    let open: (TabPlacement) -> Void
    /// The wording of the other side of the split; nil where there is none to open on (a phone).
    let otherSideTitle: String?
    let revealInSidebar: () -> Void
    let copyURL: () -> Void
    /// Nil while bookmarks are off.
    let bookmark: (isBookmarked: Bool, toggle: () -> Void)?
}

/// A listed file's menu, in the file tree's order: the Open items first, then where the file is, then its bookmark.
struct FileOpenMenuItems: View {
    let actions: ListedFileMenuActions

    var body: some View {
        Button("Open in New Tab", systemImage: VaultEntryAction.openInNewTab.systemImage) { actions.open(.newTab) }
        if let otherSideTitle = actions.otherSideTitle {
            Button(otherSideTitle, systemImage: VaultEntryAction.openOnOtherSide.systemImage) { actions.open(.otherGroup) }
        }
        OpenInNewWindowButton { actions.open(.newWindow) }
        Divider()
        Button("Reveal in Sidebar", systemImage: "scope", action: actions.revealInSidebar)
        Button("Copy Graphite URL", systemImage: "link", action: actions.copyURL)
        if let bookmark = actions.bookmark {
            Button(VaultEntryAction.bookmarkTitle(isBookmarked: bookmark.isBookmarked),
                   systemImage: bookmark.isBookmarked ? VaultEntryAction.removeBookmark.systemImage : VaultEntryAction.bookmark.systemImage,
                   action: bookmark.toggle)
        }
    }
}

/// A note's link listed in the links panel: where else it opens, as in the note's own link menu
/// (`EditorContextMenuContent.linkEntries`), and Copy Link, which copies the link as written.
struct NoteLinkMenuItems: View {
    let follow: (TabPlacement) -> Void
    let otherSideTitle: String?
    let writtenLink: String

    var body: some View {
        Button("Open in New Tab", systemImage: VaultEntryAction.openInNewTab.systemImage) { follow(.newTab) }
        if let otherSideTitle { Button(otherSideTitle, systemImage: VaultEntryAction.openOnOtherSide.systemImage) { follow(.otherGroup) } }
        OpenInNewWindowButton { follow(.newWindow) }
        Button("Copy Link", systemImage: "doc.on.doc") { Pasteboard.copy(writtenLink) }
    }
}

extension WorkspaceModel {
    /// - Parameter tabID: The tab the file is listed in, as on a canvas, which its other side is of; nil for a list beside the tabs.
    func listedFileMenuActions(for path: VaultPath, fromTab tabID: UUID? = nil) -> ListedFileMenuActions {
        let isBookmarked = isBookmarked(path)
        return ListedFileMenuActions(
            open: { [weak self] placement in
                if let tabID { self?.activateTab(tabID) }
                Task { await self?.open(path, placement: placement) }
            },
            otherSideTitle: offersOtherSide ? tabID.map(otherSideTitle(fromTab:)) ?? openOnOtherSideTitle : nil,
            revealInSidebar: { [weak self] in self?.revealInSidebar(path) },
            copyURL: { [weak self] in if let self { Pasteboard.copy(openingLink(to: path)) } },
            bookmark: preferences.isEnabled(.bookmarks) ? (isBookmarked, { [weak self] in Task { await self?.toggleBookmark(path) } }) : nil)
    }

    /// A link to `target` written in the note at `source`.
    func noteLinkMenuItems(target: String, isWiki: Bool, source: VaultPath) -> NoteLinkMenuItems {
        NoteLinkMenuItems(follow: { [weak self] placement in Task { await self?.follow(target, from: source, isWiki: isWiki, placement: placement) } },
                          otherSideTitle: otherSideTitleIfOffered, writtenLink: isWiki ? "[[\(target)]]" : target)
    }
}
