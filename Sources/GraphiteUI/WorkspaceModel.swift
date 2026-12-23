/**
 * File: WorkspaceModel.swift
 * --------------------------
 * Layer: UI
 * Description: The open vault's workspace: its files, tabs, index and services.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.165
 * Date: 23/12/2026
 */

import Foundation
import Observation
import GraphiteCore
import GraphiteIndex
import GraphiteApple

@MainActor @Observable
final class WorkspaceModel {
    /// Beyond this many changed paths, one reconciling scan is cheaper than refreshing each.
    static let maximumIncrementalRefreshCount = 200

    var folderAccess: FolderAccess?
    /// The open vault's entry in `vaultLibrary`.
    private(set) var currentVaultIdentifier: UUID? {
        didSet { if currentVaultIdentifier != oldValue { processServices.openWindows.vaultDidOpen() } }
    }
    let vaultLibrary: VaultLibrary
    /// The preferences the per-vault keys below are written to. The app's are the standard
    /// ones; a test or a hosted launch gives its own (`ProcessServices`).
    let deviceDefaults: UserDefaults
    /// Where the files kept for each vault outside it (indexes, File recovery copies,
    /// unfinished recordings) live: the system's folders, or temporary ones for tests.
    let applicationFolders: ApplicationFolders
    var store: VaultStore?
    var index: VaultIndex?
    var rootEntries: [VaultEntry] = []
    /// False from the moment a vault opens until its root was first listed: an empty
    /// `rootEntries` then says nothing about the vault.
    var hasListedRoot = false
    /// Counts the changes known to each folder, which rows and the library showing it list
    /// again for (`WorkspaceDirectoryListing.swift`).
    var folderListingVersions: [VaultPath: Int] = [:]
    /// The file list's rows, on the platforms that draw them with SwiftUI; replaced with the vault.
    @ObservationIgnored var fileTreeContents = FileTreeContents()
    /// Which root listing is the latest asked for: an older one finishing later is dropped.
    @ObservationIgnored var rootListingNumber = 0
    /// Those waiting for the scan under way to end (`isIndexCompleteAfterRunningScan`).
    @ObservationIgnored var runningScanWaits: [AsyncStream<Void>.Continuation] = []
    /// The last update of the tasks linked to reminders (`updateLinkedTasksAndReminders`): each update waits for the one
    /// before it, so none decides from a reading older than another's result.
    @ObservationIgnored var linkedTasksUpdate: Task<Void, Never>?
    @ObservationIgnored var rootListingInFlight: Task<Void, Never>?
    /// The root folder's own date just before its last listing, and when, on `clock`, the
    /// window last stopped being in front; together they tell whether coming back needs a listing.
    @ObservationIgnored var rootDateAtLastListing: Date?
    /// The files Graphite saved, and their folders' listings, in a vault sorted by modified time (`placeSavedFiles`).
    @ObservationIgnored var folderListingsAfterSaves = FolderListingsAfterSaves()
    /// The file another app opened last, being shown or imported: the next one waits for it (`importOpenedFile`).
    @ObservationIgnored var lastOpenedFile: Task<Void, Never>?
    /// Another app changed what cannot be named, and the next scan says whether it shows.
    @ObservationIgnored var isRefreshWaitingForScan = false
    @ObservationIgnored var timeLeftFront: Duration?
    /// The vault's settings files when they were last read.
    @ObservationIgnored var settingsFilesRevisionAtLastReading: [String: SettingsFileStamp]?
    /// What the person was last told about each settings file the vault could not read, so
    /// the same problem is not reported again each time the window comes to the front.
    @ObservationIgnored var reportedSettingsProblems: [SettingsProblem: String] = [:]
    /// Folders open in the sidebar, remembered per vault as Obsidian remembers them. Stored before observers hear of it, as
    /// `MarkdownSession.viewMode`: a folder's row that SwiftUI first drew from inside that notice read the folders as they
    /// were, was not drawn again, and so stayed closed and never listed its contents.
    var expandedFolders: Set<VaultPath> {
        get {
            access(keyPath: \.expandedFolders)
            return storedExpandedFolders
        }
        set {
            guard newValue != storedExpandedFolders else { return }
            storedExpandedFolders = newValue
            withMutation(keyPath: \.expandedFolders) {}
            guard let currentVaultIdentifier else { return }
            deviceDefaults.set(newValue.map(\.rawValue).sorted(), forKey: Self.expandedFoldersKey(for: currentVaultIdentifier))
        }
    }
    @ObservationIgnored private var storedExpandedFolders: Set<VaultPath> = []
    /// The Mac file tree's selected rows while the tree has the keyboard, empty otherwise: what the File menu's file
    /// commands act on in place of the file in front (`FileMenuFileItems`).
    var fileTreeKeyboardSelection: [VaultEntry] = []

    private static func expandedFoldersKey(for vaultIdentifier: UUID) -> String {
        "GraphiteExpandedFolders." + vaultIdentifier.uuidString
    }
    /// A move whose link updates wait for the person's answer.
    var pendingMove: PendingMove?
    /// A deletion waiting for confirmation ("Confirm file deletion").
    var pendingDeletion: VaultPath?
    /// Several items chosen together, waiting for one confirmation (`requestDeletion(of:undoIsVisible:)` with several paths).
    var pendingDeletionOfItems: [VaultPath]?
    /// What the file list can take back, for a few seconds (`FileUndoBar`).
    let fileUndo: FileUndoModel
    /// A rename, move, or new folder sheet on screen.
    var fileSheet: FileSheet?
    /// The file chooser of Import… (the Mac's File menu and New menu) on screen; what is chosen is copied into the vault.
    var isChoosingFilesToImport = false
    /// The window's file tree, which names new items and renames in its rows when it is on screen
    /// (`requestRename`, `requestNewFolder`, `beginNamingInFileTree`); the sheets stand in when it is not.
    @ObservationIgnored weak var fileTreeNaming: (any FileTreeNaming)?
    /// The Mac's library on screen, which renames a tile of its folder in place when the tree does not show the item.
    @ObservationIgnored weak var libraryNaming: (any FileTreeNaming)?
    /// The note's title being typed in, on the iPhone and the iPad.
    @ObservationIgnored weak var titleNaming: (any NameBeingTyped)?
    /// What the window does with names still being typed as it leaves its vault.
    @ObservationIgnored let vaultLeaving = VaultLeaving()
    /// The notebook import running or showing its report: nil until notebooks are imported and again once its report is
    /// closed (`importNotebooks`, `endNotebookImport`), so the import holds nothing while it is not used.
    var notebookImport: NotebookImportSession?
    /// The sheet of Import from Notion on screen, with the folder the export goes into (`NotionImportSheet`).
    var notionImportChoice: NotionImportChoice?
    /// The import of Notion's export running or showing its summary: nil until one starts and again once its summary is
    /// closed (`importNotionExport`, `endNotionImport`), so nothing of the Importer exists while it is not used.
    var notionImport: NotionImportSession?
    /// Files opened in Graphite from another app while no vault was open and several are known, waiting for the person
    /// to choose the vault they go into (`importOpenedFiles(_:into:)`).
    var openedFilesAwaitingVault: OpenedFilesAwaitingVault?
    /// Files and folders with a move or rename under way; a second request for one is
    /// ignored (the title bar can report the same rename twice).
    var pathsBeingMoved: Set<VaultPath> = []
    /// The index learning where the last moves put things, which the next move waits for.
    @ObservationIgnored var indexRefreshFollowingMoves: Task<Void, Never>?
    /// How each move that waited for the person's "Update links?" answer ended, by the moved
    /// path, until whoever waited for it (a plugin's rename) takes it.
    @ObservationIgnored var answeredMoveOutcomes: [VaultPath: FileMoveOutcome] = [:]
    /// Moved paths whose "Update links?" answer is being carried out, from the answer until
    /// `resolve` returns; by then each has an outcome or a question of its own.
    @ObservationIgnored var pathsMovingAfterAnswer: Set<VaultPath> = []
    /// The moves and renames asked for, of an item or of a property in every note, from the request until all is written or a
    /// question about it is asked: quitting waits for them.
    @ObservationIgnored let vaultChangesAskedFor = WorkUnderWay()
    /// Those of them that change files now. An item that has moved while the notes linking to it still name its old place
    /// must not be left so: Graphite stays open until they are written.
    @ObservationIgnored let vaultChangesUnderWay = WorkUnderWay()
    /// The open tabs and the split, remembered per vault.
    var layout = TabLayout() {
        didSet {
            guard layout != oldValue else { return }
            // Views that show only the focused file or its history are not redrawn when
            // focus moves within a note, the divider is dragged, or a background tab changes.
            if selection != layout.activeTab.path { selection = layout.activeTab.path }
            if history != layout.activeTab.history { history = layout.activeTab.history }
            if activeTabID != layout.activeTab.id { activeTabID = layout.activeTab.id }
            if activeCoreView != layout.activeTab.coreView { activeCoreView = layout.activeTab.coreView }
            if openTabCount != layout.allTabs.count { openTabCount = layout.allTabs.count }
            // Histories are not saved, so moving through them writes nothing.
            if layout.saved != oldValue.saved { saveTabLayout() }
        }
    }
    /// How many times the tabs that are saved (`layout.saved`, with the plugins' views they show)
    /// have changed, for views that act on such a change without reading `layout`, which would
    /// redraw them with every move of focus, history step and edit of a background tab.
    private(set) var savedLayoutChangeCount = 0

    /// The window has other tabs to keep for its relaunch (`windowTabsToKeep`).
    func tabsToKeepDidChange() { savedLayoutChangeCount += 1 }

    /// Set when a rename, a move or a deletion changed `selection`, until `GraphiteRootView`
    /// takes it (`takeSelectionChangeFromFileManagement`): on a phone the file list stays
    /// in front while the person manages files, and only opening a file shows the document.
    @ObservationIgnored var selectionChangeIsFromFileManagement = false
    /// The tab whose file the phone's Home left for the file list, until it is closed there
    /// (`closeDocumentLeftForFileList`) or shown again (HUNT-401).
    @ObservationIgnored var tabLeftForFileList: UUID?
    /// The vault `layout` is saved for; nil while a vault is being opened, so the layout
    /// being replaced is not saved over the new vault's.
    var layoutVaultIdentifier: UUID?
    /// True from the moment a vault opening sets the vault's store until the vault's tabs are
    /// laid out. The tabs wait for the vault's settings, so the documents column shows its
    /// progress view meanwhile, rather than one empty tab that the vault's tabs then replace.
    private(set) var isLayingOutVaultTabs = false
    /// The documents open in the tabs, by tab.
    @ObservationIgnored var tabDocuments: [UUID: TabDocument] = [:]
    /// Files picked together in the file list for plugins' actions on several files
    /// (`files-menu`); nil while the list is not picking files.
    var pickedSidebarFiles: Set<VaultPath>?
    /// What this window's sidebar and inspector list.
    let sidePanels: WindowSidePanels
    /// Plugins' sidebar views and the one the sidebar showed, saved with the layout so they
    /// open again after a restart (`CommunityPluginViews.swift`).
    @ObservationIgnored var restorableSidebarPluginViews: (views: [SavedTabLayout.PluginView], shownViewType: String?) = ([], nil)
    /// The native editors of recently hidden notes, kept with their undo history.
    @ObservationIgnored let markdownEditorRetention = MarkdownEditorRetention()
    /// Pasted and dropped files still being written, or waiting for a move of their note: they are nowhere else yet.
    @ObservationIgnored var attachmentSavesUnderWay: [UUID: Task<Void, Never>] = [:]
    /// Bases inside the open vault's notes keep their results here while scrolled out of
    /// sight. Replaced when another vault opens, since its models read the old vault.
    @ObservationIgnored private(set) var embeddedBaseModelCache = EmbeddedBaseModelCache()
    /// File recovery's copies for the open vault.
    var fileRecovery: FileRecoveryStore?
    /// The copying or moving of copies asked for last (`workOnRecoveryCopies`).
    @ObservationIgnored var latestRecoveryWork: Task<Void, Never>?
    /// The File recovery sheet on screen.
    var fileRecoveryRequest: FileRecoveryRequest?
    /// Passwords of protected PDFs unlocked since launch. Kept in memory only, never saved.
    @ObservationIgnored var pdfPasswords: [VaultPath: String] = [:]
    /// Recently opened files, remembered per vault, for the quick switcher.
    /// Kept by the process, so windows on one vault share the list (`RecentFilesStore`).
    var recentFiles: RecentFiles {
        get { currentVaultIdentifier.map { vaultIdentifier in processServices.recentFilesStore.recentFiles(forVault: vaultIdentifier) } ?? RecentFiles() }
        set {
            guard let currentVaultIdentifier else { return }
            processServices.recentFilesStore.update(newValue, forVault: currentVaultIdentifier)
        }
    }

    /// The file of the focused tab. Kept in step with `layout`.
    private(set) var selection: VaultPath?
    /// The file being loaded into a tab, whose row the phone's list marks from the tap on (`OpenNoteMark`).
    private(set) var fileBeingOpened: VaultPath?
    /// Counts the times a tab or a file open already was chosen: when it was in front before, no part of `layout` changes,
    /// and this tells the library home over it to step back (`TabGroupPane`).
    var openDocumentChoiceCount = 0
    /// Whether the library covers the first side's documents, as the window's home in Library mode (`TabGroupPane` tells it).
    var isLibraryOverFirstSide = false
    /// The focused tab, kept in step with `layout`; nil until the layout first changes. The
    /// focused document is found through it, so the views that show it, the window's root
    /// view among them, are not updated for every change of the layout, such as each frame
    /// of a drag of the split's divider.
    private(set) var activeTabID: UUID?
    /// The core plugin view the focused tab shows, such as the graph; kept in step with `layout`.
    private(set) var activeCoreView: WorkspaceTab.CoreView?
    /// How many tabs are open, kept in step with `layout`, for the tabs button.
    private(set) var openTabCount = 1
    /// The focused tab's note or PDF, once loaded.
    var markdownSession: MarkdownSession? { activeDocument.loadedPath == selection ? activeDocument.markdownSession : nil }
    var pdfSession: PDFSession? { activeDocument.loadedPath == selection ? activeDocument.pdfSession : nil }
    /// Back and forward through the focused tab. Kept in step with `layout`.
    private(set) var history = NavigationHistory()
    var searchQuery = ""
    /// Increases when a command asks for the sidebar's search field.
    var searchFocusRequest = 0
    /// Increases when the phone's Home asks the file list for the vault's root (`showVaultRootForPhoneHome`): the list
    /// scrolls to its top, and the library goes to the root folder.
    var fileListHomeRequest = 0
    /// Increases when results the sidebar shows were asked for from a view outside it, such as a tag
    /// in the note's inspector; the root view brings the sidebar forward, without focusing its field.
    var searchResultsRevealRequest = 0
    /// A file "Reveal current file" asked the sidebar to show; the root view shows the sidebar,
    /// and the sidebar scrolls to the file and clears the request. Told twice, as `FileTreeContents.rows`: a sidebar first
    /// drawn from inside the first notice read no request and never scrolled. Not stored before the first notice, or that
    /// sidebar would clear the request before the root view read it.
    var fileRevealRequest: FileRevealRequest? {
        didSet { withMutation(keyPath: \.fileRevealRequest) {} }
    }
    /// Increases when a `graphite://` link opened a file: the root view shows it on a phone even when it was the file
    /// already selected, whose selection does not change.
    var linkedFileShowRequest = 0
    var searchResults: [SearchResult] = []
    /// Where more results start; nil when every result is shown.
    private(set) var searchContinuation: SearchContinuation?
    private(set) var isLoadingMoreSearchResults = false
    /// The index's version when the last search that ended was asked for, and how long that search took; the sidebar runs an open
    /// search again by them. No view draws them.
    @ObservationIgnored private(set) var searchedIndexVersion: Int?
    @ObservationIgnored private(set) var lastSearchDuration: Duration = .zero
    var errorMessage: String?
    /// Something that happened as asked but not quite as expected; a banner over the
    /// document shows it (`NoticeBanner`) rather than an alert.
    var notice: String?
    /// The document whose opening the notice came with: its selection keeps the notice (`clearNoticeOnSelectionChange`).
    var noticeComesWithSelection: VaultPath?
    /// A link that asks for the clipboard, waiting for the person's answer.
    var linkClipboardQuestion: LinkClipboardQuestion?
    /// The clipboard's text for the note a link makes (`clipboard`); a test gives its own.
    @ObservationIgnored var readClipboardText: () -> String? = { Pasteboard.text }
    var indexingMessage = ""
    var isIndexing = false
    /// How far the running scan of the vault has come, once it has run long enough to say; nil otherwise.
    private(set) var indexingProgress: IndexingProgress?
    var directoryVersion = 0
    /// Rises each time New Note from Template is chosen in a New menu; the window then opens its template list.
    var newNoteFromTemplateRequestCount = 0
    /// Moves when a theme or snippet file is added, changed or removed, which no listing shows.
    var styleFilesVersion = 0
    /// Changes whenever a drawing file is rewritten, or files change that cannot be told by name, so previews reload
    /// their images; an embed adds its own file's changes (`embeddedFileChanges`).
    var drawingVersion = 0
    /// How many times each picture, PDF, canvas or media file changed, which an embed of it is drawn again for alone.
    @ObservationIgnored let embeddedFileChanges = EmbeddedFileChanges()
    /// Changes after the index takes in new file contents, so open bases run again, and the
    /// PostgreSQL Mirror copies the changes.
    var indexVersion = 0 {
        didSet {
            schedulePostgreSQLMirrorCopy()
            scheduleCalendarCopy()
        }
    }
    /// The vault's property names read for suggestions, kept until the index changes (`PropertySuggestions`).
    @ObservationIgnored var propertySuggestionCache: PropertySuggestionCache?
    /// The vault's Select and Status choices (`.obsidian/graphite-property-choices.json`).
    @ObservationIgnored let propertyChoiceBook = PropertyChoiceBook()
    /// The vault's property sets (`.obsidian/graphite-property-sets.json`).
    @ObservationIgnored let propertySetBook = PropertySetBook()
    /// Each property's values read for suggestions, kept until the index changes (`PropertySuggestions`).
    @ObservationIgnored var propertyValueSuggestionCache: PropertyValueSuggestionCache?
    /// The vault's tags read for suggestions, most used first, kept until the index changes (`PropertySuggestions`).
    @ObservationIgnored var tagSuggestionCache: (key: SuggestionCacheKey, tags: [TagCount])?
    /// Which files Graphite's own save changed for the newest `indexVersion`; open bases that
    /// none of them can affect do not run again.
    @ObservationIgnored var lastIndexChange: BaseContentChange?
    /// The `indexVersion` of the newest change that may have altered what the graph, the Tags view
    /// and the Properties view show: files, links, tags, aliases or properties. Typing in a note's
    /// text moves `indexVersion` and not this.
    var structureVersion = 0
    /// How far this window has shown what refreshes of the index changed, its own and those of other windows on the vault.
    @ObservationIgnored var shownIndexFactsVersion = IndexFactsVersion()
    /// The files each recent change touched (`recordIndexChange`).
    var indexChangeLog = IndexChangeLog()
    /// Changes when Graphite writes `.obsidian/types.json`, so lists of property types reload.
    var propertyTypesVersion = 0
    var vaultSettings = ObsidianSettings()
    /// Obsidian's appearance settings for the open vault (`.obsidian/appearance.json`).
    /// Changed through `applyVaultAppearance` and `updateVaultAppearance` only, which keep
    /// the resolved fonts and the accent in step (`WorkspaceAppearance.swift`).
    var vaultAppearance = ObsidianAppearance()
    /// The fonts `vaultAppearance` names, resolved once per change.
    var noteTypography = NoteTypography.standard
    /// The vault's Obsidian theme as notes draw it (`WorkspaceTheme.swift`), or nil for Graphite's look.
    var noteTheme: NoteThemeStyle?
    @ObservationIgnored var themeRefreshTask: Task<Void, Never>?
    @ObservationIgnored let themeResolver = ThemeTokenResolver()
    @ObservationIgnored var lastThemeInputs: ThemeResolverInputs?
    /// The pending write of a font size or font changed here, which waits for a pinch or
    /// the slider to come to rest.
    @ObservationIgnored var pendingAppearanceSave: Task<Void, Never>?
    /// The appearance settings as they were before the changes not written yet: only what differs from them is written.
    @ObservationIgnored var appearanceBeforeUnsavedChanges: ObsidianAppearance?
    /// Obsidian's Templates and Daily notes settings for the open vault, as read from its files
    /// (`WorkspaceTemplates.swift`). Each is replaced whenever a vault opens.
    var templateSettingsReading = VaultSettingsReading.read(TemplateSettings())
    var dailyNoteSettingsReading = VaultSettingsReading.read(DailyNoteSettings())
    /// The vault's keyboard shortcuts, with its changes in `.obsidian/hotkeys.json`.
    let keyboardShortcuts = VaultKeyboardShortcuts()
    /// The Format and Insert menus of the note being edited, which the Mac's menu bar shows.
    let editorMenus = EditorMenuRegistry()
    /// Obsidian's bookmarks, from `.obsidian/bookmarks.json`.
    var bookmarks = BookmarkList()
    /// The whole vault's graph, built once per change of the vault's files, links, tags and aliases, and the index it
    /// was read from: a vault being left keeps its index until the next one's is open, and a graph asked for meanwhile
    /// is the old vault's, whatever the structure version (HUNT-384).
    @ObservationIgnored var graphCache: (index: ObjectIdentifier, structureVersion: Int, graph: LinkGraph)?
    /// Where the graph view left its nodes, so it opens as it was.
    @ObservationIgnored var graphPositions: [String: SIMD2<Double>] = [:]
    /// Whether the graph view is on screen.
    /// The notes the map places, read once per index change.
    @ObservationIgnored var placedNotesCache: (index: ObjectIdentifier, structureVersion: Int, propertyNames: [String], notes: [PlacedNote])?
    /// Whether the map view is on screen.
    var isMapPresented = false
    /// The note the map view opens centred on (Show on Map); nil frames every note.
    var mapFocusPath: VaultPath?
    /// Whether the vault list is on screen. Settings asks for it too, from its own window on the Mac.
    var isVaultManagerPresented = false
    /// An unfinished recording offered back, one at a time.
    var recordingRecoveryOffer: RecoverableRecording?
    /// Unfinished recordings whose saving just failed: not offered again until the next launch, so the alert does not
    /// come straight back with the error. The recording stays on disk for then.
    @ObservationIgnored var recordingsNotOfferedAgain: Set<URL> = []
    /// Files that iCloud or another file provider keeps other versions of, among those
    /// the sidebar lists and the tabs show (see `WorkspaceConflictVersions.swift`).
    var conflictedPaths: Set<VaultPath> = []
    /// The Versions sheet on screen.
    var conflictVersionsRequest: ConflictVersionsRequest?
    /// The note whose Share is on screen (`NoteSharePresentation`).
    var noteShareRequest: NoteShareRequest?
    /// The files the system's share sheet is shown with (`FileSharePresentation`).
    var fileShareRequest: FileShareRequest?
    /// The Share… chosen last; one chosen before it, still saving, then shows nothing.
    @ObservationIgnored var latestFileShare: UUID?
    /// The note on its way to the Templates folder, while its name and group are chosen (`NoteTemplatePresentation`).
    var noteTemplateSaveRequest: NoteTemplateSaveRequest?
    /// The provider's kept versions; tests replace it with versions of their own making.
    @ObservationIgnored var conflictVersionStore: any ConflictVersionStore = FileProviderConflictVersions()
    @ObservationIgnored var pendingConflictChecks: [VaultPath] = []
    /// The same paths as `pendingConflictChecks`, to tell at once whether one is waiting.
    @ObservationIgnored var pendingConflictCheckPaths: Set<VaultPath> = []
    /// Files asked about since the vault opened; a file listed again is not asked again, since
    /// a version it gains or loses is reported as a change to it.
    @ObservationIgnored var conflictCheckedPaths: Set<VaultPath> = []
    @ObservationIgnored var conflictCheckTask: Task<Void, Never>?
    var drawingEditorRequest: DrawingEditorRequest?
    /// Whether a sheet is open over this window's Settings: a window of its own on the Mac (`FrontmostWindow`).
    #if os(macOS)
    @ObservationIgnored var hasSettingsSheet = false
    #else
    var hasSettingsSheet: Bool { settingsSheetWatch?.hasSheet ?? false }
    @ObservationIgnored weak var settingsSheetWatch: SettingsSheetWatchView?
    #endif
    /// The note the zoomed image came from, so the zoom can offer to draw on it.
    @ObservationIgnored var viewedImageNote: VaultPath?
    /// The picture zoomed in over the window (`ImageZoomOverlay`), with the open note behind it, and the
    /// pictures of the note it was opened from, which the phone's viewer swipes through. One value, so a
    /// picture opened from anywhere else never shows another note's pictures.
    var viewedPicture: ViewedPicture?
    /// The image zoomed in. Setting it shows that picture alone, without a note's pictures; nil closes the zoom.
    var viewedImage: VaultPath? {
        get { viewedPicture?.path }
        set { viewedPicture = newValue.map { path in ViewedPicture(path: path) } }
    }
    /// The pictures of the note the zoomed picture was opened from; nil for a picture opened alone.
    var viewedImageGallery: PictureGallery? { viewedPicture?.gallery }
    /// A heading to show in the focused tab's note (from `[[Note#Heading]]` or the outline).
    var headingScrollRequest: HeadingScrollRequest? {
        get { activeDocument.headingScrollRequest }
        set { activeDocument.headingScrollRequest = newValue }
    }
    let preferences: GraphitePreferences
    /// The PostgreSQL Mirror core plugin's copies of the open vault.
    let postgreSQLMirror: PostgreSQLMirrorController
    /// The Calendar Copy core plugin's copies of the open vault into Apple Calendar.
    let calendarCopy: CalendarCopyController
    let recording = RecordingController()
    /// The window's reading, while the Read Aloud core plugin is on; nil while it is off, so
    /// no speech engine, voice library or renderer exists and no Read Aloud control shows.
    private(set) var readAloud: ReadAloudController?
    /// Callouts the person expanded or collapsed, which Read Aloud follows.
    let calloutFolds = CalloutFoldStore()
    /// Jumps, section skips, the listening queue and remembered places for Read Aloud; nil
    /// while Read Aloud is off.
    private(set) var readAloudNavigator: ReadAloudNavigator?
    /// What every window of the app shares: the place store, the add-on packs and what builds
    /// `readAloud` when the plugin is on at launch or turned on later.
    @ObservationIgnored let processServices: ProcessServices
    /// The open vault's Obsidian community plugins, which every window on the vault shares
    /// (`CommunityPluginHosts`); before a vault opens, an idle host of the window's own.
    private(set) var communityPlugins: CommunityPluginHost
    /// The open vault's math snippets, which read nothing until a note is edited with Math Snippets on.
    @ObservationIgnored private(set) lazy var mathSnippets = MathSnippetLibrary(store: { [weak self] in self?.store })
    /// A window to open on this vault, asked for by "Open in New Window"; the window's scene
    /// opens it and clears the request.
    var newWindowRequest: GraphiteWindowContent?
    /// What Settings holds typed for this window's vault, which quitting saves too.
    @ObservationIgnored let typedSettings = TypedSettings()
    /// The PDFs embedded in this window's notes, which its views read from the environment.
    let embeddedPDFSessions = EmbeddedPDFSessions()
    /// The open vault's videos on this device, which its video embeds and Settings read from the environment.
    let videoDownloads: VideoDownloads
    /// The passes that offload the videos the device's delay makes due, while the app is in front (`startVideoOffloadPasses`).
    @ObservationIgnored var videoOffloadPasses: Task<Void, Never>?
    #if canImport(UIKit)
    /// The PDF view of the tab left last, kept so showing it again builds nothing (`HiddenPDFViews`).
    @ObservationIgnored let hiddenPDFViews = HiddenPDFViews(notificationCenter: .default)
    #endif
    /// Takes turns for opening vaults, so a second pick while the first opens does not interleave with it.
    private let vaultSwitches = VaultSwitchQueue()
    /// The window closed while a vault was opening in it, which is let go of again once it has opened.
    @ObservationIgnored private var closedDuringVaultOpening = false
    /// This window among the process's windows (`OpenWindows`), for what one window runs at a time.
    @ObservationIgnored private(set) lazy var openWindow = OpenWindow(
        name: { [weak self] in self?.windowName ?? "" },
        isRecording: { [weak self] in self?.recording.state.isActive ?? false },
        isReadingAloud: { [weak self] in self?.readAloud?.isReading ?? false },
        stopReadingAloud: { [weak self] in self?.readAloud?.stop(); self?.readAloud?.showsReader = false },
        saveOpenDocuments: { [weak self] in try await self?.saveBeforeQuitting() },
        hasMoreToSave: { [weak self] in self?.hasMoreToSaveBeforeQuitting ?? false },
        lossesByQuitting: { [weak self] in self?.lossesByQuittingNow() ?? [] },
        keepUnsavedDocuments: { [weak self] writesPDFCopies in await self?.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: writesPDFCopies) ?? true },
        presentProblem: { [weak self] problem in self?.errorMessage = problem },
        hasVaultOpen: { [weak self] url in self?.hasVaultOpen(of: url) ?? false },
        openVaultIdentifier: { [weak self] in self?.currentVaultIdentifier },
        hasFileInTab: { [weak self] location in self?.hasFileInTab(at: location) ?? false },
        follow: { [weak self] url in await self?.followFromAnotherWindow(url) },
        corePluginDidSwitch: { [weak self] plugin, isEnabled in self?.runCorePlugin(plugin, isEnabled) },
        saveCanvases: { [weak self] folder in await self?.saveCanvasesWithUnsavedEdits(inside: folder) ?? [] },
        saveEdits: { [weak self] item in try await self?.saveEdits(ofItemAt: item) })
    /// Set by indexing when a scan of the whole vault finishes; tests that fill the index
    /// themselves set it too.
    var hasCompletedIndexScan = false
    /// The index finished a scan on an earlier launch: it is complete but for what changed since.
    var indexFinishedAnEarlierScan = false
    /// Whether what the index answers can be shown as the vault's: after a scan this launch, or
    /// from the last one. Acting on a name no file has still asks for `hasCompletedIndexScan`.
    var isIndexUsable: Bool { hasCompletedIndexScan || indexFinishedAnEarlierScan }
    private var monitor: VaultMonitor?
    /// This window's hold on the open vault's index, which every window on the vault shares
    /// with its scans (`VaultIndexRegistry`).
    @ObservationIgnored private var indexLease: VaultIndexLease?
    /// Hears the scans of the open vault's index, whichever window asked for them; ended
    /// with the lease, so a scan of a vault left reports nothing into the next.
    @ObservationIgnored private var indexEventsTask: Task<Void, Never>?
    /// Reads notes iCloud is downloading into the index as they arrive (`WorkspaceCloudNotes.swift`).
    @ObservationIgnored var cloudNoteReading: Task<Void, Never>?
    /// Notes the last scan found but could not read yet, such as cloud files not downloaded.
    private var pendingContentFileCount = 0
    private var externalChangeTask: Task<Void, Never>?
    private var pendingExternalChanges: Set<URL> = []
    let resolver = AttachmentResolver()
    /// What the delays of the workspace and of the sessions it opens are counted on: the
    /// settling of external changes and canvas autosave.
    let clock: any ApplicationClock
    /// What a person feels as something they asked for is done.
    @ObservationIgnored var commitFeedback = CommitFeedback()

    /// One window's workspace over the services every window shares: the preferences, the
    /// vault list, the place store and the folders, with its delays counted on `clock`. The
    /// app builds the services once per process and a workspace for each window.
    init(processServices: ProcessServices, clock: any ApplicationClock) {
        self.clock = clock
        fileUndo = FileUndoModel(clock: clock)
        postgreSQLMirror = PostgreSQLMirrorController(clock: clock, copyStore: MirroredVaultCopyStore(defaults: processServices.defaults))
        calendarCopy = CalendarCopyController(clock: clock, store: processServices.calendarCopyStore, defaults: processServices.defaults)
        self.processServices = processServices
        deviceDefaults = processServices.defaults
        sidePanels = WindowSidePanels(deviceDefaults: processServices.defaults)
        applicationFolders = processServices.applicationFolders
        preferences = processServices.preferences
        vaultLibrary = processServices.vaultLibrary
        videoDownloads = VideoDownloads(openVideos: processServices.openVideos)
        communityPlugins = CommunityPluginHost(defaults: processServices.defaults)
        if let applicationSupportFolder = processServices.applicationFolders.applicationSupportFolder {
            recording.recoveryFolderLocation = { try RecordingRecoveryFolder.location(in: applicationSupportFolder) }
        }
        if preferences.isEnabled(.readAloud) { startReadAloud() }
        processServices.openWindows.add(openWindow)
    }

    /// Turns a core plugin on or off, and starts or ends what it runs in every window, with no relaunch:
    /// Read Aloud's speech is built when it is turned on, and stopped and dropped when it is
    /// turned off. Its voices, prepared audio, pronunciations and places are kept.
    func setCorePluginEnabled(_ plugin: CorePlugin, _ isEnabled: Bool) {
        preferences.setEnabled(plugin, isEnabled)
        runCorePlugin(plugin, isEnabled)
        for window in processServices.openWindows.all where window !== openWindow { window.corePluginDidSwitch(plugin, isEnabled) }
    }

    /// This window's part of a core plugin's switch.
    private func runCorePlugin(_ plugin: CorePlugin, _ isEnabled: Bool) {
        if plugin == .readAloud {
            if isEnabled { startReadAloud() } else { endReadAloud() }
        } else if plugin == .postgreSQLMirror {
            // The mirror copies once turned on (when set up) and stops once turned off.
            if isEnabled { copyToPostgreSQLMirrorNow() } else { postgreSQLMirror.stop() }
        } else if plugin == .calendarCopy {
            // Copies once turned on (when a base is chosen, asking for access) and stops once turned off; the calendar stays.
            if isEnabled { copyToCalendarNow() } else { calendarCopy.stop() }
        } else if plugin == .mathSnippets, !isEnabled {
            mathSnippets.close()
        }
    }

    private func startReadAloud() {
        guard readAloud == nil else { return }
        let reader = processServices.makeReadAloudController { [weak self] in self?.readAloudStartRefusal }
        reader.vaultRoot = folderAccess?.root
        let navigator = ReadAloudNavigator(reader: reader)
        navigator.startReading = { [weak self] path, resumeLocation in
            Task { @MainActor in await self?.startReadingAloud(path, resumeLocation: resumeLocation) }
        }
        navigator.visiblePageIndex = { [weak self] in self?.activeDocument.pdfPageIndex }
        navigator.vaultRoot = { [weak self] in self?.folderAccess?.root }
        navigator.vaultIdentifier = { [weak self] in self?.currentVaultIdentifier }
        readAloud = reader
        readAloudNavigator = navigator
    }

    /// Stops reading as Stop does (speech, audio session, rendering ahead, Now Playing), closes
    /// the reader, and drops the controller and the navigator.
    private func endReadAloud() {
        readAloud?.clearAndLeaveNowPlaying()
        readAloud = nil
        readAloudNavigator = nil
    }

    /// A workspace on the app's own device state. Callers that do not pass their own are the
    /// tests written before the workspace could be given one; Phase 2 removes this.
    convenience init() {
        self.init(processServices: .live(), clock: LiveApplicationClock())
    }

    var title: String { folderAccess?.root.lastPathComponent ?? "Graphite" }
    var currentDirectory: VaultPath { selection?.parent ?? .root }

    /// Where a new note, notebook, or base goes: the folder asked for, else the vault's
    /// "Default location for new notes".
    func newFileDirectory(_ requestedDirectory: VaultPath?) -> VaultPath {
        if let requestedDirectory { return requestedDirectory }
        return (try? vaultSettings.newNoteLocation.directory(currentFile: selection)) ?? .root
    }

    // Opening a vault throws instead of setting `errorMessage`, so a vault sheet can show
    // the error itself; the root view's alert cannot appear over a sheet.

    /// Opens a folder the user picked, adding it to the vault list. Nothing is awaited before the
    /// pick joins `vaultSwitches`, so picks made in a row open in that order.
    func openFolderAsVault(_ folder: URL) async throws {
        try await openVault(identifier: nil, location: VaultLocator.location(forPickedFolder: folder))
    }

    /// Whether Graphite's folder in iCloud Drive can hold a new vault now: an iCloud account is
    /// signed in and iCloud Drive is on for Graphite. Found off the main thread.
    func isApplicationICloudFolderAvailable() async -> Bool {
        (try? await ApplicationICloudFolder.documentsFolderInBackground()) != nil // a failure means it is not available
    }

    /// Returns without opening it when a newer choice replaced this one while it waited its turn
    /// (`VaultSwitchQueue`): a caller that goes on to act in the vault checks `currentVaultIdentifier`.
    func openVault(_ vault: KnownVault) async throws {
        // While another vault opens, the open one may be the later choice.
        guard vault.id != currentVaultIdentifier || vaultSwitches.isBusy else { return }
        try await openVault(identifier: vault.id, location: vault.location)
    }

    /// Creates an empty vault folder in `place` and opens it.
    func createVault(named name: String, in place: NewVaultPlace) async throws {
        // Only Graphite's iCloud folder is kept by its path there; a folder picked inside it is
        // bookmarked as any other, which serves this device's vault list as well.
        let applicationICloudDocumentsFolder: URL?
        let parentFolder: URL?
        switch place {
        case .applicationICloudDocuments:
            let folder = try ApplicationICloudFolder.requiredFolder(await ApplicationICloudFolder.documentsFolderInBackground())
            applicationICloudDocumentsFolder = folder
            parentFolder = folder
        case .applicationDocuments:
            applicationICloudDocumentsFolder = nil
            parentFolder = nil
        case .pickedFolder(let folder):
            applicationICloudDocumentsFolder = nil
            parentFolder = folder
        }
        // Made once its turn has come and this vault can be left: a switch refused, or skipped for a vault picked
        // right after, would otherwise leave an empty folder behind, and trying the same name again would find it taken.
        try await openVault(identifier: nil) {
            try await self.vaultLibrary.makeNewVaultFolder(named: name, in: parentFolder, applicationICloudDocumentsFolder: applicationICloudDocumentsFolder)
        }
    }

    /// Forgets a vault other than the open one, with the folds, recent files, and tabs
    /// remembered for it. Its folder is not touched. A vault another window has open is
    /// refused: its index and remembered tabs are in use there.
    func removeFromVaultList(_ vault: KnownVault) throws {
        guard vault.id != currentVaultIdentifier else { return }
        guard !processServices.vaultIndexes.isOpen(vault.id) else { throw VaultRemovalRefusal.openInAnotherWindow }
        vaultLibrary.remove(vault.id)
        // Its File recovery copies would otherwise stay on the device with nothing to show them.
        if let fileRecovery = try? FileRecoveryStore.forVault(identifier: vault.id, in: applicationFolders.applicationSupportFolder) {
            Task.detached(priority: .utility) { try? fileRecovery.removeAllSnapshots() }
        }
        processServices.unsavedDrafts.removeAll(inVault: vault.id)
        VaultIndex.removeIndex(forVault: vault.id, in: applicationFolders.cachesFolder)
        CommunityPluginHost.forgetVault(vault.id, defaults: deviceDefaults)
        // Opening the folder again makes a new identifier, so nothing would read these again.
        let vaultKeys = [Self.expandedFoldersKey(for: vault.id),
                         Self.tabLayoutKey(for: vault.id), Self.foldsKey(for: vault.id),
                         Self.noteViewsKey(for: vault.id), Self.vaultNoteViewKey(for: vault.id), Self.linkedTasksKey(for: vault.id),
                         VideoDownloadRecords.keptDownloadsKey(for: vault.id), VideoDownloadRecords.lastUseDatesKey(for: vault.id),
                         WrittenFolderIcons.defaultsKey(forVault: vault.id), MirroredVaultCopyStore.defaultsKey(forVault: vault.id)]
        for key in vaultKeys {
            deviceDefaults.removeObject(forKey: key)
        }
        processServices.documentPlaceStore.forgetVault(vault.id)
        processServices.recentFilesStore.forgetVault(vault.id)
        processServices.vaultUsageStore.forgetVault(vault.id)
        processServices.graphColorGroups.forgetVault(vault.id)
    }

    /// Refuses to leave the vault during a recording, or while a drawing is open in its editor or a sheet in Settings,
    /// and saves every open document. An open drawing saves through the open vault's store and
    /// settings, so it stays open only when this vault opens again at its folder's new place.
    private func prepareToLeaveCurrentVault(isReopeningCurrentVault: Bool) async throws {
        try refuseToLeaveDuringWork(isReopeningCurrentVault: isReopeningCurrentVault)
        if !isReopeningCurrentVault { await keepNameBeingTypedBeforeLeavingVault() }
        rememberPlacesOfOpenDocuments()
        try await savingBeforeLeavingVault { try await self.saveOpenDocuments() }
    }

    /// Refuses while something runs that is saved through the open vault's store.
    private func refuseToLeaveDuringWork(isReopeningCurrentVault: Bool) throws {
        guard !recording.state.isActive else { throw GraphiteError.unavailable("Finish the current recording before switching vaults.") }
        guard notebookImport?.isImporting != true else { throw VaultSwitchRefusal.notebookImportIsRunning }
        guard notionImport?.isImporting != true else { throw VaultSwitchRefusal.notionImportIsRunning }
        guard isReopeningCurrentVault || drawingEditorRequest == nil else { throw VaultSwitchRefusal.drawingIsOpen }
        // The sheet would go with the vault its page belongs to, and what is typed in it too.
        guard isReopeningCurrentVault || !hasSettingsSheet else { throw VaultSwitchRefusal.settingsSheetIsOpen }
    }

    private func openVault(identifier: UUID?, location: VaultLocation, tabs: WindowTabsToRestore = .vaultsLast) async throws {
        try await openVault(identifier: identifier, tabs: tabs) { location }
    }

    /// - Parameter findLocation: Asked where the vault is only once it is about to open.
    private func openVault(identifier: UUID?, tabs: WindowTabsToRestore = .vaultsLast,
                           at findLocation: @MainActor () async throws -> VaultLocation) async throws {
        // Only the latest of several picks opens; the earlier ones wait their turn and are skipped.
        guard await vaultSwitches.begin() else { return }
        defer {
            vaultSwitches.end()
            endLeavingVault()
            if closedDuringVaultOpening { letGoOfVaultOfClosedWindow() }
        }
        let isReopeningCurrentVault = identifier != nil && identifier == currentVaultIdentifier
        try await prepareToLeaveCurrentVault(isReopeningCurrentVault: isReopeningCurrentVault)
        let location = try await findLocation()
        let (access, refreshedLocation) = try await VaultLocator.accessInBackground(location)
        let root = access.root
        // Known before anything is recorded, so the index can be named after it.
        let vaultIdentifier = vaultLibrary.existingIdentifier(identifier: identifier, root: root, location: refreshedLocation ?? location,
                                                              folderIdentity: access.folderIdentity) ?? UUID()
        let vaultMonitor = makeVaultMonitor(root: root)
        // Writes coordinated with our own presenter are not reported back as external.
        let vaultStore = VaultStore(root: root, filePresenter: vaultMonitor)
        // A vault that cannot be read is refused here, with the open one still open. What is in
        // it is read after the switch, behind the documents (`fillInVaultBehindDocuments`).
        do {
            try await vaultStore.checkFolderCanBeListed()
        } catch {
            vaultMonitor.stop()
            throw error
        }
        do {
            // The open editors stayed usable while the vault was read; what was written in
            // them meanwhile is saved before they close. A failed save keeps this vault open.
            try await savingBeforeLeavingVault { try await self.saveOpenDocuments() }
            // A font size just changed belongs to the vault being left.
            await saveVaultAppearanceNow()
        } catch {
            vaultMonitor.stop()
            throw error
        }
        // At the place it had, the folder of another known vault may be by now, which opens as itself.
        let staysInVault = isReopeningCurrentVault && vaultIdentifier == identifier
        // The plugins of the vault being left unload before anything of it closes, unless
        // another window has that vault open.
        await leaveVaultsPlugins()
        if !staysInVault { await copyEmbeddedPDFEditsBeforeLeavingVault() }
        // The editors stayed editable through the waits above: what was typed meanwhile is
        // saved now, with nothing to wait for between this and the documents closing. A failed
        // save keeps this vault open with its unsaved work, and its plugins load again.
        do {
            try await savingBeforeLeavingVault { for document in self.tabDocuments.values { try await document.saveAllChanges() } }
            // Asked again: a drawing or a recording begun while a slow vault opened would be saved into that vault.
            try refuseToLeaveDuringWork(isReopeningCurrentVault: staysInVault)
        } catch {
            vaultMonitor.stop()
            joinVaultsPlugins()
            throw error
        }
        // The vault opened again where it is (its folder moved): this window's own tabs come
        // back, not those of whichever window saved last.
        let isReopeningWithOwnLayout = staysInVault && layoutVaultIdentifier == currentVaultIdentifier
        let layoutOfVaultReopened = isReopeningWithOwnLayout ? layout.saved : nil
        forgetStateOfVaultBeingLeft()
        isLayingOutVaultTabs = true
        folderAccess = access; store = vaultStore; monitor = vaultMonitor
        readAloud?.vaultRoot = access.root
        embeddedPDFSessions.useVault(root: root, saving: embeddedPDFSaving(writer: vaultStore.writer))
        hasCompletedIndexScan = false
        indexFinishedAnEarlierScan = false
        // If this vault's settings cannot be read, Obsidian's defaults apply, rather than
        // the last vault's deletion or link settings.
        vaultSettings = ObsidianSettings()
        // The last vault's fonts and accent do not carry over while this vault's are read.
        applyVaultAppearance(ObsidianAppearance())
        currentVaultIdentifier = vaultLibrary.recordOpening(identifier: vaultIdentifier, root: root, location: refreshedLocation ?? location,
                                                            folderIdentity: access.folderIdentity)
        vaultLeaving.end()
        if let currentVaultIdentifier {
            // Folders renamed or deleted in the meantime simply stay closed.
            let savedFolders = deviceDefaults.stringArray(forKey: Self.expandedFoldersKey(for: currentVaultIdentifier)) ?? []
            expandedFolders = Set(savedFolders.compactMap { folder in try? VaultPath(folder) })
            processServices.recentFilesStore.load(forVault: currentVaultIdentifier)
        }
        useRecoveryCopiesOfCurrentVault()
        // The settings decide the note's fonts and the root's order, and normally take a moment.
        // A file iCloud has evicted makes its read wait for a download, which the note does not.
        let settingsReading = startReadingVaultSettings()
        await waitBriefly(for: settingsReading.forDocuments)
        // Cleared before the tabs below are laid out, with no suspension between, so no frame
        // shows the column without either.
        isLayingOutVaultTabs = false
        guard store === vaultStore else { return }
        // Returns to where the user left this vault, as Obsidian restores its workspace. A
        // window opened from another starts empty, and saves its tabs once they change. The window's tabs are of the
        // vault it was opened on, which may not be the one found there.
        let isVaultAskedFor = identifier == nil || identifier == vaultIdentifier
        switch tabs {
        case .window where !isVaultAskedFor: restoreTabLayout(nil)
        case .vaultsLast: restoreTabLayout(layoutOfVaultReopened)
        case .window(let windowLayout): restoreTabLayout(windowLayout)
        case .none:
            layoutVaultIdentifier = currentVaultIdentifier
            // Kept with the window even if nothing opens in it: a relaunch showed the vault's last tabs in a window left empty.
            tabsToKeepDidChange()
        }
        showFrontFilePlaceInFileTree()
        tellAboutNamesKept()
        await fillInVaultBehindDocuments(vaultIdentifier: vaultIdentifier, root: root, vaultStore: vaultStore, settingsReading: settingsReading.ofEveryFile)
        guard store === vaultStore else { return }
        checkForUnfinishedRecordings()
        if vaultSwitches.hasNewerRequest {
            // The drafts, the daily note and the reminders' tasks are read through this vault's store, which may still
            // wait for a settings file. The plugins come all the same: the newer vault may turn out not to open.
            joinVaultsPlugins()
            return
        }
        await recoverDraftsLeftBehind()
        let isFirstWindowOnVault = joinVaultsPlugins()
        // Once as the vault opens, as in Obsidian: a further window on it keeps its own tabs, or
        // the empty tab or the file it was opened for, and a vault whose folder moved its tabs.
        let isVaultStartingUp = isFirstWindowOnVault && tabs != .none && !isReopeningWithOwnLayout
        if isVaultStartingUp, preferences.isEnabled(.dailyNotes), dailyNoteSettings.opensOnStartup { await openDailyNote() }
        // Tasks ticked in Reminders while Graphite was closed; nothing is asked or read without Reminders access.
        await updateLinkedTasksAndReminders()
    }

    /// Watches the vault's folder for what other apps change in it.
    private func makeVaultMonitor(root: URL) -> VaultMonitor {
        let reportedChanges = ReportedVaultChanges()
        return VaultMonitor(root: root, onChange: { [weak self] changedLocation in
            guard reportedChanges.add(changedLocation) else { return }
            Task { @MainActor in self?.scheduleExternalRefresh(reportedChanges.takeAll()) }
        }, onVaultMove: { [weak self] newLocation in
            Task { @MainActor in await self?.vaultFolderDidMove(to: newLocation) }
        }, onItemMove: { [weak self] oldLocation, newLocation in
            Task { @MainActor in await self?.followExternalMove(from: oldLocation, to: newLocation) }
        })
    }

    /// How long a note's first showing waits for the vault's settings, so it does not draw in
    /// the wrong fonts and change a moment later.
    private static let settingsWaitBeforeFirstNote = Duration.milliseconds(150)

    private func waitBriefly(for settingsReading: Task<Void, Never>) async {
        let (firstToEnd, ended) = AsyncStream.makeStream(of: Void.self)
        let readingWatch = Task { await settingsReading.value; ended.finish() }
        let timeLimit = Task { [clock] in try? await clock.sleep(for: Self.settingsWaitBeforeFirstNote); ended.finish() } // Cancelled: the settings came first.
        for await _ in firstToEnd {}
        readingWatch.cancel(); timeLimit.cancel()
    }

    /// Reads what the documents already showing do not need: the index, the root's listing and
    /// the rest of the settings. A vault left meanwhile takes none of it.
    private func fillInVaultBehindDocuments(vaultIdentifier: UUID, root: URL, vaultStore: VaultStore, settingsReading: Task<Void, Never>) async {
        // The file list shows without the index, whose opening can take longer than listing the root.
        let rootListing = Task { await listRoot() }
        do {
            // The index another window has open on this vault, or this vault's own.
            let vaultIndexLease = try await processServices.vaultIndexes.lease(forVault: vaultIdentifier, root: root)
            guard store === vaultStore else { return vaultIndexLease.end() }
            indexFinishedAnEarlierScan = (try? await vaultIndexLease.index.hasFinishedAScan()) ?? false // Unknown: the first scan's messages show.
            guard store === vaultStore else { return vaultIndexLease.end() }
            useIndex(vaultIndexLease)
            // Another window's scan of this vault, finished or running, serves this one.
            startIndexing(.unlessScanned)
        } catch {
            // The index is a cache: the vault's documents open without it.
            indexingMessage = "Index needs attention"
            errorMessage = "Graphite couldn't open this vault's index, so search and links are unavailable. Rebuilding the index in Settings may help."
        }
        await rootListing.value
        guard await vaultSwitches.waitUnlessReplaced(for: settingsReading), store === vaultStore else { return }
        startVideoOffloadPasses()
    }

    /// Stops hearing the vault being left and drops what this window showed of it: its index,
    /// tabs, caches, pending questions and search. Nothing of it is saved into the next vault.
    private func forgetStateOfVaultBeingLeft() {
        monitor?.stop(); stopIndexing(); externalChangeTask?.cancel()
        pendingExternalChanges.removeAll(); firstPendingExternalChangeTime = nil
        indexingMessage = ""
        rootEntries = []; hasListedRoot = false; folderListingVersions = [:]; folderListingsAfterSaves.forgetAll()
        rootListingNumber += 1; rootListingInFlight = nil; rootDateAtLastListing = nil; settingsFilesRevisionAtLastReading = nil
        isRefreshWaitingForScan = false
        reportedSettingsProblems = [:]
        forgetSettingsOfVaultBeingLeft()
        readAloud?.clear()
        readAloudNavigator?.clearQueueHistoryAndPenMarks()
        calloutFolds.forgetEveryNote()
        // Nothing open in the vault being left is saved into the new vault's layout.
        layoutVaultIdentifier = nil
        layout = TabLayout(); tabDocuments = [:]; pdfPasswords = [:]; restorableSidebarPluginViews = ([], nil); pickedSidebarFiles = nil
        markdownEditorRetention.discardHiddenEditors()
        graphCache = nil; graphPositions = [:]; placedNotesCache = nil
        // The vault being left is not copied any longer; the next one is, once the index has read it.
        postgreSQLMirror.leaveVault()
        calendarCopy.leaveVault()
        embeddedBaseModelCache = EmbeddedBaseModelCache()
        // `expandedFolders` is replaced once the new vault is current: clearing it here would
        // save an empty list for the vault being left.
        pendingMove = nil; answeredMoveOutcomes = [:]; pendingDeletion = nil; pendingDeletionOfItems = nil; fileSheet = nil; linkClipboardQuestion = nil
        fileUndo.clear()
        resetConflictVersions()
        // Left open, File Recovery would restore the left vault's text over a note of the same path in the next vault.
        fileRecoveryRequest = nil; closeNoteShareOfVaultBeingLeft()
        // So would Save as Template keep the left vault's note among the next vault's templates.
        noteTemplateSaveRequest = nil
        searchQuery = ""; searchResults = []; searchContinuation = nil
        // The plugins of the vault being left close their views; a new window's first vault may have the one it starts with.
        if currentVaultIdentifier != nil { sidePanels.pluginView = nil }
    }

    /// The open vault's folder was moved, renamed, or deleted in another app. Its files,
    /// index and editors still use the old path, so the vault is opened again from its
    /// saved location, whose bookmark follows the folder, or whose path is brought up to it.
    /// - Parameter newLocation: Where the folder is now; nil when it was deleted.
    func vaultFolderDidMove(to newLocation: URL?) async {
        let reopeningAdvice = "Open it again with Open Folder as Vault."
        guard let newLocation, let vaultIdentifier = currentVaultIdentifier,
              let vault = vaultLibrary.list.vaults.first(where: { knownVault in knownVault.id == vaultIdentifier }) else {
            errorMessage = "The vault folder was moved or deleted in another app. " + reopeningAdvice
            return
        }
        guard !recording.state.isActive else {
            errorMessage = "The vault folder was moved in another app. When the recording is finished, open the vault again from the vault list."
            return
        }
        let savedLocation = vault.location
        let oldRoot = folderAccess?.root
        let movedLocation = await Task.detached(priority: .userInitiated) {
            // Without a place of its own to write down, the saved one is tried, and says why it does not open.
            (try? VaultLocator.location(savedLocation, afterMoveTo: newLocation)) ?? savedLocation
        }.value
        do {
            try await openVault(identifier: vaultIdentifier, location: movedLocation)
            if let oldRoot, currentVaultIdentifier == vaultIdentifier { await copyEmbeddedPDFEditsLeftBehind(inVaultFolder: oldRoot) }
        } catch {
            errorMessage = "The vault folder was moved in another app, and Graphite couldn't open it at its new place. " + reopeningAdvice + " " + error.localizedDescription
        }
    }

    /// The window's latest request to open a vault, which the next waits for
    /// (`inOrderOfWindowOpening`).
    @ObservationIgnored var windowVaultOpening: Task<Void, Never>?

    func reopen(_ vault: KnownVault, tabs: WindowTabsToRestore) async {
        do { try await openVault(identifier: vault.id, location: vault.location, tabs: tabs) }
        catch { errorMessage = "Graphite couldn't reopen “\(vault.name)”. " + error.localizedDescription }
    }

    // MARK: Settings

    /// Writes the settings Obsidian shares with Graphite into `.obsidian/app.json`.
    func updateVaultSettings(_ settings: ObsidianSettings) async {
        guard let store, settings != vaultSettings else { return }
        do {
            if case .specifiedFolder(let folder) = settings.attachmentLocation {
                try Self.refuseBackslash(in: folder)
                _ = try VaultPath(folder)
            }
            if case .subfolderUnderNote(let folder) = settings.attachmentLocation {
                try Self.refuseBackslash(in: folder)
                _ = try VaultPath.root.appending(folder)
            }
            // The copy the settings screen changed, so only the keys the user changed are
            // written over what Obsidian may have changed meanwhile.
            let settingsBeforeChange = vaultSettings
            try await store.saveSettings(settings, changedFrom: settingsBeforeChange)
            // Another vault may have opened while they were written.
            guard store === self.store else { return }
            guard vaultSettings == settingsBeforeChange else {
                // The file iCloud had to download was read meanwhile, or another change was written: `settings` has not got that.
                await reloadApplicationSettings(from: store)
                return await rereadDailyNoteSettings()
            }
            let sortOrderChanged = settings.fileSortOrder != vaultSettings.fileSortOrder
            let newNoteLocationChanged = settings.newNoteLocation != vaultSettings.newNoteLocation
            vaultSettings = settings
            if newNoteLocationChanged { await rereadDailyNoteSettings() }
            if sortOrderChanged { await refreshDirectory() }
        } catch {
            errorMessage.report(error)
        }
    }

    // MARK: Documents

    /// Opens a file. A file already open in a tab is shown there, at the requested page
    /// for a PDF, rather than opened twice; a note or PDF the other side shows opens again on
    /// this side when asked for there (`tabAlreadyShowing(_:placement:takesFocus:)`).
    /// - Parameters:
    ///   - placement: The tab it opens in: the current one, a new one, or one on the other
    ///     side of the split.
    ///   - pdfPageIndex: For a PDF, the zero-based page to show first.
    ///   - takesFocus: False to show a file already open on the other side without
    ///     moving focus there, as a link from a note does.
    /// - Returns: The tab showing the file, or nil when it could not be opened.
    @discardableResult
    func open(_ requestedPath: VaultPath, placement: TabPlacement = .currentTab, pdfPageIndex: Int? = nil, takesFocus: Bool = true) async -> UUID? {
        guard store != nil else { return nil }
        // A file opened as the phone's Home leaves another for the file list goes after it is closed (HUNT-401).
        await closeDocumentLeftForFileList()
        let path = storedPath(for: requestedPath)
        fileBeingOpened = path
        // Also when it could not be opened; another file asked for meanwhile keeps its mark.
        defer { if fileBeingOpened == path { fileBeingOpened = nil } }
        if placement == .newWindow {
            newWindowRequest = .showing(path, inVault: currentVaultIdentifier)
            return nil
        }
        // A file a plugin shows in a view of its own (Excalidraw's drawings, Fountain's
        // scripts) opens in that view, live in a tab, even where Graphite already shows it as a
        // file; any other file as Graphite shows it.
        if communityPlugins.mayShowInPluginView(path) {
            if let tabID = tabDocuments.first(where: { entry in
                entry.value.pluginViewIdentifier.flatMap { identifier in communityPlugins.pluginView(withIdentifier: identifier)?.filePath } == path.rawValue
            })?.key, layout.tab(withID: tabID) != nil {
                openDocumentChoiceCount += 1
                if takesFocus { activateTab(tabID) } else { revealTab(tabID) }
                return tabID
            }
            if let identifier = await communityPlugins.openFileInPluginView(path) {
                if placement == .otherGroup { openPluginViewBeside(identifier) } else { openPluginViewInTab(identifier) }
                return tabDocuments.first(where: { entry in entry.value.pluginViewIdentifier == identifier })?.key
            }
        }
        if let existingTabID = tabAlreadyShowing(path, placement: placement, takesFocus: takesFocus) {
            await show(path, inTabAlreadyShowingIt: existingTabID, pdfPageIndex: pdfPageIndex, takesFocus: takesFocus)
            return existingTabID
        }
        let existingTabIDs = Set(layout.allTabs.map(\.id))
        let previousTabID = layout.activeTab.id
        let previousFocusedGroupID = layout.focusedGroupID
        let tabID: UUID
        switch placement {
        case .currentTab: tabID = layout.tabForOpeningHere()
        // A new window was asked for above; the scene opens a tab where it cannot open one.
        case .newTab, .newWindow: tabID = layout.addTab()
        case .otherGroup: tabID = layout.tabForOpeningInOtherGroup()
        case .besideTab(let keptTabID):
            tabID = layout.tabForOpening(besideTab: keptTabID)
            layout.focus(tabID: tabID)
        }
        if tabID != previousTabID, let previousDocument = tabDocuments[previousTabID] {
            do { try await previousDocument.save() } catch { errorMessage.report(error) }
        }
        let didOpen = await load(path, into: tabID, pdfPageIndex: pdfPageIndex, recordsHistory: true)
        // A tab made for a file that could not be opened goes away again.
        if !didOpen, !existingTabIDs.contains(tabID), layout.tab(withID: tabID)?.path == nil {
            layout.closeTab(tabID)
            removeTabDocuments([tabID])
        }
        // A file that could not be opened on the other side leaves the focus where it was,
        // rather than on a side that shows nothing new.
        if !didOpen, placement == .otherGroup, layout.groups.contains(where: { group in group.id == previousFocusedGroupID }) {
            layout.focus(groupID: previousFocusedGroupID)
        }
        return didOpen ? tabID : layout.tabID(showing: path)
    }

    /// Brings the tab that has the file to the front, or only into view, at the page asked for in a PDF.
    private func show(_ path: VaultPath, inTabAlreadyShowingIt tabID: UUID, pdfPageIndex: Int?, takesFocus: Bool) async {
        openDocumentChoiceCount += 1
        if takesFocus { activateTab(tabID) } else { revealTab(tabID) }
        let document = document(for: tabID)
        if document.loadedPath == path {
            if let pdfPageIndex, let pdfSession = document.pdfSession {
                pdfSession.go(to: min(max(pdfPageIndex, 0), max(pdfSession.pageCount - 1, 0)), in: document.pdfViewer)
            }
        } else {
            await load(path, into: tabID, pdfPageIndex: pdfPageIndex, recordsHistory: false)
        }
    }

    /// Saves every open note and PDF, before files move and when the app leaves the screen.
    /// One that cannot be saved, such as a note changed in another app, does not keep the
    /// others from saving; the first failure is reported after all were tried.
    func saveOpenDocuments() async throws {
        var firstFailure: Error?
        for document in tabDocuments.values {
            do { try await document.save() } catch { firstFailure = firstFailure ?? error }
        }
        // A picture just pasted may still be written. Its embed goes into the note once it is, and is saved here too:
        // quitting, closing the window or leaving the vault right after pasting lost it.
        for note in tabDocuments.values.compactMap(\.markdownSession) {
            guard let attachmentSave = note.lastAttachmentSave else { continue }
            await attachmentSave.value
            do { try await note.save() } catch { firstFailure = firstFailure ?? error }
        }
        // Those of a note the window has left since: the file at least is in the vault then.
        for attachmentSave in attachmentSavesUnderWay.values { await attachmentSave.value }
        // Highlights and ink on the PDFs that notes show. One that cannot be saved is told in its embed, and stops nothing here.
        await embeddedPDFSessions.save()
        if let firstFailure { throw firstFailure }
    }

    // MARK: Index

    /// Asks for a scan of the open vault, which every window on it hears of. A scan asked
    /// for while one runs follows it, since the running scan may already have passed the
    /// folders that changed.
    func startIndexing(_ request: VaultIndexScanRequest = .always) {
        guard let indexLease else { return }
        // A spaced scan may start later, and says so when it does.
        if case .spaced = request {} else { isIndexing = true; indexingMessage = "Indexing…" }
        indexLease.requestScan(request)
    }

    /// Takes `lease` as the open vault's index and hears its scans.
    private func useIndex(_ lease: VaultIndexLease) {
        indexLease = lease
        index = lease.index
        shownIndexFactsVersion = IndexFactsVersion()
        // The documents show before the index is there (`fillInVaultBehindDocuments`): an embed or link looked up
        // meanwhile found nothing, and looks again only when the index changes. A scan that finds the vault as the
        // index kept it changes nothing, so the index's arrival counts as a change. Seen 2026-12-04 on a cold launch
        // by a link: "Circuit drawing.png is not in this vault yet" stayed until the next change in the vault.
        recordIndexChange(paths: nil)
        // The stream alone, not the lease: a workspace let go of ends its lease, and the
        // stream with it.
        let events = lease.events
        indexEventsTask = Task { [weak self] in
            for await event in events {
                await self?.indexDidChange(event)
            }
        }
    }

    private func indexDidChange(_ event: VaultIndexEvent) async {
        switch event {
        case .scanStarted:
            isIndexing = true; indexingMessage = "Indexing…"; indexingProgress = nil
        case .scanProgress(let progress):
            // A late word of a scan that has ended is not taken.
            guard isIndexing, progress.examinedFiles > (indexingProgress?.examinedFiles ?? 0) else { break }
            indexingProgress = progress
            indexingMessage = IndexingProgressWording.message(for: progress)
        case .scanFinished(let report, let isAnotherScanQueued):
            hasCompletedIndexScan = true
            // A vault opened unchanged since the last copy is still compared with its calendar once.
            scheduleCalendarCopy()
            pendingContentFileCount = report.pendingContentFiles
            describeIndex(fileCount: report.discoveredFiles)
            // Everything keyed on the index runs again for this, so a scan that found the
            // vault as the index has it changes nothing shown.
            if report.changedAnything { await indexScanFoundChanges() }
            isIndexing = isAnotherScanQueued
            if !isAnotherScanQueued { startReadingNotesInTheCloud() }
            indexingProgress = nil
        case .scanCancelled:
            indexingMessage = "Indexing paused"; isIndexing = false
        case .scanFailed(let error):
            indexingMessage = "Index needs attention"; errorMessage.report(error); isIndexing = false
        case .emptied:
            // An index being emptied is not complete: a link followed meanwhile creates no note.
            hasCompletedIndexScan = false
            indexFinishedAnEarlierScan = false
        }
        if !isIndexing { indexingProgress = nil; endRunningScanWaits() }
    }

    func endRunningScanWaits() {
        for wait in runningScanWaits { wait.finish() }
        runningScanWaits = []
    }

    /// Lets go of the open vault's index: it closes when no other window has the vault open.
    private func stopIndexing() {
        endRunningScanWaits()
        indexEventsTask?.cancel(); indexEventsTask = nil
        cloudNoteReading?.cancel(); cloudNoteReading = nil
        indexLease?.end(); indexLease = nil
        isIndexing = false
    }

    /// The window closed: it stops reading aloud, hearing the vault and what it does again after a while, and lets go of
    /// the vault's index, which closes unless another window has the vault open.
    func windowDidClose() {
        closedDuringVaultOpening = vaultSwitches.isBusy
        letGoOfVaultOfClosedWindow()
    }

    private func letGoOfVaultOfClosedWindow() {
        markdownEditorRetention.stopKeepingEditors()
        readAloud?.clearAndLeaveNowPlaying()
        stopVideoOffloadPasses()
        postgreSQLMirror.stop()
        monitor?.stop(); monitor = nil
        externalChangeTask?.cancel()
        stopIndexing()
        processServices.openWindows.remove(openWindow)
        Task { await leaveVaultsPlugins() }
    }

    /// The window came to the front: a new window starts with its side panels, and the vault's plugins act on it.
    func windowCameToFront() {
        sidePanels.rememberAsLastUsed()
        guard let currentVaultIdentifier else { return }
        processServices.communityPluginHosts.windowCameToFront(vault: currentVaultIdentifier, window: ObjectIdentifier(self))
    }

    /// Takes the open vault's plugin host, shared with its other windows; the first window on
    /// the vault loads the plugins.
    /// - Returns: Whether this is the first window on the vault.
    @discardableResult
    private func joinVaultsPlugins() -> Bool {
        guard let currentVaultIdentifier else { return false }
        let joined = processServices.communityPluginHosts.join(vault: currentVaultIdentifier, window: ObjectIdentifier(self)) { [weak self] in
            guard let self else { return }
            communityPlugins.vaultDidOpen(self, loadsPlugins: false)
        }
        communityPlugins = joined.host
        joined.host.vaultDidOpen(self, loadsPlugins: joined.isFirstWindow)
        // Plugins that run already hear of this window's note, which opened before it joined them.
        if !joined.isFirstWindow { joined.host.activeDocumentDidChange() }
        // Plugins that run already open the views of this window's tabs now; others as they start.
        if joined.host.hasRestoredViews { Task { await restorePluginViewsInTabs() } }
        return joined.isFirstWindow
    }

    /// Leaves the open vault's plugins to its other windows, or unloads them with the last.
    private func leaveVaultsPlugins() async {
        guard let currentVaultIdentifier else { return await communityPlugins.vaultWillClose() }
        await processServices.communityPluginHosts.leave(vault: currentVaultIdentifier, window: ObjectIdentifier(self))
    }

    // MARK: One at a time

    /// The window as its title bar names it: the document it shows and its vault.
    var windowName: String {
        guard let selection else { return "“\(title)”" }
        return "“\(selection.stem)” in \(title)"
    }

    /// Whether this window or another records: the device has one microphone and camera, and
    /// narration would reconfigure a lecture recording's audio session.
    var isRecordingInAnyWindow: Bool {
        recording.state.isActive || processServices.openWindows.windowRecording(besides: openWindow) != nil
    }

    /// Why this window may not start reading aloud now, naming the window that records or reads.
    private var readAloudStartRefusal: OtherWindowActivity? {
        let openWindows = processServices.openWindows
        if let recordingWindow = openWindows.windowRecording(besides: openWindow) { return .recording(windowName: recordingWindow.name()) }
        if let readingWindow = openWindows.windowReadingAloud(besides: openWindow) { return .readingAloud(windowName: readingWindow.name()) }
        return nil
    }

    /// Empties the index and scans the vault again, for every window on it.
    func rebuildIndex() async {
        guard let indexLease, !isIndexing else { return }
        let wasIndexComplete = hasCompletedIndexScan
        hasCompletedIndexScan = false
        do {
            try await indexLease.rebuild()
        } catch {
            if self.indexLease === indexLease { hasCompletedIndexScan = wasIndexComplete }
            errorMessage.report(error)
        }
    }

    /// Updates only the given files, for Graphite's own saves.
    func refreshIndex(for paths: [VaultPath]) {
        placeSavedFiles(paths)
        guard index != nil, folderAccess?.root != nil, !paths.isEmpty else { return }
        Task(priority: .utility) { await refreshIndexAndRecordChange(for: paths) }
    }

    /// `refreshIndex(for:)`, done when the index has taken the files in and the change is recorded.
    func refreshIndexAndRecordChange(for paths: [VaultPath]) async {
        guard let index, let root = folderAccess?.root, !paths.isEmpty else { return }
        do {
            let (change, factsVersion) = try await index.refreshReportingChange(paths: paths, root: root, since: shownIndexFactsVersion)
            if self.index === index { shownIndexFactsVersion = shownIndexFactsVersion.merged(with: factsVersion) }
            lastIndexChange = BaseContentChange(version: indexVersion + 1, paths: Set(paths))
            recordIndexChange(paths: Set(paths), changedStructure: change.changedStructure, changedNames: change.changedNames)
            if !isIndexing, hasCompletedIndexScan, self.index === index { describeIndex(fileCount: try await index.fileCount()) }
        } catch { indexingMessage = "Index needs attention" }
    }

    private func describeIndex(fileCount: Int) {
        indexingMessage = fileCount == 1 ? "1 file" : "\(fileCount.formatted()) files"
        if pendingContentFileCount > 0 { indexingMessage += " · \(pendingContentFileCount.formatted()) not yet searchable" }
    }

    /// Why the search as typed cannot run, such as a `/pattern/` that is not a valid
    /// regular expression; nil when it can. The sidebar shows it in place of results.
    var searchQueryProblem: String? {
        guard let invalidPattern = SearchQueryParser.parse(searchQuery)?.invalidRegularExpressionPatterns.first else { return nil }
        return "/\(invalidPattern)/ is not a valid regular expression."
    }

    /// Runs the search as typed. `followsChanges` is for the search that runs again unasked because files changed: it reads as many
    /// files as the list shows, so a list scrolled past its first page does not jump, and one that fails leaves the list as it is
    /// with no message, which would come back with every save.
    func search(followsChanges: Bool = false) async {
        guard let index else { return }
        let query = searchQuery, sortOrder = preferences.searchSortOrder
        let versionAtStart = indexVersion, startTime = clock.now
        func recordEnd() { searchedIndexVersion = versionAtStart; lastSearchDuration = clock.now - startTime }
        // An invalid pattern matches nothing, so excluding it would list every file.
        guard searchQueryProblem == nil else {
            searchResults = []; searchContinuation = nil
            recordEnd()
            return
        }
        do {
            // Folders `folder:` found lead, as results of their own.
            let folders = try await index.folderResults(for: query)
            var page = try await index.search(query, sortOrder: sortOrder)
            var files = page.results
            // Counted anew each time: the list may have read its next page meanwhile.
            while followsChanges, files.count < searchResults.count(where: { result in result.kind == .file }), let continuation = page.continuation {
                page = try await index.search(query, sortOrder: sortOrder, after: continuation)
                files += page.results
            }
            guard !Task.isCancelled, query == searchQuery, sortOrder == preferences.searchSortOrder else { return }
            let found = folders + files
            // Most saves change no result, and then no row is drawn again.
            if searchResults != found { searchResults = found }
            searchContinuation = page.continuation
            recordEnd()
        } catch is CancellationError {
            // The query changed while this search ran; the next search shows its results.
        } catch {
            recordEnd()
            if !followsChanges { errorMessage.report(error) }
        }
    }

    /// Adds the next page of results, as the list scrolls to its end.
    func loadMoreSearchResults() async {
        guard let index, let continuation = searchContinuation, !isLoadingMoreSearchResults else { return }
        let query = searchQuery, sortOrder = preferences.searchSortOrder
        isLoadingMoreSearchResults = true
        defer { isLoadingMoreSearchResults = false }
        do {
            let page = try await index.search(query, sortOrder: sortOrder, after: continuation)
            guard query == searchQuery, sortOrder == preferences.searchSortOrder, searchContinuation == continuation else { return }
            let shownPaths = Set(searchResults.map(\.path))
            searchResults += page.results.filter { result in !shownPaths.contains(result.path) }
            searchContinuation = page.continuation
        } catch is CancellationError {
            // Scrolling away or a new query stopped this page; nothing went wrong.
        } catch { errorMessage.report(error) }
    }

    /// Opens a note at a search match: the match is shown and marked while editing, and
    /// its section is shown in reading view.
    func open(_ path: VaultPath, at match: SearchMatch) async {
        if path != selection { await open(path) } else { openDocumentChoiceCount += 1 }
        guard selection == path, let text = markdownSession?.text else { return }
        let source = text as NSString
        let matchRange = NSRange(location: match.location, length: match.length)
        guard NSMaxRange(matchRange) <= source.length else { return }
        headingScrollRequest = HeadingLocator.scrollRequest(showing: matchRange, in: source)
    }

    // MARK: Links

    /// The vault file an embed or link target refers to. A name several files share means
    /// one of them, as in Obsidian (`WikiLinkResolver.closestFirst`).
    func resolveLink(_ target: String, from source: VaultPath, isWiki: Bool = true) async -> VaultPath? {
        guard let folderAccess else { return nil }
        if let file = WikiLinkResolver.existingDirectFile(target: target, source: source, isWiki: isWiki, in: folderAccess.root) { return storedPath(for: file) }
        return (try? await index?.resolve(target, from: source, isWiki: isWiki))?.first
    }

    /// Follows a link: to a heading or block of a note, a page of a PDF, or any file. A
    /// link to a file that does not exist creates the note, as in Obsidian.
    func follow(_ target: String, from source: VaultPath, isWiki: Bool = true, placement: TabPlacement = .currentTab) async {
        guard let index else { return }
        // A web address is no file of the vault: creating a note for it made folders out of
        // its slashes. The views that show one open it in the browser; this must not guess.
        guard !WikiLinkResolver.isExternalAddress(target, isWiki: isWiki) else {
            errorMessage = "“\(target)” is a web address, not a file in this vault."
            return
        }
        let parts = target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let headingAnchor = parts.count == 2 && !parts[1].hasPrefix("^") ? NotePreviewDocument.anchor(forHeading: parts[1]) : nil
        if parts[0].isEmpty, let headingAnchor {
            let sourceTabID = layout.tabID(showing: source) ?? layout.activeTab.id
            document(for: sourceTabID).headingScrollRequest = HeadingScrollRequest(anchor: headingAnchor)
            return
        }
        if let path = await resolveLink(target, from: source, isWiki: isWiki) {
            // A plain tap shows a file already open on the other side there, and the note
            // keeps focus, so a lecture's page links can be followed one after another.
            let takesFocus = placement != .currentTab
            if placement == .newWindow {
                let fragment = parts.count == 2 ? parts[1] : nil
                let isEncodedViewName = !isWiki && DocumentKind(path: path) == .base
                await open(path, atFragment: isEncodedViewName ? fragment?.removingPercentEncoding ?? fragment : fragment, placement: placement)
                return
            }
            if DocumentKind(path: path) == .pdf {
                // `#page=3` in a PDF link is a page, not a heading.
                await openPDF(path, atLinkFragment: parts.count == 2 ? parts[1] : nil, placement: placement, takesFocus: takesFocus)
                return
            }
            if DocumentKind(path: path) == .base {
                // `#Gallery` in a base link names one of its views.
                let viewName = parts.count == 2 ? (isWiki ? parts[1] : parts[1].removingPercentEncoding ?? parts[1]) : nil
                await openBase(path, viewName: viewName, placement: placement, takesFocus: takesFocus)
                return
            }
            guard let tabID = await open(path, placement: placement, takesFocus: takesFocus) else { return }
            if let headingAnchor { document(for: tabID).headingScrollRequest = HeadingScrollRequest(anchor: headingAnchor) }
            if parts.count == 2, parts[1].hasPrefix("^") { showBlock(String(parts[1].dropFirst()), inTab: tabID) }
            return
        }
        do {
            // The lookup again, as an index that cannot be read must not look like a link
            // with no match, which would create a note.
            guard try await index.resolve(target, from: source, isWiki: isWiki).isEmpty else { return }
            // As in Obsidian, following a link to a note that does not exist creates it.
            // Until a scan finishes the note may exist unindexed, as one synced since the
            // last launch. An index complete from then is checked in a moment, so this
            // waits for that scan instead of asking the person to try again.
            if await isIndexCompleteAfterRunningScan() {
                let matchesAfterScan = try await index.resolve(target, from: source, isWiki: isWiki)
                if matchesAfterScan.isEmpty {
                    await createNote(forLink: target, from: source, isWiki: isWiki, placement: placement)
                } else { await follow(target, from: source, isWiki: isWiki, placement: placement) }
            }
            else { errorMessage = "No file matches “\(target)” yet. Graphite is still reading the vault; try again in a moment." }
        } catch { errorMessage.report(error) }
    }

    // MARK: Creation

    /// `opens` false makes the note and shows it in the lists without opening it: a name field left by a click on
    /// another row, whose item is the one that opens. `focus` is where the cursor waits in it once open (New Note's
    /// `createUntitledNote` names it). Returns the note made, nil when none was.
    @discardableResult
    func createNote(named name: String, in directory: VaultPath? = nil, opens: Bool = true, focus: NewNoteFocus = .text) async -> VaultPath? {
        guard let store else { return nil }
        do {
            if let problem = FileNameRules.problem(with: name, isNote: true) { throw GraphiteError.unavailable(problem) }
            let directory = newFileDirectory(directory)
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: name, extension: "md")
            // Empty, as in Obsidian: the inline title shows the name.
            _ = try await store.save(Data(), at: path, expecting: .absent)
            // Another vault opened meanwhile: the new note is in the one left, and its path is another file's here.
            guard store === self.store else { return nil }
            refreshIndex(for: [path])
            if opens {
                await open(path)
                // Ready to type, as in Obsidian: the text, or the name.
                if let session = openMarkdownSession(at: path) {
                    switch focus {
                    case .text: session.startsEditingWhenShown = true
                    case .title: session.beginNamingInTitle()
                    case .none: break
                    }
                }
            }
            await showInListings(path)
            return path
        } catch {
            errorMessage.report(error)
            return nil
        }
    }

    /// Shows the block with this `^id` in the tab's note and marks it.
    func showBlock(_ identifier: String, inTab tabID: UUID) {
        let document = document(for: tabID)
        guard let text = document.markdownSession?.text, let block = NoteBlocks.block(withIdentifier: identifier, in: text) else { return }
        document.headingScrollRequest = HeadingLocator.scrollRequest(showing: block.range, in: text as NSString)
    }

    /// Creates the note an unresolved link names: at the path it gives (`[[Folder/Name]]`,
    /// or relative to the linking note for a Markdown link, `[[./Name]]` and `[[../Folder/Name]]`), else in the new-note folder. A path that starts with `/` starts at
    /// the vault's top level.
    func createNote(forLink target: String, from source: VaultPath, isWiki: Bool, placement: TabPlacement = .currentTab) async {
        guard let store else { return }
        var pathText = WikiLinkResolver.pathPart(target)
        if !isWiki { pathText = pathText.removingPercentEncoding ?? pathText }
        let fileName = (pathText as NSString).lastPathComponent
        let fileExtension = (fileName as NSString).pathExtension.lowercased()
        let stem: String
        if fileExtension == "md" {
            stem = (fileName as NSString).deletingPathExtension
        } else if DocumentKind(fileExtension: fileExtension) == .other {
            // A dot that starts no known file type is part of the name, as the resolver
            // reads it: `[[Homework 2.1]]` is Homework 2.1.md.
            stem = fileName
        } else {
            // A missing image, PDF, or other attachment cannot be created as a note.
            errorMessage = "“\(pathText)” is not in this vault."
            return
        }
        do {
            if let problem = FileNameRules.problem(with: stem, isNote: true) { throw GraphiteError.unavailable(problem) }
            let startsAtTopLevel = pathText.hasPrefix("/")
            let folderText = String((pathText as NSString).deletingLastPathComponent.drop { character in character == "/" })
            try Self.refuseBackslash(in: folderText)
            let directory: VaultPath
            if startsAtTopLevel { directory = try VaultPath(folderText) }
            else if !isWiki || WikiLinkResolver.isExplicitlyRelative(pathText) { directory = try source.parent.appending(folderText) }
            else if folderText.isEmpty { directory = newFileDirectory(nil) }
            else { directory = try VaultPath(folderText) }
            try await store.createDirectory(directory)
            let path = try directory.appending(stem + ".md")
            _ = try await store.save(Data(), at: path, expecting: .absent)
            guard store === self.store else { return } // Another vault opened meanwhile: the new file is in the one left.
            refreshIndex(for: [path])
            await open(path, placement: placement)
            await showInListings(path)
        } catch { errorMessage.report(error) }
    }

    /// Existing names may contain a backslash, but a folder typed or linked to must not:
    /// Obsidian reads a backslash as a folder separator, so it would find another folder.
    static func refuseBackslash(in folderText: String) throws {
        guard !folderText.contains("\\") else { throw GraphiteError.unavailable("A name cannot contain any of these characters: / \\ : * ? \" < > |") }
    }

    /// A new `.base` file with Obsidian's default: one table view of the whole vault.
    func createBase(named name: String, in directory: VaultPath? = nil, opens: Bool = true) async {
        guard let store else { return }
        do {
            if let problem = FileNameRules.problem(with: name, isNote: false) { throw GraphiteError.unavailable(problem) }
            let directory = newFileDirectory(directory)
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: name, extension: "base")
            _ = try await store.save(Data("views:\n  - type: table\n    name: Table\n".utf8), at: path, expecting: .absent)
            guard store === self.store else { return } // Another vault opened meanwhile: the new file is in the one left.
            refreshIndex(for: [path])
            if opens { await open(path) }
            await showInListings(path)
        } catch { errorMessage.report(error) }
    }

    /// What bases inside `note` need to run; nil when Bases are turned off or no vault is open.
    func baseEmbedContext(for note: VaultPath) -> BaseEmbedContext? {
        guard preferences.isEnabled(.bases), let store, let index else { return nil }
        return BaseEmbedContext(store: store, index: index, embeddingNote: note, contentVersion: indexVersion, contentChange: lastIndexChange,
            isIndexComplete: isIndexUsable,
                                open: { [weak self] path in Task { await self?.open(path) } },
                                filesChanged: { [weak self] paths in self?.filesSavedOutsideEditors(paths) },
                                openBase: { [weak self] basePath, viewName in Task { await self?.openBase(basePath, viewName: viewName) } },
                                modelCache: embeddedBaseModelCache, noteServices: baseNoteServices)
    }

    /// Opens a `.base` file at the named view, as `[[Books.base#Gallery]]` and an embedded
    /// base's Open Base ask. A nil or unknown name shows the base's first view.
    @discardableResult
    func openBase(_ path: VaultPath, viewName: String?, placement: TabPlacement = .currentTab, takesFocus: Bool = true) async -> UUID? {
        guard let tabID = await open(path, placement: placement, takesFocus: takesFocus) else { return nil }
        let requestedViewName = viewName.flatMap { name in name.isEmpty ? nil : name }
        document(for: tabID).baseViewRequest = requestedViewName.map { name in BaseViewRequest(path: storedPath(for: path), viewName: name) }
        return tabID
    }

    /// Files Graphite saved outside their editor tab, such as a property set from a base.
    /// Graphite's own coordinated writes send no external-change notice, so open tabs of
    /// those notes adopt the saved text here; otherwise their next save would conflict.
    @discardableResult
    func filesSavedOutsideEditors(_ paths: [VaultPath]) -> Task<Void, Never> {
        refreshIndex(for: paths)
        let savedPaths = Set(paths)
        return Task { await checkOpenDocumentsForExternalChanges(limitedTo: savedPaths) }
    }

    func createNotebook(named name: String, options: NewNotebookOptions, in directory: VaultPath? = nil) async {
        guard let store, let root = folderAccess?.root else { return }
        do {
            if let problem = FileNameRules.problem(with: name, isNote: false) { throw GraphiteError.unavailable(problem) }
            let directory = newFileDirectory(directory)
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: name, extension: "pdf")
            try await writeNotebook(options, titled: name, at: path, store: store, root: root)
            refreshIndex(for: [path])
            await open(path)
            await showInListings(path)
        } catch { errorMessage.report(error) }
    }

    /// Imports an outside file into the note's attachment folder and embeds it at `range`
    /// (the cursor when nil). A file of the note's own vault is linked where it is.
    @discardableResult
    func importAttachment(from source: URL, into session: MarkdownSession, at range: NSRange? = nil) async -> Bool {
        // The note's own vault, as in `saveAttachment`: a dropped file is read first, and another vault can open meanwhile.
        let store = session.store
        let textWhenChosen = session.text
        let hasAccess = source.startAccessingSecurityScopedResource()
        defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
        if let vaultFile = Self.vaultFile(at: source, inVaultAt: store.root) {
            insertEmbed(await linkText(for: vaultFile, in: session.path), of: vaultFile, into: session, at: range, chosenIn: textWhenChosen)
            return true
        }
        do {
            let settings = try await store.settings()
            let directory = try resolver.directory(for: settings.attachmentLocation, note: await session.pathOnceMoved())
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: source.deletingPathExtension().lastPathComponent, extension: source.pathExtension)
            let destination = try path.url(in: store.root)
            let writer = store.writer
            _ = try await Task.detached { try writer.copy(from: source, to: destination, expecting: .absent) }.value
            insertEmbed(await embed(for: path, in: session.path, settings: settings), of: path, into: session, at: range, chosenIn: textWhenChosen)
            guard self.store?.root == store.root else { return true }
            refreshIndex(for: [path])
            await showInListings(path)
            return true
        } catch {
            errorMessage.report(error)
            return false
        }
    }

    /// Saves pasted, dropped, photographed, or picked data as an attachment, like
    /// Obsidian's "Pasted image …" files, and embeds it at `range` (the cursor when nil).
    /// - Parameter textWhenChosen: The note's text when `range` was chosen; its text now
    ///   when nil. Text typed while the file is written moves the range along with it.
    @discardableResult
    func saveAttachment(_ data: Data, stem: String, fileExtension: String, into session: MarkdownSession, at range: NSRange? = nil, textWhenChosen: String? = nil,
                        placedByTheEditor: Bool = false) async -> Bool {
        // The note's own vault: a photo dragged from another app can come after another vault was opened in the window.
        let store = session.store
        let textWhenChosen = textWhenChosen ?? session.text
        do {
            let settings = try await store.settings()
            let directory = try resolver.directory(for: settings.attachmentLocation, note: await session.pathOnceMoved())
            try await store.createDirectory(directory)
            let path = try await saveUnderFreeName(data, in: directory, stem: stem, fileExtension: fileExtension, store: store)
            insertEmbed(await embed(for: path, in: session.path, settings: settings), of: path, into: session, at: range, chosenIn: textWhenChosen,
                        placedByTheEditor: placedByTheEditor)
            guard self.store?.root == store.root else { return true }
            refreshIndex(for: [path])
            await showInListings(path)
            return true
        } catch {
            errorMessage.report(error)
            return false
        }
    }

    /// Inserts the embed of an attachment just written into its note. Writing a large file
    /// takes a while, and the note may have closed or changed in another app meanwhile; the
    /// file then stays in the vault, and the person is told no embed was inserted.
    func insertEmbed(_ embedText: String, of attachment: VaultPath, into session: MarkdownSession, at range: NSRange?, chosenIn textWhenChosen: String,
                     placedByTheEditor: Bool = false) {
        // Another vault opened meanwhile can have a note of the same path.
        guard let openSession = openMarkdownSession(at: session.path), openSession.vaultRoot == session.vaultRoot else {
            errorMessage = "“\(attachment.rawValue)” was saved, but its note is no longer open, so no embed was inserted."
            return
        }
        guard !openSession.hasExternalConflict else {
            // Choosing the other app's version would drop an embed made now without a word.
            errorMessage = "“\(attachment.rawValue)” was saved, but its note was changed in another app, so no embed was inserted. Resolve the note's conflict, then embed the file."
            return
        }
        // A note opened again has a cursor of its own; a range chosen in the old one means nothing there.
        guard openSession === session, let range else {
            openSession.insertBlock(embedText)
            return
        }
        openSession.insertBlock(embedText, at: Self.insertionRange(range, chosenIn: textWhenChosen, in: session),
                                placedByTheEditor: placedByTheEditor && openSession.isEditorAttached)
        session.rememberLateInsertion(askedAt: range, chosenIn: textWhenChosen)
    }

    /// Where a range chosen in `originalText` is in `currentText`, the same note's text some
    /// time later. Text changed only before the range, or only after it, leaves the range on
    /// the same characters. Nil when the range itself, or text on both sides of it, changed.
    nonisolated static func insertionRange(_ range: NSRange, chosenIn originalText: String, currentText: String) -> NSRange? {
        let originalUnits = originalText.utf16, currentUnits = currentText.utf16
        let rangeEnd = NSMaxRange(range)
        guard range.location >= 0, range.length >= 0, rangeEnd <= originalUnits.count else { return nil }
        if rangeEnd <= currentUnits.count, originalUnits.prefix(rangeEnd).elementsEqual(currentUnits.prefix(rangeEnd)) { return range }
        let followingLength = originalUnits.count - range.location
        guard followingLength <= currentUnits.count, originalUnits.suffix(followingLength).elementsEqual(currentUnits.suffix(followingLength)) else { return nil }
        return NSRange(location: currentUnits.count - followingLength, length: range.length)
    }

    /// How often a new attachment looks for another free name when its first one was taken
    /// before it could be written.
    private static let maximumAttachmentNameAttempts = 20

    /// Writes a new file under the first free name for `stem`. Several drops or pastes save
    /// at once, and images without a name all get the same "Pasted image" name within one
    /// second; each can find that name free before any is written. The one that loses takes
    /// the next free name, rather than failing as if another app had written the file.
    func saveUnderFreeName(_ data: Data, in directory: VaultPath, stem: String, fileExtension: String, store: VaultStore) async throws -> VaultPath {
        var attemptCount = 0
        while true {
            let path = try await store.uniquePath(directory: directory, stem: stem, extension: fileExtension)
            do {
                _ = try await store.save(data, at: path, expecting: .absent)
                return path
            } catch GraphiteError.conflict where attemptCount + 1 < Self.maximumAttachmentNameAttempts {
                attemptCount += 1
            }
        }
    }

    /// Obsidian's name for a pasted image: "Pasted image 20260923221800".
    static func pastedImageStem(at date: Date = .now) -> String {
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let digits = [components.year ?? 0, components.month ?? 0, components.day ?? 0, components.hour ?? 0, components.minute ?? 0, components.second ?? 0]
        return "Pasted image " + digits.enumerated().map { position, value in position == 0 ? String(format: "%04d", value) : String(format: "%02d", value) }.joined()
    }

    /// A link to a vault file dropped into a note: an embed for images and media, else a link.
    func linkText(for path: VaultPath, in note: VaultPath) async -> String {
        let settings = vaultSettings
        let target = await linkTarget(for: path, from: note, isForWikilink: settings.usesWikilinks)
        let embeds = [.image, .media, .pdf].contains(DocumentKind(path: path))
        // These characters end or split a Wikilink target, so such names need a Markdown
        // link, as for embeds of new attachments.
        let wikilinkReservedCharacters = CharacterSet(charactersIn: "|[]#^")
        if settings.usesWikilinks, target.rangeOfCharacter(from: wikilinkReservedCharacters) == nil { return (embeds ? "!" : "") + "[[" + target + "]]" }
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~/")
        let linkedPath = LinkCompletion.withExtension(target, of: path)
        let label = VaultIndex.switcherName(path).replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
        return (embeds ? "!" : "") + "[" + label + "](" + (linkedPath.addingPercentEncoding(withAllowedCharacters: unreserved) ?? linkedPath) + ")"
    }

    /// The note shown on the other side of the split from a tab, where quotes from a PDF go.
    func noteOnOtherSide(of tabID: UUID) -> MarkdownSession? {
        guard let group = layout.group(containing: tabID), let otherGroup = layout.otherGroup(than: group.id),
              let document = tabDocuments[otherGroup.activeTabID], document.loadedPath == otherGroup.activeTab.path else { return nil }
        return document.markdownSession
    }

    func embed(for attachment: VaultPath, in note: VaultPath, settings: ObsidianSettings) async -> String {
        resolver.embed(attachment: attachment, note: note, settings: settings, isNameUniqueInVault: await isNameUnique(attachment, from: note))
    }

    /// Whether no other vault file shares the file's name, so a "shortest" link can be
    /// just the name. That needs a complete index to prove; until then it is false, and
    /// the full vault path, always a valid link, is written.
    func isNameUnique(_ path: VaultPath, from note: VaultPath) async -> Bool {
        guard hasCompletedIndexScan, let index, let fileCount = try? await index.fileCount(named: path.name) else { return false }
        if fileCount == 0 { return true }
        guard fileCount == 1 else { return false }
        return (try? await index.resolve(path.name, from: note)) == [path]
    }

    /// The folder new attachments of `note` go to, for display in settings.
    func attachmentDirectoryDescription(for note: VaultPath?, settings: ObsidianSettings) -> String {
        guard let note else {
            switch settings.attachmentLocation {
            case .vaultFolder: return "Vault folder"
            case .specifiedFolder(let folder): return folder.isEmpty ? "Vault folder" : folder
            case .sameFolderAsNote: return "The note's own folder"
            case .subfolderUnderNote(let folder): return "“\(folder)” inside the note's folder"
            }
        }
        guard let directory = try? resolver.directory(for: settings.attachmentLocation, note: note) else { return "Invalid folder name" }
        return directory.rawValue.isEmpty ? "Vault folder" : directory.rawValue
    }

    // MARK: Drawings

    /// The note's text when the new drawing's editor opened, for placing its embed.
    @ObservationIgnored private var noteTextWhenDrawingBegan: (requestIdentifier: UUID, text: String)?

    #if canImport(UIKit)

    func beginNewDrawing(in session: MarkdownSession) {
        // The drawing goes after selected text rather than replacing it: the embed is
        // inserted only when the full-screen editor closes, where a deletion goes unseen.
        let location = NSMaxRange(session.selection)
        let request = DrawingEditorRequest(
            target: .newDrawing(notePath: session.path, insertionRange: NSRange(location: location, length: 0)),
            title: "New Drawing", initialStrokeData: Data(), canvasWidth: nil,
            background: preferences.drawingBackground, format: preferences.drawingFormat, paper: preferences.drawingPaper,
            insertionSurroundings: InsertionSurroundings(of: location, in: session.text))
        noteTextWhenDrawingBegan = (request.id, session.text)
        drawingEditorRequest = request
    }

    func beginEditingDrawing(at path: VaultPath) async {
        guard let store, let root = folderAccess?.root else { return }
        do {
            let location = try path.url(in: root)
            let drawing = try await DrawingFileService(writer: store.writer).openForEditing(location)
            drawingEditorRequest = DrawingEditorRequest(
                target: .existingDrawing(path: path, location: location, revision: drawing.revision),
                title: path.name, initialStrokeData: drawing.payload.strokes, canvasWidth: drawing.payload.width,
                background: drawing.payload.background, format: drawing.format, backgroundImage: drawing.payload.backgroundImage,
                pictures: drawing.payload.pictures, paper: drawing.payload.paper, initialMonolineStrokeIndexes: drawing.payload.monolineStrokeIndexes)
        } catch { errorMessage.report(error) }
    }

    /// Saves the drawing file first, then inserts its embed. If the note cannot take the
    /// embed, the drawing file remains in the attachment folder rather than being lost.
    func saveDrawing(_ content: DrawingContent, format: DrawingFormat, for request: DrawingEditorRequest) async throws {
        guard let store, let root = folderAccess?.root else { throw GraphiteError.unavailable("Open a vault first.") }
        let drawingService = DrawingFileService(writer: store.writer)
        switch request.target {
        case .newDrawing(let notePath, let insertionRange):
            let settings = try await store.settings()
            let directory = try resolver.directory(for: settings.attachmentLocation, note: notePath)
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: resolver.drawingFileStem(createdAt: .now), extension: format.fileExtension)
            _ = try await drawingService.save(content, format: format, to: path.url(in: root), expecting: .absent)
            let embedText = await embed(for: path, in: notePath, settings: settings)
            if let session = openMarkdownSession(at: notePath) {
                if session.hasExternalConflict {
                    // Choosing the other app's version would drop an embed made now, leaving
                    // the drawing unreferenced without a word.
                    errorMessage = "The drawing was saved as “\(path.rawValue)”, but its note was changed in another app, so no embed was inserted. Resolve the note's conflict, then embed the drawing."
                } else if let noteTextWhenDrawingBegan, noteTextWhenDrawingBegan.requestIdentifier == request.id {
                    // The note may have been reloaded from another app's version while the
                    // drawing was made; the embed follows the text it was placed in.
                    session.insertBlock(embedText, at: Self.insertionRange(insertionRange, chosenIn: noteTextWhenDrawingBegan.text, in: session))
                } else if request.isRecoveredDraft {
                    session.insertBlock(embedText, at: NSRange(location: request.recoveredInsertionLocation(in: session.text), length: 0))
                } else {
                    session.insertBlock(embedText, at: insertionRange)
                }
            } else {
                errorMessage = "The drawing was saved as “\(path.rawValue)”, but its note is no longer open, so no embed was inserted."
            }
            if noteTextWhenDrawingBegan?.requestIdentifier == request.id { noteTextWhenDrawingBegan = nil }
            refreshIndex(for: [path])
        case .existingDrawing(let path, let location, let revision):
            _ = try await drawingService.save(content, format: format, to: location, expecting: .revision(revision))
            refreshIndex(for: [path])
        case .drawingOnImage(let imagePath, let notePath):
            try await saveDrawingOnImage(content, format: format, imagePath: imagePath, notePath: notePath, service: drawingService)
        }
        drawingVersion += 1
        await refreshDirectory()
    }

    /// Keeps a drawing whose file changed elsewhere in a new file beside it, and tells the
    /// person its name, since the notes keep embedding the original.
    func saveDrawingAsNewFile(_ content: DrawingContent, format: DrawingFormat, for request: DrawingEditorRequest) async throws {
        guard let store, let root = folderAccess?.root, case .existingDrawing(let path, _, _) = request.target else {
            throw SeparateCopyRefusal.drawingHasNoFile
        }
        let newPath = try await store.separateCopyPath(of: path, fileExtension: format.fileExtension)
        _ = try await DrawingFileService(writer: store.writer).save(content, format: format, to: try newPath.url(in: root), expecting: .absent)
        refreshIndex(for: [newPath])
        drawingVersion += 1
        await refreshDirectory()
        notice = "Your drawing is saved as “\(newPath.name)”. The notes still embed “\(path.name)”, which has the other app's version."
    }

    /// Encodes a copy for sharing; nothing is written into the vault.
    func exportDrawingCopy(_ content: DrawingContent, format: DrawingFormat, title: String) async throws -> URL {
        let fileData = try await DrawingFileService().fileData(for: content, format: format)
        let exportDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("Graphite Exports", isDirectory: true)
        let stem = (title as NSString).deletingPathExtension
        let exportLocation = exportDirectory.appendingPathComponent(stem.isEmpty ? "Drawing" : stem).appendingPathExtension(format.fileExtension)
        // A large drawing's file takes a while to write; the main actor stays free meanwhile.
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)
            try fileData.write(to: exportLocation, options: .atomic)
        }.value
        return exportLocation
    }
    #endif

    // MARK: Recording

    /// The note a recording was started from, so the finished file can be embedded there.
    private(set) var recordingNotePath: VaultPath?
    /// The vault a recording is saved into, kept accessible until the recording is saved.
    /// A recording whose saving failed can be saved again after another vault opened, and
    /// a folder from Files can be written only while its access lasts. Its identifier tells the
    /// vault again once its folder was moved.
    @ObservationIgnored private var recordingVault: (identifier: UUID?, access: FolderAccess)?

    /// Whether the camera's picture floats over the documents while a video is recorded.
    /// Hiding it never stops the recording.
    var showsRecordingPreview = true

    /// Records into the attachment folder of the current note, like Obsidian's recorder:
    /// audio as `.m4a`, video as `.mp4`, both under the same name.
    func startRecording(_ kind: RecordingKind = .audio) async {
        guard let store, let folderAccess else { return }
        // A recording that could not be saved is waiting; starting would not record, and the
        // note it will be embedded in must stay the one it was started from.
        guard recording.canStartRecording else { return }
        if let recordingWindow = processServices.openWindows.windowRecording(besides: openWindow) {
            errorMessage = OtherWindowActivity.recording(windowName: recordingWindow.name()).errorDescription
            return
        }
        do {
            // During a lecture or meeting of the person's calendars the recording is named after it, and goes with the
            // event's note when no note is open (Docs/Calendar-and-reminders-todo.md).
            let event = await eventUnderWayWithoutAsking(at: .now)
            // A note under the library is not the one recorded for: nothing on screen would say the recording goes into it.
            var notePath = noteInFront?.path
            if notePath == nil, let event { notePath = await existingEventNotePath(for: event) }
            let directory = try await recordingDirectory(note: notePath, store: store)
            try await store.createDirectory(directory)
            let stem = event.map { event in EventNote.fileSafeTitle(event.displayTitle) } ?? fileInFront?.stem ?? title
            let path = try await store.uniquePath(directory: directory, stem: "\(stem) Recording \(Self.recordingTimestamp())", extension: kind.fileExtension)
            recordingNotePath = notePath
            recordingVault = (currentVaultIdentifier, folderAccess)
            let destination = try path.url(in: folderAccess.root)
            let manifest = RecordingRecoveryManifest(vaultIdentifier: currentVaultIdentifier, destinationPath: path.rawValue, notePath: notePath?.rawValue, startedAt: .now)
            // The vault's presenter, so saving the recording is not reported back as a change by another app.
            switch kind {
            case .audio:
                await recording.start(destination: destination, manifest: manifest, filePresenter: monitor)
            case .video:
                showsRecordingPreview = true
                await recording.startVideo(destination: destination, manifest: manifest, camera: preferences.recordingCamera, filePresenter: monitor)
            }
            // Narration in any window stops once the recording runs, not before: a recording refused (microphone or camera
            // denied) leaves the listening session where it was. The narration's audio session is let go only if it is
            // still the playback one (`AppleReadAloudSpeech.releaseAudio`), so the recording's stays. A video whose camera was
            // taken away as it started is interrupted by now, and records by itself once the camera is back.
            if recording.state.canStop {
                for window in processServices.openWindows.all { window.stopReadingAloud() }
            }
        } catch { errorMessage.report(error) }
    }

    /// Where a recording goes: the note's attachment folder, as Obsidian's recorder does,
    /// or the current folder when no note is open.
    private func recordingDirectory(note notePath: VaultPath?, store: VaultStore) async throws -> VaultPath {
        guard let notePath else { return currentDirectory }
        return try resolver.directory(for: try await store.settings().attachmentLocation, note: notePath)
    }

    /// Saves a recording that could not be saved into the vault again. Its destination is
    /// worked out afresh, as when it started, since the folder it was going to may have
    /// been renamed or its name taken meanwhile. A recording from a vault that is no longer
    /// open is saved where it was going, unless that vault's folder was moved: it is then kept
    /// until the vault is open again.
    func retryRecordingPublication() async {
        if let destination = await freshRecordingDestination() {
            await recording.retryPublication(to: destination, filePresenter: monitor)
        } else {
            await recording.retryPublication()
            if recording.state == .failed, let vaultFolder = recordingVault?.access.root, !FileManager.default.fileExists(atPath: vaultFolder.path) {
                errorMessage = "The folder of the vault “\(vaultFolder.lastPathComponent)” is no longer where it was. "
                    + "The recording is kept in Graphite on this device. Open that vault from the vault list, then choose Try Saving Again."
            }
        }
    }

    private func freshRecordingDestination() async -> URL? {
        // Only a recording going into the open vault gets a new place: its path names that vault, or the vault's
        // identifier once the folder was moved, which left the recording trying the old place until a relaunch.
        guard let store, let folderAccess, let originalDestination = recording.destination else { return nil }
        let isOfOpenVault = recordingVault?.identifier.map { identifier in identifier == currentVaultIdentifier } ?? false
        guard isOfOpenVault || vaultPath(for: originalDestination) != nil else { return nil }
        let stem = originalDestination.deletingPathExtension().lastPathComponent
        do {
            let directory = try await recordingDirectory(note: recordingNotePath, store: store)
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: stem, extension: originalDestination.pathExtension)
            return try path.url(in: folderAccess.root)
        } catch {
            return nil
        }
    }

    /// The time in a recording's file name: "2026-09-23 22-15". A fixed 24-hour form, so
    /// morning and evening recordings differ in every region, and no language adds
    /// invisible direction marks or other digits to the name.
    static func recordingTimestamp(at date: Date = .now) -> String {
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04ld-%02ld-%02ld %02ld-%02ld", components.year ?? 0, components.month ?? 0, components.day ?? 0, components.hour ?? 0, components.minute ?? 0)
    }

    /// Called when a recording file has been published into the vault.
    func recordingDidFinish(at location: URL) async {
        recordingVault = nil
        await refreshDirectory()
        guard let path = vaultPath(for: location) else {
            // Saved again after another vault was opened: the file is in the vault it was
            // recorded for, and a note of that vault cannot take its embed now.
            recordingNotePath = nil
            errorMessage = "The recording was saved as “\(location.lastPathComponent)” in the vault it was started in. That vault is no longer open, so no embed was inserted."
            return
        }
        refreshIndex(for: [path])
        guard preferences.embedsRecordingsInNote, let notePath = recordingNotePath, let session = openMarkdownSession(at: notePath) else { return }
        // Before waiting for the settings: a closing window and its view may both report the recording, which is embedded once.
        recordingNotePath = nil
        guard let settings = try? await store?.settings() else { return } // Unreadable: the recording is in the vault, without its embed.
        session.insertBlock(await embed(for: path, in: session.path, settings: settings))
    }

    // MARK: Navigation

    /// Keeps tabs, their histories, and recent files pointing at a moved file or folder.
    func followMoveInNavigation(from oldPath: VaultPath, to newPath: VaultPath) {
        followMoveInOpenDocuments(from: oldPath, to: newPath)
        followMoveInConflictVersions(from: oldPath, to: newPath)
        changingTabsForFileManagement { layout.replacePrefix(oldPath, with: newPath) }
        recentFiles.replacePrefix(oldPath, with: newPath)
        followMoveInUsage(from: oldPath, to: newPath)
        // A PDF unlocked before the move opens at its new place without asking again.
        movePDFPasswords(from: oldPath, to: newPath)
        followMoveInFolds(from: oldPath, to: newPath)
        followMoveInNoteViews(from: oldPath, to: newPath)
        followMoveInPlaces(from: oldPath, to: newPath)
        followMoveInBookmarks(from: oldPath, to: newPath)
        followMoveInFolderStyles(from: oldPath, to: newPath)
        videoDownloads.followMove(from: oldPath, to: newPath)
        // A lecture's note often gets its title while the lecture is recorded; the recording is still embedded in it.
        // One waiting to be saved may belong to a vault opened before, whose note of the same name did not move.
        if recordingVault?.identifier == currentVaultIdentifier, let recordingNotePath,
           let movedPath = try? recordingNotePath.replacingPrefix(oldPath, with: newPath) { // No place for it: it keeps the path it had.
            self.recordingNotePath = movedPath
        }
        if let fileRecovery {
            // A renamed note keeps its history; for a folder, each note inside does.
            workOnRecoveryCopies { try? fileRecovery.followMove(from: oldPath, to: newPath) } // Copies left there are still listed.
        }
    }

    /// Closes the tabs of a deleted file or folder, without saving into it, and forgets it.
    func forgetInNavigation(_ removedPath: VaultPath) {
        followMoveInConflictVersions(from: removedPath, to: nil)
        changingTabsForFileManagement { removeTabDocuments(layout.removeTabs(inside: removedPath)) }
        recentFiles.remove(inside: removedPath)
        forgetInUsage(removedPath)
        forgetFolds(inside: removedPath)
        forgetNoteViews(inside: removedPath)
        forgetPlaces(inside: removedPath)
        forgetFolderStyles(inside: removedPath)
    }

    // MARK: External changes

    /// Records a change another app made at `changedLocation` (nil: somewhere in the vault) and
    /// refreshes the vault once reports settle (`externalRefreshDeadline`).
    func scheduleExternalRefresh(_ changedLocation: URL?) {
        var changedLocations: Set<URL> = []
        if let changedLocation { changedLocations.insert(changedLocation) }
        scheduleExternalRefresh(changedLocations)
    }

    /// The same for changes reported together; none named is a change somewhere in the vault.
    func scheduleExternalRefresh(_ changedLocations: Set<URL>) {
        pendingExternalChanges.formUnion(changedLocations)
        let now = clock.now
        let firstReport = firstPendingExternalChangeTime ?? now
        firstPendingExternalChangeTime = firstReport
        let deadline = Self.externalRefreshDeadline(firstReport: firstReport, latestReport: now)
        externalChangeTask?.cancel()
        externalChangeTask = Task { [clock] in
            do { try await clock.sleep(for: deadline - now) } catch { return }
            // A report that came just as the wait ended waits for these changes too.
            guard !Task.isCancelled else { return }
            // The changes taken here are this task's alone: a report that comes while they are looked at starts a wait
            // of its own. Cancelling this task would end the index's answers early, and an embed would keep its old text.
            externalChangeTask = nil
            let changedLocations = pendingExternalChanges
            pendingExternalChanges.removeAll(); firstPendingExternalChangeTime = nil
            guard let root = folderAccess?.root, let refreshedStore = store else { return }
            let maximumFileCount = Self.maximumIncrementalRefreshCount
            // Resolving thousands of reported paths takes a noticeable time, and so does looking
            // at each for a style file (about 2 s of a sync's reports in a vault of 30,000 notes),
            // so both are kept off the main thread.
            let (refresh, styleChanges) = await Task.detached(priority: .utility) {
                (ExternalChangeRefresh(changedLocations: changedLocations, root: root, maximumFileCount: maximumFileCount),
                 ExternalStyleChanges(changedLocations: changedLocations))
            }.value
            // Another vault may have opened meanwhile; these paths name files of the old one.
            guard store === refreshedStore else { return }
            // Obsidian changed its fonts, font size or accent.
            if styleChanges.changesAppearance { await reloadVaultAppearance() }
            readMathSnippetsIfChanged()
            await communityPlugins.pluginFilesMayHaveChanged(changedLocations)
            // A theme or snippet file was added, changed or removed; theme settings list these hidden folders.
            if styleChanges.changesThemesOrSnippets {
                communityPlugins.vaultStylesDidChange()
                scheduleThemeRefresh()
                styleFilesVersion += 1
            }
            await applyExternalChanges(refresh)
            if styleChanges.changesFolderLooks { directoryVersion += 1 }
        }
    }

    /// How long reported changes settle before the vault is refreshed.
    private static let externalRefreshDelay = Duration.milliseconds(500)
    /// The longest a reported change waits while more keep coming, as during a long sync.
    private static let maximumExternalRefreshDelay = Duration.seconds(2)
    /// When, on `clock`, the oldest change waiting for the refresh was reported.
    @ObservationIgnored private var firstPendingExternalChangeTime: Duration?

    /// When a refresh runs: once reports pause for `externalRefreshDelay`, but no later than
    /// `maximumExternalRefreshDelay` after the first change waiting for it.
    static func externalRefreshDeadline(firstReport: Duration, latestReport: Duration) -> Duration {
        min(latestReport + externalRefreshDelay, firstReport + maximumExternalRefreshDelay)
    }

    /// Recently opened files that still exist, most recent first, leaving out `excludedPaths`.
    /// Files deleted or renamed outside Graphite stay in the list until then.
    func existingRecentFiles(limit: Int, excluding excludedPaths: Set<VaultPath> = []) -> [VaultPath] {
        guard let root = folderAccess?.root else { return [] }
        var paths: [VaultPath] = []
        for path in recentFiles.paths where !excludedPaths.contains(path) {
            guard let location = try? path.url(in: root), FileManager.default.fileExists(atPath: location.path) else { continue }
            paths.append(path)
            if paths.count == limit { break }
        }
        return paths
    }

    /// The path as the file system spells it. On a case-insensitive disk, `[[note]]` or an
    /// old recent-files entry finds "Note.md"; using the stored spelling keeps one file from
    /// being open in two tabs under two names.
    func storedPath(for path: VaultPath) -> VaultPath {
        guard let root = folderAccess?.root, let location = try? path.url(in: root),
              let canonicalPath = try? location.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath,
              let stored = vaultPath(for: URL(fileURLWithPath: canonicalPath)) else { return path }
        return stored
    }

    /// Opens a vault PDF for a tab. It saves through the vault's writer, whose presenter
    /// keeps its own writes from coming back as external changes, so the index learns of
    /// each file it writes (the PDF, or a separate copy beside it) from `didSave`.
    func openPDFSession(at location: URL, password: String?) async throws -> PDFSession {
        let session = try await PDFSession.open(location, password: password, writer: store?.writer ?? AtomicFileWriter())
        // Ink and saves are not changes to what is read; Read Aloud looks at the pages' text.
        session.contentDidChange = { [weak self, weak session] in
            guard let self, let session else { return }
            readAloud?.pdfContentDidChange(session)
        }
        session.didSave = { [weak self] savedLocation in
            guard let self, let savedPath = vaultPath(for: savedLocation) else { return }
            embeddedFileChanges.recordSave(of: savedPath)
            refreshIndex(for: [savedPath])
        }
        return session
    }

    /// How PDFs embedded in the vault's notes save. An embed's save is not the tab's own,
    /// so an open tab of that PDF is checked as for a change made elsewhere.
    func embeddedPDFSaving(writer: AtomicFileWriter) -> EmbeddedPDFSessions.VaultSaving {
        EmbeddedPDFSessions.VaultSaving(writer: writer, openNeighbour: { [weak self] address, pdf in
            guard let self, let path = vaultPath(for: pdf) else { return }
            Task { await self.openNeighbour(at: address, ofPDF: path) }
        }) { [weak self] savedLocation in
            guard let self, let savedPath = vaultPath(for: savedLocation) else { return }
            embeddedFileChanges.recordSave(of: savedPath)
            filesSavedOutsideEditors([savedPath])
        }
    }

    /// Maps a URL reported by the file system back into the vault, tolerating the
    /// `/private` prefix that symbolic-link resolution adds or removes on iOS.
    func vaultPath(for location: URL) -> VaultPath? {
        guard let root = folderAccess?.root else { return nil }
        return Self.vaultPath(for: location, root: root)
    }

    nonisolated static func vaultPath(for location: URL, root: URL) -> VaultPath? {
        vaultPath(forComparablePath: comparablePath(of: location), rootPath: comparablePath(of: root))
    }

    /// The vault path of a location, both given as `comparablePath(of:)` makes them.
    nonisolated static func vaultPath(forComparablePath locationPath: String, rootPath: String) -> VaultPath? {
        guard locationPath.hasPrefix(rootPath + "/") else { return nil }
        return try? VaultPath(String(locationPath.dropFirst(rootPath.count + 1)))
    }

    /// A location's path with its symbolic links followed. The system follows none in the path of an item that is gone
    /// (moved, deleted), and then leaves the `/private` it drops from its folder's path: the nearest folder that is there
    /// is resolved, or the item's old place would seem to be outside the vault (HUNT-872).
    nonisolated static func comparablePath(of location: URL) -> String {
        let standardizedLocation = location.standardizedFileURL
        guard standardizedLocation.pathComponents.count > 1, !FileManager.default.fileExists(atPath: standardizedLocation.path) else {
            return standardizedLocation.resolvingSymlinksInPath().path
        }
        let folderPath = comparablePath(of: standardizedLocation.deletingLastPathComponent())
        return (folderPath as NSString).appendingPathComponent(standardizedLocation.lastPathComponent)
    }

    /// Reloads notes and PDFs changed by another app, in every tab. A document with
    /// unsaved edits is kept, and its conflict is shown instead.
    /// - Parameter changedPaths: The files known to have changed; nil checks every tab.
    /// - Parameter openChangedPDF: Reads a PDF another app changed into a new session; a test gives its own
    ///   to act at the moment the new version is being read, which the old session stays on screen for.
    func checkOpenDocumentsForExternalChanges(limitedTo changedPaths: Set<VaultPath>? = nil,
                                              openChangedPDF: ((URL, String?) async throws -> PDFSession)? = nil) async {
        // A PDF on both sides is one session in two tabs, read again once.
        var reloadedPDFSessions = Set<ObjectIdentifier>()
        for document in tabDocuments.values {
            if let changedPaths {
                guard let loadedPath = document.loadedPath, changedPaths.contains(loadedPath) else { continue }
            }
            await document.markdownSession?.checkExternalChange()
            await document.canvasSession?.checkExternalChange()
            guard let pdfSession = document.pdfSession, !reloadedPDFSessions.contains(ObjectIdentifier(pdfSession)) else { continue }
            reloadedPDFSessions.insert(ObjectIdentifier(pdfSession))
            do {
                guard try await pdfSession.hasChangedExternally(), !pdfSession.hasUnsavedChanges, document.pdfSession === pdfSession else { continue }
                let password = document.loadedPath.flatMap { path in pdfPasswords[path] }
                let reloadedSession = try await (openChangedPDF ?? openPDFSession(at:password:))(pdfSession.location, password)
                let change = await pdfSession.change(toReadingOf: reloadedSession)
                // Reading a large PDF takes a while, and the old session stays on screen.
                // Another file may have opened in the tab by now, and it stays.
                guard document.pdfSession === pdfSession else { continue }
                takeVersion(reloadedSession, change: change, of: pdfSession)
            } catch { pdfSession.reportFailedFileCheck(error) }
        }
        await openAgainNotesThatChangedSize(limitedTo: changedPaths)
    }

    /// Shows `location` in the tab whose PDF conflicted: the separate copy just saved, or
    /// the other app's version.
    func resolvePDFConflict(opening location: URL, inTab tabID: UUID) async {
        do {
            guard let path = vaultPath(for: location) else { throw GraphiteError.outsideVault }
            // This action is called only after a separate copy was saved or the
            // user explicitly confirmed discarding the open PDF edits.
            let replacement = try await openPDFSession(at: location, password: pdfPasswords[path])
            let document = document(for: tabID)
            // The other side of a PDF shown on both conflicted with it too; it shows the same file again.
            if let conflicted = document.pdfSession, location == conflicted.location { replace(conflicted, with: replacement) }
            document.pdfSession = replacement; document.markdownSession = nil; document.loadedPath = path
            layout.show(path, inTab: tabID, recordsHistory: path != layout.tab(withID: tabID)?.path)
            await showInListings(path)
        } catch { errorMessage.report(error) }
    }
}

extension WorkspaceModel {
    /// Opens a note or PDF from the listening queue and reads it, from where it was left.
    func startReadingAloud(_ path: VaultPath, resumeLocation: Int?) async {
        guard let readAloud, let readAloudNavigator else { return }
        await open(path)
        if let session = markdownSession, session.path == path {
            let hidden = ReadAloudFolding.hiddenRanges(in: session.text, foldedKeys: session.foldedKeys,
                                                       calloutExpansion: calloutFolds.expansion(for: path.rawValue),
                                                       device: SettingsDevice.current.calloutDevice)
            readAloud.readMarkdown(session.text, path: path, hiddenRanges: hidden)
            readAloudNavigator.resumeWhenPrepared(at: resumeLocation)
        } else if let pdf = pdfSession, pdf.location.lastPathComponent == path.name {
            // A PDF's place is its page, remembered by its file.
            let remembered = readAloudNavigator.rememberedLocation(for: pdf.location.path) ?? 0
            let first = min(max(0, remembered), max(0, pdf.pageCount - 1))
            readAloud.readPDF(pdf, firstPageIndex: first, lastPageIndex: max(first, pdf.pageCount - 1))
        } else if activeDocument.oversizedNote != nil {
            errorMessage = "This note is too large to read aloud."
        }
    }
}

extension WorkspaceModel {
    /// The open vault's files and index for a base run away from its pane, or nil while no vault is open.
    var baseVaultAccess: BaseVaultAccess? {
        guard let store, let index else { return nil }
        return BaseVaultAccess(store: store, index: index)
    }
}

/// The index answers the Icons, Covers and Columns core plugin's catalog.
extension VaultIndex: NoteIconLookup {}
