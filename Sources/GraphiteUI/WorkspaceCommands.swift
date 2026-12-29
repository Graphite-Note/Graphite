/**
 * File: WorkspaceCommands.swift
 * -----------------------------
 * Layer: UI
 * Description: The command palette's workspace commands: files, tabs, splits, notes and plugins.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.35
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// What commands need from the window that shows them.
struct WindowActions {
    let showQuickSwitcher: () -> Void
    let showSettings: () -> Void
    let showVaultManager: () -> Void
    let toggleLinksInspector: () -> Void
    let toggleSidebar: () -> Void
    /// Shows the left sidebar if it is hidden.
    let showSidebar: () -> Void
    /// Shows the right sidebar if it is hidden.
    let showLinksInspector: () -> Void
    let create: (CreationKind) -> Void
    /// Lists the Templates folder's notes to insert one into the current note.
    let showTemplatePicker: () -> Void
    /// Shows every open tab as a card (`TabOverview`).
    let showTabOverview: () -> Void
    var toggleFocusMode: (() -> Void)? = nil
    /// Whether Focus hides the sidebars now, which names View's item Enter or Exit Focus Mode.
    var isFocusModeActive = false
    /// Whether the files' sidebar is beside the documents, which names the View menu's item Show or Hide Sidebar.
    var isSidebarShown = true
    /// Whether the note's links and outline are beside it, which names the item Show or Hide Inspector.
    var isLinksInspectorShown = false
    /// Close Window, on the iPad while another window remains; nil elsewhere.
    var windowClosing: WindowClosing? = nil
    /// What lies over the window's tabs, as a sheet, which Close Tab leaves alone.
    var cover: WindowCover? = nil
    /// Closes Graphite's own overlay in front of the tabs, the zoomed picture or a palette; false when there is none.
    var closeOverlay: (() -> Bool)? = nil
    /// Closes all that Graphite itself shows over the documents, for a command that goes on in the one in front.
    var uncoverDocuments: (() -> Void)? = nil
}

extension WindowActions {
    /// Runs a command that changes the window's tabs or goes to another one, unless a sheet covers them.
    @MainActor
    func actOnTabs(_ action: () -> Void) {
        guard cover?.leavesTabsInFront() != false else { return }
        action()
    }

    /// Shows a panel of the note's right sidebar, as the local graph and the local map open.
    @MainActor
    func showLinksInspector(_ panel: NoteLinksInspector.InspectorPanel, in sidePanels: WindowSidePanels) {
        sidePanels.inspectorPanel = panel
        showLinksInspector()
    }
}

/// The command palette's commands, named as Obsidian names them where they match.
@MainActor
enum WorkspaceCommandList {
    /// - Parameter offersSplit: False on a phone, where there are no sides: Split right would only make an empty
    ///   second group of tabs, and moving a tab to the right has nowhere to go.
    static func commands(for workspace: WorkspaceModel, window: WindowActions, offersSplit: Bool = true) -> [PaletteCommand] {
        var commands: [PaletteCommand] = [
            PaletteCommand(id: "switcher", command: .quickSwitcher, systemImage: "doc.text.magnifyingglass", run: window.showQuickSwitcher),
            PaletteCommand(id: "search", command: .searchAllFiles, systemImage: "magnifyingglass") { workspace.searchFocusRequest += 1 },
            PaletteCommand(id: "new-note", command: .newNote, systemImage: "square.and.pencil") { window.create(.note) },
            PaletteCommand(id: "new-notebook", command: .newNotebook, systemImage: "book.closed") { window.create(.notebook) },
            PaletteCommand(id: "new-folder", command: .newFolder, systemImage: "folder.badge.plus") { workspace.requestNewFolder(in: workspace.newFileDirectory(nil)) },
            PaletteCommand(id: "toggle-left-sidebar", command: .toggleLeftSidebar, systemImage: "sidebar.left", run: window.toggleSidebar),
            PaletteCommand(id: "settings", command: .openSettings, systemImage: "gearshape", run: window.showSettings),
            PaletteCommand(id: "vaults", command: .openVault, systemImage: "building.columns", run: window.showVaultManager),
            PaletteCommand(id: "collapse-folders", command: .collapseFolders, systemImage: "arrow.down.right.and.arrow.up.left") { workspace.collapseAllFolders() },
            PaletteCommand(id: "filter-files", command: .filterFiles, systemImage: "line.3.horizontal.decrease.circle") { workspace.requestFileTreeFilter() },
        ]
        // The Mac cannot write in a notebook, so it does not offer to make one (`CreationKind.canBeEditedOnThisDevice`).
        if !CreationKind.notebook.canBeEditedOnThisDevice { commands.removeAll { command in command.id == "new-notebook" } }
        if workspace.preferences.isEnabled(.bases) {
            commands.append(PaletteCommand(id: "new-base", command: .newBase, systemImage: "tablecells") { window.create(.base) })
        }
        if workspace.preferences.isEnabled(.canvas), CreationKind.canvas.canBeEditedOnThisDevice {
            commands.append(PaletteCommand(id: "new-canvas", command: .newCanvas, systemImage: "rectangle.3.group") { window.create(.canvas) })
        }
        if workspace.history.canGoBack {
            commands.append(PaletteCommand(id: "back", command: .goBack, systemImage: "chevron.left") { Task { await workspace.goBack() } })
        }
        if workspace.history.canGoForward {
            commands.append(PaletteCommand(id: "forward", command: .goForward, systemImage: "chevron.right") { Task { await workspace.goForward() } })
        }
        commands += tabCommands(for: workspace, window: window, offersSplit: offersSplit)
        if let windowClosing = window.windowClosing {
            commands.append(PaletteCommand(id: "close-window", command: .closeWindow, systemImage: "rectangle.badge.xmark", run: windowClosing.closeWindow))
        }
        if workspace.preferences.isEnabled(.fileRecovery) {
            commands.append(PaletteCommand(id: "file-recovery-all", command: .browseSnapshots, systemImage: "clock.arrow.circlepath") {
                workspace.fileRecoveryRequest = FileRecoveryRequest(path: nil)
            })
            if let path = workspace.fileInFront, DocumentKind(path: path) == .markdown {
                commands.append(PaletteCommand(id: "file-recovery-note", command: .openLocalHistory, systemImage: "clock.arrow.circlepath") {
                    workspace.fileRecoveryRequest = FileRecoveryRequest(path: path)
                })
            }
        }
        if let path = workspace.fileInFront {
            commands.append(PaletteCommand(id: "copy-url", command: .copyURL, systemImage: "link") { Pasteboard.copy(workspace.openingLink(to: path)) })
        }
        if let toggleFocusMode = window.toggleFocusMode {
            commands.append(PaletteCommand(id: "workspace-focus", command: .toggleFocusMode, systemImage: "arrow.up.left.and.arrow.down.right", run: toggleFocusMode))
        }
        if workspace.preferences.isEnabled(.graph) {
            commands.append(PaletteCommand(id: "graph-open", command: .openGraph, systemImage: "point.3.connected.trianglepath.dotted") {
                workspace.showGraph()
            })
            if workspace.noteInFront != nil {
                commands.append(PaletteCommand(id: "graph-local", command: .openLocalGraph, systemImage: "point.3.filled.connected.trianglepath.dotted") {
                    window.showLinksInspector(.graph, in: workspace.sidePanels)
                })
            }
        }
        if workspace.preferences.isEnabled(.map) {
            commands.append(PaletteCommand(id: "map-open", command: .openMap, systemImage: "map") { workspace.isMapPresented = true })
            if workspace.noteInFront != nil {
                commands.append(PaletteCommand(id: "map-local", command: .openLocalMap, systemImage: "mappin.and.ellipse") {
                    window.showLinksInspector(.map, in: workspace.sidePanels)
                })
            }
        }
        commands += workspace.sidebarListCommands(showSidebar: window.showSidebar)
        if workspace.preferences.isEnabled(.bookmarks) {
            commands.append(PaletteCommand(id: "bookmarks-show", command: .showBookmarks, systemImage: "bookmark") {
                workspace.showSidebarPanel(.bookmarks)
                window.showSidebar()
            })
            if let path = workspace.fileInFront {
                let isBookmarked = workspace.isBookmarked(path)
                commands.append(PaletteCommand(id: "bookmarks-file", command: .bookmarkCurrentFile, title: isBookmarked ? "Bookmarks: Remove bookmark" : "Bookmarks: Bookmark current file",
                                               systemImage: isBookmarked ? "bookmark.slash" : "bookmark") { Task { await workspace.toggleBookmark(path) } })
            }
            let query = workspace.sidebarSearch.query.trimmingCharacters(in: .whitespaces)
            if !query.isEmpty, workspace.bookmarks.searchBookmark(for: query) == nil {
                commands.append(PaletteCommand(id: "bookmarks-search", command: .bookmarkCurrentSearch, systemImage: "magnifyingglass") {
                    Task { await workspace.bookmarkSearch(query) }
                })
            }
        }
        if workspace.preferences.isEnabled(.dailyNotes) {
            commands += [
                PaletteCommand(id: "daily-today", command: .todaysDailyNote, systemImage: "calendar") { Task { await workspace.openDailyNoteToType() } },
                PaletteCommand(id: "daily-previous", command: .previousDailyNote, systemImage: "chevron.backward.circle") {
                    Task { await workspace.openAdjacentDailyNoteToType(forward: false) }
                },
                PaletteCommand(id: "daily-next", command: .nextDailyNote, systemImage: "chevron.forward.circle") {
                    Task { await workspace.openAdjacentDailyNoteToType(forward: true) }
                },
            ]
        }
        if workspace.preferences.isEnabled(.calendar) {
            commands.append(PaletteCommand(id: "calendar-show", command: .showCalendar, systemImage: "calendar") {
                workspace.showSidebarPanel(.calendar)
                window.showSidebar()
            })
            if workspace.store != nil {
                commands.append(PaletteCommand(id: "calendar-event-note", command: .openCurrentEventNote, systemImage: "calendar.badge.clock") {
                    Task { await workspace.openNoteForCurrentEvent(at: .now) }
                })
            }
        }
        if let path = workspace.fileInFront {
            commands += [
                PaletteCommand(id: "rename", command: .renameFile, systemImage: "pencil") { workspace.requestRename(path) },
                PaletteCommand(id: "move", command: .moveFile, systemImage: "folder") { workspace.fileSheet = .move(path) },
                PaletteCommand(id: "copy", command: .duplicateFile, systemImage: "plus.square.on.square") {
                    Task { await workspace.duplicateFileInFront(path) }
                },
                PaletteCommand(id: "delete", command: .deleteFile, systemImage: "trash") { Task { await workspace.requestDeletion(of: path) } },
                PaletteCommand(id: "reveal", command: .revealFile, systemImage: "scope") { workspace.revealCurrentFile() },
            ]
            if workspace.conflictVersions.conflictedPaths.contains(path) {
                commands.append(PaletteCommand(id: "review-versions", command: .reviewOtherVersions, systemImage: "square.on.square") {
                    workspace.conflictVersions.request = ConflictVersionsRequest(path: path)
                })
            }
        }
        if let session = workspace.noteInFront {
            commands += noteCommands(session: session, workspace: workspace, window: window) + workspace.calendarNoteCommands(session: session)
                + workspace.photoLibraryNoteCommands(session: session)
        } else if workspace.markdownSession != nil {
            // Under the library the note's inspector stays beside it, so it can be hidden there, as in the View menu.
            commands.append(rightSidebarCommand(window: window))
        }
        if workspace.preferences.isEnabled(.audioRecorder) {
            if workspace.recording.canStartRecording {
                commands.append(PaletteCommand(id: "record", command: .startRecording, systemImage: "mic") { Task { await workspace.startRecording() } })
                commands.append(PaletteCommand(id: "record-video", command: .startVideoRecording, systemImage: "video") { Task { await workspace.startRecording(.video) } })
            } else if workspace.recording.state.canStop {
                commands.append(PaletteCommand(id: "stop-recording", command: .stopRecording, systemImage: "stop.fill") { workspace.recording.stop() })
            }
        }
        commands += communityPluginCommands(for: workspace)
        let table = workspace.keyboardShortcuts.table(pluginCommands: workspace.communityPlugins.commands)
        return commands.map { command in command.showingShortcut(from: table) }
    }

    /// The commands of the vault's community plugins, named as Obsidian names them
    /// ("Plugin: Command"), with their ribbon buttons and open views. Editor commands are
    /// listed only while a note is open for editing, as in Obsidian.
    private static func communityPluginCommands(for workspace: WorkspaceModel) -> [PaletteCommand] {
        let host = workspace.communityPlugins
        guard host.isRuntimeRunning || host.isWaitingForFirstUse else { return [] }
        let isEditingNote = workspace.noteInFront.map { session in session.viewMode != .reading } ?? false
        var commands = host.commands.filter { command in !command.needsEditor || isEditingNote }.map { command in
            PaletteCommand(id: "community-plugin:" + command.id, shortcutCommandIdentifier: command.id, title: command.name, systemImage: "puzzlepiece.extension") {
                Task { await workspace.pluginsActingHere().run(command) }
            }
        }
        commands += host.ribbonActions.map { ribbonAction in
            let pluginName = host.pluginName(of: ribbonAction.pluginIdentifier) ?? ribbonAction.pluginIdentifier
            return PaletteCommand(id: "community-plugin-ribbon:" + ribbonAction.id, title: pluginName + ": " + ribbonAction.title,
                                  systemImage: "puzzlepiece") { Task { await workspace.pluginsActingHere().run(ribbonAction) } }
        }
        commands += host.pluginViews.map { pluginView in
            PaletteCommand(id: "community-plugin-view:" + pluginView.id, title: "Show " + pluginView.title, systemImage: "rectangle.on.rectangle") {
                Task { await workspace.pluginsActingHere().show(pluginView) }
            }
        }
        return commands
    }

    /// Obsidian's tab and split commands.
    private static func tabCommands(for workspace: WorkspaceModel, window: WindowActions, offersSplit: Bool) -> [PaletteCommand] {
        let layout = workspace.layout
        let tab = layout.activeTab
        var commands = [PaletteCommand(id: "new-tab", command: .newTab, systemImage: "plus") { workspace.openNewTab() }]
        // The tab the library covers is not acted on, as in the menu bar (`tabMenuActions`).
        let hasTabInFront = !workspace.isFocusedSideUnderLibrary, hasSeveralTabs = layout.focusedGroup.tabs.count > 1
        if hasTabInFront {
            commands += [
                PaletteCommand(id: "close-tab", command: .closeTab, systemImage: "xmark") { Task { await workspace.closeTab(tab.id) } },
                PaletteCommand(id: "pin-tab", command: .togglePin, title: tab.isPinned ? "Unpin current tab" : "Pin current tab",
                               systemImage: tab.isPinned ? "pin.slash" : "pin") {
                    workspace.togglePin(tab.id)
                },
            ]
        }
        if hasTabInFront, layout.focusedGroup.hasOtherTabsToClose(keeping: tab.id) {
            commands.append(PaletteCommand(id: "close-other-tabs", command: .closeOtherTabs, systemImage: "xmark.square") {
                Task { await workspace.closeOtherTabs(keeping: tab.id) }
            })
        }
        if hasSeveralTabs {
            commands += [
                PaletteCommand(id: "next-tab", command: .nextTab, systemImage: "arrow.right.square") { workspace.activateNeighborTab(forward: true) },
                PaletteCommand(id: "previous-tab", command: .previousTab, systemImage: "arrow.left.square") { workspace.activateNeighborTab(forward: false) },
            ]
        }
        commands.append(PaletteCommand(id: "show-tab-overview", command: .showTabOverview, systemImage: "square.on.square", run: window.showTabOverview))
        commands.append(PaletteCommand(id: "toggle-stacked-tabs", command: .toggleStackedTabs,
                                       systemImage: layout.focusedGroup.isStacked ? "rectangle" : "rectangle.stack") {
            workspace.toggleStackedTabs()
        })
        if layout.canReopenClosedTab {
            commands.append(PaletteCommand(id: "reopen-tab", command: .reopenClosedTab, systemImage: "arrow.uturn.backward") {
                Task { await workspace.reopenClosedTab() }
            })
        }
        return commands + workspace.paletteSplitCommands(offersSplit: offersSplit)
    }

    /// Where "Move current tab" sends the tab: to the other side of the split, or of the one
    /// it would open, side by side or one above the other.
    fileprivate static func moveTabTitle(isFirstSide: Bool, isSideBySide: Bool) -> String {
        switch (isSideBySide, isFirstSide) {
        case (true, true): "Move current tab to the right"
        case (true, false): "Move current tab to the left"
        case (false, true): "Move current tab below"
        case (false, false): "Move current tab above"
        }
    }

    fileprivate static func moveTabSymbol(isFirstSide: Bool, isSideBySide: Bool) -> String {
        switch (isSideBySide, isFirstSide) {
        case (true, true): "rectangle.righthalf.inset.filled.arrow.right"
        case (true, false): "rectangle.lefthalf.inset.filled.arrow.left"
        case (false, true): "rectangle.bottomhalf.inset.filled"
        case (false, false): "rectangle.tophalf.inset.filled"
        }
    }

    /// The note commands below that do what an entry of the note's Paragraph or Insert menu does;
    /// the slash commands list the menu's entry alone (`SlashCommandList`).
    static let commandsTheInsertMenuAlsoOffers: Set<String> = Set((1...6).map { level in "heading-\(level)" })
        .union(["task", "table", "math", "callout", "insert-template", "new-notebook-in-note", "draw"])

    /// The note's commands of core plugins that are on: Templates' "Insert template", and Properties' "Add file property", as
    /// Obsidian names it, whose new name field opens with the keyboard on it.
    private static func pluginNoteCommands(session: MarkdownSession, preferences: GraphitePreferences, window: WindowActions,
                                           editingMode: EditingMode) -> [PaletteCommand] {
        var commands: [PaletteCommand] = []
        if preferences.isEnabled(.templates) {
            commands.append(PaletteCommand(id: "insert-template", command: .insertTemplate, systemImage: "doc.on.doc", run: window.showTemplatePicker))
        }
        if preferences.isEnabled(.properties) {
            commands.append(PaletteCommand(id: "add-property", command: .addProperty, systemImage: "list.bullet.rectangle") {
                session.beginAddingProperty(editingMode: editingMode)
            })
        }
        return commands
    }

    private static func rightSidebarCommand(window: WindowActions) -> PaletteCommand {
        PaletteCommand(id: "toggle-right-sidebar", command: .toggleRightSidebar, systemImage: "sidebar.right", run: window.toggleLinksInspector)
    }

    private static func noteCommands(session: MarkdownSession, workspace: WorkspaceModel, window: WindowActions) -> [PaletteCommand] {
        let editingMode = workspace.defaultEditingMode
        var commands = [
            PaletteCommand(id: "toggle-reading", command: .toggleReadingView, systemImage: "book") {
                workspace.showNote(session, in: NoteViewModeMenuChoice.resulting(from: session.viewMode, choosing: .reading, editingMode: editingMode))
            },
            PaletteCommand(id: "toggle-source", command: .toggleSourceMode, systemImage: "chevron.left.forwardslash.chevron.right") {
                workspace.showNote(session, in: NoteViewModeMenuChoice.resulting(from: session.viewMode, choosing: .source, editingMode: editingMode))
            },
            rightSidebarCommand(window: window),
            PaletteCommand(id: "find-in-note", command: .findInNote, systemImage: "text.magnifyingglass") {
                session.requestFind(.find, editingMode: editingMode)
            },
            PaletteCommand(id: "replace-in-note", command: .findAndReplaceInNote, systemImage: "arrow.left.arrow.right") {
                session.requestFind(.findAndReplace, editingMode: editingMode)
            },
            PaletteCommand(id: "toggle-fold", command: .toggleFold, systemImage: "chevron.down") {
                session.toggleFold(atLine: session.selection.location)
            },
            PaletteCommand(id: "fold-all", command: .foldAll, systemImage: "rectangle.compress.vertical") { session.foldAll() },
            PaletteCommand(id: "unfold-all", command: .unfoldAll, systemImage: "rectangle.expand.vertical") { session.unfoldAll() },
        ]
        commands += pluginNoteCommands(session: session, preferences: workspace.preferences, window: window, editingMode: editingMode)
        guard session.viewMode != .reading else { return commands }
        let text = { session.text as NSString }
        commands += (1...6).map { level in
            PaletteCommand(id: "heading-\(level)", command: GraphiteCommand.heading(level), title: "Set as heading \(level)", systemImage: "number") {
                if session.runsOnEachSelection(.heading(level)) { return }
                session.apply(MarkdownEditing.settingHeading(level: level, in: text(), selection: session.selection))
            }
        }
        commands += session.tableCellCommands + [
            PaletteCommand(id: "task", command: .insertTask, systemImage: "checklist") { session.insertTask() },
            PaletteCommand(id: "table", command: .insertTable, systemImage: "tablecells") { session.insertBlockFromMenu(EditorContextMenuContent.tableBlock) },
            PaletteCommand(id: "math", command: .insertMathBlock, systemImage: "function") { session.insertBlockFromMenu(EditorContextMenuContent.mathBlock) },
            PaletteCommand(id: "callout", command: .insertCallout, systemImage: "text.bubble") {
                session.insertBlockFromMenu(EditorContextMenuContent.calloutBlock)
            },
        ]
        commands += workspace.preferences.isEnabled(.bases) ? baseCommands(session: session) : []
        commands += workspace.mathSnippetCommands
        let document = workspace.activeDocument
        if document.markdownSession === session, CreationKind.notebook.canBeEditedOnThisDevice {
            commands.append(PaletteCommand(id: "new-notebook-in-note", command: .insertNotebook, systemImage: "book.closed") {
                document.notebookInsertion = NotebookInsertionRequest(session: session)
            })
        }
        #if canImport(UIKit)
        if workspace.preferences.isEnabled(.drawings) {
            commands.append(PaletteCommand(id: "draw", command: .insertDrawing, systemImage: "pencil.tip.crop.circle.badge.plus") { workspace.beginNewDrawing(in: session) })
        }
        #endif
        return commands
    }
}

extension WorkspaceCommandList {
    /// Insert new base, while the Bases feature is on: a table of every note as a block of the note, the same text a `.base` file holds.
    @MainActor private static func baseCommands(session: MarkdownSession) -> [PaletteCommand] {
        [PaletteCommand(id: "insert-base", command: .insertBase, systemImage: "tablecells.badge.ellipsis") {
            session.insertBlockFromMenu(EditorContextMenuContent.baseBlock)
        }]
    }

    /// Commands that do nothing a phone shows: it has no stacked tabs, and its file list is the back button's, not a
    /// sidebar's. The quick switcher too, as the phone's palette is the quick switcher.
    static let commandsHiddenOnPhone: Set<String> = ["toggle-stacked-tabs", "toggle-left-sidebar", "switcher"]

    /// What iPhone Duo's open display leaves out: it has a sidebar and rows of tabs.
    static let commandsHiddenOnOpenPhone: Set<String> = ["switcher"]

    /// The commands as the phone's palette lists them: without what this width has no place for, under the phone's own names
    /// (`PhoneCommandWording`), the links panel named as in the note's menu, where the phone shows it as a sheet rather than
    /// a right sidebar.
    static func phoneCommands(_ commands: [PaletteCommand], isCompactWidth: Bool = true) -> [PaletteCommand] {
        let hiddenCommands = isCompactWidth ? commandsHiddenOnPhone : commandsHiddenOnOpenPhone
        return PhoneCommandWording.apply(to: commands.filter { command in !hiddenCommands.contains(command.id) })
    }
}

fileprivate extension MarkdownSession {
    /// The commands of the table cell being edited, or last edited (`TableCellCommandTarget`),
    /// that apply to it; none while no table's cell has been edited since the note's text had the keyboard.
    var tableCellCommands: [PaletteCommand] {
        guard let target = blockViews.tableCellCommandTarget else { return [] }
        return TableCellCommand.allCases.filter(target.isAvailable).map { command in
            PaletteCommand(id: command.graphiteCommand.identifier, command: command.graphiteCommand, systemImage: command.symbolName) {
                target.perform(command)
            }
        }
    }
}

/// The palette's commands for the sidebar's lists and the split, the workspace being the one they act on.
fileprivate extension WorkspaceModel {
    /// Show Tags and Show Properties, beside Show Bookmarks and Show Calendar.
    func sidebarListCommands(showSidebar: @escaping () -> Void) -> [PaletteCommand] {
        func showing(_ panel: SidebarPanel, _ command: GraphiteCommand, id: String) -> PaletteCommand {
            PaletteCommand(id: id, command: command, systemImage: panel.systemImage) {
                self.showSidebarPanel(panel)
                showSidebar()
            }
        }
        var commands: [PaletteCommand] = []
        if preferences.isEnabled(.tags) { commands.append(showing(.tags, .showTags, id: "tags-show")) }
        if preferences.isEnabled(.properties) { commands.append(showing(.properties, .showProperties, id: "properties-show")) }
        return commands
    }

    /// Obsidian's split commands: going to or closing the other side, splitting right or down,
    /// and moving the tab across.
    func paletteSplitCommands(offersSplit: Bool) -> [PaletteCommand] {
        let workspace = self
        let layout = workspace.layout
        let tab = layout.activeTab
        var commands: [PaletteCommand] = []
        let isSideBySide = layout.splitDirection == .sideBySide
        if layout.isSplit {
            let focusedGroupID = layout.focusedGroupID
            commands += [
                PaletteCommand(id: "focus-other-side", command: .focusOtherSide, systemImage: isSideBySide ? "arrow.left.arrow.right" : "arrow.up.arrow.down") {
                    workspace.focusOtherSide()
                },
                PaletteCommand(id: "close-side", command: .closeThisSide, systemImage: "xmark.rectangle") { Task { await workspace.closeGroup(focusedGroupID) } },
            ]
        }
        // Both where there is no split; on a split, the one that turns it the other way.
        if offersSplit && (!layout.isSplit || !isSideBySide) {
            commands.append(PaletteCommand(id: "split-right", command: .splitRight, systemImage: "rectangle.split.2x1") { workspace.splitRight() })
        }
        if offersSplit && (!layout.isSplit || isSideBySide) {
            commands.append(PaletteCommand(id: "split-down", command: .splitDown, systemImage: "rectangle.split.1x2") { workspace.splitDown() })
        }
        if offersSplit && !isFocusedSideUnderLibrary && (tab.path != nil || tab.coreView != nil || layout.focusedGroup.tabs.count > 1 || layout.isSplit) {
            let isFirstSide = layout.groups.first?.id == layout.focusedGroupID
            commands.append(PaletteCommand(id: "move-tab", command: .moveTabToOtherSide, title: WorkspaceCommandList.moveTabTitle(isFirstSide: isFirstSide, isSideBySide: isSideBySide),
                                           systemImage: WorkspaceCommandList.moveTabSymbol(isFirstSide: isFirstSide, isSideBySide: isSideBySide)) {
                workspace.moveTabToOtherGroup(tab.id)
            })
        }
        return commands
    }
}
