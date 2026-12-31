/**
 * File: GraphiteRootView.swift
 * ----------------------------
 * Layer: UI
 * Description: The root view of one window: the sidebar and documents split view, the window's toolbar and phone
 *              bottom bar, palettes, sheets and full-screen viewers, and the links the window handles.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.115
 * Date: 31/12/2026
 */

import SwiftUI
import QuickLook
import GraphiteCore
import GraphiteApple

struct GraphiteRootView: View {
    @State private var workspace: WorkspaceModel
    /// What the window was opened to show, which the system keeps with it; this view keeps it
    /// at the vault it shows, so a relaunch opens the window there.
    @Binding private var windowContent: GraphiteWindowContent?
    /// The window's tabs (`WindowTabs`), which the system keeps with the window, so each
    /// window shows its own tabs again after a relaunch.
    @SceneStorage(WindowTabs.sceneStorageKey) private var keptWindowTabs: Data?
    /// False for a hosted-tests launch, which opens no vault of its own (`LaunchMode`).
    private let restoresLastVault: Bool
    /// False for a hosted-tests launch, which never opens the welcome tour by itself.
    private let presentsWelcomeTour: Bool
    /// The Mac shows Settings in its own window (`GraphiteMacScenes`).
    @State private var showsSettings = false
    /// `graphite://` links wait until the last vault has reopened.
    @State private var isVaultRestored = false
    @State private var pendingLinks: [URL] = []
    /// Whether the last vault has reopened and the links that launched Graphite, if any, have opened what they point to:
    /// What's New opens after them, over what they opened.
    @State private var isLaunchSettled = false
    @State private var opensVaultManagerAfterSettings = false
    @State private var creation: CreationRequest?
    @State private var library = LibraryModel()
    @State private var tabOverview = TabOverviewModel(clock: LiveApplicationClock())
    /// What the drawing editor's zoom out of a note is matched in (`DrawingZoomSourceMarker`).
    @Namespace private var drawingZoomNamespace
    /// The note whose title has scrolled away, for the iPhone's bar to name it (`NoteTitleInBar`).
    @State private var titleInBar = NoteTitleInBar()
    /// The person's own paper templates, which the New Notebook sheets of the window read from the environment.
    @State private var templateLibrary = TemplateLibraryModel()
    @State private var showsInspector = false
    /// Links and Outline stood beside the note as iPhone Duo was closed, and shows as a sheet since then.
    @State private var isLinksPanelNowASheet = false
    @State private var activePalette: ActivePalette?
    @State private var windowCover = WindowCover()
    @State private var columnVisibility: NavigationSplitViewVisibility
    /// On a phone the split view is one stack: the document comes first, as in Obsidian
    /// mobile, and the file list is a step back.
    @State private var preferredCompactColumn = NavigationSplitViewColumn.detail
    /// Counts the requests to bring a phone's file list to the front (`CompactFileListReveal`).
    @State private var compactFileListRequest = 0
    #if os(iOS)
    @State private var compactColumnStack = CompactColumnStack()
    #endif
    #if canImport(UIKit)
    /// The file list's picture under the phone's swipe Home (`PhoneBackSwipe`).
    @State private var phoneFileListSnapshot = PhoneFileListSnapshot()
    #endif
    /// Whether the software keyboard, or the note's keyboard toolbar alone with a hardware
    /// keyboard, is on screen.
    @State private var isKeyboardShown = false
    /// Whether the document in front needs the bottom of a phone's screen, as a PDF's docked pen palette does.
    @State private var documentNeedsPhoneBottomEdge = false
    @State private var focusMode = WorkspaceFocusMode()
    /// In automatic mode an iPad shows only the detail column when the window is taller
    /// than wide, so toggling the sidebar has to know the window's shape.
    @State private var isWindowTallerThanWide = false
    /// Whether the window's shape was measured once, after which a turn of the iPad keeps the sidebar as it was.
    @State private var hasMeasuredWindowShape = false
    /// The sidebar as the window showed it sideways, put back when an iPad turned upright turns sideways again, or iPhone Duo
    /// is opened again; nil until the window has been sideways in the mode it shows its files in.
    @State private var sidewaysColumnVisibility: NavigationSplitViewVisibility?
    /// While the window becomes wide with a note in front (`keepNoteInFrontOfFiles`).
    @State private var isNoteStayingInFront = false
    /// True until the remembered vault has opened or failed to, so the welcome screen does
    /// not flash up before the vault appears.
    @State private var isRestoringVault = true
    /// Close Window, offered by the window's scene (`WindowClosingOffer`).
    @Environment(\.windowClosing) private var windowClosing
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideBarsEdge) private var sideBarsEdge
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    /// Which window is in front, for the Settings window (`GraphiteMacScenes`).
    @Environment(FrontmostWindow.self) private var frontmostWindow: FrontmostWindow?
    @Environment(\.controlActiveState) private var controlActiveState
    #endif

    private enum ActivePalette { case quickSwitcher, commandPalette, templatePicker, newNoteTemplatePicker }

    /// A phone, or an iPad window as narrow as one. Tabs then live behind the tab button of
    /// the bottom bar, which also moves between files, and the navigation bar holds only the
    /// document's own controls.
    private var isCompactWidth: Bool { horizontalSizeClass == .compact }

    /// A phone held sideways (a Plus or Max one is a regular width, but not a regular height) has about 400 points
    /// of height. While the keyboard is up the note then gets the format toolbar as its only chrome: the navigation
    /// bar and the tab bar would leave it one line of text. They come back with the keyboard's going.
    private var hidesChromeWhileTyping: Bool {
        DocumentToolbarLayout.hidesChromeWhileTyping(verticalSizeClass: verticalSizeClass, isKeyboardShown: isKeyboardShown,
                                                     barsStandOnSide: sideBarsEdge != nil)
    }

    /// The root view of one window of a launch in `launchMode`, over the window's workspace
    /// (`GraphiteWindowScene` makes it once per window).
    init(workspace: WorkspaceModel, launchMode: LaunchMode, windowContent: Binding<GraphiteWindowContent?>) {
        _workspace = State(initialValue: workspace)
        _windowContent = windowContent
        restoresLastVault = launchMode.restoresLastVault
        presentsWelcomeTour = launchMode.presentsWelcomeTour
        _isRestoringVault = State(initialValue: launchMode.restoresLastVault)
        _columnVisibility = State(initialValue: Self.sidebarVisibility(beforeFirstShapeIn: workspace.preferences.library.presentation))
    }

    /// For tests: the root view of a workspace already opened on a vault, which it does not
    /// replace with the last vault this device opened.
    init(workspace: WorkspaceModel) {
        _workspace = State(initialValue: workspace)
        _windowContent = .constant(nil)
        restoresLastVault = true
        presentsWelcomeTour = false
        _isRestoringVault = State(initialValue: false)
        _columnVisibility = State(initialValue: Self.sidebarVisibility(beforeFirstShapeIn: workspace.preferences.library.presentation))
    }

    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $preferredCompactColumn) {
            // The binding of a stored state, which SwiftUI sees as the same each time: a binding
            // made anew for each update made the iPad's sidebar update again without end, and
            // the app never drew its first frame. The Mac's sidebar has no Settings button.
            FileListAfterFirstFile(documentsOnTheirWay: workspace.documentsOnTheirWay, isOutOfSight: isFileListOutOfSight, title: workspace.title, fileList:
                VaultSidebar(workspace: workspace, creation: $creation, showsSettings: $showsSettings, showsVaultManager: $workspace.isVaultManagerPresented,
                             showDocument: showDocumentColumn, isWindowCompact: isCompactWidth,
                             isDocumentColumnInFront: !isCompactWidth || preferredCompactColumn == .detail))
                // The library is the file browser in Library mode: no button opens a sidebar beside it.
                .toolbar(removing: isLibraryWindow ? .sidebarToggle : nil)
                .tint(workspace.accentColor)
                // Last: set before `.toolbar(removing:)`, the width does not reach the Mac's split view, whose sidebar
                // then opens at AppKit's 140-point minimum and cuts the file names.
                .navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 480)
                #if canImport(UIKit)
                .background {
                    if usesPhoneBottomBar {
                        PhoneFileListPicture(openFile: workspace.selection, isListInFront: preferredCompactColumn == .sidebar, snapshot: phoneFileListSnapshot)
                    }
                }
                #endif
                .environment(\.vaultNameBeingRestored, vaultNameBeingRestored)
                .overlay { if isCompactWidth && preferredCompactColumn == .sidebar { workspace.windowActivityCards } }
        } detail: {
            detailColumn
                .tint(workspace.accentColor)
                #if os(iOS)
                // Upright the sidebar shows over the documents, which keep the window's width (HUNT-317).
                .background { SidebarOverDocumentUpright(isWindowTallerThanWide: isWindowTallerThanWide && !isCompactWidth) }
                .background {
                    if isSidebarOverDocuments && activePalette == nil {
                        SidebarOverDocumentsEscapeKey(tabOverview: tabOverview) { columnVisibility = .detailOnly }
                    }
                }
                .background { compactFileListReveal }
                #endif
        }
        #if os(iOS)
        // The window's own shape: the root view gives the software keyboard its room (HUNT-353).
        .background { WindowShapeReader { isTallerThanWide in windowShapeMeasured(isTallerThanWide) } }
        #else
        .onGeometryChange(for: Bool?.self, of: Self.windowShape) { measuredShape in windowShapeMeasured(measuredShape) }
        #endif
        // The bars take this, and the system's overflow menu (•••) takes its icons' color from the bar: in the accent they
        // were dark blue on the menu's dark material. The columns' contents keep the accent, for selection and toggles.
        .tint(Color.primary)
        // Links' preview cards, while the core plugin Page Preview is on.
        .modifier(LinkPreviewLayer(isEnabled: workspace.preferences.isEnabled(.pagePreview), vault: workspace.linkPreviewVault))
        // Once per device, over the reopened vault or the welcome screen.
        .modifier(firstLaunchWelcomeTour)
        // Once after every update, in the same launches as the welcome tour (never one that hosts tests), and after the
        // question of which vault takes files opened with Graphite, which a page over the window would keep from showing.
        .modifier(AfterUpdateWhatsNew(isReadyToShow: presentsWelcomeTour && isLaunchSettled && workspace.openedFilesAwaitingVault == nil,
                                      opening: workspace.processServices.whatsNewOpening))
        // The settings the views keep with `@AppStorage` are read from the preferences the
        // workspace writes to: the standard ones in the app, a private suite in a hosted run.
        .defaultAppStorage(workspace.deviceDefaults)
        #if os(iOS)
        // A tap on Back records the file list as the compact column without moving the collapsed stack (iOS 27), so the first tap
        // did nothing and only a second one went back; the stack is taken back as the tap asked (`CompactFileListReveal`).
        .onChange(of: preferredCompactColumn) { _, column in if column == .sidebar && isCompactWidth { compactColumnBecameFileList() } }
        #endif
        .onChange(of: columnVisibility) { _, requestedVisibility in
            if focusMode.isActive, requestedVisibility != .detailOnly {
                focusMode.leave(columnVisibility: &columnVisibility, showsInspector: &showsInspector)
                columnVisibility = requestedVisibility
            }
            #if os(iOS)
            if isSidebarBesideDocuments, PencilToolbarStyle.isPhone { showsInspector = false }
            // iPhone Duo open and upright: the files come over the note, and typing ends as it does when a phone goes to its
            // file list. The keyboard and the note's keyboard bar lay across the files.
            if isSidebarOverDocuments, PencilToolbarStyle.isPhone, !isNoteStayingInFront {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
            #endif
        }
        .onChange(of: isCompactWidth) { _, isCompact in
            focusMode.widthDidChange(isCompactWidth: isCompact, columnVisibility: &columnVisibility, showsInspector: &showsInspector)
            #if os(iOS)
            // iPhone Duo's closed display stands upright, so opening the device reads as a turn sideways, which brought back a
            // sidebar that had been put away.
            if isCompact, !isWindowTallerThanWide {
                sidewaysColumnVisibility = Self.sidebarVisibility(keptAcrossTurnOf: columnVisibility, wasTallerThanWide: false)
            }
            #endif
            if !isRestoringVault { keepWhatIsInFront(isCompact: isCompact) }
            makeRoomForLinksPanel()
            isLinksPanelNowASheet = isCompact && showsInspector && PencilToolbarStyle.isPhone
        }
        .onChange(of: isCompactWidth, initial: true) { _, isCompact in workspace.isWindowWideEnoughForSplit = !isCompact }
        // Typing goes on in the note, so the panel does not stay over it as a sheet: the note's keyboard lay across that sheet
        // (2026-12-24). Links and Outline asked for on the closed display, from the command list say, comes as asked.
        .onChange(of: isLinksPanelNowASheet && workspace.markdownSession?.isTyping == true) { _, coversNoteTypedIn in
            if coversNoteTypedIn { showsInspector = false }
        }
        .onChange(of: showsInspector) { _, requestedInspector in
            makeRoomForLinksPanel()
            if !requestedInspector { isLinksPanelNowASheet = false }
            if focusMode.isActive, requestedInspector {
                focusMode.leave(columnVisibility: &columnVisibility, showsInspector: &showsInspector)
                showsInspector = true
            }
        }
        .modifier(LibraryModeSidebarVisibility(presentation: sidebarPresentation, isCompactWidth: isCompactWidth,
                                               columnVisibility: $columnVisibility, sidewaysColumnVisibility: $sidewaysColumnVisibility))
        .modifier(SidebarMakesWayAtFold(isCompactWidth: isCompactWidth, showsSidesBesideEachOther: showsSidesBesideEachOther,
                                        isSidebarBesideDocuments: isSidebarBesideDocuments,
                                        isSidebarUnwanted: focusMode.isActive || showsInspector || sidebarPresentation == .library,
                                        isWindowTallerThanWide: isWindowTallerThanWide, columnVisibility: $columnVisibility,
                                        sidewaysColumnVisibility: $sidewaysColumnVisibility))
        .environment(\.accent, workspace.accentColor)
        .environment(\.isSidebarBesideDocuments, isSidebarBesideDocuments)
        .environment(library)
        .environment(tabOverview)
        .environment(workspace.documentsOnTheirWay)
        .environment(\.libraryWindowActions, libraryWindowActions)
        // Notes, embeds and content lists draw in the vault's fonts (Settings › Appearance › Font).
        .environment(\.noteTypography, workspace.appearance.typography)
        // Notes take the vault's Obsidian theme (Settings › Appearance › Use the Vault's Obsidian Theme).
        .environment(\.noteTheme, workspace.appearance.theme.style)
        // Code blocks take the code theme chosen in Settings › Editor.
        .environment(\.codeColorTheme, workspace.preferences.codeColorTheme)
        // The menu bar's commands and their shortcuts act on this window (`GraphiteCommands`).
        .focusedSceneValue(\.workspaceMenuActions, WorkspaceMenuActions(workspace: workspace, window: windowActions,
                                                                          showCommandPalette: { activePalette = .commandPalette },
                                                                          save: { Task { await save() } }))
        .modifier(TabOverviewLayer(model: tabOverview, overview: TabOverviewOverlay(model: tabOverview, workspace: workspace),
                                   dismissed: workspace.returnKeyboardToActiveNote))
        // Inside the export's scope, so the palette lists Export as PDF and Print (`NotePDFPaletteCommands` reads its action).
        // The template sheets, New Note from Template's palette and the imports' sheets: not on the detail column, which a phone's file list hides.
        .overlay { paletteOverlay }.modifier(noteTemplatePresentation).modifier(workspace.windowActivitySheets)
        // Export to PDF and Print for the note in front or a note in the file list.
        .modifier(WindowNotePDFExport(source: { workspace.notePDFExportSource }, cover: windowCover))
        // A phone's palette rises with the keyboard as one surface (`PaletteOverlay`), so it takes the surface spring.
        .animation(GraphiteMotion.commandAnimation(for: isCompactWidth ? .surface : .control), value: activePalette)
        .onChange(of: activePalette) { tabOverview.isPaletteOnScreen = activePalette != nil }
        #if canImport(UIKit)
        .sheet(isPresented: $showsSettings, onDismiss: {
            if opensVaultManagerAfterSettings { opensVaultManagerAfterSettings = false; workspace.isVaultManagerPresented = true }
        }) {
            SettingsView(workspace: workspace) { opensVaultManagerAfterSettings = true }
                .tint(workspace.accentColor)
                .presentationSizing(.page)
        }
        #endif
        .sheet(isPresented: $workspace.isVaultManagerPresented) {
            NavigationStack { VaultManagerView(workspace: workspace) }
                .tint(workspace.accentColor)
                .sheetMinimumSize(width: 480, height: 360)
                .closesSheetWithCommandW()
        }
        .sheet(item: $creation) { request in creationSheet(for: request).tint(workspace.accentColor) }
        .modifier(FileManagementPresentation(workspace: workspace))
        .modifier(LinkClipboardQuestionPresentation(question: $workspace.linkClipboardQuestion))
        .modifier(CommunityPluginPresentation(workspace: workspace) { showSettings() })
        #if canImport(UIKit)
        .fullScreenCover(isPresented: $workspace.isMapPresented) {
            VaultMapScreen(workspace: workspace).tint(workspace.accentColor)
        }
        #else
        .modifier(MacMapWindowOpening(isMapAskedFor: $workspace.isMapPresented, map: VaultMapScreen(workspace: workspace, isInWindowOfItsOwn: true)))
        #endif
        .sheet(item: $workspace.fileRecoveryRequest) { request in
            FileRecoverySheet(workspace: workspace, request: request)
                .tint(workspace.accentColor)
                .closesSheetWithCommandW()
        }
        #if canImport(UIKit)
        .overlay { DrawingZoomSourceMarker(drawing: workspace.drawingBeingEdited, namespace: drawingZoomNamespace) }
        .fullScreenCover(item: Bindable(workspace.drawingBeingEdited).request) { request in
            DrawingEditor(request: request, noteDestination: workspace.lassoNoteDestination(for: request), clock: workspace.clock,
                          replaySurroundings: DrawingReplaySurroundings(vaultRoot: workspace.folderAccess?.root) { workspace.isRecordingInAnyWindow }) { content, format in
                try await workspace.saveDrawing(content, format: format, for: request)
            } saveAsNewDrawing: { content, format in
                try await workspace.saveDrawingAsNewFile(content, format: format, for: request)
            } exportCopy: { content, format in
                try await workspace.exportDrawingCopy(content, format: format, title: request.title)
            } preserveDraft: { content in
                guard let vaultIdentifier = workspace.currentVaultIdentifier else { return }
                workspace.processServices.drawingDrafts.markOpenInThisProcess(request.id)
                let backgroundTask = BackgroundTaskAssertion(name: "Keep drawing draft")
                let write = workspace.processServices.drawingDrafts.preserve(DrawingEditorDraft(request: request, vaultIdentifier: vaultIdentifier)) {
                    try await DrawingFileService().draftFileData(for: content)
                }
                Task { await write?.value; backgroundTask.end() }
            } removeDraft: {
                workspace.processServices.drawingDrafts.removeDraft(withIdentifier: request.id)
            }
            .zoomsOutOfDrawing(workspace.drawingBeingEdited.zoomsFromSource, in: drawingZoomNamespace)
        }
        // At first too: the window's first frame may show its vault already (`LastVaultReading`).
        .onChange(of: workspace.currentVaultIdentifier, initial: true) { _, vaultIdentifier in
            if let vaultIdentifier { Task { await reopenDrawingDraft(forVault: vaultIdentifier) } }
        }
        #endif
        // A picture zoomed in over the window, as Obsidian zooms: the note stays behind it.
        .overlay { imageZoom }
        #if os(macOS)
        .modifier(ProblemAlertOfOneWindow(window: ObjectIdentifier(workspace), problem: $workspace.errorMessage, isSettings: false))
        #else
        .messageAlert($workspace.errorMessage)
        #endif
        .modifier(OpenedFilesVaultChoiceDialog(waiting: $workspace.openedFilesAwaitingVault, vaults: workspace.vaultLibrary.vaults,
                                               choose: { files, vault in Task { await workspace.importOpenedFiles(files, into: vault) } }))
        .task {
            if restoresLastVault { await openVaultOfWindow() }
            isRestoringVault = false
            if workspace.store == nil { workspace.documentsOnTheirWay.waitForFile(ofRestoredTab: nil) }
            showFileListWhenNothingIsOpen()
            // Links that arrived while the last vault reopened, as when one launched Graphite.
            isVaultRestored = true
            let links = pendingLinks
            pendingLinks = []
            for link in links { await workspace.handle(link) }
            isLaunchSettled = true
        }
        .modifier(WindowRequestsFollowing(requests: { workspace.windowRequests }, takesPluginRequests: { workspace.isWindowOfItsPlugins },
                                          showPluginView: { identifier in workspace.sidebarSearch.query = ""; workspace.showPluginViewInSidebar(identifier) },
                                          showSidebar: showSidebar, showDocumentColumn: showDocumentColumn, showLinkedFile: showLinkedFile, layoutWasSaved: {
            // The scene keeps the window's tabs, for its own restoration after a relaunch.
            keptWindowTabs = workspace.windowTabsToKeep()
            tabOverview.thumbnails.keepThumbnails(of: workspace.layout.allTabs)
        }))
        // A file opened from the list, a link or a search shows on a phone at once.
        // A rename, a move or a deletion that changes the selection leaves the file list in front.
        .onChange(of: workspace.selection) { _, selection in selectionChanged(to: selection) }
        // The note or the graph in front, chosen again from the sidebar over it, changes no selection.
        .onChange(of: workspace.openDocumentChoiceCount) { putAwaySidebarOverDocuments() }
        // A vault opened with nothing to show, as a new one, shows its files on a phone.
        .onChange(of: workspace.currentVaultIdentifier) {
            // Left open, New Note in a folder of the vault left would make that folder and the note in the next vault.
            creation = nil
            if !isRestoringVault { showFileListWhenNothingIsOpen() }
        }
        #if canImport(UIKit)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            if KeyboardNotice.isOfAKeyboardInUse { isKeyboardShown = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isKeyboardShown = false }
        #endif
        .onOpenURL { url in
            // A request to the developer's diagnostics, not a link to a note.
            if Self.handlesDiagnosticLink(url) { return }
            if isVaultRestored { Task { await workspace.handle(url) } } else { pendingLinks.append(url) }
        }
        .background { WindowCoverReader(cover: windowCover).accessibilityHidden(true) }
        #if os(macOS)
        .background { WindowBroughtToFront(openWindow: workspace.openWindow).accessibilityHidden(true) }
        .onChange(of: controlActiveState, initial: true) { _, state in
            if state == .key { frontmostWindow?.workspace = workspace; workspace.windowCameToFront() }
        }
        #endif
        .onChange(of: scenePhase) { previousPhase, phase in
            workspace.scenePhaseDidChange(from: previousPhase, to: phase, saveBeforeLeaving: saveBeforeLeavingScreen)
        }
        .alert("Unfinished Recording", isPresented: Binding(get: { workspace.recordingRecoveryOffers.current != nil }, set: { isPresented in
            if !isPresented { workspace.recordingRecoveryOffers.current = nil }
        }), presenting: workspace.recordingRecoveryOffers.current) { unfinished in
            Button("Save to Vault") { Task { await workspace.recover(unfinished) } }
            Button("Delete Recording", role: .destructive) { workspace.discard(unfinished) }
            Button("Not Now", role: .cancel) {}
        } message: { unfinished in
            Text(recoveryMessage(for: unfinished))
        }
        .modifier(UnsavedTextOfferAlert(offer: { workspace.unsavedTextOfferToShow }, open: { offer in Task { await workspace.openFiles(of: offer) } },
                                        close: { workspace.unsavedTextOffer = nil }))
        .onChange(of: workspace.recording.lastCompletedURL) { _, completedLocation in
            if let completedLocation { Task { await workspace.recordingDidFinish(at: completedLocation) } }
        }
        .preferredColorScheme(workspace.preferences.appearanceMode.windowColorScheme(isPhone: PencilToolbarStyle.isPhone))
        .modifier(PageLookLayer(isEnabled: workspace.preferences.isEnabled(.pageLook)) { [workspace] in workspace.noteIconSource })
        .modifier(StickerLayer(store: { [workspace] in workspace.store }, makeStickers: { [workspace] in workspace.makeStickerCollection() }))
        // Outermost, so the window's sheets (the welcome tour, Settings) read the add-on packs and the shortcuts the
        // tooltips name (`CommandHelp`) too. Every window shares one library (`ProcessServices`).
        .environment(workspace.processServices.addOns).environment(workspace.keyboardShortcuts)
        .environment(\.embeddedPDFSessions, workspace.embeddedPDFSessions).environment(\.videoDownloads, workspace.videoDownloads)
        #if canImport(UIKit)
        .environment(\.hiddenPDFViews, workspace.hiddenPDFViews)
        .environment(\.windowAccentHex, workspace.accentHex)
        #endif
    }

    /// Opens the vault the window was opened on, or, for the window of a launch, the vault
    /// used last; from then on the window's content follows the vault it shows.
    private func openVaultOfWindow() async {
        guard await workspace.waitForWindowBeforeVaultReadAtStart() else { return }
        // Before anything else is awaited: what is read by now is in the window's next update, not in one of its own.
        workspace.showVaultReadAtStart()
        if let windowContent, let vaultIdentifier = windowContent.vaultIdentifier {
            await workspace.openVaultOfWindow(vaultIdentifier, tabs: windowContent.tabsToRestore(keptTabs: keptWindowTabs),
                                              showing: windowContent.file, atFragment: windowContent.fragment)
        } else {
            await workspace.restoreVault()
        }
        windowContent = .kept(afterOpening: windowContent, shownVault: workspace.currentVaultIdentifier)
        #if canImport(UIKit)
        InteractionHints.shared.watchHardwareKeyboard()
        #endif
    }

    private func recoveryMessage(for unfinished: RecoverableRecording) -> String {
        let started = unfinished.startedAt.formatted(date: .abbreviated, time: .shortened)
        let size = ByteCountFormatter.string(fromByteCount: Int64(unfinished.byteCount), countStyle: .file)
        let place = unfinished.destination.map { destination in "as “\(destination.name)” in “\(destination.parent.rawValue.isEmpty ? workspace.title : destination.parent.rawValue)”" }
            ?? "in this vault"
        return "A recording started \(started) (\(size)) was not finished, as when Graphite is closed while recording. It can be saved \(place), up to where it stopped."
    }

    /// Save as Template… in a note's menu, and New Note from Template in a New menu.
    private var noteTemplatePresentation: NoteTemplatePresentation {
        NoteTemplatePresentation(model: templateLibrary, saveRequest: $workspace.noteTemplateSaveRequest, accentColor: workspace.accentColor,
                                 newNoteFromTemplateRequestCount: { [workspace] in workspace.newNoteFromTemplateRequestCount },
                                 templateSaved: { [workspace] in Task { await workspace.rereadTemplateSettings() } },
                                 showNewNoteTemplatePicker: showNewNoteTemplatePicker)
    }

    private var isFileListOutOfSight: Bool {
        Self.isFileListOutOfSight(compactColumn: isCompactWidth ? preferredCompactColumn : nil, visibility: columnVisibility,
                                  hasMeasuredWindowShape: hasMeasuredWindowShape, automaticHidesSidebar: automaticHidesSidebar)
    }

    private var detailColumn: some View {
        documentArea
            // The New Notebook sheet that Insert › New Notebook opens in a note, a PDF's Add Page menus and the note
            // template lists read the Templates folder from here.
            .modifier(TemplateLibraryEnvironment(model: templateLibrary, source: workspace.templateLibrarySource,
                                                 directoryVersion: { [workspace] in workspace.listings.everyFolderVersion }))
            // Nothing a document view holds carries over to another vault.
            .id(workspace.currentVaultIdentifier)
            .modifier(FadesInWhenReplaced(identity: workspace.currentVaultIdentifier))
            .overlay { RecordingPreviewOverlay(workspace: workspace) }
            .overlay { workspace.windowActivityCards }
            .environment(\.transcribeRecording, workspace.transcribeRecordingAction)
            .onChange(of: workspace.selection) { workspace.clearNoticeOnSelectionChange(); workspace.shownRecordingTranscripts?.dismissSaved() }
            // Editable, so the title bar's menu offers Rename, as for documents in Files.
            .modifier(DocumentTitle(title: titleBinding, isCompactWidth: isCompactWidth,
                                    noteNamedInItsText: workspace.showsInlineTitle ? workspace.markdownSession?.path : nil, openFile: workspace.selection,
                                    isNamedByTabs: showsRowOfTabsBesideSideBars))
            // Outside the views that report to it and the title that reads it.
            .environment(\.noteTitleInBar, SettingsDevice.current == .phone ? titleInBar : nil)
            .modifier(WindowSubtitle())
            #if canImport(UIKit)
            // The app switcher names each window after its document, as it does Files' and Preview's.
            .background { WindowSceneTitle(title: titleBinding.wrappedValue) }
            .navigationBarTitleDisplayMode(.inline)
            // The iPad's bar names the file at its start, beside Back and Forward, in every view: centred, the name moved
            // there whenever a view's buttons left no room in the middle (Live Preview and Source), and not in Reading.
            .toolbarRole(isCompactWidth ? .automatic : .editor)
            #endif
            .toolbar { detailToolbar }
            #if canImport(UIKit)
            .toolbar { compactBottomBar }
            .toolbar { phoneSideBar }
            .safeAreaBar(edge: .bottom, spacing: 0) { phoneBottomBar }
            .onPreferenceChange(PhoneBottomEdgeNeededPreferenceKey.self) { isNeeded in documentNeedsPhoneBottomEdge = isNeeded }
            .modifier(phoneBackNavigationBar)
            .toolbar(hidesChromeWhileTyping || libraryHomeDrawsNavigationControls ? .hidden : .automatic, for: .navigationBar)
            #endif
            .environment(\.showTemplatePicker, templatePickerAction)
            .environment(\.saveNoteAsTemplate, saveNoteAsTemplateAction)
            .environment(\.showCommandPalette, CommandPaletteAction { activePalette = .commandPalette })
            .environment(\.showTabOverview, TabOverviewAction(show: showTabOverview))
            .environment(\.workspaceMoreMenuActions, isCompactWidth ? nil : workspaceMoreMenuActions)
            #if canImport(UIKit)
            // The phone's note menu ends with Settings: the file list's gear is a screen away there.
            .environment(\.openSettingsFromNote, PencilToolbarStyle.isPhone ? SettingsOpeningAction { showSettings() } : nil)
            #endif
            // In ••• where the bar has no title to rename in: a phone's width, and bars on the side.
            .environment(\.renameDocument, isCompactWidth || sideBarsEdge != nil ? DocumentRenameAction {
                if let path = workspace.selection { workspace.fileSheet = .rename(path) }
            } : nil)
            .modifier(InspectorBesideNotes(isAskedFor: $showsInspector, isNoteInFront: { workspace.isNoteInFront },
                                           note: { workspace.markdownSession }) { note, isShown in
                NoteLinksInspector(session: note, workspace: workspace, isShown: isShown)
            })
    }

    /// A window in Library mode wider than a phone: the library replaces the sidebar.
    private var isLibraryWindow: Bool {
        workspace.preferences.library.presentation == .library && !isCompactWidth
    }

    private var libraryWindowActions: LibraryWindowActions {
        LibraryWindowActions(showSearch: { activePalette = .quickSwitcher }, showSettings: showSettings,
                             showVaults: { workspace.isVaultManagerPresented = true },
                             navigationControls: libraryHomeDrawsNavigationControls ? libraryNavigationControls : nil)
    }

    /// Whether the library, as the window's home on the iPad, draws Back, Forward and the recording control in its own row:
    /// the navigation bar over it would be a band with only that small capsule in it. Focus keeps its controls
    /// in the bar, so it keeps the bar. So does a note beside the library: its mode switch, links and More menu are there.
    /// A bar at the side takes no height and holds the library's own controls.
    private var libraryHomeDrawsNavigationControls: Bool {
        #if canImport(UIKit)
        isLibraryHomeShown && workspace.store != nil && !focusMode.isActive && !workspace.layout.isSplit && sideBarsEdge == nil
        #else
        false
        #endif
    }

    private var libraryNavigationControls: LibraryNavigationControls {
        LibraryNavigationControls(goBack: { Task { await workspace.goBack() } }, goForward: { Task { await workspace.goForward() } },
                                  canGoBack: workspace.history.canGoBack, canGoForward: workspace.history.canGoForward,
                                  recordingControl: showsRecordingControl ? AnyView(RecordingControl(workspace: workspace)) : nil)
    }

    /// Whether the library is the window's home, over the documents of its first side.
    private var isLibraryHomeShown: Bool {
        library.isShownAsHome && workspace.preferences.library.presentation == .library && !isCompactWidth
    }

    /// What the window is called while it shows no file. A Mac window keeps its last title when it is given an empty one,
    /// so over the graph or an empty tab it went on naming the file shown before: there it names the view in front of
    /// it, or the vault. Elsewhere the bar stays empty, and the app switcher shows the app's name alone.
    private var titleWithoutDocument: String {
        #if os(macOS)
        let activeTab = workspace.layout.activeTab
        let showsView = activeTab.coreView != nil || workspace.tabDocuments[activeTab.id]?.pluginViewIdentifier != nil
        return showsView && !isLibraryHomeShown ? workspace.title(ofTab: activeTab) : workspace.title
        #else
        ""
        #endif
    }

    /// Whether the library covers the document the window's title would name; a note in use beside the library keeps its name.
    private var isDocumentInUseUnderLibrary: Bool {
        isLibraryHomeShown && (!workspace.layout.isSplit || workspace.isFocusedSideUnderLibrary)
    }

    /// While a phone opens on the file it was left on: the file's name stood alone over the empty page for a moment, before
    /// the note's own buttons took its place in the bar.
    private var isFrontFileBeingRestored: Bool { isCompactWidth && workspace.documentsOnTheirWay.isRestoringFile(ofTab: workspace.activeTabID) }

    private var titleBinding: Binding<String> {
        Binding(get: {
            isDocumentInUseUnderLibrary || isFrontFileBeingRestored
                ? titleWithoutDocument : workspace.selection.map(windowTitle(for:)) ?? titleWithoutDocument
        }, set: { newTitle in
            guard let path = workspace.selection else { return }
            let fileExtension = (path.name as NSString).pathExtension
            var newName = newTitle.trimmingCharacters(in: .whitespaces)
            if !fileExtension.isEmpty, newName.lowercased().hasSuffix("." + fileExtension.lowercased()) { newName = String(newName.dropLast(fileExtension.count + 1)) }
            Task { await workspace.rename(path, to: newName) }
        })
    }

    @ToolbarContentBuilder private var detailToolbar: some ToolbarContent {
        if RecordingControl.standsBeforeMore && workspace.store != nil && showsRecordingControl { RecordingControl(workspace: workspace).toolbarItem }
        // A compact width moves these to the bottom bar (`compactBottomBar`), as Obsidian
        // mobile does, where they do not crowd the back button and the title. A regular
        // width keeps Back and Forward here and puts the Quick Switcher, the command palette
        // and Focus in the document's More menu (`WorkspaceMoreMenuItems`), so the toolbar
        // stays short enough for the title; Exit Focus stays in view while Focus hides the rest.
        if workspace.store != nil && !isCompactWidth && !holdsToolbarBackForFirstFile {
            workspace.documentsToolbarNewNoteButton(showsNewNote: !isLibraryHomeShown && !focusMode.isActive, creation: $creation)
            ToolbarItemGroup(placement: .navigation) {
                if focusMode.isActive {
                    Button("Exit Focus", toolbarSymbol: "arrow.down.right.and.arrow.up.left") { toggleFocusMode() }
                        .accessibilityIdentifier("workspaceFocusMode")
                        .help("Restore sidebars and tabs")
                        .tint(.primary)
                } else {
                    Group {
                        Button("Back", toolbarSymbol: "chevron.backward") { Task { await workspace.goBack() } }
                            .help("Back", command: .goBack)
                            .disabled(!workspace.history.canGoBack)
                        Button("Forward", toolbarSymbol: "chevron.forward") { Task { await workspace.goForward() } }
                            .help("Forward", command: .goForward)
                            .disabled(!workspace.history.canGoForward)
                    }
                    .tint(.primary)
                }
            }
            // Notes, PDFs and canvases end their own More menu with these commands; other
            // documents and an empty tab have no menu of their own, so the window shows one.
            if showsWindowMoreMenu { WindowMoreMenu() }
        }
        if !RecordingControl.standsBeforeMore && workspace.store != nil && showsRecordingControl { RecordingControl(workspace: workspace).toolbarItem }
    }

    /// A Mac window's toolbar is laid out anew with each control that comes or goes, so at a launch its controls come once.
    private var holdsToolbarBackForFirstFile: Bool {
        #if os(macOS)
        workspace.documentsOnTheirWay.isFirstFileAwaited
        #else
        false
        #endif
    }

    /// Whether the toolbar has the window's own More menu. On the iPhone and the iPad also over a document the library
    /// covers, whose menu goes with it; the Mac has these commands in its menu bar.
    private var showsWindowMoreMenu: Bool {
        #if os(macOS)
        !focusedDocumentHasMoreMenu && !workspace.isSideInUseLoadingItsFirstFile
        #else
        !focusedDocumentHasMoreMenu || isDocumentInUseUnderLibrary
        #endif
    }

    /// Whether the focused document puts a More menu of its own in the toolbar.
    private var focusedDocumentHasMoreMenu: Bool {
        workspace.markdownSession != nil || workspace.pdfSession != nil || workspace.canvasSession != nil
    }

    private var workspaceMoreMenuActions: WorkspaceMoreMenuActions {
        WorkspaceMoreMenuActions(showQuickSwitcher: { activePalette = .quickSwitcher },
                                 showCommandPalette: { activePalette = .commandPalette },
                                 toggleFocusMode: toggleFocusMode,
                                 tabs: sideBarsEdge == nil || showsRowOfTabsBesideSideBars ? nil : WorkspaceTabCommands(
                                    openNewTab: { workspace.openNewTab(inGroup: workspace.layout.focusedGroupID) },
                                    splitRight: { workspace.splitRight() }, showAllTabs: showTabOverview))
    }

    /// Whether the documents have a row of tabs above them where the bars stand on the side: the open files' names are
    /// there, and the tabs' commands.
    private var showsRowOfTabsBesideSideBars: Bool {
        guard !isCompactWidth, !focusMode.isActive, let group = workspace.layout.groups.first else { return false }
        return TabBarVisibility.isShown(on: .current, tabCount: group.tabs.count, isSplit: workspace.layout.isSplit, isStacked: group.isStacked,
                                        showsLibraryHome: workspace.preferences.library.presentation == .library, holdsDocumentControls: false,
                                        barsStandOnSide: true)
    }

    /// Whether the window's toolbar shows the recording control. A compact width shows it
    /// only while there is a recording to follow or a message about one: its navigation bar
    /// holds the document's own controls beside the title, and a recording starts from the
    /// command palette.
    private var showsRecordingControl: Bool {
        let recording = workspace.recording
        let hasRecordingToFollow = !recording.canStartRecording || recording.message != nil
        if isCompactWidth { return hasRecordingToFollow }
        #if os(macOS)
        // The Mac starts a recording from Tools › Record Audio or Record Video: a microphone on every note's bar was one
        // more item in a full bar for something most notes never use (2026-12-12). The bar follows a running recording.
        return hasRecordingToFollow || recording.state.isActive
        #else
        return workspace.preferences.isEnabled(.audioRecorder) || recording.state.isActive
        #endif
    }

    #if canImport(UIKit)
    /// The iPhone's own bottom bar (`PhoneBottomBar`); an iPad window as narrow as a phone keeps `compactBottomBar`.
    private var usesPhoneBottomBar: Bool { isCompactWidth && PencilToolbarStyle.isPhone && workspace.store != nil }

    /// The phone's Back, to the previous note, and Home, its button and the swipe from the left edge, to the file list at
    /// the vault's root (`PhoneBackNavigationBar`).
    private var phoneBackNavigationBar: PhoneBackNavigationBar {
        // Also while the vault reopens: the system's Back stood there for a moment before Home took its place.
        let isPhoneRestoringVault = isCompactWidth && PencilToolbarStyle.isPhone && vaultNameBeingRestored != nil
        return PhoneBackNavigationBar(isEnabled: usesPhoneBottomBar || isPhoneRestoringVault, history: workspace.history,
                               displayName: workspace.preferences.displayName(for:),
                               actions: PhoneBackActions(moveInHistory: { steps in Task { await workspace.moveInHistory(steps: steps) } },
                                                         goHome: { workspace.showVaultRootForPhoneHome(); showSidebar() },
                                                         showInFileList: { workspace.revealCurrentFile() }),
                               fileListSnapshot: phoneFileListSnapshot)
    }

    @ViewBuilder private var phoneBottomBar: some View {
        if usesPhoneBottomBar && sideBarsEdge == nil {
            PhoneBottomBar(tabCount: workspace.openTabCount, isShown: !isTypingOnPhone && !documentNeedsPhoneBottomEdge,
                           isCoveredByPalette: activePalette != nil,
                           documentIdentity: workspace.selection?.rawValue, accent: workspace.accentColor,
                           actions: phoneBottomBarActions)
                .modifier(ShownOnceNoteIsAtRest(isWaitingForFile: isWaitingForFrontFile))
        }
    }

    /// The same buttons in the system's column, where the bars stand on the side. A document that needs the bottom of the
    /// screen leaves them: the column is beside it.
    private var phoneSideBar: PhoneSideBar {
        PhoneSideBar(isShown: usesPhoneBottomBar && sideBarsEdge != nil && !isTypingOnPhone && !isWaitingForFrontFile, tabCount: workspace.openTabCount,
                     accent: workspace.accentColor, actions: phoneBottomBarActions)
    }

    /// A launch that has not reached its note yet: the bar's buttons come with the note.
    private var isWaitingForFrontFile: Bool { workspace.isLayingOutVaultTabs || isFrontFileBeingRestored }

    private var isTypingOnPhone: Bool { isKeyboardShown || workspace.markdownSession?.isTyping == true }

    private var phoneBottomBarActions: PhoneBottomBarActions {
        let showsLinks = workspace.markdownSession != nil && workspace.preferences.isEnabled(.backlinks)
        return PhoneBottomBarActions(showLinks: showsLinks ? {
                                         workspace.sidePanels.inspectorPanel = .backlinks
                                         showsInspector = true
                                     } : nil,
                                     find: { activePalette = .quickSwitcher }, showTabs: showTabOverview,
                                     newNote: { workspace.beginNewNote(creation: $creation) })
    }

    /// Obsidian mobile's navigation bar: back and forward through the files seen, find a
    /// file, a new note, the open tabs, and the command palette. Only in an iPad window as narrow as a phone;
    /// a PDF hides it while the palette docks at the bottom of the screen.
    @ToolbarContentBuilder private var compactBottomBar: some ToolbarContent {
        // The keyboard, and the note's keyboard toolbar, take over while typing, as in
        // Obsidian mobile; the two bars would otherwise stand one over the other.
        // Groups and spacers of the toolbar rather than spacing inside one group, so the bar
        // keeps its groups where iPhone Duo stands it on the side; finding a file, a new note
        // and the open tabs stay in view longest when it has no room for every button.
        if workspace.store != nil && isCompactWidth && !usesPhoneBottomBar && !isKeyboardShown && workspace.markdownSession?.isTyping != true {
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Back", systemImage: "chevron.backward") { Task { await workspace.goBack() } }
                    .help("Back", command: .goBack)
                    .disabled(!workspace.history.canGoBack)
                    .tint(.primary)
                Button("Forward", systemImage: "chevron.forward") { Task { await workspace.goForward() } }
                    .help("Forward", command: .goForward)
                    .disabled(!workspace.history.canGoForward)
                    .tint(.primary)
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                // A page with a magnifier: it finds a file by name, and the sidebar's field is the search of text.
                // Named and drawn as the iPhone's bar names it: the button finds a note by its name.
                Button("Find Note", systemImage: "magnifyingglass") { activePalette = .quickSwitcher }.tint(.primary)
            }
            .keptInViewWhenNarrow()
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                Button("New Note", systemImage: "square.and.pencil") { creation = workspace.creationSheet(.note) }.tint(.primary)
            }
            .keptInViewWhenNarrow()
            // With one tab there is nothing to show beside it, as on the iPhone's bar.
            if workspace.openTabCount > 1 {
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button(action: showTabOverview) {
                        TabCountLabel(count: workspace.openTabCount)
                    }
                    .accessibilityValue("\(workspace.openTabCount) open")
                    .tint(.primary)
                }
                .keptInViewWhenNarrow()
            }
        }
    }
    #endif

    @ViewBuilder private var paletteOverlay: some View {
        if let activePalette, workspace.store != nil {
            PaletteOverlay(close: { self.activePalette = nil }) {
                switch activePalette {
                case .quickSwitcher:
                    quickSwitcher
                case .templatePicker:
                    TemplatePicker(workspace: workspace) { self.activePalette = nil }
                case .newNoteTemplatePicker:
                    TemplatePicker(workspace: workspace, createsNewNote: true) { self.activePalette = nil }
                case .commandPalette:
                    NotePDFPaletteCommands(hasNoteInFront: workspace.noteInFront != nil, shortcuts: workspace.keyboardShortcuts) { noteCommands in
                        CommandPalette(commands: WorkspaceCommandList.commands(for: workspace, window: windowActions, offersSplit: !isCompactWidth) + noteCommands,
                                       recentCommandIdentifiers: recentCommandIdentifiers, frecency: workspace.commandFrecency,
                                       didRunCommand: workspace.recordCommandUse,
                                       context: isCompactWidth ? paletteCommandContext : nil) {
                            self.activePalette = nil
                        }
                    }
                }
            }
            // Over the whole window, outside the columns that have the vault's accent.
            .tint(workspace.accentColor).environment(\.accent, workspace.accentColor)
        }
    }

    private var firstLaunchWelcomeTour: FirstLaunchWelcomeTour {
        FirstLaunchWelcomeTour(isReadyToShow: presentsWelcomeTour && !isRestoringVault, fetchesPicturesAtLaunch: presentsWelcomeTour,
                               isAskedFor: $workspace.isWelcomeTourAskedFor, vaultActions: workspace.welcomeTourVaultActions)
    }

    /// What the phone's `>` ranks its commands for: the document in front, or the file list when that is in front or nothing
    /// is open. iPhone Duo's open display has the document beside the file list, unless the library covers it.
    private var paletteCommandContext: PaletteCommandContext {
        let isDocumentInFront = isCompactWidth ? preferredCompactColumn == .detail : !isDocumentInUseUnderLibrary
        return isDocumentInFront && workspace.selection != nil ? .document : .fileList
    }

    private var recentCommandIdentifiers: Binding<[String]> {
        Binding(get: { workspace.preferences.recentCommandIdentifiers }, set: { identifiers in workspace.preferences.recentCommandIdentifiers = identifiers })
    }

    /// The quick switcher; on a phone also the command palette, behind a first ">" in its field, as the phone has no ⌘ button.
    @ViewBuilder private var quickSwitcher: some View {
        // The phone's by the device, not the width: iPhone Duo opened with Find in front keeps the text typed in it (#542).
        if isCompactWidth || PencilToolbarStyle.isPhone {
            NotePDFPaletteCommands(hasNoteInFront: workspace.noteInFront != nil, shortcuts: workspace.keyboardShortcuts) { noteCommands in
                // Opening the quick switcher from inside it would only close it.
                let allCommands = WorkspaceCommandList.commands(for: workspace, window: windowActions, offersSplit: !isCompactWidth) + noteCommands
                let commands = SettingsDevice.current == .phone ? WorkspaceCommandList.phoneCommands(allCommands, isCompactWidth: isCompactWidth)
                    : allCommands.filter { command in command.id != "switcher" }
                QuickSwitcher(workspace: workspace, phone: QuickSwitcherPhone(commands: commands, recentCommandIdentifiers: recentCommandIdentifiers,
                                                                             showNewNoteFromTemplate: showNewNoteTemplatePicker,
                                                                             commandContext: paletteCommandContext)) {
                    self.activePalette = nil
                }
            }
        } else {
            QuickSwitcher(workspace: workspace) { self.activePalette = nil }
        }
    }

    /// The name of the vault the window is reopening at launch, while it opens: the window's
    /// own vault, or the vault used last for a window that has none. Nil once it has opened
    /// or failed to, and for a launch with no vault to reopen.
    private var vaultNameBeingRestored: String? {
        guard isRestoringVault, workspace.store == nil else { return nil }
        let vaultLibrary = workspace.vaultLibrary
        let windowVault = windowContent?.vaultIdentifier.flatMap { vaultIdentifier in vaultLibrary.vault(withIdentifier: vaultIdentifier) }
        return (windowVault ?? vaultLibrary.list.mostRecentlyOpened)?.name
    }

    private var showsTabBars: Bool { !focusMode.isActive && !isCompactWidth && !hidesChromeWhileTyping }

    @ViewBuilder private var documentArea: some View {
        // While the vault reopens and until its tabs are laid out: the vault manager, or one
        // empty tab that the vault's tabs then replace, would otherwise flash up first.
        if vaultNameBeingRestored != nil || workspace.isLayingOutVaultTabs {
            DelayedProgressView(sharedWait: workspace.documentsOnTheirWay).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if workspace.store == nil {
            VaultManagerView(workspace: workspace, isPresentedAsSheet: false).centredInEmptyWindow()
        } else {
            WorkspacePanes(workspace: workspace, showsLinksInspector: $showsInspector,
                           create: { request in creation = workspace.creationSheet(for: request) },
                           showQuickSwitcher: { activePalette = .quickSwitcher },
                           acceptsFocusTouches: activePalette == nil, showsTabBar: showsTabBars)
            #if canImport(UIKit)
            .modifier(ToolbarEdgeOverTabs(isShown: showsTabBars && sideBarsEdge == nil && !libraryHomeDrawsNavigationControls))
            #endif
            .modifier(WindowPaletteCommandsOffer(offersSplit: !isCompactWidth) { [workspace, windowActions] offersSplit in
                WorkspaceCommandList.commands(for: workspace, window: windowActions, offersSplit: offersSplit) })
            #if canImport(UIKit)
            .overlay(alignment: .bottom) { if usesPhoneBottomBar { newNoteUndoBar } }
            #endif
            .overlay(alignment: .bottom) { PictureUndoBar(model: workspace.fileUndo, shows: workspace.isOfferForPictureOfOpenNote,
                                                          undo: workspace.undoLastFileAction) }
            #if os(macOS)
            // The documents never get narrower than the toolbar's controls need: AppKit then keeps the window at least
            // as wide as the sidebar, the documents and the inspector together, and widens it when a panel opens, so the
            // note keeps a readable column and its view button never leaves the toolbar for a row of its own.
            .frame(minWidth: DocumentToolbarLayout.minimumMacDetailWidthForToolbarControls)
            #endif
        }
    }

    #if canImport(UIKit)
    /// Undo of a note the phone has just made, over the note itself while nothing is written in it. New Note and a pull of
    /// the list open the note over the list whose bar offers Undo, so a pull that went further than meant could be taken
    /// back only by going back to the list first (decided 2026-12-22). The bar stands above the keyboard the note opens
    /// with, and leaves with the first letter typed or when the offer's time is over; the list keeps its own. It leads back
    /// to the note before, or to the list when there is none.
    private var newNoteUndoBar: some View {
        FileUndoBar(model: workspace.fileUndo, shows: { [workspace] offer in workspace.isOfferForEmptyOpenNote(offer) }, isOverNote: true) {
            Task { if !(await workspace.undoNewNoteInFront()) { showSidebar() } }
        }
    }
    #endif

    private var windowActions: WindowActions {
        // Focus is offered where it can be seen and ended; a compact width has neither.
        var focusModeAction: (() -> Void)?
        if WorkspaceFocusMode.isOffered(isCompactWidth: isCompactWidth) { focusModeAction = { toggleFocusMode() } }
        return WindowActions(showQuickSwitcher: { activePalette = .quickSwitcher },
                      showSettings: showSettings,
                      showVaultManager: { workspace.isVaultManagerPresented = true },
                      toggleLinksInspector: { showsInspector.toggle() },
                      toggleSidebar: {
                          if isCompactWidth {
                              if preferredCompactColumn == .sidebar { preferredCompactColumn = .detail } else { showSidebar() }
                          } else {
                              columnVisibility = Self.sidebarVisibility(toggling: columnVisibility, automaticHidesSidebar: automaticHidesSidebar)
                          }
                      },
                      showSidebar: showSidebar,
                      showLinksInspector: { showsInspector = true },
                      create: { kind in creation = workspace.creationSheet(kind) },
                      showTemplatePicker: showTemplatePicker,
                      showTabOverview: showTabOverview,
                      toggleFocusMode: focusModeAction,
                      isFocusModeActive: focusMode.isActive,
                      isSidebarShown: isSidebarBesideDocuments,
                      isLinksInspectorShown: showsInspector,
                      windowClosing: windowClosing,
                      cover: windowCover,
                      closeOverlay: closeOverlayInFront,
                      uncoverDocuments: uncoverDocuments)
    }

    /// Closes the zoomed picture or the palette, whichever is in front of the tabs; false when neither is open.
    private func closeOverlayInFront() -> Bool {
        if workspace.viewedImage != nil {
            closeImageZoom()
        } else if activePalette != nil {
            activePalette = nil
        } else {
            return false
        }
        return true
    }

    private func uncoverDocuments() {
        if workspace.viewedImage != nil { closeImageZoom() }
        if activePalette != nil { activePalette = nil }
        if tabOverview.isPresented { tabOverview.dismiss() }
    }

    /// A file a link opened: what lay over the documents was for the file in front before. The template list, left open, put
    /// its template in the linked note, and Settings hid the note (HUNT-1239).
    private func showLinkedFile() {
        uncoverDocuments()
        #if canImport(UIKit)
        showsSettings = false
        #endif
        showDocumentColumn()
    }

    private func showTabOverview() { workspace.presentTabOverview(tabOverview) }

    private func showSettings() {
        #if os(macOS)
        openSettings()
        #else
        showsSettings = true
        #endif
    }

    private var templatePickerAction: TemplatePickerAction? {
        guard workspace.preferences.isEnabled(.templates) else { return nil }
        return TemplatePickerAction { showTemplatePicker() }
    }

    private var saveNoteAsTemplateAction: SaveNoteAsTemplateAction? {
        guard workspace.preferences.isEnabled(.templates) else { return nil }
        return SaveNoteAsTemplateAction { [workspace] in workspace.startSavingNoteAsTemplate() }
    }

    /// Opens the template list, in place of the command palette when that chose it.
    private func showTemplatePicker() {
        guard workspace.noteInFront != nil else { return }
        activePalette = .templatePicker
    }

    /// Opens the template list whose choice makes a new note. The quick switcher closes just before it runs (`QuickPalette.perform`).
    private func showNewNoteTemplatePicker() { activePalette = .newNoteTemplatePicker }

    @ViewBuilder private func creationSheet(for request: CreationRequest) -> some View {
        let directory = workspace.newFileDirectory(request.directory)
        let folderDescription = directory.rawValue.isEmpty ? workspace.title : directory.rawValue
        switch request.kind {
        case .notebook:
            NewNotebookSheet(folderDescription: folderDescription, initialOptions: workspace.preferences.notebookCreation.initialOptions()) { name, options in
                workspace.preferences.notebookCreation.remember(options)
                if request.opensInNewTab { openTabForLibraryCreation() }
                Task { await workspace.createNotebook(named: name, options: options, in: request.directory) }
            }
            .environment(templateLibrary)
        case .note, .base, .canvas:
            CreateDocumentSheet(kind: request.kind, folderDescription: folderDescription) { name in
                if request.opensInNewTab { openTabForLibraryCreation() }
                Task {
                    switch request.kind {
                    case .note: await workspace.createNote(named: name, in: request.directory)
                    case .base: await workspace.createBase(named: name, in: request.directory)
                    case .canvas: await workspace.createCanvas(named: name, in: request.directory)
                    case .notebook: break
                    }
                }
            }
        }
    }

    /// A file made from the library gets a tab of its own unless the active tab is empty,
    /// and the library steps back to show it.
    private func openTabForLibraryCreation() {
        if workspace.libraryOpeningPlacement == .newTab { workspace.openNewTab() }
        library.leaveHome()
    }

    private func displayName(for path: VaultPath) -> String {
        workspace.preferences.displayName(for: path)
    }

    /// The window's title: on the Mac a note's name without `.md`, as its inline title and Obsidian name it, whatever
    /// Show File Extensions says for the tab and the file list, so the Window menu and the toolbar read as the note does.
    private func windowTitle(for path: VaultPath) -> String {
        SettingsDevice.current == .mac && DocumentKind(path: path) == .markdown ? path.stem : displayName(for: path)
    }

    private func save() async {
        do { try await workspace.saveOpenDocuments() }
        catch { workspace.errorMessage.report(error) }
    }

    private func saveBeforeLeavingScreen() {
        #if canImport(UIKit)
        // Without it the system can suspend a slow coordinated write, such as one to iCloud
        // Drive, as soon as the app is off screen, and end the app before it finishes.
        let backgroundTask = BackgroundTaskAssertion(name: "Save open documents")
        Task {
            // First, as it is quick and local: the save may be refused, or slow enough for iPadOS to end the app.
            _ = await workspace.keepUnsavedTextInDrafts()
            await save()
            // What was typed in Settings without Return is saved as its page closes, which is too late once iPadOS ends the app.
            await workspace.typedSettings.save()
            await workspace.appearance.saveNow()
            // Plugins' views of files (an Excalidraw drawing) save what they hold too, as when
            // Obsidian closes; their writes go through the vault like any plugin write.
            await workspace.communityPlugins.saveOpenFileViews()
            backgroundTask.end()
        }
        #else
        Task {
            await save()
            await workspace.communityPlugins.saveOpenFileViews()
        }
        #endif
    }

    #if os(iOS)
    /// Upright on an iPad: the sidebar is over the documents until it is put away.
    private var isSidebarOverDocuments: Bool {
        isWindowTallerThanWide && !isCompactWidth && !Self.isSidebarHidden(columnVisibility, automaticHidesSidebar: automaticHidesSidebar)
    }
    #endif

    /// iPhone Duo's open display holds the note and one panel beside it, 951 points: with the files on one side and Links
    /// and Outline on the other the note had 260. Opening one puts the other away.
    private func makeRoomForLinksPanel() {
        if showsInspector, PencilToolbarStyle.isPhone, isSidebarBesideDocuments { columnVisibility = .detailOnly }
    }

    private var showsSidesBesideEachOther: Bool {
        !isCompactWidth && workspace.layout.isSplit && workspace.layout.splitDirection == .sideBySide
    }

    private var isSidebarBesideDocuments: Bool {
        #if os(iOS)
        // Upright an iPad's sidebar shows over the documents (`SidebarOverDocumentUpright`), never beside them.
        if isWindowTallerThanWide { return false }
        #endif
        return !isCompactWidth && !Self.isSidebarHidden(columnVisibility, automaticHidesSidebar: automaticHidesSidebar)
    }

    #if os(macOS)
    /// Whether the window is taller than wide; nil for a layout pass before the window has its size, which measures
    /// nothing: taken as a shape, an empty size read as wider than tall and showed an upright window's sidebar beside
    /// its documents, the PDF 514 of 834 points wide on the physical iPad (HUNT-317; the iPad reads `WindowShapeReader`).
    nonisolated private static func windowShape(of geometry: GeometryProxy) -> Bool? {
        geometry.size.width > 0 && geometry.size.height > 0 ? geometry.size.height > geometry.size.width : nil
    }
    #endif

    private var sidebarPresentation: LibraryPresentation {
        Self.sidebarPresentation(chosen: workspace.preferences.library.presentation, device: .current,
                                 showsWelcomeScreen: workspace.store == nil && vaultNameBeingRestored == nil)
    }

    private func windowShapeMeasured(_ measuredShape: Bool?) {
        guard let isTallerThanWide = measuredShape else { return }
        #if os(iOS)
        if !isCompactWidth {
            if !hasMeasuredWindowShape {
                // The window's first shape decides the sidebar as an explicit choice.
                columnVisibility = Self.sidebarVisibility(forFirstShapeTallerThanWide: isTallerThanWide, from: columnVisibility,
                                                          presentation: sidebarPresentation)
            } else if isTallerThanWide != isWindowTallerThanWide, !focusMode.isActive {
                // Focus keeps the documents alone in either shape.
                let turned = Self.sidebarVisibility(afterTurningUpright: isTallerThanWide, from: columnVisibility, keptSideways: sidewaysColumnVisibility,
                                                    presentation: sidebarPresentation)
                // With the turn, which is still under way: set without motion, the documents jumped by the sidebar's width in it.
                withAnimation(GraphiteMotion.animation(for: .surface)) { columnVisibility = turned.shown }
                sidewaysColumnVisibility = turned.keptSideways
            }
        }
        #else
        // Resizing the window keeps the view it showed: the sidebar beside the documents, or not (HUNT-311).
        if hasMeasuredWindowShape, isTallerThanWide != isWindowTallerThanWide {
            columnVisibility = Self.sidebarVisibility(keptAcrossTurnOf: columnVisibility, wasTallerThanWide: isWindowTallerThanWide)
        }
        #endif
        hasMeasuredWindowShape = true
        isWindowTallerThanWide = isTallerThanWide
        makeRoomForLinksPanel()
    }

    /// Links for the developer's diagnostics: the freeze recorder (`ResponsivenessLink`) and,
    /// on the iPad, a request to write down what the PDFs' touches reach (`PDFTouchCapture`).
    private static func handlesDiagnosticLink(_ url: URL) -> Bool {
        if ResponsivenessLink.handle(url) { return true }
        #if canImport(UIKit)
        return PDFTouchCapture.handle(url)
        #else
        return false
        #endif
    }

    /// A file opened from the list, a link or a search shows on a phone at once; a rename, a move or a deletion that
    /// changes the selection leaves the file list in front.
    private func selectionChanged(to selection: VaultPath?) {
        let followsFileManagement = workspace.takeSelectionChangeFromFileManagement()
        DiagnosticContext.showsFile(selection)
        if selection != nil, !followsFileManagement { showDocumentColumn() }
        if selection == nil, !isRestoringVault { showFileListWhenNothingIsOpen() }
    }

    /// What is chosen from the sidebar shown over the documents upright puts the sidebar away, as in Notes and Files.
    private func putAwaySidebarOverDocuments() {
        #if os(iOS)
        if isSidebarOverDocuments { columnVisibility = .detailOnly }
        #endif
    }

    /// In automatic mode an iPad shows only the detail column while the window is taller
    /// than wide.
    private var automaticHidesSidebar: Bool {
        #if os(iOS)
        isWindowTallerThanWide
        #else
        false
        #endif
    }

    private func showSidebar() {
        if isCompactWidth {
            #if os(iOS)
            compactColumnStack.fileListAsked(isColumnChanging: preferredCompactColumn != .sidebar)
            #endif
            preferredCompactColumn = .sidebar
            #if os(iOS)
            compactFileListRequest += 1
            #endif
            return
        }
        focusMode.leave(columnVisibility: &columnVisibility, showsInspector: &showsInspector)
        columnVisibility = Self.sidebarVisibility(revealing: columnVisibility, automaticHidesSidebar: automaticHidesSidebar)
    }

    /// A phone never shows an empty tab ("No file is open"): with nothing open (a vault with no note to open on,
    /// `WorkspaceModel.landingNote`, or the last tab closed) its file list is in front. An iPad window as narrow as a phone keeps its empty tab.
    private func showFileListWhenNothingIsOpen() {
        guard isCompactWidth, PencilToolbarStyle.isPhone, workspace.store != nil, !isSomethingOpen else { return }
        showSidebar()
    }

    /// Whether the active tab shows a file or is opening one, or shows the graph, another of Graphite's own views or a plugin's view.
    private var isSomethingOpen: Bool {
        workspace.selection != nil || workspace.activeCoreView != nil || workspace.fileBeingOpened != nil
            || workspace.activeDocument.pluginViewIdentifier != nil
    }

    /// Closing or opening iPhone Duo, and any window that becomes as narrow as a phone or wide again, goes on with what was in
    /// front. The two widths keep it in places of their own: the narrow one in its column, the wide one in the library,
    /// which is the narrow one's file list. A note opened on the open display was behind the file list once closed, and the
    /// library behind "No file is open" once opened (2026-12-24).
    private func keepWhatIsInFront(isCompact: Bool) {
        let isLibraryTheHome = workspace.preferences.library.presentation == .library
        if isCompact {
            let isLibraryInFront = isLibraryTheHome && library.isShownAsHome && workspace.layout.focusedGroup.id == workspace.layout.groups.first?.id
            if isLibraryInFront { showSidebar() } else if isSomethingOpen { showDocumentColumn() } else { showFileListWhenNothingIsOpen() }
        } else {
            // A note Home was still taking to the file list stays in its tab, which the wide window has: closing it now
            // would put "No file is open" over the library.
            workspace.keepDocumentLeftForFileList()
            guard isLibraryTheHome else { return keepNoteInFrontOfFiles() }
            if preferredCompactColumn == .sidebar { library.comeBackHome() } else if isSomethingOpen { library.leaveHome() }
        }
    }

    /// iPhone Duo opened upright on a note: the split view shows its sidebar by itself as it gets its columns back, and there
    /// it lies over the note and ends the typing (seen in a hosted test, 2026-12-24). It is put away after that update; opened
    /// sideways, the sidebar is as it was when the device was closed. A file list that was in front stays there.
    private func keepNoteInFrontOfFiles() {
        #if os(iOS)
        guard preferredCompactColumn == .detail, isSomethingOpen else {
            columnVisibility = .all
            return
        }
        isNoteStayingInFront = true
        DispatchQueue.main.async {
            if isSidebarOverDocuments {
                columnVisibility = .detailOnly
            } else if !isWindowTallerThanWide, let sidewaysColumnVisibility {
                columnVisibility = sidewaysColumnVisibility
            }
            isNoteStayingInFront = false
        }
        #endif
    }

    #if os(iOS)
    /// The window asked for the list or a tap on Back did, and the stack goes back to it; reported by SwiftUI while a note
    /// asked for since is still on its way in, the note stays asked for (HUNT-1190).
    private func compactColumnBecameFileList() {
        if compactColumnStack.isFileListWanted() { compactFileListRequest += 1 } else { preferredCompactColumn = .detail }
    }

    /// Takes a phone's stack back to the file list when asked; once the list is in front, the file Home left there
    /// closes (HUNT-401).
    private var compactFileListReveal: CompactFileListReveal {
        CompactFileListReveal(request: compactFileListRequest, columnStack: compactColumnStack,
                              isFileListAsked: { preferredCompactColumn == .sidebar },
                              fileListInFront: { workspace.phoneFileListCameToRestInFront() })
    }
    #endif

    /// On a phone, shows the document rather than the file list; an iPad's sidebar over the document is put away, and one
    /// beside it stays.
    private func showDocumentColumn() {
        // A file Home was taking to the list, shown again before it closed, stays open (HUNT-401).
        workspace.keepDocumentLeftForFileList()
        if isCompactWidth {
            #if os(iOS)
            compactColumnStack.documentAsked()
            #endif
            preferredCompactColumn = .detail
        } else {
            putAwaySidebarOverDocuments()
        }
    }

    private func toggleFocusMode() {
        withAnimation(GraphiteMotion.commandAnimation(for: .control)) {
            if focusMode.isActive {
                focusMode.leave(columnVisibility: &columnVisibility, showsInspector: &showsInspector)
            } else {
                focusMode.enter(columnVisibility: &columnVisibility, showsInspector: &showsInspector)
            }
        }
    }

    /// The picture zoomed in over the window, while one is.
    @ViewBuilder private var imageZoom: some View {
        if let path = workspace.viewedImage, let root = workspace.folderAccess?.root,
           let location = try? path.url(in: root) { // An invalid path zooms into nothing.
            ImageZoomOverlay(location: location, title: path.name, drawOnImage: drawOnViewedImage(path), gallery: workspace.viewedImageGallery,
                             removal: workspace.removalOfViewedPicture(), naming: workspace.namingOfViewedPicture(), close: closeImageZoom)
            .keepsScrollsFromViewsBehind()
            .transition(ImageZoomOverlay.transition)
        }
    }

    private func closeImageZoom() {
        withAnimation(GraphiteMotion.animation(for: .surface)) { workspace.viewedImage = nil }
    }

    /// Closes the zoom and opens the drawing editor over its image; nil where the image did
    /// not come from a note, is not a picture to draw on, drawings are off, or on the Mac.
    private func drawOnViewedImage(_ path: VaultPath) -> (() -> Void)? {
        #if canImport(UIKit)
        guard workspace.preferences.isEnabled(.drawings), DrawableImages.canDrawOn(path), let notePath = workspace.viewedImageNote else { return nil }
        return {
            workspace.viewedImage = nil
            Task { await workspace.beginDrawingOnImage(at: path, fromNote: notePath) }
        }
        #else
        return nil
        #endif
    }

    #if canImport(UIKit)

    /// Reopens a drawing whose editor was open when the system ended the app, with its
    /// unsaved strokes, as if the app had never left.
    private func reopenDrawingDraft(forVault vaultIdentifier: UUID) async {
        let drafts = workspace.processServices.drawingDrafts
        let recoveredDrafts = await drafts.drafts(forVault: vaultIdentifier)
        guard let recoveredDraft = recoveredDrafts.first(where: { recoveredDraft in !drafts.isOpenInThisProcess(recoveredDraft.draft.requestIdentifier) }),
              workspace.currentVaultIdentifier == vaultIdentifier, workspace.drawingBeingEdited.request == nil,
              let root = workspace.folderAccess?.root else { return }
        drafts.markOpenInThisProcess(recoveredDraft.draft.requestIdentifier)
        do {
            let request = try recoveredDraft.editorRequest(inVaultAt: root)
            // A new drawing's embed goes into its note, which must be open when it is saved.
            if case .newDrawing(let notePath, _) = request.target, workspace.openMarkdownSession(at: notePath) == nil {
                _ = await workspace.open(notePath)
            }
            // A recovered draft was not opened from a picture on screen.
            workspace.drawingBeingEdited.sourceFrame = nil
            workspace.drawingBeingEdited.request = request
        } catch {
            drafts.removeDraft(withIdentifier: recoveredDraft.draft.requestIdentifier)
        }
    }
    #endif
}
