/**
 * File: GraphiteCommands.swift
 * ----------------------------
 * Layer: UI
 * Description: The menu bar's commands and their shortcuts.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.32
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(AppKit)
import AppKit
#endif

/// What the menu bar's commands act on: the focused window's workspace and the parts of
/// the window only its view can show.
struct WorkspaceMenuActions {
    let workspace: WorkspaceModel
    let window: WindowActions
    let showCommandPalette: () -> Void
    let save: () -> Void
}

extension FocusedValues {
    @Entry var workspaceMenuActions: WorkspaceMenuActions?
}

/// Graphite's menus, with Obsidian's keyboard shortcuts. On iPad they appear in the menu
/// bar and when ⌘ is held; the editor adds its own editing shortcuts while a note is
/// being edited.
public struct GraphiteCommands: Commands {
    @FocusedValue(\.workspaceMenuActions) private var actions
    /// Export to PDF and Print for the focused window's note in front (`NotePDFExportPresentation`).
    @FocusedValue(\.notePDFExport) private var notePDFExport
    /// Start Presentation for the focused window's note in front (`NotePresentationLauncher`).
    @FocusedValue(\.notePresentation) private var notePresentation
    #if os(macOS)
    /// The markup row of the focused window's PDF in front (`PDFMarkupMenuActions`).
    @FocusedValue(\.pdfMarkupMenuActions) private var pdfMarkupActions
    /// Arrange for the selected picture, text box or shape of the focused window's PDF (`PDFArrangeMenuActions`).
    @FocusedValue(\.pdfArrangeMenuActions) private var pdfArrangeActions
    /// The search of the focused window's PDF in front (`MacPDFTextFinder`).
    @FocusedValue(\.pdfTextFinder) private var pdfTextFinder
    #endif
    /// The shortcuts of the Mac's one workspace, which the menus keep while the Settings
    /// window, which has no workspace actions, is in front.
    private let keyboardShortcutsOutsideFocus: VaultKeyboardShortcuts?

    /// The Mac's preferences, which say what core plugins are on while no window with a workspace is in front.
    private let preferencesOutsideFocus: GraphitePreferences?

    #if canImport(UIKit)
    /// Whether a window has had its actions since the start, from when on the menus have their items.
    @State private var firstWindowActions = FirstWindowActions()
    #endif

    /// Whether the menus offer their items yet (`MacMenuBarItems`). Always outside the Mac.
    private let offersItems: Bool

    public init() {
        keyboardShortcutsOutsideFocus = nil
        preferencesOutsideFocus = nil
        offersItems = true
    }

    init(keyboardShortcutsOutsideFocus: VaultKeyboardShortcuts, preferencesOutsideFocus: GraphitePreferences, offersItems: Bool) {
        self.keyboardShortcutsOutsideFocus = keyboardShortcutsOutsideFocus
        self.preferencesOutsideFocus = preferencesOutsideFocus
        self.offersItems = offersItems
    }

    var workspace: WorkspaceModel? { actions?.workspace.store == nil ? nil : actions?.workspace }

    /// Whether the menus list a core plugin's items: while it is on, dimmed where they cannot act, so an item keeps its
    /// place when Settings or no window is in front.
    func offers(_ plugin: CorePlugin) -> Bool {
        (actions?.workspace.preferences ?? preferencesOutsideFocus)?.isEnabled(plugin) ?? true
    }

    /// The vault's shortcuts, or the defaults before a window has a workspace.
    private var keyboardShortcuts: VaultKeyboardShortcuts? { actions?.workspace.keyboardShortcuts ?? keyboardShortcutsOutsideFocus }

    /// The shortcut a menu item shows and answers, from the vault's shortcuts.
    func shortcut(_ command: GraphiteCommand) -> KeyboardShortcut? {
        guard let keyboardShortcuts else { return Self.defaultShortcuts.combinations(for: command.identifier).lazy.compactMap(\.keyboardShortcut).first }
        return keyboardShortcuts.menuShortcut(for: command)
    }

    private static let defaultShortcuts = KeyboardShortcutTable(commands: GraphiteCommand.available(on: .current).map(\.defaults), file: HotkeyFile())

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            onceOffered {
                Group { fileCommands }.disabled(workspace == nil)
                openingItems
            }
        }
        CommandGroup(replacing: .saveItem) { onceAWindowActs { saveItems } }
        CommandGroup(replacing: .printItem) {
            onceAWindowActs { PrintMenuItems(export: notePDFExport, hasNote: workspace?.noteInFront != nil, shortcut: shortcut) }
        }
        #if canImport(UIKit)
        // The Mac's Settings scene puts "Settings…" and ⌘, in the app menu itself.
        CommandGroup(replacing: .appSettings) {
            onceAWindowActs { SettingsMenuItem(show: { actions?.window.showSettings() }, shortcut: shortcut(.openSettings)) }
        }
        #endif
        CommandGroup(after: .textEditing) { onceOffered { textEditingItems } }
        CommandGroup(before: .sidebar) { onceOffered { viewCommands } }
        #if os(macOS)
        // As in Obsidian, the same items as the note's right-click menu and toolbar.
        CommandGroup(replacing: .textFormatting) { onceOffered { editorMenu(\.format) } }
        CommandMenu("Insert") { onceOffered { editorMenu(\.insert) } }
        // As in Preview.
        CommandMenu("Tools") { onceOffered { toolsMenuItems } }
        #endif
        CommandMenu("Go") {
            onceOffered { Group { goCommands }.disabled(workspace?.offersOtherPlaces(window: actions?.window) != true) }
        }
    }

    /// New Window, Open Vault, then the items that act in the window's vault.
    @ViewBuilder private var openingItems: some View {
        NewWindowMenuItem(vaultIdentifier: actions?.workspace.currentVaultIdentifier, sidePanels: actions?.workspace.sidePanels)
        // Also in front of a window with no vault yet, whose way to one it is.
        Menu("Open Vault") {
            if let actions {
                VaultSwitcherMenuItems(workspace: actions.workspace, manageVaults: actions.window.showVaultManager, showsIndexingMessage: false,
                                       manageVaultsShortcut: shortcut(.openVault))
            }
        }
        .disabled(actions == nil)
        (workspace?.fileMenuOpeningItems(window: actions?.window, offers: offers, shortcut: shortcut)
            ?? .withoutAWorkspace(offers: offers, shortcut: shortcut))
            .disabled(workspace == nil)
    }

    #if os(macOS)
    /// Preview's Annotate and Arrange for the PDF in front, then recording.
    @ViewBuilder private var toolsMenuItems: some View {
        PDFAnnotateMenu(actions: pdfMarkupActions, shortcut: shortcut)
        PDFArrangeCommandsMenu(actions: pdfArrangeActions, shortcut: shortcut)
        RecordingMenuItems(isOffered: offers(.audioRecorder), actions: workspace?.recordingMenuActions)
    }

    private func requestFindInNote(_ request: MarkdownSession.FindRequest) {
        workspace?.findInNote(request, window: actions?.window)
    }

    /// One of the editor menus for the note being edited in the focused side. While there is none its items stay, dimmed,
    /// as a Mac menu keeps them, so the menu shows what it offers before a note is opened.
    @ViewBuilder private func editorMenu(_ items: KeyPath<EditorMenuEntries, [EditorContextMenuEntry]>) -> some View {
        if let entries = actions?.workspace.editorMenus.entries {
            EditorMenuEntriesView(entries: entries[keyPath: items])
        } else {
            let preferences = actions?.workspace.preferences
            let colors = preferences?.isEnabled(.colors) == true ? preferences?.colorPalette : nil
            EditorMenuEntriesView(entries: EditorMenuEntries.withoutANote(colors: colors)[keyPath: items])
                .disabled(true)
        }
    }
    #endif

    @ViewBuilder private var saveItems: some View {
        #if os(macOS)
        // ⌘W closes a tab, so the window, which the system's Close item would have closed, keeps ⇧⌘W.
        // Also in front of the Settings window, which has no workspace.
        // A window with a sheet on it stays, as in every Mac app.
        Button("Close Window") {
            if let keyWindow = NSApp.keyWindow, keyWindow.sheetParent == nil { keyWindow.performClose(nil) }
        }
        .keyboardShortcut("w", modifiers: [.command, .shift])
        .disabled(hasSheetInFront)
        #else
        // The iPad's, while another window remains: swiping the window in front away in the app switcher quits the app.
        if let windowClosing = actions?.window.windowClosing {
            Button("Close Window", action: windowClosing.closeWindow)
                .keyboardShortcut(shortcut(.closeWindow))
        }
        #endif
        // Saving is automatic; the shortcut is for people who save out of habit.
        Button("Save") { actions?.save() }
            .keyboardShortcut(shortcut(.save))
            .disabled(workspace == nil)
    }

    /// The Edit menu's own items: finding and searching, then the Table submenu of the table cell being edited.
    @ViewBuilder private var textEditingItems: some View {
        findAndSearchItems
        TableCellCommandsMenu(target: workspace?.noteInFront?.blockViews.tableCellCommandTarget, shortcut: shortcut)
    }

    @ViewBuilder private var findAndSearchItems: some View {
        #if os(macOS)
        if let pdfTextFinder {
            // A PDF in front finds with its toolbar's search field, on the same ⌘F.
            PDFFindMenuItems(finder: pdfTextFinder, shortcut: shortcut, uncoverDocuments: actions?.window.uncoverDocuments)
                .disabled(hasSheetInFront)
        } else {
            let hasNoteToFindIn = workspace?.noteInFront != nil && !hasSheetInFront
            // The text view finds, but only a menu item makes Find part of the Edit menu.
            Button("Find in Note…") { requestFindInNote(.find) }
                .keyboardShortcut(shortcut(.findInNote))
                .disabled(!hasNoteToFindIn)
            Button("Find and Replace in Note…") { requestFindInNote(.findAndReplace) }
                .keyboardShortcut(shortcut(.findAndReplaceInNote))
                .disabled(!hasNoteToFindIn)
            NoteFindMenuItems(find: hasNoteToFindIn ? { request in requestFindInNote(request) } : nil, shortcut: shortcut)
        }
        #endif
        Button("Search in All Files") { workspace?.searchFocusRequest += 1 }
            .keyboardShortcut(shortcut(.searchAllFiles))
            .disabled(workspace == nil)
        Button("Filter Files") { workspace?.requestFileTreeFilter() }
            .keyboardShortcut(shortcut(.filterFiles))
            .disabled(workspace == nil)
        if offers(.templates) {
            Button("Insert Template…") { actions?.window.showTemplatePicker() }
                .keyboardShortcut(shortcut(.insertTemplate))
                .disabled(workspace?.noteInFront == nil)
        }
    }

    @ViewBuilder private var fileCommands: some View {
        Button("New Note") { actions?.window.create(.note) }
            .keyboardShortcut(shortcut(.newNote))
        if CreationKind.notebook.canBeEditedOnThisDevice {
            Button("New Notebook") { actions?.window.create(.notebook) }
                .keyboardShortcut(shortcut(.newNotebook))
        }
        if offers(.bases) {
            Button("New Base") { actions?.window.create(.base) }
                .keyboardShortcut(shortcut(.newBase))
        }
        if offers(.canvas), CreationKind.canvas.canBeEditedOnThisDevice {
            Button("New Canvas") { actions?.window.create(.canvas) }
                .keyboardShortcut(shortcut(.newCanvas))
        }
        FileMenuNewFolderButton(actions: workspace?.fileMenuActions, shortcut: shortcut(.newFolder))
        Button("New Tab") { actOnTabs { workspace in workspace.openNewTab() } }
            .keyboardShortcut(shortcut(.newTab))
            .disabled(hasSheetInFront)
    }

    /// The core plugins' views of the vault, and of the note in front.
    @ViewBuilder private func graphAndMapCommands(note: MarkdownSession?) -> some View {
        if offers(.graph) {
            Button("Graph View") { workspace?.showGraph() }
                .keyboardShortcut(shortcut(.openGraph))
                .disabled(workspace == nil)
            Button("Local Graph") { showInspector(.graph) }
                .keyboardShortcut(shortcut(.openLocalGraph))
                .disabled(note == nil)
        }
        if offers(.map) {
            Button("Map View") { workspace?.isMapPresented = true }
                .keyboardShortcut(shortcut(.openMap))
                .disabled(workspace == nil)
            Button("Local Map") { showInspector(.map) }
                .keyboardShortcut(shortcut(.openLocalMap))
                .disabled(note == nil)
        }
    }

    private func showInspector(_ panel: NoteLinksInspector.InspectorPanel) {
        guard let workspace else { return }
        actions?.window.showLinksInspector(panel, in: workspace.sidePanels)
    }

    @ViewBuilder private var viewCommands: some View {
        let note = workspace?.noteInFront
        // The three modes the window's view control shows, the current one checked.
        NoteViewModeMenuItems(currentMode: note?.viewMode, shortcut: shortcut) { chosenMode in
            guard let workspace, let note else { return }
            workspace.showNote(note, in: NoteViewModeMenuChoice.resulting(from: note.viewMode, choosing: chosenMode, editingMode: workspace.defaultEditingMode))
        }
        #if os(macOS)
        PDFMarkupToolbarMenuItem(actions: pdfMarkupActions, shortcut: shortcut(.toggleMarkupToolbar))
        #endif
        // Absent while the Slides core plugin is off, which leaves no action.
        if offers(.slides) {
            Button("Start Presentation") { notePresentation?.start(nil) }
                .keyboardShortcut(shortcut(.startPresentation))
                .disabled(notePresentation == nil || note == nil)
        }
        Divider()
        // The inspector stays beside the library with its note's links, so it can be hidden there.
        PanelVisibilityMenuItems(window: actions?.window, hasNote: workspace?.markdownSession != nil,
                                 sidebarShortcut: shortcut(.toggleLeftSidebar), inspectorShortcut: shortcut(.toggleRightSidebar))
        ViewMenuPanelItems(actions: workspace?.viewMenuPanelActions(window: actions?.window) ?? ViewMenuPanelActions(), offers: offers, shortcut: shortcut)
        Divider()
        graphAndMapCommands(note: note)
        tabArrangementCommands
        Divider()
        Button("Command Palette…") { actions?.showCommandPalette() }
            .keyboardShortcut(shortcut(.commandPalette))
            .disabled(workspace == nil)
        commandsWithShortcuts
        Divider()
        // Settings › Appearance › Font › Quick Font Size Adjustment, as in Obsidian; the size
        // is the vault's, so the commands act only while a vault is open. They stay
        // enabled at the default size and at the ends of the range, where they change
        // nothing: a disabled item left ⌘0 pressed again with no menu item, and the Mac beeped.
        if offersTextSizes {
            Group {
                Button("Make Text Bigger") { workspace?.appearance.adjustBaseFontSize(bySteps: 1) }
                    .keyboardShortcut(shortcut(.increaseFontSize))
                Button("Make Text Smaller") { workspace?.appearance.adjustBaseFontSize(bySteps: -1) }
                    .keyboardShortcut(shortcut(.decreaseFontSize))
                Button("Default Text Size") { workspace?.appearance.resetBaseFontSize() }
                    .keyboardShortcut(shortcut(.resetFontSize))
            }
            .disabled(workspace == nil)
            Divider()
        }
    }

    /// Always on the Mac, whose menu dims them with no vault; the iPad has them while its setting is on.
    private var offersTextSizes: Bool {
        #if os(macOS)
        true
        #else
        workspace?.appearance.offersTextSizeKeys == true
        #endif
    }

    /// Whether a sheet covers the window in front, whose tabs and note the commands then leave as they are.
    private var hasSheetInFront: Bool { actions?.window.cover?.hasSheet == true }

    /// Runs a command of the window's tabs. The iPad's items are not dimmed under a sheet, and then do nothing.
    func actOnTabs(_ action: (WorkspaceModel) -> Void) {
        guard let workspace else { return }
        actions?.window.actOnTabs { action(workspace) }
    }

    /// How the window's tabs are laid out: split in two, stacked, or seen all at once.
    @ViewBuilder private var tabArrangementCommands: some View {
        Button(workspace?.layout.isSplit == true ? "Close This Side" : "Split Right") {
            actOnTabs { workspace in
                if workspace.layout.isSplit { Task { await workspace.closeGroup(workspace.layout.focusedGroupID) } } else { workspace.splitRight() }
            }
        }
        .keyboardShortcut(shortcut(workspace?.layout.isSplit == true ? .closeThisSide : .splitRight))
        .disabled(workspace == nil || hasSheetInFront)
        // Split Down where there is no split, as Obsidian has both; on a split, the one that
        // turns it the other way.
        let turnsToSideBySide = workspace?.layout.isSplit == true && workspace?.layout.splitDirection == .aboveAndBelow
        Button(turnsToSideBySide ? "Split Right" : "Split Down") {
            actOnTabs { workspace in if turnsToSideBySide { workspace.splitRight() } else { workspace.splitDown() } }
        }
        .keyboardShortcut(shortcut(turnsToSideBySide ? .splitRight : .splitDown))
        .disabled(workspace == nil || hasSheetInFront)
        Button(workspace?.layout.focusedGroup.isStacked == true ? "Unstack Tabs" : "Stack Tabs") { actOnTabs { workspace in workspace.toggleStackedTabs() } }
            .keyboardShortcut(shortcut(.toggleStackedTabs))
            .disabled(workspace == nil || hasSheetInFront)
        Button("Show All Tabs") { actOnTabs { _ in actions?.window.showTabOverview() } }
            .keyboardShortcut(shortcut(.showTabOverview))
            .disabled(workspace == nil || hasSheetInFront)
        TabArrangementMenuItems(actions: workspace?.tabMenuActions(window: actions?.window) ?? TabMenuActions(), shortcut: shortcut)
    }

    /// The command palette's commands that have a shortcut and no menu item of their own, and
    /// the community plugins' commands with a shortcut: a menu item is what makes a shortcut
    /// work. Nothing is built while no such command has one.
    @ViewBuilder private var commandsWithShortcuts: some View {
        if let workspace, let actions, let keyboardShortcuts, keyboardShortcuts.recordingCommandIdentifier == nil {
            let table = keyboardShortcuts.table(pluginCommands: workspace.communityPlugins.commands)
            if Self.hasCommandWithShortcut(in: table, pluginCommands: workspace.communityPlugins.commands) {
                let commands = WorkspaceCommandList.commands(for: workspace, window: actions.window).filter { command in
                    command.shortcutCombination != nil && Self.needsMenuItem(command.shortcutCommandIdentifier)
                }
                if !commands.isEmpty {
                    Menu("Commands with Shortcuts") {
                        ForEach(commands) { command in
                            Button(command.title) { actOnTabs { _ in command.run() } }.keyboardShortcut(command.shortcutCombination?.keyboardShortcut)
                                .disabled(hasSheetInFront)
                        }
                    }
                }
            }
        }
    }
}

extension GraphiteCommands {
    /// `items`, on the Mac from the moment the menus offer them. Until then one dimmed item keeps the menu in the menu bar:
    /// SwiftUI leaves out a menu that starts with none, also later.
    @ViewBuilder private func onceOffered(@ViewBuilder _ items: () -> some View) -> some View {
        #if os(macOS)
        if offersItems {
            items()
        } else {
            Button("Opening Graphite…") {}.disabled(true)
        }
        #else
        onceAWindowActs(items)
        #endif
    }

    /// `items`, on the iPhone and the iPad from the moment a window has something for them to act on. UIKit builds the menu bar
    /// while the first window is made, on an iPhone too, where only a keyboard shows it, and builds it again once the window has
    /// its actions: the items in the first build took 34 to 44 ms of a start and did nothing yet. From then on they stay, dimmed
    /// while no window is in front.
    @ViewBuilder private func onceAWindowActs(@ViewBuilder _ items: () -> some View) -> some View {
        #if os(macOS)
        items()
        #else
        if firstWindowActions.haveCome(with: actions) { items() }
        #endif
    }
}

/// View's items that show and hide the sidebar and the inspector. ⌃⌘S is iPadOS's own Show Sidebar; giving it to this item
/// too made the menu bar report a conflict, so the iPad names these items apart from the system's. The Mac's titles
/// follow what the window shows, as Finder's do.
struct PanelVisibilityMenuItems: View {
    let window: WindowActions?
    let hasNote: Bool
    let sidebarShortcut: KeyboardShortcut?
    let inspectorShortcut: KeyboardShortcut?

    var body: some View {
        #if os(macOS)
        Button(window?.isSidebarShown == false ? "Show Sidebar" : "Hide Sidebar") { window?.toggleSidebar() }
            .keyboardShortcut(sidebarShortcut)
            .disabled(window == nil)
        Button(window?.isLinksInspectorShown == true ? "Hide Inspector" : "Show Inspector") { window?.toggleLinksInspector() }
            .keyboardShortcut(inspectorShortcut)
            .disabled(!hasNote)
        #else
        Button("Show or Hide Files") { window?.toggleSidebar() }
            .keyboardShortcut(sidebarShortcut)
        Button("Show or Hide Links") { window?.toggleLinksInspector() }
            .keyboardShortcut(inspectorShortcut)
            .disabled(!hasNote)
        #endif
    }
}
