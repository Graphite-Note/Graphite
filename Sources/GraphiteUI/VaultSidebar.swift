/**
 * File: VaultSidebar.swift
 * ------------------------
 * Layer: UI
 * Description: The sidebar's file list of the vault: folders and files, their menus (open, rename, move, share, export to PDF,
 *              delete), drag and drop, and creating files in a folder.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.82
 * Date: 29/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers
import CoreTransferable
import GraphiteCore
import GraphiteIndex

/// What the sidebar asks the root view to create, and in which folder (nil: the vault's
/// "Default location for new notes").
struct CreationRequest: Identifiable {
    let kind: CreationKind
    var directory: VaultPath?
    /// Opens the new file in a tab of its own, as from the library, which stays as the home tab.
    var opensInNewTab = false
    var id: String { kind.rawValue + "|" + (directory?.rawValue ?? "") }
}

enum CreationKind: String, Identifiable {
    case note, notebook, base, canvas
    var id: String { rawValue }
    var title: String {
        switch self {
        case .note: "New Note"
        case .notebook: "New Notebook"
        case .base: "New Base"
        case .canvas: "New Canvas"
        }
    }
    /// What the new file is called when no name is typed; the file name is then made different
    /// from the ones in the folder ("Untitled 1"), as Obsidian's new note is.
    var untitledName: String {
        switch self {
        case .notebook: "Untitled Notebook"
        case .note, .base, .canvas: "Untitled"
        }
    }

    /// The name a new file gets from what was typed: the typed name without surrounding spaces, or `untitledName` when
    /// nothing was typed, so Create works with an empty field, as Obsidian's new note does (HUNT-296). The new file's
    /// extension is added to it, so a typed copy ("Groceries.md") is dropped, as a rename drops it.
    func chosenName(typed: String) -> String {
        let trimmedName = RenamedFileName.withoutTypedExtension(typed.trimmingCharacters(in: .whitespacesAndNewlines),
                                                                fileExtension: FileTreeCreatableKind(self)?.fileExtension ?? "pdf")
        return trimmedName.isEmpty ? untitledName : trimmedName
    }
}

// MARK: Sidebar

struct VaultSidebar: View {
    @Bindable var workspace: WorkspaceModel
    @Binding var creation: CreationRequest?
    @Binding var showsSettings: Bool
    @Binding var showsVaultManager: Bool
    /// Shows the document column on a phone, where the list and the document take turns
    /// on screen; also for the file already open, whose selection does not change.
    @UnchangingAction var showDocument: () -> Void = {}
    /// Whether the window is as narrow as a phone. The sidebar's own column is narrow on an
    /// iPad too, so the library's place is decided by the window's width, not the column's.
    var isWindowCompact = false
    /// Whether the document is the column in front: always beside the list on an iPad, the screen shown on a phone. On a
    /// phone the list's selection is what slides the document in, so the list marks the open file only while the
    /// document is in front: a rename that changes the selection, or a search asked for from the note, then leaves the
    /// list in front (HUNT-183).
    var isDocumentColumnInFront = true
    @State private var isRootDropTargeted = false
    /// The query the results shown answer; the list says it is searching while the field holds another.
    @State private var searchedQuery = ""
    @State private var searchPause = TypedQueryPause(.milliseconds(180))
    /// Whether the phone's search lists its operators, which its suggestions open with one row.
    @State private var isSearchOperatorListOpen = false
    /// The vault's tags, property names or values for the search term being typed (`SearchTermCompletion`).
    @State private var vaultSearchSuggestions: [PropertySuggestions.Suggestion] = []
    /// The file "Reveal Current File" scrolls to once the folders above it have listed their contents.
    @State private var fileToReveal: FileToReveal?
    /// The phone's reveal of the open note scrolls only when its row is off screen, so the list stays where it was left.
    @State private var revealsOnlyOffScreenRow = false
    /// When a phone's files last came back from a note or from a list shown in their place, for the tap on Settings that was
    /// meant for Back (`BackButtonFollowUpTap`).
    @State private var filesReturnedTime: Duration?
    /// Counts the requests for a phone's bookmarks, which are the first rows of its files (`FileListReturnFromNote`).
    @State private var bookmarksRequest = 0
    /// Counts the steps back from a phone's search to the list it was started from (`PhoneSearchEnd`).
    @State private var searchBackCount = 0
    /// Whether a phone's bookmarks were asked for and no note was in front since: they are unfolded, and without any bookmark
    /// their heading shows all the same and says how to make one. The choice to keep them folded stays as it was.
    @State private var areBookmarksAskedFor = false
    /// The width of the bar over a phone's list, which the vault's name shares with the bar's buttons (`FileListPhonePage.barWidth`).
    @State private var phoneBarWidth: CGFloat = 402
    /// Counts the phone's requests for the New picker from the list's ••• menu (`FileListNewItemPickerHost`).
    @State private var newItemPickerRequest = 0
    @FocusState private var isSearchFocused: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Whether the sidebar is shown beside the documents; the root view's column visibility.
    @Environment(\.isSidebarBesideDocuments) private var isSidebarBesideDocuments
    @Environment(\.vaultNameBeingRestored) private var vaultNameBeingRestored
    /// The vault's interface font, which the Mac's file tree draws names in.
    @Environment(\.noteTypography) private var typography
    @State private var overview = VaultOverviewModel()
    /// Holds a list chosen from a phone's search until its field is up.
    @State private var searchOpening = PhoneSearchOpening()
    /// The calendar panel's month and chosen day, kept while the sidebar lives.
    @State private var calendarPanel = CalendarPanelModel(today: CalendarDay(.now, in: .vaultDays))
    @Environment(LibraryModel.self) private var library: LibraryModel?
    /// Read rather than the library's presentation, which changes one update before the column folds (`SidebarFilesPlace`).
    @Environment(\.sidebarFilesPlace) private var filesPlace

    /// In Library mode on a wide window the library is the file browser, so the sidebar
    /// keeps search, bookmarks, tags and properties but not a second file tree.
    private var availablePanels: [SidebarPanel] {
        SidebarPanel.allCases.filter { panel in
            (panel.plugin.map(workspace.preferences.isEnabled) ?? true) && (panel != .files || filesPlace != .besideLibrary)
        }
    }

    /// The chosen panel, or the first offered when its plugin was turned off or the library
    /// replaces the file list. A phone's bookmarks are above its files, not in their place.
    private var panel: SidebarPanel {
        let chosenPanel = workspace.sidePanels.sidebarPanel
        if filesPlace == .foldedByLibrary || (hasBookmarksAboveFiles && chosenPanel == .bookmarks) { return .files }
        return availablePanels.contains(chosenPanel) ? chosenPanel : (availablePanels.first ?? .files)
    }
    /// A community plugin's view chosen in the picker, shown in place of Graphite's panels.
    private var shownPluginView: CommunityPluginView? { workspace.sidebarPluginView }

    /// What the picker chooses between: Graphite's panels and plugins' sidebar views.
    private enum SidebarChoice: Hashable {
        case panel(SidebarPanel)
        case pluginView(String)
        /// Search results are shown in place of every list; the picker has no segment for them, so none is lit.
        case searchResults
    }

    /// Plugins' sidebar views the picker offers: the first three and the one shown, so the
    /// picker keeps to about seven segments, as Apple recommends; the command palette lists
    /// every view ("Show …").
    private var pickerPluginViews: [CommunityPluginView] {
        let views = workspace.communityPlugins.sidebarViews
        var offered = Array(views.prefix(Self.maximumPluginSegments))
        if let shownPluginView, !offered.contains(shownPluginView) { offered.append(shownPluginView) }
        return offered
    }

    private static let maximumPluginSegments = 3

    private var pickerChoice: Binding<SidebarChoice> {
        Binding(get: { workspace.sidebarSearch.query.isEmpty ? shownPluginView.map { view in .pluginView(view.id) } ?? .panel(panel) : .searchResults },
                set: { choice in
            // A search would keep hiding the chosen list.
            workspace.sidebarSearch.query = ""
            switch choice {
            case .panel(let newPanel):
                workspace.showSidebarPanel(newPanel)
            case .pluginView(let identifier):
                workspace.showPluginViewInSidebar(identifier)
            case .searchResults:
                break
            }
        })
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            sidebarContent
                .modifier(phonePageFollowing)
                .modifier(FileListReveal(contents: workspace.fileTreeContents, areFoldersOpen: workspace.areFoldersOpen(above:),
                                         listFoldersAbove: workspace.listFoldersInFileTree(above:),
                                         scrollProxy: scrollProxy, scrollsOnlyOffScreenRow: revealsOnlyOffScreenRow,
                                         isListShown: !isWindowCompact || !isDocumentColumnInFront, slidesToFront: isWindowCompact,
                                         fileToReveal: $fileToReveal))
                // On a phone the list comes back from a note scrolled to the open note, or at the vault's root after Home.
                .modifier(FileListReturnFromNote(state: fileListReturnState, isListInFront: !isDocumentColumnInFront, scrollProxy: scrollProxy,
                    libraryShown: showsLibrary ? library : nil, fileToReveal: $fileToReveal, revealOpenNote: revealOpenNoteOnPhone))
        }
        // A list shown in place of a phone's files is a page of its own, titled as one.
        .navigationTitle(phonePage?.title ?? workspace.title)
        #if canImport(UIKit)
        .onPhoneBarWidthChange { width in phoneBarWidth = width }
        // On a phone the list fills the screen: a large title would take a row of it, so the title is inline, and the vault's
        // name after Settings switches vaults, as the vault bar does beside a document; it is drawn as a button so that it
        // reads as one (`PhoneVaultTitleButton`).
        .navigationBarTitleDisplayMode(isCompactWidth ? .inline : .automatic)
        // The bar's own title stayed behind that button as a 1-point text VoiceOver could land on, a second
        // "Graphite Guide" after the button's (accessibility check, 2026-12-04); the title still names the window.
        .toolbar(removing: isCompactWidth && phonePage?.title == nil ? .title : nil)
        .background { if isPhoneList { phoneNewItemPicker } }
        #endif
        .modifier(SidebarPanelLoading(contents: { workspace.sidebarContents(of: panel) }, load: { showsNestedTags in
            await overview.load(panel, workspace: workspace, showsNestedTags: showsNestedTags)
        }))
        // "Reveal current file": scrolled to once, then the request is cleared, so a list
        // that appears later does not jump back to it.
        .task(id: workspace.fileRevealRequest) {
            guard let request = workspace.fileRevealRequest else { return }
            reveal(request.path, onlyWhenOffScreen: false)
            workspace.fileRevealRequest = nil
        }
        // On a phone the open note is marked in the list and, when its folders are open, the list is scrolled to it, as it
        // opens and when the list returns.
        .onChange(of: workspace.selection) { revealOpenNoteOnPhone() }
        .onChange(of: isDocumentColumnInFront) { _, isInFront in
            if isInFront { areBookmarksAskedFor = false } else { filesReturnedTime = workspace.clock.now }
        }
        .propertyRenameAlert(overview, workspace: workspace)
        .bookmarkAlerts(overview, workspace: workspace)
        #if canImport(UIKit)
        // Before the search, whose suggestions would be hidden with the list.
        .hiddenBehindSearchSuggestions(isSearchFocused && !searchSuggestions.isEmpty)
        #endif
        // The Mac's file tree is an outline view, which SwiftUI cannot put its sidebar field
        // over: there the field is in the toolbar, as Notes' and Mail's, and its results fill
        // the sidebar. Every platform's field reads Search Notes and lists the notes whose names match before those whose
        // text does (`SearchNameMatchesSection`).
        #if os(macOS)
        .searchable(text: Bindable(workspace.sidebarSearch).query, placement: .toolbar, prompt: "Search Notes")
        #else
        .searchable(text: Bindable(workspace.sidebarSearch).query, placement: .sidebarKeptInView(isPhoneList: isPhoneList), prompt: "Search Notes")
        #endif
        .modifier(SearchNamesFollowing(query: workspace.sidebarSearch.query, filter: workspace.fileTreeContents.searchNameFilter))
        .onSubmit(of: .search) { workspace.recordSearch(workspace.sidebarSearch.query) }
        .onChange(of: workspace.sidebarSearch.query) { _, query in
            guard query == SearchSuggestionPlan.operatorListToggleText else { return }
            workspace.sidebarSearch.query = ""
            isSearchOperatorListOpen.toggle()
        }
        .searchFocused($isSearchFocused)
        .modifier(PhoneSearchClearing(isEnabled: isPhoneList, query: workspace.sidebarSearch.query, isSearchFocused: $isSearchFocused,
                                      isOperatorListOpen: $isSearchOperatorListOpen, clock: workspace.clock))
        .modifier(SearchFocusOnceTheListIsInFront(searchFocusRequest: workspace.searchFocusRequest, isWindowCompact: isWindowCompact,
                                                   isDocumentColumnInFront: isDocumentColumnInFront, isSearchFocused: $isSearchFocused))
        .searchSuggestions { searchSuggestions }
        .task(id: workspace.sidebarSearch.query) { await findVaultSearchSuggestions(for: workspace.sidebarSearch.query) }
        .task(id: workspace.sidebarSearch.query) {
            // An empty field shows the file tree. Results of the last query are cleared rather
            // than replaced by a search for everything, which would show under the next query.
            guard !workspace.sidebarSearch.query.isEmpty else { workspace.sidebarSearch.results = []; searchedQuery = ""; return }
            let query = workspace.sidebarSearch.query
            let delay = searchPause.delayAfterChange(at: workspace.clock.now)
            do { try await workspace.clock.sleep(for: delay); await workspace.search() } catch { return }
            // A task a newer query cancelled does not say its query was answered.
            if !Task.isCancelled { searchedQuery = query }
        }
        .task(id: SearchFollowingChanges(query: workspace.sidebarSearch.query, searchedQuery: searchedQuery, indexVersion: workspace.indexVersion)) {
            // Files changed while a search is open, or while it ran: a renamed note has its new name, a deleted one is gone, and
            // a match is where its words are now.
            guard !searchedQuery.isEmpty, searchedQuery == workspace.sidebarSearch.query,
                  workspace.sidebarSearch.searchedIndexVersion != workspace.indexVersion else { return }
            do { try await workspace.clock.sleep(for: SearchFollowingChanges.pause(afterSearchLasting: workspace.sidebarSearch.lastDuration)) } catch { return }
            // A scan's own search may have taken the change in meanwhile.
            guard workspace.sidebarSearch.searchedIndexVersion != workspace.indexVersion else { return }
            await workspace.search(followsChanges: true)
        }
        .toolbar {
            #if canImport(UIKit)
            phoneBarItems
            // A phone's search field at the bottom, with New Note beside it as on the note's bar.
            FileListPhoneBottomBar(isEnabled: isPhoneList && workspace.store != nil,
                                   accent: workspace.accentColor) { workspace.beginNewNote(creation: $creation) }
            #endif
            // Not on the Mac, whose View › Graph View (⇧⌘G) opens the graph (`DocumentsToolbarNewNoteButton`).
            if workspace.store != nil, showsToolbarButtons, showsGraphButton {
                // An item of its own, kept in view when the sidebar is narrow.
                ToolbarItem(placement: sidebarButtonsPlacement) { GraphViewButton(showGraph: { workspace.showGraph() }) }
                    .keptInViewWhenNarrow()
            }
            #if canImport(UIKit)
            if workspace.store != nil, showsToolbarButtons {
                ToolbarItemGroup(placement: sidebarButtonsPlacement) {
                    // A phone has one New, the New Note at the list's bottom; the other kinds are under ••• › New…. The iPad has
                    // it in the bar with the graph and •••, one capsule at the bar's start (2026-12-15; from 2026-12-04 it
                    // was beside the panels, as grey circles, while the bar held Settings).
                    if !isPhoneList {
                        NewItemButton(firstKind: workspace.preferences.library.firstCreatedKind, isEnabled: workspace.preferences.isEnabled,
                                      actions: newItemActions) { Label("New", systemImage: "square.and.pencil") }
                        .tint(.primary)
                    }
                    panelOptionsMenu
                }
            }
            #endif
        }
        // The iPad's bar keeps its background: under the soft edge, scrolled rows showed through the filter field (2026-12-15).
        .sidebarBar(edge: .top, fadesRowsUnderTheBar: isPhoneList) { topBar }
        .sidebarBar(edge: .bottom) {
            // The system's search field lies over the foot of the sidebar on iPhone Duo's open display, higher than the
            // room it keeps for it: the number of files stood half under it.
            bottomBar(showsStatusBars: showsFileStatusBars, vaultSwitcherPlace: vaultSwitcherPlace,
                      roomUnderVaultName: isBesideDocumentsOnPhone ? Self.roomUnderVaultNameOnPhone : nil, openSettings: settingsBesideVaultName) {
                showsVaultManager = true
            }
        }
        .modifier(FileUndoWindowHistory(model: workspace.fileUndo) { [weak workspace] in await workspace?.undoLastFileAction() })
    }

    #if canImport(UIKit)
    /// What a phone's bar has besides Graph View and •••: Settings and the vault's name, or the way back from a list shown in
    /// place of the files.
    @ToolbarContentBuilder private var phoneBarItems: some ToolbarContent {
        // On the Mac, Settings is in the app menu (⌘,), as in every Mac app. A phone places it before the vault's name
        // itself: as `.navigation` the bar moved it beside •••, with the name where Back stands on a note. The iPad has
        // it beside the vault's name at the bottom of the sidebar (`VaultSwitcherBar.openSettings`).
        if !vaultSwitcherPlace.holdsSettings, phonePage == nil {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape") {
                    if BackButtonFollowUpTap.isOwnTap(at: workspace.clock.now, listReturnedAt: filesReturnedTime) { showsSettings = true }
                }
                .tint(.primary)
            }
        }
        // A list shown in place of a phone's files has the way back to them there instead.
        FileListPhonePageToolbarItems(page: phonePage, barWidth: phoneBarWidth, goBack: leavePhonePage)
        PhoneVaultTitleToolbarItems(isEnabled: vaultSwitcherPlace == .titleOfTheBar && phonePage == nil,
                                    vaultName: workspace.store == nil ? vaultNameBeingRestored : workspace.title, barWidth: phoneBarWidth,
                                    trailingButtonCount: phoneBarTrailingButtonCount) {
            VaultSwitcherMenuItems(workspace: workspace) { showsVaultManager = true }
        }
    }
    #endif

    private var phonePageFollowing: FileListPhonePageFollowing {
        FileListPhonePageFollowing(page: phonePage,
                                   search: PhoneSearchStart(query: workspace.sidebarSearch.query, focusRequest: workspace.searchFocusRequest,
                                                            isDocumentInFront: isDocumentColumnInFront),
                                   searchEnd: PhoneSearchEnd(panelRequest: workspace.sidePanels.lastRequest,
                                                             pluginView: workspace.sidePanels.pluginView?.viewType, backCount: searchBackCount),
                                   endsSearches: isPhoneList, searchOpening: searchOpening, reopenSearch: { isSearchFocused = true }, clock: workspace.clock,
                                   goBack: leavePhonePage, searchLeftPage: { workspace.showFileTreeUnderSearch() }, panelWasAskedFor: panelWasAskedFor)
    }

    /// One level back from a list shown in place of a phone's files, for the bar's button, the edge swipe and VoiceOver's scrub:
    /// from a search to the list it was started from, from a property's values to the properties, from a list to the files.
    private func leavePhonePage() {
        switch phonePage?.backStep {
        case .endSearch:
            workspace.sidebarSearch.query = ""
            isSearchFocused = false
            searchBackCount += 1
        case .closeProperty:
            withAnimation(GraphiteMotion.animation(for: .control)) { overview.openProperty(nil) }
        case .showFiles:
            workspace.showFileTree()
            filesReturnedTime = workspace.clock.now
        case nil:
            break
        }
    }

    /// A list asked for shows from its start: every property, and on a phone the bookmarks unfolded at the top of its files.
    private func panelWasAskedFor(_ panel: SidebarPanel) {
        overview.openProperty(nil)
        guard panel == .bookmarks, hasBookmarksAboveFiles else { return }
        areBookmarksAskedFor = true
        bookmarksRequest += 1
    }

    private func showCalendarToday() {
        Task { await calendarPanel.showToday(CalendarDay(.now, in: .vaultDays), actions: workspace.calendarPanelActions()) }
    }

    private func revealOpenNoteOnPhone() {
        guard isCompactWidth, panel == .files, !showsLibrary, let path = workspace.openNoteShownInFileTree() else { return }
        reveal(path, onlyWhenOffScreen: true)
    }

    private func reveal(_ path: VaultPath, onlyWhenOffScreen: Bool) {
        revealsOnlyOffScreenRow = onlyWhenOffScreen
        // A reveal of the same file still waiting for its row, or for the list to come to the front, starts again.
        fileToReveal = FileToReveal(path: path)
    }

    /// The panels' picker, then the Files panel's filter field under it.
    /// List or Library is chosen in Settings only (2026-12-04).
    @ViewBuilder private var topBar: some View {
        if showsPanelPicker || showsOptionsBesidePanels || showsFileTreeFilter || showsSearchFieldOverResults {
            VStack(spacing: 0) {
                if showsNavigatorBar {
                    // The Mac's row: plain icons across the sidebar's width and ••• at its end (`SidebarNavigatorBar`).
                    SidebarNavigatorBar(tabs: showsPanelPicker ? panelTabs : [], selection: pickerChoice) {
                        panelOptionsMenu.besideSidebarPanels()
                    }
                } else if showsPanelPicker || showsOptionsBesidePanels {
                    HStack(spacing: 10) {
                        if showsPanelPicker { panelPicker }
                        if showsOptionsBesidePanels { panelOptionsMenu.besideSidebarPanels() }
                    }
                    // The iPad's rows keep one gap under the search field, the tabs and the filter (2026-12-15).
                    .padding(.horizontal, 16).padding(.bottom, 6)
                }
                SidebarSearchResultsField(query: Bindable(workspace.sidebarSearch).query, isShown: showsSearchFieldOverResults)
                if showsFileTreeFilter {
                    HStack(spacing: 4) {
                        FileTreeFilterField(filter: workspace.fileTreeContents.filter)
                        // The sort order one tap away, where the phone's menu had it behind "…" and a submenu.
                        if isCompactWidth { FileSortMenuButton(sortOrder: workspace.fileSortOrderBinding) }
                    }
                    .padding(.horizontal, showsNavigatorBar ? SidebarNavigatorBarLayout.horizontalInset : 16).padding(.bottom, showsNavigatorBar ? 6 : 10)
                    .padding(.top, showsPanelPicker || showsNavigatorBar ? 0 : 6)
                }
            }
        }
    }

    /// The filter field shows with the file tree: the Files panel, no search, no plugin's view, no picking of files, and
    /// not where the library takes the tree's place.
    private var showsFileTreeFilter: Bool {
        workspace.store != nil && panel == .files && workspace.sidebarSearch.query.isEmpty && shownPluginView == nil
            && workspace.pickedSidebarFiles == nil && !showsLibrary && !isPhoneList
    }

    /// Not on a phone: a row of Files, Tags, Properties, Bookmarks and Calendar set ways of finding notes beside views of them,
    /// so the bookmarks are above the files, and the others in the ••• menu, Tags and Properties in the search too (2026-12-24).
    private var showsPanelPicker: Bool {
        !isPhoneList && workspace.store != nil && availablePanels.count + workspace.communityPlugins.sidebarViews.count > 1
    }

    /// On the Mac the shown panel's options (•••) are in the row of the panels (`SidebarPanelOptionsMenu`).
    private var showsOptionsBesidePanels: Bool { DocumentToolbarLayout.Toolbar.current == .mac && workspace.store != nil }

    /// Bookmark This Search, nil while the Bookmarks core plugin is off or the search is bookmarked already.
    private var bookmarkSearchAction: (() -> Void)? {
        let query = workspace.sidebarSearch.query
        guard workspace.preferences.isEnabled(.bookmarks),
              workspace.bookmarks.searchBookmark(for: query.trimmingCharacters(in: .whitespaces)) == nil else { return nil }
        return { Task { await workspace.bookmarkSearch(query) } }
    }

    /// Whether the panels are the Mac's navigator bar (`SidebarNavigatorBar`) rather than a segmented control.
    private var showsNavigatorBar: Bool { showsOptionsBesidePanels }

    private var panelOptionsMenu: some View {
        SidebarPanelOptionsMenu(panel: panel) {
            if isPhoneList, panel == .files { phoneMenuLists }
            SidebarPanelMenu(panel: panel, overview: overview, showNewItemPicker: isPhoneList ? { newItemPickerRequest += 1 } : nil,
                             showToday: showCalendarToday) {
                if isPhoneList, workspace.preferences.isEnabled(.bookmarks) {
                    // The bookmarks above the files have no menu of their own.
                    Button("New Bookmark Group…", systemImage: "rectangle.stack.badge.plus") { overview.askForNewBookmarkGroup() }
                }
                FileExplorerMenuItems(workspace: workspace, listsSortOrdersInPlace: isPhoneList, offersSelect: offersSelect)
            }
        }
    }

    private var phoneMenuLists: some View {
        FileListPhoneMenuLists(panels: SidebarPanel.reachedFromMenu(among: availablePanels, listsBookmarksAboveFiles: hasBookmarksAboveFiles),
                               pluginViews: workspace.communityPlugins.sidebarViews, showPanel: { panel in workspace.showSidebarPanel(panel) },
                               showPluginView: { view in workspace.showPluginViewInSidebar(view.id) })
    }

    private var panelTabs: [SidebarNavigatorTab<SidebarChoice>] {
        availablePanels.map { panel in SidebarNavigatorTab(choice: .panel(panel), title: panel.title, systemImage: panel.systemImage) }
            + pickerPluginViews.map { view in
                SidebarNavigatorTab(choice: .pluginView(view.id), title: view.title, systemImage: view.systemImage)
            }
    }

    private var panelPicker: some View {
        Picker("Sidebar", selection: pickerChoice) {
            ForEach(availablePanels) { panel in Label(panel.title, systemImage: panel.systemImage).help(panel.title).tag(SidebarChoice.panel(panel)) }
            ForEach(pickerPluginViews) { view in
                Label(view.title, systemImage: view.systemImage).help(view.title).tag(SidebarChoice.pluginView(view.id))
            }
        }
        .pickerStyle(.segmented)
        // Symbols, which fit five panels in a narrow sidebar where their names were cut off; VoiceOver
        // reads the names, and the Mac's tooltips show them. The Mac otherwise writes the picker's own name, "Sidebar", before it.
        .labelStyle(.iconOnly)
        .labelsHidden()
    }

    private var isCompactWidth: Bool { horizontalSizeClass == .compact }
    /// The Undo bar and the index's progress line at the bottom (the iPhone's and the iPad's), and Select with one Undo (the iPad's).
    private var showsFileStatusBars: Bool { SettingsDevice.current.showsFileUndoBar }
    private var offersSelect: Bool { showsFileStatusBars && !isPhoneList }
    /// The buttons at the end of a phone's bar, beside the vault's name.
    private var phoneBarTrailingButtonCount: Int {
        workspace.store == nil ? 0 : 1 + (workspace.preferences.isEnabled(.graph) ? 1 : 0)
    }
    /// Graph View in the sidebar's bar, but beside a list shown in place of a phone's files, whose name needs the room.
    private var showsGraphButton: Bool {
        SettingsDevice.current != .mac && phonePage == nil && workspace.preferences.isEnabled(.graph)
    }
    /// The list a phone shows in place of its files, whose bar leads back to them; nil while the files show.
    private var phonePage: FileListPhonePage? {
        guard isPhoneList, workspace.store != nil else { return nil }
        let listTitle = shownPluginView?.title ?? (panel == .files ? nil : panel.title)
        let openedPropertyName = shownPluginView == nil && panel == .properties ? overview.openedProperty?.key : nil
        return FileListPhonePage(listTitle: listTitle, openedPropertyName: openedPropertyName, isSearching: !workspace.sidebarSearch.query.isEmpty,
                                 filesTitle: isLibraryChosen ? LibraryPresentation.library.title : SidebarPanel.files.title)
    }
    /// Whether the library takes the place of a phone's files.
    private var isLibraryChosen: Bool { workspace.preferences.library.presentation == .library }
    /// Whether a phone lists the bookmarks above its files. In the library, which has no rows, they are a list of their own.
    private var hasBookmarksAboveFiles: Bool { isPhoneList && !isLibraryChosen && workspace.preferences.isEnabled(.bookmarks) }
    private var listsBookmarksAboveFiles: Bool {
        hasBookmarksAboveFiles && workspace.pickedSidebarFiles == nil && (areBookmarksAskedFor || !workspace.bookmarks.items.isEmpty)
    }
    private var fileListReturnState: FileListReturnState {
        workspace.fileListReturnState(bookmarksRequest: bookmarksRequest, listsBookmarks: listsBookmarksAboveFiles)
    }
    /// An iPhone's list, with its search field and New Note at the bottom (`FileListPhoneBottomBar`); not an iPad window
    /// as narrow as a phone, nor the sidebar beside the documents on iPhone Duo's open display, whose column is narrow too.
    private var isPhoneList: Bool { isWindowCompact && PencilToolbarStyle.isPhone }
    /// The sidebar of iPhone Duo's open display.
    private var isBesideDocumentsOnPhone: Bool { !isWindowCompact && PencilToolbarStyle.isPhone }
    /// What the search field takes of the bar above it there, measured in the simulator (iOS 27.2).
    private static let roomUnderVaultNameOnPhone: CGFloat = 16
    /// Where the sidebar's bar puts Graph View, New and •••: at its start on the iPad, in line with the search field under it
    /// and away from Hide Sidebar at its end (2026-12-15: at the end, the capsule left the bar's start empty, "like there's a
    /// bubble that you just want to put something there"); at the end on a phone, after the vault's name, and on the Mac.
    private var sidebarButtonsPlacement: ToolbarItemPlacement {
        #if canImport(UIKit)
        isPhoneList ? .primaryAction : .topBarLeading
        #else
        .primaryAction
        #endif
    }
    /// Settings beside the vault's name at the bottom of the iPad's sidebar; the Mac's is in the app menu, the phone's in its bar.
    private var settingsBesideVaultName: (() -> Void)? {
        #if canImport(UIKit)
        vaultSwitcherPlace.holdsSettings ? { showsSettings = true } : nil
        #else
        nil
        #endif
    }
    /// The phone's bar title, or the bottom of the sidebar.
    private var vaultSwitcherPlace: VaultSwitcherPlace { .of(isCompactWidth: isWindowCompact, isPhone: PencilToolbarStyle.isPhone) }

    /// Whether the sidebar's buttons are in the window's toolbar. A hidden sidebar keeps its part of the Mac's toolbar,
    /// which AppKit squeezes beside the window's buttons and empties into the overflow menu (») however wide the window,
    /// the sidebar's own toggle with it; the documents' toolbar shows Graph View then (`DocumentsToolbarNewAndGraphButtons`).
    private var showsToolbarButtons: Bool {
        #if os(macOS)
        isSidebarBesideDocuments
        #else
        true
        #endif
    }

    private var newItemActions: NewItemActions { workspace.newItemActions(creation: $creation) }

    #if canImport(UIKit)
    /// The New picker of the phone's list, opened from ••• › New…: its button left the top bar, where it was a second New
    /// beside the New Note at the bottom (iPhone review, 2026-12-02). The button is not drawn; it holds the picker and the
    /// choosers its entries open.
    private var phoneNewItemPicker: some View {
        NewItemButton(firstKind: workspace.preferences.library.firstCreatedKind, isEnabled: workspace.preferences.isEnabled,
                      actions: newItemActions, pickerRequest: newItemPickerRequest) { Color.clear.frame(width: 1, height: 1) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
    #endif

    /// The chosen list, or a community plugin's view, which fills the sidebar below the picker
    /// (a search shows its results instead).
    @ViewBuilder private var sidebarContent: some View {
        if let pluginView = shownPluginView, workspace.sidebarSearch.query.isEmpty, workspace.store != nil {
            CommunityPluginViewContent(host: workspace.communityPlugins, viewIdentifier: pluginView.id)
                .id(pluginView.id)
        } else {
            sidebarList
        }
    }

    private var sidebarList: some View {
        Group {
            #if os(macOS)
            if showsNativeFileTree {
                MacFileTree(workspace: workspace, typography: typography, fileToReveal: $fileToReveal) { kind, directory in
                    creation = workspace.creationSheet(kind, in: directory)
                }
            } else {
                swiftUIList
            }
            #else
            if let library, showsLibrary {
                let requestCreation = { (kind: CreationKind, directory: VaultPath?) in creation = workspace.creationSheet(kind, in: directory) }
                // The document shows once the file is open, as from the list, so a phone does not slide in the note it
                // had before and swap it for the new one after the slide.
                LibraryView(library: library, vault: workspace.libraryVault,
                            actions: workspace.libraryActions(openFile: { path in Task { await workspace.open(path); showDocument() } },
                                                              requestCreation: requestCreation),
                            entries: workspace.libraryEntryPresentation { kind, directory in requestCreation(kind, directory) })
            } else {
                swiftUIList
            }
            #endif
        }
        .modifier(FileTreeFilterLoading(
            filter: workspace.fileTreeContents.filter, isTreeShown: showsFileTreeFilter,
            namesVersion: "\(workspace.currentVaultIdentifier?.uuidString ?? "")|\(workspace.structureVersion)|\(workspace.directoryVersion)",
            fileEntries: { [index = workspace.index] in try await index?.fileEntries() ?? [] },
            listedEntries: { [workspace] in workspace.rootEntries + workspace.fileTreeContents.listedEntries }, vaultRoot: workspace.folderAccess?.root,
            sortOrder: workspace.vaultSettings.fileSortOrder, revealFolder: { folder in workspace.revealFolder(folder) }))
        .modifier(FileTreeFilterLoading(
            filter: workspace.fileTreeContents.searchNameFilter, isTreeShown: false,
            namesVersion: "\(workspace.currentVaultIdentifier?.uuidString ?? "")|\(workspace.structureVersion)|\(workspace.directoryVersion)",
            fileEntries: { [index = workspace.index] in try await index?.fileEntries() ?? [] },
            listedEntries: { [workspace] in workspace.rootEntries + workspace.fileTreeContents.listedEntries }, vaultRoot: workspace.folderAccess?.root,
            sortOrder: workspace.vaultSettings.fileSortOrder, revealFolder: { _ in }))
        // Folders expanded in one vault must not stay expanded, with stale contents, in the next.
        .id(workspace.currentVaultIdentifier)
    }

    /// On a phone the sidebar is the whole screen, so the library takes the file list's place;
    /// a wider window shows it in an empty tab instead.
    private var showsLibrary: Bool {
        isWindowCompact && workspace.preferences.library.presentation == .library && workspace.store != nil
            && workspace.sidebarSearch.query.isEmpty && panel == .files && workspace.pickedSidebarFiles == nil
    }

    #if os(macOS)
    /// The file tree is AppKit's outline view on the Mac (`MacFileTree`); picking several
    /// files, search results and the other panels stay lists.
    private var showsNativeFileTree: Bool {
        workspace.store != nil && workspace.sidebarSearch.query.isEmpty && panel == .files
            && workspace.pickedSidebarFiles == nil && !workspace.rootEntries.isEmpty
    }
    #endif

    private var swiftUIList: some View {
        Group {
            if let pickedFiles = workspace.pickedSidebarFiles, workspace.sidebarSearch.query.isEmpty, panel == .files {
                // Picking several files for plugins' actions, as Obsidian's file explorer does
                // with several files selected.
                List(selection: Binding(get: { pickedFiles }, set: { newSelection in workspace.pickedSidebarFiles = newSelection })) { listContent }
                    #if canImport(UIKit)
                    .environment(\.editMode, .constant(.active))
                    #endif
                    .sidebarBar(edge: .bottom, spacing: nil) {
                        pickingBar(pickedFiles: pickedFiles, offersFileActions: offersSelect)
                    }
            } else {
                openingList
            }
        }
        .task { await workspace.fileTreeContents.follow(rootEntries: { workspace.rootEntries }, expandedFolders: { workspace.expandedFolders }) }
        // The sidebar style beside a document; on a phone, where it draws a card of rows
        // with separators, a plain list in the page's color, as Obsidian mobile's explorer.
        .modifier(VaultSidebarListStyle(isCompactWidth: isCompactWidth, joinsSections: panel == .files && workspace.sidebarSearch.query.isEmpty))
        // Denser than the system's sidebar on a touch screen, as Obsidian's file explorer, with room for a finger; the Mac takes
        // the system's sidebar row size, as its AppKit file tree does.
        .environment(\.defaultMinListRowHeight, FileTreeMetrics.rowHeight(for: horizontalSizeClass))
        // Dropping on the list outside any folder or file moves the item to the vault's root;
        // a file from another app (Files, Photos, Safari, Mail) is copied there.
        .modifier(LibraryDropDestination(folder: .root, actions: LibraryDropActions(receive: workspace.receiveDrop), isTargeted: $isRootDropTargeted))
        .overlay { FileListRootDropRing(isListTargeted: isRootDropTargeted, contents: workspace.fileTreeContents) }
    }

    /// The file list as it usually is: picking a file opens it.
    private var openingList: some View {
        List(selection: Binding(get: { isDocumentColumnInFront ? workspace.selection : nil }, set: { newSelection in
            // The file already open shows at once. Another one shows when it is loaded and
            // becomes the selection (`GraphiteRootView`), so a phone does not slide in the
            // note it had before and swap it for the new one after the slide.
            if let newSelection, newSelection == workspace.selection { showDocument() }
            if newSelection != nil { workspace.fileTreeContents.revealedFolder = nil }
            if let newSelection, newSelection != workspace.selection {
                #if canImport(UIKit)
                // The search field keeps its results but lets go of the keyboard, or focus
                // would later pass to the note and scroll it to its end.
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                #endif
                workspace.recordSearch(workspace.sidebarSearch.query)
                workspace.openFromFileList(newSelection)
            }
        })) { listContent }
        .modifier(workspace.fileTreeRowNamingList(showsTree: panel == .files))
        .modifier(FileListPullDown(isEnabled: isCompactWidth && panel == .files && workspace.sidebarSearch.query.isEmpty && workspace.store != nil,
                                   actions: FileListPullDownActions(search: { workspace.searchFocusRequest += 1 },
                                                                    newNote: { workspace.beginNewNote(creation: $creation) })))
        .modifier(FileUndoBarLeavesOnScroll(isEnabled: showsFileStatusBars, model: workspace.fileUndo))
    }

    @ViewBuilder private var listContent: some View {
            if workspace.store == nil && vaultNameBeingRestored != nil {
                // The window's vault is reopening at launch: its root is listed next.
                ProgressView().frame(maxWidth: .infinity)
            } else if workspace.store == nil {
                Text("Open a vault to see its files here.").foregroundStyle(.secondary).wrappingInList()
            } else if !workspace.sidebarSearch.query.isEmpty {
                SearchNameMatchesSection(filter: workspace.fileTreeContents.searchNameFilter, displayName: workspace.preferences.displayName(for:),
                                         revealFolder: workspace.revealFolder)
                searchResults

            } else if panel == .tags {
                VaultTagsList(workspace: workspace, overview: overview)
            } else if panel == .properties {
                switch PropertiesTabContent(openedProperty: overview.openedProperty, isPhone: isPhoneList) {
                case .properties: VaultPropertiesList(workspace: workspace, overview: overview, opensValues: isPhoneList)
                case .values(let property):
                    VaultPropertyValuesList(property: property, valuesVersion: "\(workspace.structureVersion)|\(workspace.indexVersion)",
                                            loadValues: workspace.propertyValueTallies, showNotes: workspace.searchForPropertyValue)
                }
            } else if panel == .bookmarks {
                VaultBookmarksList(workspace: workspace, overview: overview)
            } else if panel == .calendar {
                CalendarPanel(model: calendarPanel, actions: workspace.calendarPanelActions(),
                              filesVersion: "\(workspace.currentVaultIdentifier?.uuidString ?? "")|\(workspace.structureVersion)")
            } else if !workspace.hasListedRoot {
                // The vault is open and its documents show; its root is being listed.
                ProgressView().frame(maxWidth: .infinity)
            } else if workspace.rootEntries.isEmpty {
                if isCompactWidth {
                    PhoneEmptyVaultRow { workspace.beginNewNote(creation: $creation) }
                } else {
                    EmptyVaultText(store: workspace.store, listingVersion: workspace.structureVersion)
                }
            } else {
                if listsBookmarksAboveFiles {
                    FileListPhoneBookmarks(bookmarks: workspace.bookmarks.items, areAskedFor: $areBookmarksAskedFor) { bookmarks, expandedGroups in
                        BookmarkRows(bookmarks: bookmarks, fileListDepth: 1, workspace: workspace, overview: overview, expandedGroups: expandedGroups)
                    }
                }
                FileTreeRows(workspace: workspace) { kind, directory in creation = workspace.creationSheet(kind, in: directory) }
            }
    }

    @ViewBuilder private var searchResults: some View {
        Section {
            // Folders that `folder:` found lead, as results of their own.
            ForEach(workspace.sidebarSearch.results.filter { result in result.kind == .folder }) { result in folderResult(result.path) }
            ForEach(workspace.sidebarSearch.results.filter { result in result.kind == .file }) { result in
                SearchResultRow(result: result, workspace: workspace).rowHoverHighlight()
                    .tag(result.path)
                    .contextMenu { FileOpenMenuItems(actions: workspace.listedFileMenuActions(for: result.path)) }
                    .onAppear {
                        // More results load as the list reaches its end.
                        if result.path == workspace.sidebarSearch.results.last?.path { Task { await workspace.loadMoreSearchResults() } }
                    }
            }
            if workspace.sidebarSearch.results.isEmpty {
                SidebarSearchEmptyContent(state: .state(queryProblem: workspace.sidebarSearch.queryProblem,
                                                        isSearching: searchedQuery != workspace.sidebarSearch.query,
                                                        isIndexUsable: workspace.isIndexUsable),
                                          query: workspace.sidebarSearch.query, usesPhoneLayout: isCompactWidth,
                                          nameFilter: workspace.fileTreeContents.searchNameFilter) { workspace.sidebarSearch.query = $0 }
            }
            if workspace.sidebarSearch.isLoadingMore {
                ProgressView().frame(maxWidth: .infinity)
            }
        } header: {
            HStack {
                Text("In Notes")
                Spacer()
                SearchSortMenu(sortOrder: Binding(get: { workspace.preferences.searchSortOrder }, set: { sortOrder in
                    workspace.preferences.searchSortOrder = sortOrder
                    Task { await workspace.search() }
                }), bookmarkSearch: bookmarkSearchAction)
            }
        }
    }

    /// A folder `folder:` found: choosing it reveals it in the file tree; its menu is the folder's menu in the tree.
    private func folderResult(_ folder: VaultPath) -> some View {
        FolderSearchResultRow(folder: folder) {
            // The field gives up the keyboard, whose suggestions covered the folder shown in the tree (HUNT-335).
            isSearchFocused = false
            workspace.revealFolder(folder)
        } menu: {
            VaultEntryMenu(entry: VaultEntry(path: folder, isDirectory: true, size: 0, modified: .distantPast), workspace: workspace,
                           requestCreation: { kind, directory in creation = workspace.creationSheet(kind, in: directory) },
                           actionWillRun: workspace.takeKeyboardFromNote(forUndoOf:))
        }
    }

    /// The vault's tags after `tag:`, its property names after `[`, and a property's values after `[name:`.
    private func findVaultSearchSuggestions(for query: String) async {
        guard let completion = SearchTermCompletion(query: query) else { vaultSearchSuggestions = []; return }
        let suggestions = workspace.propertySuggestions
        let found = switch completion {
        case .tag(let tagQuery): await suggestions.values(of: "tags", matching: tagQuery, leavingOut: [])
        case .propertyName(let nameQuery): await suggestions.names(matching: nameQuery, leavingOut: [])
        case .propertyValue(let name, let valueQuery): await suggestions.values(of: name, matching: valueQuery, leavingOut: [])
        }
        guard workspace.sidebarSearch.query == query else { return }
        vaultSearchSuggestions = Array(found.prefix(PropertySuggestionState.maximumShownCount))
    }

    /// Obsidian's search operators, offered while the query does not use one yet, and the vault's tags, names and values
    /// while a `tag:` or `[` term is typed; on a phone Tags, Properties and the recent searches before anything is typed, and the
    /// operators one tap away.
    private var searchSuggestions: SidebarSearchSuggestionList {
        let offeredPanels = isPhoneList && workspace.store != nil
            ? SidebarPanel.reachedFromSearch(among: availablePanels, listsBookmarksAboveFiles: hasBookmarksAboveFiles) : []
        return SidebarSearchSuggestionList(query: workspace.sidebarSearch.query, recentSearches: workspace.recentSearches,
                                           vaultSuggestions: vaultSearchSuggestions,
                                           vaultCompletion: SearchTermCompletion(query: workspace.sidebarSearch.query),
                                           usesPhoneLayout: isCompactWidth, isOperatorListOpen: isSearchOperatorListOpen, offeredPanels: offeredPanels,
                                           showPanel: { panel in
                                               searchOpening.choose(clock: workspace.clock) { isSearchFocused = false; workspace.showSidebarPanel(panel) }
                                           }, clearRecentSearches: { workspace.recentSearches = RecentSearches() })
    }
}

/// What an open search runs again for: a change of the index, once the query typed was answered.
struct SearchFollowingChanges: Equatable {
    let query: String
    let searchedQuery: String
    let indexVersion: Int

    /// How long the vault rests before an open search runs again, so a scan or an import runs it once at its end. Every save while
    /// typing changes the index: a search that takes long in a large vault waits longer, for the typing to end.
    static func pause(afterSearchLasting duration: Duration) -> Duration { max(.milliseconds(300), duration * 5) }
}

/// The order of the search's results, chosen from a symbol in the results' header, and Bookmark This Search.
private struct SearchSortMenu: View {
    @Binding var sortOrder: SearchSortOrder
    let bookmarkSearch: (() -> Void)?

    var body: some View {
        Menu {
            Picker("Sort", selection: $sortOrder) {
                ForEach(SearchSortOrder.allCases) { sortOrder in Text(sortOrder.title).tag(sortOrder) }
            }
            if let bookmarkSearch {
                Button("Bookmark This Search", systemImage: "bookmark", action: bookmarkSearch)
            }
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down").labelStyle(.iconOnly)
        }
        // A borderless symbol, as ••• beside the panels: the Mac drew a pop-up capsule wider than the header's room.
        .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).fixedSize()
        .help("Sort").textCase(nil)
    }
}

/// A search result: the file, then the lines that matched, each opening the note there.
private struct SearchResultRow: View {
    let result: SearchResult
    @Bindable var workspace: WorkspaceModel
    @Environment(\.accent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                // Named by file, as in Obsidian's search; the index title is often just the first heading.
                Text(workspace.preferences.displayName(for: result.path)).lineLimit(1).interfaceFont(.body)
                Spacer(minLength: 4)
                if result.matchCount > 0 {
                    Text(result.matchCount.formatted()).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        .accessibilityLabel(result.matchCount == 1 ? "1 matching line" : "\(result.matchCount) matching lines")
                }
            }
            if !result.path.parent.rawValue.isEmpty {
                Text(result.path.parent.rawValue).interfaceFont(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            ForEach(result.matches, id: \.self) { match in
                Button { workspace.recordSearch(workspace.sidebarSearch.query); Task { await workspace.open(result.path, at: match) } } label: {
                    // A plain color: `.secondary` would derive from the button's accent tint.
                    Text(highlightedExcerpt(match))
                        .interfaceFont(.caption).foregroundStyle(Color.secondary).lineLimit(3)
                        // A Mac button centres the lines of its label.
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .matchingLineBackground()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityHint("Opens the note at this line")
            }
            if result.matchCount > result.matches.count {
                Text("\((result.matchCount - result.matches.count).formatted()) more in this note").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    /// The line reads as text, as the phone's backlinks do (`readableExcerpt`): its Markdown, a property's quotes and a
    /// picture's size showed around the match (second persona review, 2026-12-11). The Mac showed the line as written,
    /// as Obsidian's search does, until 2026-12-12, a "# " or "> " before the words the iPhone shows plain.
    private func highlightedExcerpt(_ match: SearchMatch) -> AttributedString {
        match.readableExcerpt().highlightedExcerpt(accent: accent)
    }
}

// MARK: Files and folders

/// The vault's file tree as one row per file or folder shown, an expanded folder's contents
/// following it.
///
/// Each row is a single view (`FileTreeItemRow`, `.equatable()`), whatever it shows, so the list finds a row by its
/// position at once and makes only the rows on screen. Without it a row's view count is known only once the row is made:
/// the Mac's outline view, which looks up every row each time it inserts rows, made all the rows before each one, and a
/// vault of 24,680 files at its root kept the main thread busy for minutes and never showed (measured 2026-10-15). On the
/// iPhone and the iPad the choice between a file and a name field stood here, outside the row, until 2026-12-23: each letter
/// in the filter over 30,000 files made or let go every row and held the screen for 0.8 to 2 seconds. No `if` or `switch`
/// belongs around a row here. The wrapper hides every list trait set inside it, so the selection tag, insets, separator and
/// background are set here, outside it, and so is the Mac's drag: inside it, the drag kept a click from selecting a file.
private struct FileTreeRows: View, Equatable {
    let workspace: WorkspaceModel
    let requestCreation: (CreationKind, VaultPath) -> Void
    @Environment(\.accent) private var accent
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Owned by the workspace, so tapping a folder redraws only what `rows` changes, and this
    /// view reads nothing but `rows`.
    private var contents: FileTreeContents { workspace.fileTreeContents }
    private var naming: FileTreeRowNaming { contents.rowNaming }

    /// The tree is the same as long as its workspace is: `requestCreation` is a new closure
    /// each time the sidebar is drawn but always sets the same binding, and what the tree
    /// reads from the workspace is tracked by Observation. Without this, each redraw of the
    /// sidebar, as opening a note causes, rebuilt every row: 1.4 s of the main thread with
    /// 24,712 rows on the Mac, where the outline view keeps them all (measured 2026-10-16).
    nonisolated static func ==(leftTree: FileTreeRows, rightTree: FileTreeRows) -> Bool {
        leftTree.workspace === rightTree.workspace
    }

    private var shownItems: [FileTreeListItem] {
        let rows = contents.shownRows
        var items = rows.map(FileTreeListItem.entry)
        if let field = naming.field, case .newItem(let kind, let folder) = field.subject,
           let place = FileTreeRowNaming.newItemPlace(in: rows, folder: folder, isFolder: kind == .folder) {
            items.insert(.newItemField(field, depth: place.depth), at: place.index)
        }
        return items
    }

    var body: some View {
        let shownItems = shownItems
        #if os(macOS)
        ForEach(shownItems) { item in row(of: item) }
        #else
        // In blocks, so that a turn of a list scrolled far down does not count every row above the screen (`FileTreeRowBlock`).
        ForEach(FileTreeRowBlock.blocks(of: shownItems)) { block in
            Section { ForEach(block.rows) { item in row(of: item) } }
                .listSectionSeparator(.hidden)
        }
        #endif
        // A phone's filter that matched no name: once the names are read, not while they are.
        if shownItems.isEmpty, horizontalSizeClass == .compact, contents.filter.isFiltering, contents.filter.result != nil {
            PhoneNoNameMatchesRow(filterText: contents.filter.text) { [workspace] in
                let words = workspace.fileTreeContents.filter.text.trimmingCharacters(in: .whitespaces)
                workspace.fileTreeContents.filter.text = ""
                workspace.sidebarSearch.query = words
            }
        }
    }

    /// One view for every item: what depends on the item is a value here, or a choice inside `FileTreeItemRow`.
    private func row(of item: FileTreeListItem) -> some View {
        contents.listMadeRow()
        let entry = naming.field?.renamedPath == item.entry?.path ? nil : item.entry // Nil for a row that is a name field.
        let path = entry?.path ?? .root // The root has no row, so a name field is never the file selected.
        return FileTreeItemRow(item: item, naming: naming, entryRow: { row in
            VaultEntryRow(entry: row.entry, depth: row.depth, workspace: workspace, contents: contents, requestCreation: requestCreation)
        })
            .equatable()
            // Only files can be selected; a folder just folds.
            .tag(path)
            .selectionDisabled(entry?.isDirectory ?? true)
            .fileTreeRow()
            .listRowBackground(rowBackground(of: entry?.path))
            .modifier(FileRowSwipeActions(isEnabled: entry != nil && FileRowSwipePlan.isOffered(on: SettingsDevice.current),
                                          isBookmarked: { [workspace] in
                                              workspace.preferences.isEnabled(.bookmarks) ? workspace.isBookmarked(path) : nil
                                          },
                                          perform: { [workspace] action in workspace.perform(action, on: path, fromFileList: true) }))
            #if os(macOS)
            .draggableVaultEntry(item.entry ?? VaultEntry(path: path, isDirectory: true, size: 0, modified: .distantPast),
                                 inVault: workspace.currentVaultIdentifier, atRoot: workspace.folderAccess?.root) {
                item.entry.map { entry in VaultItemDragPreview(entry: entry, name: workspace.preferences.displayName(for: entry.path)) }
            }
            #endif
    }

    /// The folder a drag is over, or a folder revealed, which is marked as a selected row is.
    private func rowBackground(of path: VaultPath?) -> (some View)? {
        let isMarked = path != nil && (contents.dropTargetFolder == path || contents.revealedFolder == path)
        return isMarked ? RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius).fill(accent.opacity(0.18)) : nil
    }
}

/// A row of the tree, or the field naming a new item in a row of its folder.
private enum FileTreeListItem: Identifiable, Equatable {
    case entry(FileTreeRow)
    case newItemField(FileTreeRowNaming.Field, depth: Int)

    var id: String {
        switch self {
        case .entry(let row): row.entry.path.rawValue
        case .newItemField(let field, _): field.rowIdentifier
        }
    }

    /// The file or folder of the row; nil for a new item's field.
    var entry: VaultEntry? {
        if case .entry(let row) = self { row.entry } else { nil }
    }
}

/// What a row of the tree shows: a file or folder, or the field its name is typed in. The list sees one view either way
/// (`FileTreeRows`).
private struct FileTreeItemRow: View, Equatable {
    let item: FileTreeListItem
    let naming: FileTreeRowNaming
    let entryRow: (FileTreeRow) -> VaultEntryRow

    /// As `VaultEntryRow`: rows compare by what they show; `naming` is the same object for the whole tree and tracked by
    /// Observation, and `entryRow` makes the same row for the same item.
    nonisolated static func ==(leftRow: FileTreeItemRow, rightRow: FileTreeItemRow) -> Bool { leftRow.item == rightRow.item }

    var body: some View {
        switch item {
        case .newItemField(let field, let depth): FileTreeNameFieldRow(naming: naming, field: field, depth: depth)
        case .entry(let row):
            if let field = naming.field, field.renamedPath == row.entry.path {
                FileTreeNameFieldRow(naming: naming, field: field, depth: row.depth)
            } else {
                #if os(macOS)
                entryRow(row).equatable()
                #else
                // The drag is inside the row, so a name field has nothing to drag; the list lifts its row all the same.
                entryRow(row).draggedOutOfTheList
                #endif
            }
        }
    }
}

/// A file or folder of the file tree, as Obsidian's file explorer draws one: the name alone,
/// a folder marked by the chevron before it, a level of nesting by an indent and a faint
/// guide line, and a file's extension muted after its name. A folder's row lists its
/// contents when it expands; `FileTreeRows` shows them as rows of their own.
private struct VaultEntryRow: View, Equatable {
    let entry: VaultEntry
    /// How deep in the vault the row is: 0 at its root.
    var depth = 0
    @Bindable var workspace: WorkspaceModel
    let contents: FileTreeContents
    let requestCreation: (CreationKind, VaultPath) -> Void
    @Environment(\.accent) private var accent
    @Environment(\.noteIcons) private var noteIcons
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A phone's rows carry an icon before the name, and mark the note that is open (`FileTreeRowIcon`).
    private var isCompactList: Bool { horizontalSizeClass == .compact }

    /// Rows compare by their entry and depth alone, so an update of the list does not rebuild
    /// every row: `requestCreation` is a new closure each time but always sets the same
    /// binding, `contents` is the same object for the whole tree, and what a row reads from
    /// the workspace or `contents` is tracked by Observation on its own.
    nonisolated static func ==(leftRow: VaultEntryRow, rightRow: VaultEntryRow) -> Bool {
        leftRow.entry == rightRow.entry && leftRow.depth == rightRow.depth
    }

    #if !os(macOS)
    /// The row, updated only when what it shows changes, with its file or folder to drag out of the list.
    var draggedOutOfTheList: some View {
        equatable().draggableVaultEntry(entry, inVault: workspace.currentVaultIdentifier, atRoot: workspace.folderAccess?.root) {
            VaultItemDragPreview(entry: entry, name: workspace.preferences.displayName(for: entry.path))
        }
    }
    #endif

    /// The folder's expansion: the filter's own while it filters, so the tree's comes back as it was.
    private var isExpanded: Binding<Bool> {
        Binding(get: { filter.isFiltering ? filter.expandedFolders.contains(entry.path) : workspace.expandedFolders.contains(entry.path) }, set: { expands in
            contents.revealedFolder = nil
            if filter.isFiltering { return filter.setExpanded(entry.path, expands) }
            if expands { workspace.expandedFolders.insert(entry.path) } else { workspace.expandedFolders.remove(entry.path) }
        })
    }

    private var filter: FileTreeFilter { contents.filter }

    /// A name with the part the filter matched marked.
    private func title(_ name: String) -> Text {
        guard filter.isFiltering else { return Text(name) }
        return Text(FileTreeFilterHighlight.highlighted(name, matching: filter.text, accent: accent))
    }

    private var isDropTargeted: Bool { contents.dropTargetFolder == entry.path }

    var body: some View {
        if entry.isDirectory {
            folderRow
        } else {
            fileRow
        }
    }

    private var folderRow: some View {
        // A folder is never opened as a document: tapping its name folds it, as in Obsidian.
        Button { withAnimation(GraphiteMotion.animation(for: .control)) { isExpanded.wrappedValue.toggle() } } label: {
            FileTreeRowLabel(depth: depth) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    // An icon reads at 3:1 (WCAG 1.4.11); the tertiary grey was 1.8:1 on white (2026-12-04).
                    .foregroundStyle(isDropTargeted ? AnyShapeStyle(accent) : AnyShapeStyle(GraphiteChrome.explanatoryText))
                    .rotationEffect(.degrees(isExpanded.wrappedValue ? 90 : 0))
            } title: {
                HStack(alignment: FileTreeRowLabel<EmptyView, EmptyView>.rowAlignment(at: dynamicTypeSize), spacing: 8) {
                    if isCompactList { FileTreeRowIcon(symbol: entry.listSymbol, isFolder: true) }
                    title(entry.path.name).lineLimit(FileTreeRowLabel<EmptyView, EmptyView>.nameLineLimit(at: dynamicTypeSize))
                }
            }
        }
        .buttonStyle(.plain)
        .modifier(FolderRowAccessibility(name: entry.path.name, isExpanded: isExpanded.wrappedValue) {
            withAnimation(GraphiteMotion.animation(for: .control)) { isExpanded.wrappedValue.toggle() }
        })
        .contextMenu { VaultEntryMenu(entry: entry, workspace: workspace, requestCreation: requestCreation) }
        .modifier(FolderRowDrops(folder: entry.path, receive: workspace.receiveDrop, clock: workspace.clock, contents: contents, isExpanded: isExpanded))
        // Lists again once the filter is cleared, for a folder opened while filtering, which listed nothing.
        .task(id: "\(isExpanded.wrappedValue)-\(filter.isFiltering)-\(workspace.directoryVersion)-\(workspace.folderListingVersions[entry.path] ?? 0)-\(workspace.vaultSettings.fileSortOrder.rawValue)") {
            // While filtering, a folder shows what the vault's names hold (`FileTreeNameIndex`): nothing is listed.
            guard isExpanded.wrappedValue, !filter.isFiltering, let store = workspace.store else { return }
            do {
                let listedChildren = try await workspace.childrenForFileList(of: entry.path, in: store, sortedBy: workspace.vaultSettings.fileSortOrder)
                // Every directory refresh lists the folder again; unchanged rows are left alone.
                contents.setChildren(listedChildren, of: entry.path)
                workspace.conflictVersions.check(listedFiles: listedChildren.lazy.filter { child in !child.isDirectory }.map(\.path))
            } catch {
                // A folder another app removed or renamed goes away with its parent's next
                // listing; that is not an error to report.
                guard !Task.isCancelled, workspace.isDirectory(entry.path) else { return }
                workspace.errorMessage.report(error)
            }
        }
    }

    private var fileRow: some View {
        FileTreeFileRowLabel(depth: depth, listSymbol: entry.listSymbol, noteIcon: noteIcons?.icon(of: entry.path), isCompactList: isCompactList) {
            HStack(spacing: 0) {
                title(entry.path.stem).lineLimit(FileTreeRowLabel<EmptyView, EmptyView>.nameLineLimit(at: dynamicTypeSize))
                if let extensionSuffix {
                    title(extensionSuffix).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                }
            }
        } trailing: {
            if workspace.conflictVersions.conflictedPaths.contains(entry.path) { ConflictVersionsMarker() }
        }
        .modifier(OpenNoteMark(isEnabled: isCompactList, isOpen: { [workspace, path = entry.path] in
            workspace.selection == path || workspace.fileBeingOpened == path
        }))
        .onAppear { workspace.conflictVersions.checkRowShown(entry.path) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(workspace.preferences.displayName(for: entry.path))
        .modifier(FileRowContextMenu(entry: entry, displayName: workspace.preferences.displayName(for: entry.path),
                                     menu: VaultEntryMenu(entry: entry, workspace: workspace, requestCreation: requestCreation),
                                     reading: { [workspace] dynamicTypeSize in workspace.linkPreviewReading(at: dynamicTypeSize) }))
        .modifier(FileRowDrops(file: entry.path, receive: workspace.receiveDrop, contents: contents))
    }

    /// The extension after the name, muted so the name reads first: always for files other
    /// than notes, which tells a lecture's note from its slides, and for notes where Settings
    /// shows extensions.
    private var extensionSuffix: String? {
        let fileExtension = (entry.path.name as NSString).pathExtension
        guard !fileExtension.isEmpty else { return nil }
        if entry.kind == .markdown && !workspace.preferences.showsFileExtensions { return nil }
        return "." + fileExtension
    }

}

/// What a file or folder looks like while it is dragged: its icon and name.
private struct VaultItemDragPreview: View {
    let entry: VaultEntry
    let name: String

    var body: some View {
        Label(name, systemImage: symbol)
            .padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    private var symbol: String {
        if entry.isDirectory { return "folder" }
        switch entry.kind {
        case .markdown: return "doc.text"
        case .pdf: return "doc.richtext"
        case .image: return "photo"
        case .media: return DocumentKind.videoFileExtensions.contains(entry.path.fileExtension) ? "film" : "waveform"
        case .base: return "tablecells"
        case .canvas: return "rectangle.3.group"
        case .other: return "doc"
        }
    }
}

/// The layout every file tree row shares: indented by its depth, with a guide line for each
/// level above it, a slot for a folder's chevron so names line up, and the title.
struct FileTreeRowLabel<Marker: View, Title: View>: View {
    let depth: Int
    @ViewBuilder var marker: Marker
    @ViewBuilder var title: Title
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    static var indentWidth: CGFloat { 14 }
    static var markerWidth: CGFloat { 16 }

    /// The lines a name may take. One up to the largest standard text size; at the accessibility sizes three, as Files
    /// and Notes wrap theirs: on one line nearly every name of the Guide ended in "…" on an iPhone ("2 Coming fro…",
    /// "Handwritin…"), and two notes read the same (persona review, 2026-12-04).
    static func nameLineLimit(at dynamicTypeSize: DynamicTypeSize) -> Int {
        dynamicTypeSize.isAccessibilitySize ? 3 : 1
    }

    /// How a row's chevron, icon and name line up. At the accessibility sizes, where a name wraps, on the name's first line:
    /// centred, the icons stood between the lines of a wrapped name (second persona review, 2026-12-11).
    static func rowAlignment(at dynamicTypeSize: DynamicTypeSize) -> VerticalAlignment {
        dynamicTypeSize.isAccessibilitySize ? .firstTextBaseline : .center
    }

    /// The room above and below a row's name. At the accessibility sizes the rows of wrapped names ran together with no space
    /// between one name's last line and the next one's first (second persona review, 2026-12-11).
    static func rowVerticalPadding(at dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 8 : 0
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: Self.rowAlignment(at: dynamicTypeSize), spacing: 4) {
            // Decoration: a folder's chevron, left alone, was read by its symbol's default name, "Forward"; the folder's row
            // says whether it is open (`FolderRowAccessibility`).
            marker.frame(width: Self.markerWidth).accessibilityHidden(true)
            // File and folder names are content, so they take the vault's interface font.
            title.interfaceFont(.body)
            Spacer(minLength: 0)
        }
        .padding(.leading, CGFloat(depth) * Self.indentWidth)
        .padding(.vertical, Self.rowVerticalPadding(at: dynamicTypeSize))
        .frame(maxWidth: .infinity, minHeight: FileTreeMetrics.rowHeight(for: horizontalSizeClass), alignment: .leading)
        .overlay(alignment: .leading) {
            // One faint line under each enclosing folder's chevron, as Obsidian draws them.
            ZStack(alignment: .leading) {
                ForEach(0..<depth, id: \.self) { level in
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 1)
                        .offset(x: CGFloat(level) * Self.indentWidth + Self.markerWidth / 2)
                }
            }
            .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }
}

/// The file tree's row height: room for a finger on a phone, denser beside a document.
@MainActor
enum FileTreeMetrics {
    static func rowHeight(for horizontalSizeClass: UserInterfaceSizeClass?) -> CGFloat {
        #if os(macOS)
        systemSidebarRowHeight
        #else
        horizontalSizeClass == .compact ? 40 : 32
        #endif
    }

    #if os(macOS)
    /// The height AppKit gives a sidebar's rows at System Settings › Appearance › Sidebar icon size (24, 32 and 40 points
    /// on macOS 27), so the Tags, search and bookmark lists match the AppKit file tree (`MacFileTree`) beside them.
    static var systemSidebarRowHeight: CGFloat {
        sidebarRowHeights[sidebarOutlineView.effectiveRowSizeStyle] ?? sidebarRowHeights[.medium] ?? 32
    }

    /// A sidebar outline view at the system's size, which tells the size the setting asks for now.
    private static let sidebarOutlineView: NSOutlineView = {
        let outlineView = NSOutlineView()
        outlineView.style = .sourceList
        outlineView.rowSizeStyle = .default
        return outlineView
    }()

    /// AppKit's sidebar row height at each size, measured once from a sidebar outline view.
    private static let sidebarRowHeights: [NSTableView.RowSizeStyle: CGFloat] = {
        let outlineView = NSOutlineView()
        outlineView.style = .sourceList
        var heights: [NSTableView.RowSizeStyle: CGFloat] = [:]
        for sizeStyle: NSTableView.RowSizeStyle in [.small, .medium, .large] {
            outlineView.rowSizeStyle = sizeStyle
            heights[sizeStyle] = outlineView.rowHeight
        }
        return heights
    }()
    #endif
}

private extension View {
    /// A file tree row reaches from top to bottom of its row, with no separator: the guide
    /// lines join from row to row, and the indent alone shows the nesting.
    func fileTreeRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10))
            .listRowSeparator(.hidden)
    }
}

extension SearchMatch {
    /// The excerpt with the matched words marked in the accent color, as search and the
    /// backlinks panel show it.
    func highlightedExcerpt(accent: Color) -> AttributedString {
        let text = NSMutableAttributedString(string: excerpt)
        let length = text.length
        for range in highlightedRanges where range.upperBound <= length {
            let highlightedRange = NSRange(location: range.lowerBound, length: range.count)
            #if canImport(UIKit)
            text.addAttribute(.foregroundColor, value: UIColor.label, range: highlightedRange)
            text.addAttribute(.backgroundColor, value: UIColor(accent).withAlphaComponent(0.22), range: highlightedRange)
            #endif
        }
        #if canImport(UIKit)
        return (try? AttributedString(text, including: \.uiKit)) ?? AttributedString(excerpt)
        #else
        // The same mark on the Mac, where the words were left unmarked until 2026-12-12.
        var marked = AttributedString(excerpt)
        for range in highlightedRanges where range.upperBound <= length {
            guard let markedRange = Range(NSRange(location: range.lowerBound, length: range.count), in: marked) else { continue }
            marked[markedRange].foregroundColor = .primary
            marked[markedRange].backgroundColor = accent.opacity(0.22)
        }
        return marked
        #endif
    }
}

/// Focuses the sidebar's search field when a search is asked for. On a phone showing the document, the field is focused
/// once the list is in front: focused while the list was out of the window, the field's presentation failed ("not in
/// the window hierarchy" on the physical iPad, 2026-11-05) and the stack went back to the note (HUNT-183).
private struct SearchFocusOnceTheListIsInFront: ViewModifier {
    let searchFocusRequest: Int
    let isWindowCompact: Bool
    let isDocumentColumnInFront: Bool
    var isSearchFocused: FocusState<Bool>.Binding
    /// A search asked for while the document was in front, waiting for the list.
    @State private var focusesSearchWhenInFront = false

    func body(content: Content) -> some View {
        content
            #if os(macOS)
            // The toolbar's field, given the keyboard by AppKit as a window opens, gives it up (`ToolbarSearchLaunchFocus`).
            .background(ToolbarSearchLaunchFocus())
            #endif
            // At first too: a search asked for while the list still waited for the window's first file (`FileListAfterFirstFile`).
            .onChange(of: searchFocusRequest, initial: true) {
                guard searchFocusRequest > 0 else { return }
                if isWindowCompact && isDocumentColumnInFront { focusesSearchWhenInFront = true } else { isSearchFocused.wrappedValue = true }
            }
            .onChange(of: isDocumentColumnInFront) { _, isDocumentInFront in
                guard !isDocumentInFront, focusesSearchWhenInFront else { return }
                focusesSearchWhenInFront = false
                isSearchFocused.wrappedValue = true
            }
    }
}
