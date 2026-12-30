/**
 * File: LibraryModel.swift
 * ------------------------
 * Layer: UI
 * Description: The library of one window: the folder shown as a grid, its listing, the filter, the
 *
 * Authors: Bahey Shalash
 * Version: 0.15
 * Date: 30/12/2026
 */

import Foundation
import CoreGraphics
import Observation
import GraphiteCore
import GraphiteApple

/// The library of one window: the folder shown as a grid, its listing, the filter, the
/// folders' colors, and the previews of the tiles on screen.
///
/// It holds more than 15 stored properties because the grid's tiles on screen need four kinds of
/// derived data that live and die with the tiles: previews (with their queue, cache and counts),
/// the folders' looks, and the folders' item counts. Each has its own type; this class only
/// starts and stops them as tiles come and go.
@MainActor @Observable
final class LibraryModel {
    /// What the listing and previews are read from; replaced when the vault changes.
    struct Source {
        let vaultIdentifier: UUID
        let store: VaultStore
        /// Finder's looks of the vault's folders, read on every platform and written on the Mac.
        let finderAttributes: FinderFolderAttributes
        /// The folder looks being changed, one record for all windows on the vault.
        var folderLookChanges = FolderLookChanges()
        /// Makes a tile's preview, as `LibraryPreviewLoader.preview` does. It runs inside the
        /// tile's own task, off the main actor, so cancelling the tile reaches it.
        let renderPreview: @Sendable (VaultPath, _ longerSidePixels: Int) async -> LibraryTilePreview
    }

    /// Recently shown previews kept for scrolling back; on-screen tiles keep theirs in
    /// `visiblePreviews`. The cache gives memory back on its own under pressure.
    static let cachedPreviewCount = 240
    /// The cache's memory budget: the decoded pixels of the previews it keeps.
    static let cachedPreviewBytes = 64 * 1024 * 1024
    /// Previews drawn at the same time; tiles beyond wait their turn in `waitingPreviews`.
    static let maximumConcurrentRenders = 4
    /// A tile's preview, longer side in pixels: enough for a tile of about 180 points at 3x.
    static let previewPixels = 540

    /// Whether the library covers the first side's documents as the window's home, as
    /// Goodnotes shows its library until a document tab is chosen.
    private(set) var isShownAsHome = true
    private(set) var folder: VaultPath = .root
    /// Which way the folder shown was reached, for its tiles to arrive from that side.
    private(set) var folderDirection = LibraryFolderDirection.neither
    /// The library or a document that just came in front and has not been drawn arriving (`LibraryArrival`).
    @ObservationIgnored private(set) var pendingArrival: LibraryArrivalSide?
    /// Where the tile of the file being opened stands in the window.
    @ObservationIgnored var openingTileFrame: CGRect?
    /// What the grid's own drag carries: a folder among them does not open under it.
    @ObservationIgnored var draggedRawPaths: Set<String> = []
    private(set) var items: [VaultEntry] = []
    /// Whether the folder shown has been listed: false from the moment it is chosen until its listing arrives (or fails),
    /// so a folder being listed is not shown as an empty one.
    private(set) var hasListedFolder = false
    private(set) var failure: LibraryFailure?
    var filter: LibraryFilter = .all { didSet { filterTask = applyFilter() } }
    /// The folders' looks: Graphite's styles and Finder's; replaced with the vault.
    private(set) var folderLooks = LibraryFolderLooks(attributes: nil, appleArt: AppleFolderArt()) { _, _ in nil }
    /// How many items the folder tiles on screen hold; replaced with the vault.
    private(set) var folderItemCounts = LibraryFolderItemCounts { _ in nil }
    /// Previews of the tiles on screen; a tile's entry goes when it scrolls away.
    let visiblePreviews = LibraryTileValues<LibraryTilePreview>()

    #if os(iOS)
    /// The pages of the notes on screen, each drawn with its preview; the grid's cells show these pictures.
    let visibleNotePages = LibraryTileValues<CGImage>()
    /// How the grid shown wants its notes' pages; nil until a grid shows.
    @ObservationIgnored private var notePageAppearance: LibraryNotePageAppearance?
    #endif

    /// Where the vault's folders were scrolled to; replaced with the vault.
    @ObservationIgnored private(set) var scrollPlaces = LibraryScrollPlaces()

    @ObservationIgnored private var source: Source?
    @ObservationIgnored private var listedEntries: [VaultEntry] = []
    /// The filtering of the latest listing or filter tap, off the main actor; a test awaits it.
    @ObservationIgnored private(set) var filterTask: Task<Void, Never>?
    @ObservationIgnored private var sortOrder = FileSortOrder.alphabetical
    /// Lists a folder off the main actor; a test puts its own here to hold a listing back.
    @ObservationIgnored var listChildren: @Sendable (VaultStore, VaultPath, FileSortOrder) async throws -> [VaultEntry] = { store, folder, sortOrder in
        try await store.children(of: folder, sortedBy: sortOrder)
    }
    /// Raised each time another folder or vault is shown: a listing begun before it is no longer asked for.
    @ObservationIgnored private var folderVisit = 0
    /// Listings are numbered as they begin. They run side by side, so an older one can end last.
    @ObservationIgnored private var startedListingCount = 0
    /// The number of the listing shown; an older one that ends after it is dropped.
    @ObservationIgnored private var shownListingNumber = 0
    /// The renders running now, by file; never more than `maximumConcurrentRenders`.
    @ObservationIgnored private var previewTasks: [VaultPath: Task<Void, Never>] = [:]
    /// Tiles on screen whose preview waits for a render to finish, oldest first.
    @ObservationIgnored private var waitingPreviews: [VaultEntry] = []
    /// The file version each on-screen tile's preview was made or asked for, so a listing
    /// that shows the file changed asks again.
    @ObservationIgnored private var requestedPreviewKeys: [VaultPath: LibraryPreviewCache.Key] = [:]
    /// How many tiles of each file are on screen. SwiftUI shows a rebuilt grid's tile before
    /// it removes the old one, so a file's preview goes only when its last tile does.
    @ObservationIgnored private var visibleTileCounts: [VaultPath: Int] = [:]
    @ObservationIgnored private var previewCache = LibraryModel.makePreviewCache()

    /// Lists the folder again, from a new vault's root when the vault changed.
    func reload(source newSource: Source?, sortOrder newSortOrder: FileSortOrder) async {
        if newSource?.vaultIdentifier != source?.vaultIdentifier {
            cancelPreviews()
            previewCache = Self.makePreviewCache()
            folderLooks = Self.makeFolderLooks(for: newSource)
            folderItemCounts.cancelAll()
            folderItemCounts = Self.makeFolderItemCounts(for: newSource)
            folder = .root
            folderDirection = .neither
            scrollPlaces = LibraryScrollPlaces()
            // The filter is kept from folder to folder; another vault starts with everything shown.
            filter = .all
            startListing()
        }
        source = newSource
        sortOrder = newSortOrder
        await listFolder()
    }

    /// The house button, as a tab bar's tab: from a document it brings the library back at
    /// the folder it was showing; on the library it goes up to the vault's root.
    func showHome() async {
        guard isShownAsHome else { return comeBackHome() }
        await show(.root, fromItsTop: true)
    }

    /// The library in front at the folder it was showing.
    func comeBackHome() {
        guard !isShownAsHome else { return }
        pendingArrival = .home
        isShownAsHome = true
    }

    /// A document tab was chosen or a file opened: the library steps back.
    func leaveHome() {
        guard isShownAsHome else { return }
        pendingArrival = .document
        isShownAsHome = false
    }

    func arrivalWasDrawn() {
        pendingArrival = nil
        openingTileFrame = nil
    }

    /// Shows another folder: one around the folder shown as it was left, any other, and with `fromItsTop` that one too, from its top.
    func show(_ shownFolder: VaultPath, fromItsTop: Bool = false) async {
        guard shownFolder != folder else { return }
        cancelPreviews()
        scrollPlaces.prepare(toShow: shownFolder, after: folder, fromItsTop: fromItsTop)
        folderDirection = .from(folder, to: shownFolder)
        folder = shownFolder
        startListing()
        await listFolder()
    }

    /// Forgets the previous folder's entries, so the tiles under the new folder's title are never the old ones' (tapping
    /// one would open something not in view), and marks the new folder as not listed yet.
    private func startListing() {
        folderVisit += 1
        listedEntries = []
        items = []
        hasListedFolder = false
        filterTask?.cancel()
        filterTask = nil
    }

    /// Lists the folder shown. The folder's files and the vault's folder colors are read
    /// apart, so a style file that cannot be read never hides the folder.
    private func listFolder() async {
        guard let source else {
            listedEntries = []; items = []; failure = nil
            filterTask?.cancel(); filterTask = nil
            hasListedFolder = true // Nothing to list.
            return
        }
        let listedFolder = folder, visit = folderVisit
        startedListingCount += 1
        let listingNumber = startedListingCount
        let entries: [VaultEntry]
        do {
            entries = try await listChildren(source.store, listedFolder, sortOrder)
        } catch {
            guard visit == folderVisit, listingNumber > shownListingNumber else { return }
            // A folder deleted or moved while shown: the library goes up to one that exists.
            var isGone = false
            // `try?`: an unanswerable check counts as present.
            if !listedFolder.rawValue.isEmpty { isGone = (try? await source.store.fileExists(listedFolder)) == false }
            guard visit == folderVisit, listingNumber > shownListingNumber else { return }
            shownListingNumber = listingNumber
            if isGone {
                folderDirection = .outward
                folder = listedFolder.parent
                startListing()
                await listFolder()
            } else {
                failure = .folderUnreadable
                hasListedFolder = true
            }
            return
        }
        guard visit == folderVisit, listingNumber > shownListingNumber else { return }
        shownListingNumber = listingNumber
        listedEntries = entries
        if failure == .folderUnreadable { failure = nil }
        let filtering = applyFilter()
        filterTask = filtering
        await filtering.value
        guard visit == folderVisit else { return }
        hasListedFolder = true
        await refreshChangedPreviews()
        guard visit == folderVisit else { return }
        folderItemCounts.refreshVisibleFolders()
        await loadFolderStyles(from: source.store)
        guard visit == folderVisit else { return }
        await folderLooks.readFinderLooks(of: entries.filter(\.isDirectory).map(\.path))
        guard visit == folderVisit else { return }
        await reconcileFolderLooks(store: source.store)
    }

    /// Brings each listed folder's two copies of its look together, one folder at a time:
    /// a style only in Graphite's file (chosen before Graphite wrote folder attributes, or on a
    /// device whose attributes did not sync) is written to the folder; a look changed in Finder
    /// or Files after Graphite's becomes the style. Failed writes are reported.
    private func reconcileFolderLooks(store: VaultStore) async {
        // Another vault opened meanwhile has looks of its own: this vault's are written only to this vault's folders.
        let folderLooks = folderLooks
        var adoptedLooks: [(folder: VaultPath, replacedStyle: FolderStyle?, style: FolderStyle?)] = []
        for (folder, action) in folderLooks.reconciliations() {
            // A look chosen for this folder while an earlier one was written is the newer.
            guard folderLooks.reconciliation(of: folder) == action else { continue }
            switch action {
            case .writeAttributes(let style):
                if await !folderLooks.writeFinderLook(style, of: folder) { failure = .finderLookNotWritten }
            case .adoptFinderLook(let style):
                adoptedLooks.append((folder, folderLooks.styles.style(for: folder), style))
            case .none:
                continue
            }
        }
        let adopted = adoptedLooks.filter { look in folderLooks.reconciliation(of: look.folder) == .adoptFinderLook(look.style) }
        guard !adopted.isEmpty else { return }
        do {
            folderLooks.replaceStyles(try await store.updateFolderStyles { @Sendable styles in
                // A style saved since the looks were compared stays.
                for look in adopted where styles.style(for: look.folder) == look.replacedStyle { styles.setStyle(look.style, for: look.folder) }
            })
        } catch {
            failure = .styleNotSaved
        }
    }

    /// Reads the folder colors. A file that is not Graphite's format is moved aside under a
    /// name of its own, never written over, and the folders show plain; a read that fails
    /// for another reason (the provider, a file not yet downloaded) keeps the colors shown.
    private func loadFolderStyles(from store: VaultStore) async {
        do {
            let styles = try await store.folderStyles()
            await store.bringBackPictures(of: styles)
            folderLooks.replaceStyles(styles)
        } catch is FolderStyleListError {
            folderLooks.replaceStyles(FolderStyleList())
            do {
                let keptCopy = try await store.moveFolderStylesAside()
                failure = .folderStylesSetAside(keptCopyName: keptCopy.name)
            } catch {
                failure = .folderStylesUnreadable
            }
        } catch {
            return
        }
    }

    /// Filters the sorted listing off the main actor: a root of 24,712 files is not looked
    /// through and compared on the thread that drew the tap. Only the latest filtering shows.
    private func applyFilter() -> Task<Void, Never> {
        filterTask?.cancel()
        let entries = listedEntries, filter = filter, shownItems = items
        return Task { [weak self] in
            let filteredItems = await Task.detached(priority: .userInitiated) { () -> [VaultEntry]? in
                let filteredItems = LibraryListing.items(ofSorted: entries, filter: filter)
                return filteredItems == shownItems ? nil : filteredItems
            }.value
            guard !Task.isCancelled, let self, let filteredItems else { return }
            self.items = filteredItems
        }
    }

    /// Saves a folder's look in the vault, then on the Mac where Finder reads it. A failure
    /// to save leaves the folder as it was; each failure is reported.
    func setStyle(_ style: FolderStyle?, for styledFolder: VaultPath) async {
        guard let source else { return }
        // The vault this folder is in, should another one open meanwhile.
        let folderLooks = folderLooks
        folderLooks.beginLookChange(of: styledFolder)
        defer { folderLooks.endLookChange(of: styledFolder) }
        do {
            folderLooks.replaceStyles(try await source.store.updateFolderStyles { @Sendable styles in styles.setStyle(style, for: styledFolder) })
        } catch {
            failure = .styleNotSaved
            return
        }
        if await !folderLooks.writeFinderLook(style, of: styledFolder) { failure = .finderLookNotWritten }
    }

    /// Makes a framed picture the folder's look: saved as a PNG in the vault, then the style
    /// that points at it. Returns the new look, nil when the picture could not be saved.
    func setPicture(_ framedPicture: CGImage, layout: FolderPictureLayout, color: FolderColor?, for styledFolder: VaultPath) async -> FolderStyle? {
        guard let source else { return nil }
        do {
            let pngData = try await Task.detached(priority: .userInitiated) { try FolderIconRenderer.pngData(of: framedPicture) }.value
            let picturePath = try await source.store.saveFolderPicture(pngData)
            let style = FolderStyle(color: color, mark: .picture(FolderPicture(path: picturePath, layout: layout)))
            await setStyle(style, for: styledFolder)
            return failure == .styleNotSaved ? nil : style
        } catch {
            failure = .styleNotSaved
            return nil
        }
    }

    /// A picture of the vault chosen for a folder, bounded as a picked file is.
    func pictureData(at path: VaultPath) async throws -> Data {
        guard let source else { throw CancellationError() }
        return try await source.store.read(path, maximumBytes: PickedImageFiles.maximumImageBytes).data
    }

    func dismissFailure() { failure = nil }

    // MARK: Previews

    /// Starts the preview of a tile that came on screen, from the cache when it is current.
    func tileAppeared(_ entry: VaultEntry) {
        guard source != nil else { return }
        if entry.isDirectory {
            folderLooks.tileAppeared(entry.path)
            folderItemCounts.tileAppeared(entry.path)
            return
        }
        visibleTileCounts[entry.path, default: 0] += 1
        // A tile of the same file already asked for this version.
        let isRequested = requestedPreviewKeys[entry.path] == LibraryPreviewCache.Key(entry: entry)
        if isRequested, hasFinalPreview(entry.path) || isPreviewPending(entry.path) { return }
        requestPreview(of: entry)
    }

    /// Graphite or another app saved these files: a tile of one on screen shows the saved version. A save of
    /// Graphite's own lists no folder again (an autosave every few seconds would list a large folder each
    /// time), so only the entries of the saved files on screen are read again. The old picture stays until
    /// the new one is drawn.
    func filesWereSaved(_ paths: Set<VaultPath>) async {
        guard let source else { return }
        let shownPaths = paths.filter { path in visibleTileCounts[path] != nil }
        guard !shownPaths.isEmpty else { return }
        let savedEntries = await source.store.entries(at: shownPaths)
        guard source.vaultIdentifier == self.source?.vaultIdentifier else { return }
        for case let (path, savedEntry?) in savedEntries where visibleTileCounts[path] != nil {
            guard requestedPreviewKeys[path] != LibraryPreviewCache.Key(entry: savedEntry) else { continue }
            // The listing gets the new date and size, so a tile scrolled back asks for this version.
            if let listedIndex = listedEntries.firstIndex(where: { entry in entry.path == path }) { listedEntries[listedIndex] = savedEntry }
            if let itemIndex = items.firstIndex(where: { entry in entry.path == path }) { items[itemIndex] = savedEntry }
            requestPreview(of: savedEntry)
        }
    }

    /// Stops a tile's preview work and lets go of its picture once it leaves the screen.
    func tileDisappeared(_ entry: VaultEntry) {
        if entry.isDirectory {
            folderLooks.tileDisappeared(entry.path)
            folderItemCounts.tileDisappeared(entry.path)
            return
        }
        let remainingTiles = max(visibleTileCounts[entry.path, default: 0] - 1, 0)
        visibleTileCounts[entry.path] = remainingTiles == 0 ? nil : remainingTiles
        guard remainingTiles == 0 else { return }
        cancelPreview(of: entry.path)
        showPreview(nil, of: entry.path)
        requestedPreviewKeys[entry.path] = nil
        startWaitingPreviews()
    }

    /// Asks again for the preview of every tile on screen whose file the new listing shows
    /// changed, and of those saying "In iCloud", since a download changes neither a file's
    /// date nor its size. The old picture stays until the new one is drawn.
    private func refreshChangedPreviews() async {
        guard !requestedPreviewKeys.isEmpty else { return }
        let entries = listedEntries, requestedKeys = requestedPreviewKeys
        let pathsNotDownloaded = visiblePreviews.paths.filter { path in visiblePreviews[path]?.isFinal == false }
        // A look through the whole listing, off the main actor, for the few tiles on screen.
        let changedEntries = await Task.detached(priority: .userInitiated) {
            entries.filter { entry in
                guard !entry.isDirectory, let requestedKey = requestedKeys[entry.path] else { return false }
                return requestedKey != LibraryPreviewCache.Key(entry: entry) || pathsNotDownloaded.contains(entry.path)
            }
        }.value
        for entry in changedEntries where visibleTileCounts[entry.path] != nil { requestPreview(of: entry) }
    }

    /// Shows the cached preview of this version, or queues a render of it.
    private func requestPreview(of entry: VaultEntry) {
        let key = LibraryPreviewCache.Key(entry: entry)
        requestedPreviewKeys[entry.path] = key
        cancelPreview(of: entry.path)
        if let cached = previewCache.preview(for: key) {
            showPreview(cached, of: entry.path)
            return
        }
        waitingPreviews.append(entry)
        startWaitingPreviews()
    }

    /// Starts waiting renders while fewer than `maximumConcurrentRenders` run.
    private func startWaitingPreviews() {
        while previewTasks.count < Self.maximumConcurrentRenders, !waitingPreviews.isEmpty, let source {
            let entry = waitingPreviews.removeFirst()
            let key = LibraryPreviewCache.Key(entry: entry)
            let renderPreview = source.renderPreview
            previewTasks[entry.path] = Task { [weak self] in
                // Awaited in this task, so cancelling the tile cancels the render.
                let preview = await renderPreview(entry.path, Self.previewPixels)
                let drawnPreview = await self?.drawnPreview(preview)
                guard let drawnPreview else { return }
                self?.finishPreview(drawnPreview, of: entry.path, key: key, wasCancelled: Task.isCancelled)
            }
        }
    }

    /// A preview with the note's page drawn, off the main actor, as the grid on the iPad and the iPhone shows it.
    private func drawnPreview(_ preview: LibraryTilePreview) async -> LibraryDrawnPreview {
        #if os(iOS)
        guard let notePageAppearance else { return LibraryDrawnPreview(preview: preview) }
        return LibraryDrawnPreview(preview: preview, notePage: await LibraryNotePagePicture.page(of: preview, appearance: notePageAppearance))
        #else
        return LibraryDrawnPreview(preview: preview)
        #endif
    }

    private func showPreview(_ drawnPreview: LibraryDrawnPreview?, of path: VaultPath) {
        #if os(iOS)
        if visibleNotePages.paths.contains(path) || drawnPreview?.notePage != nil { visibleNotePages[path] = drawnPreview?.notePage }
        #endif
        visiblePreviews[path] = drawnPreview?.preview
    }

    #if os(iOS)
    /// Draws notes' pages for the grid shown: another text size or accent color draws those on screen again, their former
    /// pages shown until then.
    func drawNotePages(for appearance: LibraryNotePageAppearance) {
        guard appearance != notePageAppearance else { return }
        let hadPages = notePageAppearance != nil
        notePageAppearance = appearance
        guard hadPages else { return }
        previewCache = Self.makePreviewCache()
        for entry in items where visibleTileCounts[entry.path] != nil { requestPreview(of: entry) }
    }
    #endif

    private func finishPreview(_ preview: LibraryDrawnPreview, of path: VaultPath, key: LibraryPreviewCache.Key, wasCancelled: Bool) {
        guard !wasCancelled else { return }
        previewTasks[path] = nil
        previewCache.store(preview, for: key)
        if requestedPreviewKeys[path] == key { showPreview(preview, of: path) }
        startWaitingPreviews()
    }

    /// Whether the tile shows a preview that stays as it is until the file changes; "In iCloud" is only for now.
    private func hasFinalPreview(_ path: VaultPath) -> Bool {
        visiblePreviews[path]?.isFinal == true
    }

    private func isPreviewPending(_ path: VaultPath) -> Bool {
        previewTasks[path] != nil || waitingPreviews.contains { entry in entry.path == path }
    }

    /// Takes a file's render off the queue, or cancels it while it runs and frees its slot.
    private func cancelPreview(of path: VaultPath) {
        waitingPreviews.removeAll { entry in entry.path == path }
        previewTasks.removeValue(forKey: path)?.cancel()
    }

    private func cancelPreviews() {
        for task in previewTasks.values { task.cancel() }
        previewTasks = [:]
        waitingPreviews = []
        requestedPreviewKeys = [:]
        visiblePreviews.removeAll()
        #if os(iOS)
        visibleNotePages.removeAll()
        #endif
        visibleTileCounts = [:]
    }

    /// A folder's picture is a PNG in the vault, read as a picture tile's preview is.
    private static func makeFolderLooks(for source: Source?) -> LibraryFolderLooks {
        let renderPreview = source?.renderPreview
        return LibraryFolderLooks(attributes: source?.finderAttributes, appleArt: AppleFolderArt(),
                                  changes: source?.folderLookChanges ?? FolderLookChanges()) { picturePath, longerSidePixels in
            guard case .picture(let image) = await renderPreview?(picturePath, longerSidePixels) else { return nil }
            return image
        }
    }

    /// Counts a folder's items off the main actor, as the tile says them under its name.
    private static func makeFolderItemCounts(for source: Source?) -> LibraryFolderItemCounts {
        guard let root = source?.store.root else { return LibraryFolderItemCounts { _ in nil } }
        let counter = FolderItemCounter(root: root)
        return LibraryFolderItemCounts { folder in
            await Task.detached(priority: .utility) { try? counter.childCount(of: folder) }.value // A folder that cannot be read shows its date.
        }
    }

    private static func makePreviewCache() -> LibraryPreviewCache {
        LibraryPreviewCache(countLimit: cachedPreviewCount, totalCostLimitBytes: cachedPreviewBytes)
    }
}

/// What went wrong in the library, for the view to word.
enum LibraryFailure: Equatable {
    case folderUnreadable
    case styleNotSaved
    /// The look was saved in the vault, but Finder's copy of it on the folder was not written.
    case finderLookNotWritten
    /// The vault's folder-color file was not Graphite's format; it was kept under this name
    /// beside it, and the folders show plain.
    case folderStylesSetAside(keptCopyName: String)
    /// The folder-color file was not Graphite's format and could not be moved aside either.
    case folderStylesUnreadable
}
