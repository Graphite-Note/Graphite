/**
 * File: FileListPhoneBookmarks.swift
 * ----------------------------------
 * Layer: UI
 * Description: The bookmarks at the top of a phone's file list: a row that folds like a folder's, and the vault's first
 *              five bookmarks under it, the others one tap away.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// The bookmarks above a phone's files, folded and unfolded by a row drawn as the folders under it are, and left as they were
/// at the next launch. They were a tab beside Files until 2026-12-24, though they lead to the same notes.
struct FileListPhoneBookmarks<Rows: View>: View {
    let bookmarks: [Bookmark]
    /// Whether the bookmarks were just asked for (Show Bookmarks), which unfolds them for now and leaves the choice stored.
    @Binding var areAskedFor: Bool
    /// These bookmarks as rows of the list, given the groups unfolded among them.
    @ViewBuilder let rows: ([Bookmark], Binding<Set<String>>) -> Rows
    @AppStorage(SidebarPanelSettingKey.showsBookmarksAboveFiles) private var staysExpanded = true
    /// Whether every bookmark is listed, until the heading folds them.
    @State private var showsAll = false
    @State private var expandedGroups: Set<String> = []

    private var isExpanded: Bool { staysExpanded || areAskedFor }
    private var list: PhoneBookmarkList { PhoneBookmarkList(bookmarks: bookmarks, showsAll: showsAll) }

    var body: some View {
        FileListFoldingRow(title: SidebarPanel.bookmarks.title, symbol: SidebarPanel.bookmarks.systemImage, depth: 0, isExpanded: isExpanded, toggle: toggle)
            .accessibilityIdentifier("fileListBookmarks")
            .modifier(BookmarkRowPlace())
            .id(SidebarPanel.bookmarksHeadingRowIdentifier)
        if isExpanded {
            if bookmarks.isEmpty {
                BookmarksEmptyText().modifier(BookmarkRowPlace(indent: FileTreeRowLabel<EmptyView, EmptyView>.indentWidth
                                                                   + FileTreeRowLabel<EmptyView, EmptyView>.markerWidth))
            } else {
                rows(list.shown, $expandedGroups).modifier(BookmarkRowPlace())
                if list.offersShowAll { showAllRow }
            }
        }
    }

    private var showAllRow: some View {
        Button { withAnimation(GraphiteMotion.animation(for: .control)) { showsAll = true } } label: {
            BookmarkRowLabel(symbol: "ellipsis", fileListDepth: 1) { Text("Show All").foregroundStyle(GraphiteChrome.explanatoryText) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show All \(bookmarks.count) Bookmarks")
        .modifier(BookmarkRowPlace())
    }

    private func toggle() {
        withAnimation(GraphiteMotion.animation(for: .control)) {
            staysExpanded = !isExpanded
            areAskedFor = false
            showsAll = false
        }
    }
}

/// How many of the bookmarks are listed above a phone's files: the first five, so that a long list of them does not push the
/// files off the screen, until Show All is chosen. A group counts as one, folded or not.
struct PhoneBookmarkList: Equatable {
    static let countBeforeShowAll = 5

    let shown: [Bookmark]
    let offersShowAll: Bool

    init(bookmarks: [Bookmark], showsAll: Bool) {
        offersShowAll = !showsAll && bookmarks.count > Self.countBeforeShowAll
        shown = offersShowAll ? Array(bookmarks.prefix(Self.countBeforeShowAll)) : bookmarks
    }
}

extension SidebarPanel {
    /// The identity of the bookmarks' heading in a phone's file list. No file's row has it: a path in the vault never starts
    /// with "/".
    static let bookmarksHeadingRowIdentifier = "/bookmarks"
}

/// A row above a phone's files that folds what is under it, drawn as a folder's row: the bookmarks' heading, and a group of them.
struct FileListFoldingRow: View {
    let title: String
    let symbol: String
    let depth: Int
    let isExpanded: Bool
    let toggle: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: toggle) {
            FileTreeRowLabel(depth: depth) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(GraphiteChrome.explanatoryText)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            } title: {
                HStack(alignment: FileTreeRowLabel<EmptyView, EmptyView>.rowAlignment(at: dynamicTypeSize), spacing: 8) {
                    FileTreeRowIcon(symbol: symbol, isFolder: true)
                    Text(title).lineLimit(FileTreeRowLabel<EmptyView, EmptyView>.nameLineLimit(at: dynamicTypeSize))
                }
            }
        }
        .buttonStyle(.plain)
        .modifier(FolderRowAccessibility(name: title, isExpanded: isExpanded, toggle: toggle))
    }
}

/// A bookmark's icon and name: in the Bookmarks panel a label as the list draws it, and above a phone's files a file's row, with
/// the icon and the places of the names under it. As a label there, its icon was larger and black, and its name began further in.
struct BookmarkRowLabel<Title: View>: View {
    let symbol: String
    var isFolder = false
    var noteIcon: NoteIcon?
    /// How deep the row is among a phone's files; nil in the Bookmarks panel.
    let fileListDepth: Int?
    @ViewBuilder let title: Title

    var body: some View {
        if let fileListDepth {
            if isFolder {
                FileTreeRowLabel(depth: fileListDepth) {
                    Color.clear.frame(height: 1)
                } title: {
                    HStack(spacing: 8) {
                        FileTreeRowIcon(symbol: symbol, isFolder: true)
                        title
                    }
                }
            } else {
                FileTreeFileRowLabel(depth: fileListDepth, listSymbol: symbol, noteIcon: noteIcon, isCompactList: true) { title } trailing: {}
            }
        } else {
            Label { title } icon: { Image(systemName: symbol) }
        }
    }
}

/// A row above the files, laid out as the file tree's rows are: no separator, and no room of its own above and below.
private struct BookmarkRowPlace: ViewModifier {
    /// The inset of the file tree's rows from the list's edges.
    private static let edgeInset: CGFloat = 10
    /// The room before a row that is no file's, whose own layout has it.
    var indent: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 0, leading: Self.edgeInset + indent, bottom: 0, trailing: Self.edgeInset))
            .listRowSeparator(.hidden)
    }
}
