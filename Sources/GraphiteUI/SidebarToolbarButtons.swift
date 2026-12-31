/**
 * File: SidebarToolbarButtons.swift
 * ---------------------------------
 * Layer: UI
 * Description: The sidebar's Graph View button and the Mac's New Note menu, which the documents' toolbar shows, with
 *              Graph View while the Mac's sidebar is hidden.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore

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
    /// Nil while the Import from Other Apps core plugin is off.
    let importFromAnotherApp: (@MainActor () -> Void)?
    /// Saves a picture chosen from the photo library as a file, as the iPad's and the iPhone's New menu does.
    let savePicture: @MainActor (Data, Date, VaultPath?) async -> Void
    /// Opens the list of note templates whose choice makes a new note.
    let createNoteFromTemplate: @MainActor () -> Void
}

extension WorkspaceModel {
    func newDocumentMenuActions(creation: Binding<CreationRequest?>) -> NewDocumentMenuActions {
        NewDocumentMenuActions(isEnabled: { [self] plugin in preferences.isEnabled(plugin) },
                               create: { [self] kind in creation.wrappedValue = creationSheet(kind) },
                               openDailyNote: { [self] in Task { await openDailyNote() } },
                               newFolder: { [self] in requestNewFolder(in: newFileDirectory(nil)) },
                               importFiles: { [self] in isChoosingFilesToImport = true },
                               importFromAnotherApp: noteAppImportOpener, savePicture: pictureSaver(),
                               createNoteFromTemplate: { [self] in requestNewNoteFromTemplate() })
    }
}

extension WorkspaceModel {
    /// The documents' toolbar's New Note on the Mac (`DocumentsToolbarNewNoteButton`).
    func documentsToolbarNewNoteButton(showsNewNote: Bool, creation: Binding<CreationRequest?>) -> DocumentsToolbarNewNoteButton {
        DocumentsToolbarNewNoteButton(showsNewNote: showsNewNote, newDocumentActions: newDocumentMenuActions(creation: creation))
    }
}

/// A click makes a note, as Notes' compose button does; the arrow beside it offers the other kinds: the same list, in the
/// same order, as the iPad's and the iPhone's New menu (`CreatableItem.offered`), less what a Mac has no camera for.
struct NewDocumentMenuButton: View {
    let actions: NewDocumentMenuActions
    @State private var showsPhotoPicker = false
    @State private var showsCamera = false

    var body: some View {
        Menu { newDocumentMenuItems } label: {
            ToolbarSymbolLabel(title: "New Note", systemImage: "square.and.pencil")
        } primaryAction: {
            actions.create(.note)
        }
        // The same control and menu as the automatic style's, which besides makes every entry a second time, at once, for the
        // bar's overflow menu (»). The window is never too narrow for this button, so it is not in that menu
        // (Docs/Snappiness-Mac-todo.md section 13).
        .menuStyle(.button)
        .tint(.primary)
        .help("New Note", command: .newNote)
        .modifier(NewItemPicturePresentation(showsPhotoPicker: $showsPhotoPicker, showsCamera: $showsCamera, directory: nil,
                                             save: actions.savePicture))
    }

    @ViewBuilder private var newDocumentMenuItems: some View {
        let enabledPlugins = Set(CorePlugin.allCases.filter(actions.isEnabled))
        let offered = CreatableItem.offered(firstKind: .note, isEnabled: { plugin in enabledPlugins.contains(plugin) },
                                            canScanDocuments: false, canTakePhoto: false)
        ForEach(offered.large + offered.others) { item in
            if item == .importFiles { Divider() }
            Button(item.menuTitle, menuSymbol: item.systemImage) { choose(item) }
        }
    }

    private func choose(_ item: CreatableItem) {
        switch item {
        case .document(let kind): actions.create(kind)
        case .dailyNote: actions.openDailyNote()
        case .noteFromTemplate: actions.createNoteFromTemplate()
        case .pictureFromPhotos: showsPhotoPicker = true
        case .importFiles: actions.importFiles()
        case .importFromAnotherApp: actions.importFromAnotherApp?()
        case .folder: actions.newFolder()
        case .scanDocuments, .takePhoto: break
        }
    }
}

/// The Mac's New Note in the documents' toolbar, before Back and Forward, where it stays whether the sidebar is shown or
/// hidden, as Notes' and Mail's compose button does. The sidebar's part of the window's toolbar sits beside the window's
/// buttons and has room for the sidebar's toggle only: AppKit moved New Note and the panel's options from there into the
/// overflow menu (») at the window's default size (`VaultSidebar.showsToolbarButtons`). Graph View is not in the Mac's
/// toolbar since 2026-12-12: the leading edge holds the sidebar, New Note and going back, and View › Graph View (⇧⌘G)
/// opens the graph. The iPad and iPhone keep New and Graph View in the sidebar.
struct DocumentsToolbarNewNoteButton: ToolbarContent {
    /// False while the library's home, which has a New button of its own, is shown, and in Focus.
    let showsNewNote: Bool
    let newDocumentActions: NewDocumentMenuActions

    var body: some ToolbarContent {
        #if os(macOS)
        if showsNewNote { ToolbarItem(placement: .navigation) { NewDocumentMenuButton(actions: newDocumentActions) } }
        #endif
    }
}

/// The note's toolbar button that shows or hides its links and outline beside it. The Mac calls that panel the
/// inspector, as Pages and Xcode do, and the iPad uses the same name: its window bar already has a Sidebar button for the
/// left sidebar.
struct LinksInspectorToolbarButton: View {
    @Binding var isShown: Bool

    var body: some View {
        Button(Self.title(on: SettingsDevice.current), toolbarSymbol: Self.systemImage(on: SettingsDevice.current)) { isShown.toggle() }
            // The system draws it in the bar, where no bubble can be pointed: the VoiceOver hint alone, and its own tooltip,
            // which names the keyboard shortcut.
            .explained(SettingsDevice.current == .phone ? .linksAndOutline : .inspector, showsOnLongPress: false, setsHelp: false)
            .help(Self.help(isShown: isShown), command: .toggleRightSidebar)
    }

    static let title = "Inspector"

    /// An iPhone names and draws it as its bottom bar does: iPhone Duo shows the one button closed and the other open.
    static func title(on device: SettingsDevice) -> String { device == .phone ? ControlExplanation.linksAndOutline.title : title }
    static func systemImage(on device: SettingsDevice) -> String { device == .phone ? "link" : "sidebar.right" }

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
