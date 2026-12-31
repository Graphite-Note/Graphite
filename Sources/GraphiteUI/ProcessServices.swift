/**
 * File: ProcessServices.swift
 * ---------------------------
 * Layer: UI
 * Description: What every window of the app shares, built once per process.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.25
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex
import GraphiteApple

/// What every window of the app shares, built once per process (decision 12 of
/// `Docs/solid/rewrite-foundations.md`): the preferences, the vault list, what the device
/// remembers per vault (open folders, recent files, tabs, folds, places, plugin consent), the
/// folders of the files kept for each vault, the add-on packs and each open vault's index.
/// Each window's `WorkspaceModel` holds its own tabs, sidebar and alerts over these; one
/// preferences object for all of them is why a setting changed in one window reaches every
/// other at once.
///
/// The app builds the live ones once, in `GraphiteApp.init`; a test or a hosted launch
/// builds ones of its own, so neither touches the preferences or folders of the device.
@MainActor
public final class ProcessServices {
    /// Where the workspaces write their per-vault keys and what the views read as
    /// `@AppStorage`. The preferences and the vault list are kept in the same one.
    let defaults: UserDefaults
    let preferences: GraphitePreferences
    let vaultLibrary: VaultLibrary
    /// Where documents were left in each vault. One store for every window, so two windows
    /// on one vault do not overwrite each other's places with copies read earlier.
    let documentPlaceStore: DocumentPlaceStore
    /// The writing guides chosen for each vault's PDFs.
    let writingGuideStore: WritingGuideStore
    /// The recently opened files of each vault, one list for every window on the vault.
    let recentFilesStore: RecentFilesStore
    /// The note a phone opens each vault on when nothing was left open, for the vaults that have one chosen.
    let openingNoteStore: OpeningNoteStore
    /// What each vault's files and commands were used for (the quick switcher's and the palette's ranking) and its recent searches.
    let vaultUsageStore: VaultUsageStore
    /// Each vault's graph groups, for every window. Built the first time a graph or a vault's
    /// removal asks for it, so a launch that shows no graph builds nothing for it.
    private(set) lazy var graphColorGroups = GraphColorGroupStore(defaults: defaults, makeIdentifier: UUID.init)
    let applicationFolders: ApplicationFolders
    /// The extras Graphite downloads or that came with it, such as the welcome tour's
    /// pictures, and which of them are on this device; every window and Settings read the same one.
    let addOns: AddOnLibrary
    /// One index per open vault, shared by every window on it.
    let vaultIndexes: VaultIndexRegistry
    /// The moves and renames of each vault, which take turns in all windows on it.
    private var changesInTurnByVault: [UUID: VaultChangesInTurn] = [:]
    /// The folder looks being changed in each vault, one record for all windows on it.
    private var folderLookChangesByVault: [UUID: FolderLookChanges] = [:]
    /// The unsaved strokes of drawing editors, kept in Application Support for every window.
    let drawingDrafts: DrawingEditorDraftStore
    /// The signatures drawn on this device for signing PDFs, outside every vault. Made the first
    /// time a PDF's markup row asks; it reads its folder only when the Sign menu first shows.
    private(set) lazy var pdfSignatures = PDFSignatureStore(directory: PDFSignatureStore.directory(in: applicationFolders))
    /// Text of notes and canvases that could not reach their files, kept in Application
    /// Support for every window.
    let unsavedDrafts: UnsavedDocumentDraftStore
    /// The open windows, for what only one of them may run at a time.
    let openWindows = OpenWindows()
    #if canImport(UIKit)
    /// The iPad's windows as UIKit keeps them, for Close Window, which is offered while another window remains.
    let windowSessions = WindowSessions()
    #endif
    #if os(macOS)
    /// Has every window's vault hear changes again once its external disk is back.
    private let vaultDiskReturn = VaultDiskReturn()
    #endif
    /// The notes open in every window, so a note open in two windows is one text.
    let openNotes = OpenNoteFiles()
    /// The canvases open in every window, as the notes.
    let openCanvases = OpenCanvasFiles()
    /// The versions of PDFs saved in every window's tabs: one made from the version another window shows is no other app's change.
    var savedPDFVersions = SavedPDFVersions()
    /// The turns of the PDFs whose ink is drawn, in every window: one copy of a PDF with its strokes in memory at a time.
    let pdfInkCopyTurns = PDFInkCopyTurns()
    /// The videos the players of every window have open, which no window's pass offloads.
    let openVideos = OpenVideos()
    /// The page Settings was last left on, so it opens there again (`SettingsOpening`).
    let settingsPageMemory = SettingsPageMemory()
    /// Which window opens What's New after an update.
    let whatsNewOpening = WhatsNewOpening()
    /// Obsidian's list of community themes once loaded, for the Theme page.
    let themeDirectoryCache = ThemeDirectoryCache()
    /// Where the device is, for the maps' location control, shared by every window. It makes no
    /// location manager until a map asks: access is asked only at the first use of the control.
    let deviceLocation: any DeviceLocation = LiveDeviceLocation()
    /// Apple's Calendar and Reminders, for the Calendar core plugin, shared by every window. The live store makes no event
    /// store until a calendar feature is used, and asks for access only at that first use.
    let calendar: CalendarServices
    /// The Calendar Copy core plugin's calendar, shared by every window; it makes no event store until a copy runs.
    let calendarCopyStore: any CalendarCopyStore
    /// The device's speech recognition for the Recording Transcripts core plugin; it loads nothing until a transcript runs.
    let recordingTranscriber: any RecordingTranscribing
    let recordingTranscriptPreferences: RecordingTranscriptPreferences
    /// The photo library Save All Images to Photos adds a note's pictures to, shared by every window; nil where Graphite
    /// does not save to it (the Mac). The live library asks for access only at the first save.
    let photoLibrarySaving: PhotoLibrarySaving?
    /// One community plugin runtime per open vault, shared by its windows.
    let communityPluginHosts: CommunityPluginHosts

    /// Services over `defaults` and `applicationFolders`.
    /// - Parameter calendarStore: The live store for the app; tests give one that answers for Calendar and Reminders.
    /// - Parameter photoLibrary: The live library on iOS (`livePhotoLibrary()`); tests give one that answers for it.
    init(defaults: UserDefaults, applicationFolders: ApplicationFolders, minimumSpacingOfSpacedScans: Duration = .seconds(30), calendarStore: any CalendarStore,
         calendarCopyStore: any CalendarCopyStore = LiveCalendarCopyStore(), photoLibrary: (any PhotoLibrary)?,
         recordingTranscriber: any RecordingTranscribing = OnDeviceRecordingTranscriber()) {
        self.defaults = defaults
        preferences = GraphitePreferences(defaults: defaults)
        vaultLibrary = VaultLibrary(defaults: defaults)
        documentPlaceStore = DocumentPlaceStore(defaults: defaults)
        writingGuideStore = WritingGuideStore(defaults: defaults)
        recentFilesStore = RecentFilesStore(defaults: defaults)
        openingNoteStore = OpeningNoteStore(defaults: defaults)
        vaultUsageStore = VaultUsageStore(defaults: defaults)
        self.applicationFolders = applicationFolders
        addOns = .standard(applicationFolders: applicationFolders, defaults: defaults)
        vaultIndexes = VaultIndexRegistry(cachesFolder: applicationFolders.cachesFolder, minimumSpacingOfSpacedScans: minimumSpacingOfSpacedScans,
                                           drawingRecordings: DrawingRecordingReader(recordings: DrawingMetadataReader.inkRecordings(atCoordinatedLocation:)))
        drawingDrafts = DrawingEditorDraftStore(directory: DrawingEditorDraftStore.directory(in: applicationFolders))
        unsavedDrafts = UnsavedDocumentDraftStore(directory: UnsavedDocumentDraftStore.directory(in: applicationFolders))
        communityPluginHosts = CommunityPluginHosts(defaults: defaults)
        calendar = CalendarServices(store: calendarStore)
        self.calendarCopyStore = calendarCopyStore
        self.recordingTranscriber = recordingTranscriber
        recordingTranscriptPreferences = RecordingTranscriptPreferences(defaults: defaults)
        photoLibrarySaving = photoLibrary.map(PhotoLibrarySaving.init)
    }

    func vaultChangesInTurn(forVault vaultIdentifier: UUID) -> VaultChangesInTurn {
        if let changes = changesInTurnByVault[vaultIdentifier] { return changes }
        let changes = VaultChangesInTurn()
        changesInTurnByVault[vaultIdentifier] = changes
        return changes
    }

    func folderLookChanges(forVault vaultIdentifier: UUID) -> FolderLookChanges {
        if let changes = folderLookChangesByVault[vaultIdentifier] { return changes }
        let changes = FolderLookChanges(writtenIcons: WrittenFolderIcons(defaults: defaults, vaultIdentifier: vaultIdentifier))
        folderLookChangesByVault[vaultIdentifier] = changes
        return changes
    }

    /// Drops what the device keeps for a vault taken off the list: its index, its File recovery copies, its folds, tabs,
    /// places, writing guides, recent files, opening note and graph groups, and its plugins' consent.
    func forgetVault(_ vaultIdentifier: UUID) {
        // Its File recovery copies would otherwise stay on the device with nothing to show them.
        if let fileRecovery = try? FileRecoveryStore.forVault(identifier: vaultIdentifier, in: applicationFolders.applicationSupportFolder) {
            Task.detached(priority: .utility) { try? fileRecovery.removeAllSnapshots() }
        }
        unsavedDrafts.removeAll(inVault: vaultIdentifier)
        VaultIndex.removeIndex(forVault: vaultIdentifier, in: applicationFolders.cachesFolder)
        CommunityPluginHost.forgetVault(vaultIdentifier, defaults: defaults)
        // Opening the folder again makes a new identifier, so nothing would read these again.
        for key in [WorkspaceModel.expandedFoldersKey(for: vaultIdentifier), WorkspaceModel.tabLayoutKey(for: vaultIdentifier),
                    WorkspaceModel.foldsKey(for: vaultIdentifier), WorkspaceModel.noteViewsKey(for: vaultIdentifier),
                    WorkspaceModel.vaultNoteViewKey(for: vaultIdentifier), WorkspaceModel.linkedTasksKey(for: vaultIdentifier),
                    VideoDownloadRecords.keptDownloadsKey(for: vaultIdentifier), VideoDownloadRecords.lastUseDatesKey(for: vaultIdentifier),
                    WrittenFolderIcons.defaultsKey(forVault: vaultIdentifier), FormerPostgreSQLMirror.lastCopyKey(forVault: vaultIdentifier)] {
            defaults.removeObject(forKey: key)
        }
        documentPlaceStore.forgetVault(vaultIdentifier)
        writingGuideStore.forgetVault(vaultIdentifier)
        recentFilesStore.forgetVault(vaultIdentifier)
        openingNoteStore.forgetVault(vaultIdentifier)
        vaultUsageStore.forgetVault(vaultIdentifier)
        graphColorGroups.forgetVault(vaultIdentifier)
    }

    /// The device's photo library on the iPhone and the iPad; none on the Mac, whose sandbox has no photo-library
    /// entitlement (`SEC-01`).
    static func livePhotoLibrary() -> (any PhotoLibrary)? {
        #if os(iOS)
        return LivePhotoLibrary()
        #else
        return nil
        #endif
    }

    /// The app's own: the standard preferences and the system's folders.
    static func live() -> ProcessServices {
        ProcessServices(defaults: .standard, applicationFolders: .system, calendarStore: LiveCalendarStore(), photoLibrary: livePhotoLibrary())
    }

    /// What a launch in `launchMode` uses. A hosted-tests launch gets a preferences suite of
    /// its own and a temporary root for the Caches and Application Support folders, both
    /// named with a fresh identifier; the operating system clears the temporary folder.
    public static func make(for launchMode: LaunchMode) -> ProcessServices {
        switch launchMode {
        case .normal:
            return live()
        case .hostedTests:
            let uniqueName = "GraphiteHostedTests-" + UUID().uuidString
            let folderRoot = FileManager.default.temporaryDirectory.appendingPathComponent(uniqueName, isDirectory: true)
            // Named by a path, the suite has its file there too: one with a plain name left a file in the Preferences
            // folder at every launch.
            try? FileManager.default.createDirectory(at: folderRoot, withIntermediateDirectories: true) // Without it the preferences stay in memory.
            // A name that cannot make a suite is not a reason to fall back to the device's
            // own preferences: a hosted run must never write them.
            guard let suite = UserDefaults(suiteName: folderRoot.appendingPathComponent("Preferences").path) else {
                preconditionFailure("The preferences suite \(uniqueName) cannot be made, and a hosted-tests launch must not use the device's preferences.")
            }
            // The live store and library, which ask nothing until a calendar feature or a save to Photos is used; the
            // hosted tests of those features give a workspace a store and a library that answer for them.
            return ProcessServices(defaults: suite, applicationFolders: .temporary(below: folderRoot), calendarStore: LiveCalendarStore(),
                                   photoLibrary: livePhotoLibrary())
        }
    }
}
