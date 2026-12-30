/**
 * File: VaultBookmarksList.swift
 * ------------------------------
 * Layer: UI
 * Description: The vault's bookmarks as rows: the sidebar's Bookmarks panel, and the bookmarks above a phone's files, with
 *              their groups, their menus and the field that renames one in its row.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore

extension View {
    /// New Group, shared with Obsidian's Bookmarks; a bookmark is renamed in its row (`BookmarkNameField`).
    func bookmarkAlerts(_ overview: VaultOverviewModel, workspace: WorkspaceModel) -> some View {
        let title = Binding(get: { overview.newBookmarkTitle }, set: { title in overview.newBookmarkTitle = title })
        return alert("New Bookmark Group", isPresented: Binding(get: { overview.isCreatingBookmarkGroup }, set: { isPresented in overview.isCreatingBookmarkGroup = isPresented })) {
            TextField("Name", text: title)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let newTitle = overview.newBookmarkTitle
                Task { await workspace.addBookmarkGroup(named: newTitle) }
            }
        }
    }
}

/// Obsidian's Bookmarks view: notes (or a heading or block in one), folders, searches and
/// groups of them, from the vault's `.obsidian/bookmarks.json`.
struct VaultBookmarksList: View {
    @Bindable var workspace: WorkspaceModel
    let overview: VaultOverviewModel
    @State private var expandedGroups: Set<String> = []

    var body: some View {
        Section {
            BookmarkRows(bookmarks: workspace.bookmarks.items, workspace: workspace, overview: overview, expandedGroups: $expandedGroups)
            if workspace.bookmarks.items.isEmpty {
                BookmarksEmptyText()
            }
        }
    }
}

/// How to bookmark something, where there are no bookmarks to list.
struct BookmarksEmptyText: View {
    var body: some View {
        Text("No bookmarks yet. Bookmark a note from its More menu, or a file or folder from its menu in Files. Bookmarks are shared with Obsidian.")
            .foregroundStyle(GraphiteChrome.explanatoryText).wrappingInList()
    }
}

/// The vault's bookmarks as rows of a list: under the Bookmarks panel, and above a phone's files (`FileListPhoneBookmarks`).
struct BookmarkRows: View {
    let bookmarks: [Bookmark]
    /// How deep the rows are among a phone's files, which they are then drawn as; nil in the Bookmarks panel.
    var fileListDepth: Int?
    @Bindable var workspace: WorkspaceModel
    let overview: VaultOverviewModel
    @Binding var expandedGroups: Set<String>

    var body: some View {
        ForEach(IdentifiedBookmark.rows(of: bookmarks)) { identified in
            let bookmark = identified.bookmark
            if bookmark.type == "group", let fileListDepth {
                fileListGroup(bookmark, depth: fileListDepth)
            } else if bookmark.type == "group" {
                DisclosureGroup(isExpanded: Binding(get: { expandedGroups.contains(bookmark.id) }, set: { expands in
                    if expands { expandedGroups.insert(bookmark.id) } else { expandedGroups.remove(bookmark.id) }
                })) {
                    BookmarkRows(bookmarks: bookmark.children, workspace: workspace, overview: overview, expandedGroups: $expandedGroups)
                } label: {
                    if overview.renamedBookmark == bookmark {
                        Label { nameField(for: bookmark) } icon: { Image(systemName: "rectangle.stack") }
                    } else {
                        Label(bookmark.displayTitle, systemImage: "rectangle.stack").lineLimit(1)
                            .contextMenu { menu(for: bookmark) }
                            .rowHoverHighlight()
                    }
                }
            } else if overview.renamedBookmark == bookmark {
                BookmarkRowLabel(symbol: bookmark.sidebarSystemImage, fileListDepth: fileListDepth) { nameField(for: bookmark) }
            } else {
                BookmarkRow(bookmark: bookmark, fileListDepth: fileListDepth, workspace: workspace)
                    .contextMenu { menu(for: bookmark) }
                    .rowHoverHighlight()
                    .modifier(BookmarkRowSwipe { workspace.swipeBookmarkAway(bookmark) })
            }
        }
    }

    /// A group above a phone's files: a folder's row, and its bookmarks as the folder's contents.
    @ViewBuilder private func fileListGroup(_ group: Bookmark, depth: Int) -> some View {
        let isExpanded = expandedGroups.contains(group.id)
        if overview.renamedBookmark == group {
            BookmarkRowLabel(symbol: "rectangle.stack", isFolder: true, fileListDepth: depth) { nameField(for: group) }
        } else {
            FileListFoldingRow(title: group.displayTitle, symbol: "rectangle.stack", depth: depth, isExpanded: isExpanded) {
                withAnimation(GraphiteMotion.animation(for: .control)) {
                    if isExpanded { expandedGroups.remove(group.id) } else { expandedGroups.insert(group.id) }
                }
            }
            .contextMenu { menu(for: group) }
        }
        if isExpanded {
            BookmarkRows(bookmarks: group.children, fileListDepth: depth + 1, workspace: workspace, overview: overview, expandedGroups: $expandedGroups)
        }
    }

    /// The bookmark's name as a field in its row, as files are renamed in theirs. An empty name shows the note, folder or
    /// search itself, as Obsidian's Bookmarks do.
    private func nameField(for bookmark: Bookmark) -> some View {
        InPlaceNameField(initialText: bookmark.title ?? "", prompt: bookmark.displayTitle, rename: { title in
            if overview.renamedBookmark == bookmark { overview.renamedBookmark = nil }
            Task { await workspace.renameBookmark(bookmark, to: title) }
        }, cancel: { if overview.renamedBookmark == bookmark { overview.renamedBookmark = nil } })
        .help("Leave the name empty to show the note, folder, or search itself.")
    }

    @ViewBuilder private func menu(for bookmark: Bookmark) -> some View {
        // A note no longer in the vault has nothing to open.
        if bookmark.type == "file", let path = bookmark.vaultPath, workspace.isInVault(path) {
            Button("Open in New Tab", systemImage: "plus.rectangle.on.rectangle") { Task { await workspace.open(bookmark, placement: .newTab) } }
            if let otherSideTitle = workspace.otherSideTitleIfOffered {
                Button(otherSideTitle, systemImage: "rectangle.split.2x1") { Task { await workspace.open(bookmark, placement: .otherGroup) } }
            }
            OpenInNewWindowButton { Task { await workspace.open(path, placement: .newWindow) } }
            Divider()
        }
        Button("Rename…", systemImage: "pencil") { overview.renamedBookmark = bookmark }
        Button(bookmark.type == "group" ? "Remove Group" : "Remove Bookmark", systemImage: "bookmark.slash", role: .destructive) {
            // A group's bookmarks come back with Undo, which a note being typed in would answer.
            if !bookmark.children.isEmpty { workspace.takeKeyboardFromNote(forUndoOf: .delete) }
            Task { await workspace.removeBookmark(bookmark) }
        }
    }
}

private struct BookmarkRow: View {
    let bookmark: Bookmark
    let fileListDepth: Int?
    @Bindable var workspace: WorkspaceModel
    @Environment(\.noteIcons) private var noteIcons
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        switch bookmark.type {
        case "file", "folder", "search", "graph":
            Button { Task { await workspace.open(bookmark) } } label: { label(subtitle: isMissing ? "Not in this vault" : nil).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .foregroundStyle(isMissing ? .secondary : .primary)
        case "url":
            if let url = bookmark.url.flatMap(URL.init(string:)) {
                Link(destination: url) { label(subtitle: nil) }.foregroundStyle(.primary)
            } else {
                label(subtitle: nil).foregroundStyle(.secondary)
            }
        default:
            // Another kind Obsidian shows; kept in the file, listed here.
            label(subtitle: "Opens in Obsidian").foregroundStyle(.secondary)
        }
    }

    private func label(subtitle: String?) -> some View {
        BookmarkRowLabel(symbol: fileListDepth == nil ? bookmark.sidebarSystemImage : bookmark.fileListSymbol, isFolder: bookmark.type == "folder",
                         noteIcon: bookmark.wholeFile.flatMap { path in noteIcons?.icon(of: path) }, fileListDepth: fileListDepth) {
            VStack(alignment: .leading, spacing: 2) {
                Text(bookmark.displayTitle)
                    .lineLimit(fileListDepth == nil ? 1 : FileTreeRowLabel<EmptyView, EmptyView>.nameLineLimit(at: dynamicTypeSize))
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(GraphiteChrome.explanatoryText) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isMissing: Bool {
        guard bookmark.type == "file" || bookmark.type == "folder" else { return false }
        return bookmark.vaultPath.map { path in !workspace.isInVault(path) } ?? true
    }
}

private extension Bookmark {
    /// The file bookmarked, when it is the file itself and no heading or block in it.
    var wholeFile: VaultPath? { type == "file" && subpath == nil ? vaultPath : nil }

    /// The symbol above a phone's files, where a file has the one its own row has.
    var fileListSymbol: String {
        wholeFile.map { path in DocumentKind(path: path).listSymbol(fileExtension: path.fileExtension) } ?? sidebarSystemImage
    }

    /// The symbol the sidebar lists the bookmark with.
    var sidebarSystemImage: String {
        switch type {
        case "file":
            if subpath?.contains("^") == true { return "square.dashed" }
            if subpath != nil { return "number" }
            return vaultPath.map { path in DocumentKind(path: path) == .pdf ? "doc.richtext" : "doc.text" } ?? "doc.text"
        case "folder": return "folder"
        case "search": return "magnifyingglass"
        case "url": return "globe"
        case "graph": return "point.3.connected.trianglepath.dotted"
        default: return "bookmark"
        }
    }
}
