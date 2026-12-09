/**
 * File: SidebarToolbarButtons.swift
 * ---------------------------------
 * Layer: UI
 * Description: The sidebar's Graph View button and the Mac's New Note menu, which the documents' toolbar shows, with
 *              Graph View while the Mac's sidebar is hidden.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 09/12/2026
 */

import SwiftUI

/// One click from the window to the whole vault's graph, in a tab of its own.
struct GraphViewButton: View {
    let showGraph: @MainActor () -> Void

    var body: some View {
        Button("Graph View", systemImage: "point.3.connected.trianglepath.dotted", action: showGraph)
            .tint(.primary)
            .help("Graph View", command: .openGraph)
    }
}

/// What the Mac's New Note menu does, read from the workspace where the menu is placed.
struct NewDocumentMenuActions {
    let isEnabled: @MainActor (CorePlugin) -> Bool
    /// Names the new file in the Mac's file tree when it is on screen, or asks for the creation sheet.
    let create: @MainActor (CreationKind) -> Void
    let openDailyNote: @MainActor () -> Void
    let newFolder: @MainActor () -> Void
    let importFiles: @MainActor () -> Void
    /// Nil while the Notion Import core plugin is off.
    let importFromNotion: (@MainActor () -> Void)?
}

extension WorkspaceModel {
    func newDocumentMenuActions(creation: Binding<CreationRequest?>) -> NewDocumentMenuActions {
        NewDocumentMenuActions(isEnabled: { [self] plugin in preferences.isEnabled(plugin) },
                               create: { [self] kind in creation.wrappedValue = creationSheet(kind) },
                               openDailyNote: { [self] in Task { await openDailyNote() } },
                               newFolder: { [self] in requestNewFolder(in: newFileDirectory(nil)) },
                               importFiles: { [self] in isChoosingFilesToImport = true },
                               importFromNotion: notionImportOpener)
    }
}

extension WorkspaceModel {
    /// The documents' toolbar's New Note, and Graph View while the sidebar is hidden (`DocumentsToolbarNewAndGraphButtons`).
    func documentsToolbarNewAndGraphButtons(isSidebarHidden: Bool, showsNewNote: Bool,
                                            creation: Binding<CreationRequest?>) -> DocumentsToolbarNewAndGraphButtons {
        DocumentsToolbarNewAndGraphButtons(isSidebarHidden: isSidebarHidden, showsGraph: preferences.isEnabled(.graph), showsNewNote: showsNewNote,
                                           showGraph: { [self] in showGraph() }, newDocumentActions: newDocumentMenuActions(creation: creation))
    }
}

/// A click makes a note, as Notes' compose button does; the arrow beside it offers the other kinds.
struct NewDocumentMenuButton: View {
    let actions: NewDocumentMenuActions

    var body: some View {
        Menu { newDocumentMenuItems } label: {
            Label("New Note", systemImage: "square.and.pencil")
        } primaryAction: {
            actions.create(.note)
        }
        .tint(.primary)
        .help("New Note", command: .newNote)
    }

    @ViewBuilder private var newDocumentMenuItems: some View {
        Button("New Note", systemImage: "doc.text") { actions.create(.note) }
        Button("New Notebook", systemImage: "book.closed") { actions.create(.notebook) }
        if actions.isEnabled(.bases) { Button("New Base", systemImage: "tablecells") { actions.create(.base) } }
        if actions.isEnabled(.canvas) { Button("New Canvas", systemImage: "rectangle.3.group") { actions.create(.canvas) } }
        if actions.isEnabled(.dailyNotes) { Button("Today's Daily Note", systemImage: "calendar", action: actions.openDailyNote) }
        Divider()
        Button("New Folder", systemImage: "folder.badge.plus", action: actions.newFolder)
        ImportMenuButtons(importFiles: actions.importFiles, importFromNotion: actions.importFromNotion)
    }
}

/// The Mac's New Note in the documents' toolbar, before Back and Forward, where it stays whether the sidebar is shown or
/// hidden, as Notes' and Mail's compose button does; Graph View joins it while the sidebar is hidden. The sidebar's part of
/// the window's toolbar sits beside the window's buttons and has room for Graph View and the sidebar's toggle only: AppKit
/// moved New Note and the panel's options from there into the overflow menu (») at the window's default size, and a
/// hidden sidebar's items, its toggle included, however wide the window (`VaultSidebar.showsToolbarButtons`). The iPad
/// and iPhone keep New in the sidebar.
struct DocumentsToolbarNewAndGraphButtons: ToolbarContent {
    /// Hidden, by its toggle or by Library mode, and not in Focus, which hides the rest of the bar.
    let isSidebarHidden: Bool
    let showsGraph: Bool
    /// False while the library's home, which has a New button of its own, is shown, and in Focus.
    let showsNewNote: Bool
    let showGraph: @MainActor () -> Void
    let newDocumentActions: NewDocumentMenuActions

    private var isMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    var body: some ToolbarContent {
        if isMac && isSidebarHidden && showsGraph { ToolbarItem(placement: .navigation) { GraphViewButton(showGraph: showGraph) } }
        if isMac && showsNewNote { ToolbarItem(placement: .navigation) { NewDocumentMenuButton(actions: newDocumentActions) } }
    }
}

/// The note's toolbar button that shows or hides its links and outline beside it. The Mac calls that panel the
/// inspector, as Pages and Xcode do, and its tooltip says what a click does; the iPad keeps "Sidebar".
struct LinksInspectorToolbarButton: View {
    @Binding var isShown: Bool

    var body: some View {
        Button(Self.title, systemImage: "sidebar.right") { isShown.toggle() }
            .help(Self.help(isShown: isShown), command: .toggleRightSidebar)
    }

    #if os(macOS)
    static let title = "Inspector"
    #else
    static let title = "Sidebar"
    #endif

    static func help(isShown: Bool) -> String { isShown ? "Hide Inspector" : "Show Inspector" }
}

/// The shown sidebar panel's options menu (•••): sorting, collapsing, and the panel's own commands. On the Mac it is in
/// the row of the panels, as the sidebar's part of the window's toolbar has room beside the window's buttons for Graph
/// View and the sidebar's toggle only and moved the rest into the overflow menu (»); elsewhere it is in that toolbar.
struct SidebarPanelOptionsMenu<Items: View>: View {
    let panel: SidebarPanel
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu("\(panel.title) Options", systemImage: "ellipsis") { items() }
            .tint(.primary)
            .help("\(panel.title) Options")
    }
}

extension View {
    /// The sidebar panel's options menu as a borderless icon in the row of the panels.
    func besideSidebarPanels() -> some View {
        menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).fixedSize().labelStyle(.iconOnly)
    }
}
