/**
 * File: VaultEntryMenu.swift
 * --------------------------
 * Layer: UI
 * Description: The menu of a file or folder of the file tree: open, rename, move, copy, share, export, bookmark and
 *              delete. A phone's file menu is short enough to show without scrolling and copies a link, not a path.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.6
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// The menu of a file or folder of the tree: the iPad's rows show it as their context menu,
/// the Mac's outline view as an AppKit menu (`NSHostingMenu`).
struct VaultEntryMenu: View {
    let entry: VaultEntry
    @Bindable var workspace: WorkspaceModel
    let requestCreation: (CreationKind, VaultPath) -> Void
    /// Whether the Undo bar is on screen where the menu is shown (`FileDeletionPolicy`): the file list's, not the iPad's library.
    var undoIsVisible = true

    private var isPhone: Bool { SettingsDevice.current == .phone }

    var body: some View {
        if entry.isDirectory {
            folderMenu
        } else {
            fileMenu
        }
    }

    @ViewBuilder private var fileMenu: some View {
        if workspace.conflictedPaths.contains(entry.path) {
            Button("Review Versions…", systemImage: "square.on.square") { workspace.conflictVersionsRequest = ConflictVersionsRequest(path: entry.path) }
            Divider()
        }
        actionButton(.openInNewTab)
        // A phone shows no split and no second window, so Open to the Right would send the file to a side nobody sees.
        if !isPhone {
            actionButton(.openOnOtherSide)
            OpenInNewWindowButton { Task { await workspace.open(entry.path, placement: .newWindow) } }
        }
        if let navigator = workspace.readAloudNavigator { ReadAloudQueueMenuItems(navigator: navigator, path: entry.path) }
        Divider()
        actionButton(.rename)
        actionButton(.moveTo)
        actionButton(.makeCopy)
        FileShareMenuButton(path: entry.path, vaultRoot: workspace.folderAccess?.root, shareNote: workspace.shareNote(at:),
                            shareFiles: workspace.shareFiles(at:))
        if isPhone {
            // A link to paste into a note, in the vault's own link format, in place of a path and a graphite:// address.
            Button("Copy Link", systemImage: "link") { Task { Pasteboard.copy(await workspace.linkToCopy(for: entry.path)) } }
        } else {
            Button("Copy Vault Path", systemImage: "doc.on.doc") { Pasteboard.copy(entry.path.rawValue) }
            RevealInFinderButton(path: entry.path, vaultRoot: workspace.folderAccess?.root)
            Button("Copy Graphite URL", systemImage: "link") { Pasteboard.copy(workspace.openingLink(to: entry.path)) }
        }
        if DocumentKind(path: entry.path) == .markdown {
            NotePDFFileMenuButton(path: entry.path)
            NotePresentationButton(path: entry.path)
        }
        bookmarkButton
        CommunityPluginFileActionsButton(host: workspace.communityPlugins, path: entry.path, actInWindow: { workspace.pluginsActingHere() })
        Divider()
        actionButton(.delete)
    }

    @ViewBuilder private var folderMenu: some View {
        Button("New Note", systemImage: "doc.text") { requestCreation(.note, entry.path) }
        Button("New Notebook", systemImage: "book.closed") { requestCreation(.notebook, entry.path) }
        if workspace.preferences.isEnabled(.bases) {
            Button("New Base", systemImage: "tablecells") { requestCreation(.base, entry.path) }
        }
        if workspace.preferences.isEnabled(.canvas) { Button("New Canvas", systemImage: "rectangle.3.group") { requestCreation(.canvas, entry.path) } }
        Button("New Folder", systemImage: "folder.badge.plus") { workspace.requestNewFolder(in: entry.path) }
        Divider()
        actionButton(.rename)
        actionButton(.moveTo)
        actionButton(.makeCopy)
        Button("Copy Vault Path", systemImage: "doc.on.doc") { Pasteboard.copy(entry.path.rawValue) }
        RevealInFinderButton(path: entry.path, vaultRoot: workspace.folderAccess?.root)
        if workspace.preferences.isEnabled(.graph) {
            // The folder's files, as the graph's filter reads a quoted path.
            Button("Show in Graph", systemImage: "point.3.connected.trianglepath.dotted") {
                workspace.showGraph(filteredBy: "path:\"" + entry.path.rawValue + "/\"")
            }
        }
        bookmarkButton
        CommunityPluginFileActionsButton(host: workspace.communityPlugins, path: entry.path, actInWindow: { workspace.pluginsActingHere() })
        Divider()
        actionButton(.delete)
    }

    @ViewBuilder private var bookmarkButton: some View {
        if workspace.preferences.isEnabled(.bookmarks) {
            actionButton(workspace.isBookmarked(entry.path) ? .removeBookmark : .bookmark)
        }
    }

    /// One of the shared actions, which VoiceOver offers as well.
    private func actionButton(_ action: VaultEntryAction) -> some View {
        Button(title(of: action), systemImage: action.systemImage, role: action.isDestructive ? .destructive : nil) {
            workspace.perform(action, on: entry.path, fromFileList: undoIsVisible)
        }
    }

    private func title(of action: VaultEntryAction) -> String {
        #if os(macOS)
        if action == .delete { return VaultEntryAction.macDeletionTitle(method: workspace.vaultSettings.deletionMethod) }
        #endif
        return action.title(otherSideTitle: workspace.openOnOtherSideTitle)
    }
}
