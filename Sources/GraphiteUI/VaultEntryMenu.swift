/**
 * File: VaultEntryMenu.swift
 * --------------------------
 * Layer: UI
 * Description: The menu of a file or folder of the file tree: open, rename, move, copy, share, export, bookmark and
 *              delete. A phone's file menu is short enough to show without scrolling and copies a link, not a path.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.11
 * Date: 31/12/2026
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
    /// Told of one of the shared actions before it runs.
    var actionWillRun: (VaultEntryAction) -> Void = { _ in }

    private var isPhone: Bool { SettingsDevice.current == .phone }

    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.notePDFExport) private var notePDFExport
    @Environment(\.notePresentation) private var notePresentation

    var body: some View {
        let sections = sections(in: VaultEntryMenuSurroundings(supportsMultipleWindows: supportsMultipleWindows, notePDFExport: notePDFExport,
                                                               notePresentation: notePresentation))
        ForEach(sections) { section in
            if section.id != sections.first?.id { Divider() }
            ForEach(section.items) { item in VaultEntryMenuButton(item: item) }
        }
    }

    /// The menu's entries in the order shown, for a window that offers `surroundings`. A section without entries is left out.
    func sections(in surroundings: VaultEntryMenuSurroundings) -> [VaultEntryMenuSection] {
        let sections = entry.isDirectory ? folderSections : fileSections(in: surroundings)
        return sections.filter { section in !section.items.isEmpty }
    }

    // MARK: A file

    private func fileSections(in surroundings: VaultEntryMenuSurroundings) -> [VaultEntryMenuSection] {
        [VaultEntryMenuSection(id: .conflicts, items: conflictItems),
         VaultEntryMenuSection(id: .opening, items: openingItems(in: surroundings)),
         VaultEntryMenuSection(id: .changing, items: fileChangingItems(in: surroundings)),
         VaultEntryMenuSection(id: .removing, items: [actionItem(.delete)])]
    }

    private var conflictItems: [VaultEntryMenuItem] {
        guard workspace.conflictVersions.conflictedPaths.contains(entry.path) else { return [] }
        return [VaultEntryMenuItem(.reviewVersions, "Review Versions…", systemImage: "square.on.square") {
            workspace.conflictVersions.request = ConflictVersionsRequest(path: entry.path)
        }]
    }

    private func openingItems(in surroundings: VaultEntryMenuSurroundings) -> [VaultEntryMenuItem] {
        var items = [actionItem(.openInNewTab)]
        // A phone's compact window shows no split, so Open to the Right would send the file to a side nobody sees.
        if workspace.offersOtherSide { items.append(actionItem(.openOnOtherSide)) }
        if !isPhone, surroundings.supportsMultipleWindows {
            items.append(VaultEntryMenuItem(.openInNewWindow, OpenInNewWindowButton.title, systemImage: OpenInNewWindowButton.symbol) {
                Task { await workspace.open(entry.path, placement: .newWindow) }
            })
        }
        if let transcripts = workspace.shownRecordingTranscripts, DocumentKind(path: entry.path) == .media {
            items.append(VaultEntryMenuItem(.transcribeRecording, TranscribeRecordingAction.title, systemImage: TranscribeRecordingAction.systemImage) {
                transcripts.choosingRecording = entry.path
            })
        }
        return items
    }

    private func fileChangingItems(in surroundings: VaultEntryMenuSurroundings) -> [VaultEntryMenuItem] {
        [actionItem(.rename), actionItem(.moveTo), actionItem(.makeCopy)] + shareItems + copyItems + noteItems(in: surroundings) + bookmarkItems + pluginItems
    }

    /// Share… of the file: a note offers its forms first, any other file goes to the system's share sheet once its edits
    /// are saved.
    private var shareItems: [VaultEntryMenuItem] {
        guard let vaultRoot = workspace.folderAccess?.root, (try? entry.path.url(in: vaultRoot)) != nil else { return [] } // Outside the vault: nothing to share.
        return [VaultEntryMenuItem(.share, "Share…", systemImage: "square.and.arrow.up") {
            if DocumentKind(path: entry.path) == .markdown { workspace.shareNote(at: entry.path) } else { Task { await workspace.shareFiles(at: [entry.path]) } }
        }]
    }

    private var copyItems: [VaultEntryMenuItem] {
        // A link to paste into a note, in the vault's own link format, in place of a path and a graphite:// address.
        if isPhone {
            return [VaultEntryMenuItem(.copyLink, "Copy Link", systemImage: "link") { Task { Pasteboard.copy(await workspace.linkToCopy(for: entry.path)) } }]
        }
        return [copyPathItem] + revealItems + [VaultEntryMenuItem(.copyGraphiteURL, "Copy Graphite URL", systemImage: "link") {
            Pasteboard.copy(workspace.openingLink(to: entry.path))
        }]
    }

    private func noteItems(in surroundings: VaultEntryMenuSurroundings) -> [VaultEntryMenuItem] {
        guard DocumentKind(path: entry.path) == .markdown else { return [] }
        let export = surroundings.notePDFExport
        var items = [VaultEntryMenuItem(.exportToPDF, "Export to PDF…", systemImage: "doc.richtext", isEnabled: export != nil) {
            export?.start(entry.path, .save)
        }]
        if let presentation = surroundings.notePresentation {
            items.append(VaultEntryMenuItem(.startPresentation, "Start Presentation", systemImage: "play.rectangle") { presentation.start(entry.path) })
        }
        return items
    }

    // MARK: A folder

    private var folderSections: [VaultEntryMenuSection] {
        [VaultEntryMenuSection(id: .opening, items: creationItems),
         VaultEntryMenuSection(id: .changing, items: [actionItem(.rename), actionItem(.moveTo), actionItem(.makeCopy), copyPathItem]
            + revealItems + graphItems + bookmarkItems + pluginItems),
         VaultEntryMenuSection(id: .removing, items: [actionItem(.delete)])]
    }

    private var creationItems: [VaultEntryMenuItem] {
        FolderCreationMenuItems(directory: entry.path, isPluginEnabled: workspace.preferences.isEnabled, requestCreation: requestCreation,
                                newFolder: { [workspace] directory in workspace.requestNewFolder(in: directory) }).items
    }

    private var graphItems: [VaultEntryMenuItem] {
        guard workspace.preferences.isEnabled(.graph) else { return [] }
        // The folder's files, as the graph's filter reads a quoted path.
        return [VaultEntryMenuItem(.showInGraph, "Show in Graph", systemImage: "point.3.connected.trianglepath.dotted") {
            workspace.showGraph(filteredBy: "path:\"" + entry.path.rawValue + "/\"")
        }]
    }

    // MARK: Both

    private var copyPathItem: VaultEntryMenuItem {
        VaultEntryMenuItem(.copyVaultPath, "Copy Vault Path", systemImage: "doc.on.doc") { Pasteboard.copy(entry.path.rawValue) }
    }

    /// Only the Mac has Finder: elsewhere the entry is left out.
    private var revealItems: [VaultEntryMenuItem] {
        #if os(macOS)
        let vaultRoot = workspace.folderAccess?.root
        return [VaultEntryMenuItem(.revealInFinder, "Reveal in Finder", systemImage: "finder", isEnabled: vaultRoot != nil) {
            RevealInFinderButton.reveal([entry.path], in: vaultRoot)
        }]
        #else
        return []
        #endif
    }

    private var bookmarkItems: [VaultEntryMenuItem] {
        workspace.preferences.isEnabled(.bookmarks) ? [actionItem(workspace.isBookmarked(entry.path) ? .removeBookmark : .bookmark)] : []
    }

    /// "Plugin Actions…", while plugins offer some; the plugins act on the window the menu is in.
    private var pluginItems: [VaultEntryMenuItem] {
        let host = workspace.communityPlugins
        guard CommunityPluginFileActionsButton.offersActions(of: host) else { return [] }
        return [VaultEntryMenuItem(.pluginActions, CommunityPluginFileActionsButton.title, systemImage: CommunityPluginFileActionsButton.symbol) {
            workspace.pluginsActingHere()
            Task { await host.showFileActions(for: entry.path) }
        }]
    }

    /// One of the shared actions, which VoiceOver offers as well.
    private func actionItem(_ action: VaultEntryAction) -> VaultEntryMenuItem {
        VaultEntryMenuItem(.entryAction(action), title(of: action), systemImage: action.systemImage, isDestructive: action.isDestructive) {
            actionWillRun(action)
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

/// What can be made in a folder: the top of its menu, and the whole menu of the space below the Mac's file list, which
/// stands for the vault's own folder.
struct FolderCreationMenuItems: View {
    let directory: VaultPath
    let isPluginEnabled: (CorePlugin) -> Bool
    let requestCreation: (CreationKind, VaultPath) -> Void
    let newFolder: (VaultPath) -> Void

    var body: some View {
        ForEach(items) { item in VaultEntryMenuButton(item: item) }
    }

    var items: [VaultEntryMenuItem] {
        var items = [creationItem(.note, "New Note", systemImage: "doc.text"), creationItem(.notebook, "New Notebook", systemImage: "book.closed")]
        if isPluginEnabled(.bases) { items.append(creationItem(.base, "New Base", systemImage: "tablecells")) }
        if isPluginEnabled(.canvas) { items.append(creationItem(.canvas, "New Canvas", systemImage: "rectangle.3.group")) }
        items.append(VaultEntryMenuItem(.newFolder, "New Folder", systemImage: "folder.badge.plus") { newFolder(directory) })
        return items
    }

    private func creationItem(_ kind: CreationKind, _ title: String, systemImage: String) -> VaultEntryMenuItem {
        VaultEntryMenuItem(.create(kind), title, systemImage: systemImage) { requestCreation(kind, directory) }
    }
}

/// An entry of a file's or folder's menu in a SwiftUI menu.
struct VaultEntryMenuButton: View {
    let item: VaultEntryMenuItem

    var body: some View {
        if let unavailableReason = item.unavailableReason {
            button.help(unavailableReason).accessibilityHint(unavailableReason)
        } else {
            button
        }
    }

    @ViewBuilder private var button: some View {
        // Share… keeps the symbol image the Mac's toolbar menus need (`MenuItemLabel`), as the note's own menu has it.
        if item.id == .share {
            Button(item.title, menuSymbol: item.systemImage, action: item.perform).disabled(!item.isEnabled)
        } else {
            Button(item.title, systemImage: item.systemImage, role: item.isDestructive ? .destructive : nil, action: item.perform).disabled(!item.isEnabled)
        }
    }
}
