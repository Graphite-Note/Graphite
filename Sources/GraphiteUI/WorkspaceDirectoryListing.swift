/**
 * File: WorkspaceDirectoryListing.swift
 * -------------------------------------
 * Layer: UI
 * Description: Keeping the file lists up to date: a change touches the folder it names and no other,
 *              what another app's reported changes refresh, where a save of Graphite's own goes in a list
 *              sorted by modified time, and what coming back to the front lists.
 *
 * Authors: Bahey Shalash
 * Version: 0.16
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// Keeping the file lists up to date: a change touches the folder it names and no other.
///
/// Listing a root of 24,712 files reads each file's metadata and sorts them, about 360,000 name
/// comparisons; so a change to a named file reads that one file and places it in the listing
/// already sorted. The root is listed in full only when a vault opens, when Graphite's own
/// command may have moved anything, and when another app changed what cannot be named.
extension WorkspaceModel {
    /// How long a window can be away before coming back lists the root whatever its date says:
    /// the date moves when a name is added or removed, not when a file is edited, and a sort by
    /// date reads those too.
    static let awayTimeBeforeListingAgain = Duration.seconds(300)

    /// Lists the root, and has every expanded folder list itself: for a change of Graphite's
    /// own that may have moved anything.
    func refreshDirectory() async {
        folderListingsAfterSaves.forgetAll()
        await listRoot()
        directoryVersion += 1
    }

    /// Lists the root off the main actor and adopts the result when it differs. A listing asked
    /// for later wins, whichever ends first.
    func listRoot() async {
        guard let store else { return }
        rootListingNumber += 1
        let listingNumber = rootListingNumber
        let listing = Task { await readRootListing(from: store, listingNumber: listingNumber) }
        rootListingInFlight = listing
        await listing.value
        if listingNumber == rootListingNumber { rootListingInFlight = nil }
    }

    private func readRootListing(from store: VaultStore, listingNumber: Int) async {
        let sortOrder = vaultSettings.fileSortOrder
        do {
            let rootDate = await store.listingDate(of: .root)
            let entries = try await store.children(of: .root, sortedBy: sortOrder)
            guard store === self.store, listingNumber == rootListingNumber else { return }
            rootDateAtLastListing = rootDate
            adoptRootListing(entries)
        } catch {
            guard store === self.store, listingNumber == rootListingNumber else { return }
            hasListedRoot = true
            errorMessage.report(error)
        }
        // The vault's settings arrived with another order while this one was being sorted.
        if store === self.store, listingNumber == rootListingNumber, vaultSettings.fileSortOrder != sortOrder { await listRoot() }
    }

    func adoptRootListing(_ entries: [VaultEntry]) {
        hasListedRoot = true
        // An unchanged listing asks the file provider about nothing again, and no row is drawn.
        guard entries != rootEntries else { return }
        rootEntries = entries
        conflictVersions.check(listedFiles: entries.lazy.filter { entry in !entry.isDirectory }.map(\.path))
    }

    /// A file or folder Graphite just made or deleted at `path`: the listings of the folders above it, which may be new as
    /// well, follow, in every window. Another window otherwise hears of it only from the disk, whose reports can be missed.
    func showInListings(_ path: VaultPath) async {
        if let root = folderAccess?.root, let location = try? path.url(in: root) { // Else it was found in no folder.
            for window in processServices.openWindows.all where window !== openWindow { window.showInListings(location) }
        }
        await refreshListingsAbove(path)
    }

    /// Another window made or deleted the item. That window does not wait for this one's lists.
    func showItemOfAnotherWindowInListings(at location: URL) {
        guard let path = vaultPath(for: location) else { return } // It is of another vault.
        Task { await refreshListingsAbove(path) }
    }

    private func refreshListingsAbove(_ path: VaultPath) async {
        var foldersAbove: Set<VaultPath> = []
        var folder = path.parent
        while !folder.rawValue.isEmpty {
            foldersAbove.insert(folder)
            folder = folder.parent
        }
        await refreshListings(changedItems: [path], foldersToListAgain: foldersAbove.union([.root]))
    }

    /// Brings the listings up to date with changes to these items and leaves everything else
    /// alone: each top-level item they are in is read and placed in the root's sorted listing,
    /// and only `foldersToListAgain` list themselves; for `isAfterSaves` they place the files saved instead
    /// (`FolderListingsAfterSaves`).
    func refreshListings(changedItems: [VaultPath], foldersToListAgain: Set<VaultPath>, isAfterSaves: Bool = false) async {
        guard let store else { return }
        if !isAfterSaves { folderListingsAfterSaves.forget(foldersToListAgain) }
        // Read after a listing under way, so it cannot bring back what changed since it read.
        await rootListingInFlight?.value
        guard store === self.store else { return }
        let topLevelItems = Set(changedItems.compactMap(Self.topLevelItem))
        let changes = await store.entries(at: topLevelItems)
        guard store === self.store else { return }
        await placeInRootListing(changes, of: store)
        guard store === self.store, !foldersToListAgain.isEmpty else { return }
        var versions = folderListingVersions
        for folder in foldersToListAgain { versions[folder, default: 0] += 1 }
        folderListingVersions = versions
    }

    /// The item directly in the vault's root that holds `path`, or is it.
    nonisolated static func topLevelItem(of path: VaultPath) -> VaultPath? {
        guard let firstComponent = path.rawValue.split(separator: "/", maxSplits: 1).first else { return nil }
        return try? VaultPath(String(firstComponent)) // A name no vault path can hold is not listed.
    }

    /// Takes the comparisons off the main actor, where a sync's many reports would add up. The
    /// root's listing may change meanwhile, and the changes are then placed in the new one;
    /// the changes of a vault left meanwhile are dropped, or its files would show in the listing of the next.
    func placeInRootListing(_ changes: [VaultPath: VaultEntry?], of store: VaultStore) async {
        let sortOrder = vaultSettings.fileSortOrder
        while store === self.store {
            let listedEntries = rootEntries
            let placedEntries = await Task.detached(priority: .utility) { () -> [VaultEntry] in
                // A folder's listed date moves with each file added to it, and no list draws it:
                // a folder already listed stays as it is, and so do the root's rows. Folders
                // come first in every order.
                let listedFolders = Set(listedEntries.prefix { entry in entry.isDirectory }.map(\.path))
                let shownChanges = changes.filter { path, entry in entry?.isDirectory != true || !listedFolders.contains(path) }
                return sortOrder.applying(shownChanges, to: listedEntries)
            }.value
            guard store === self.store, listedEntries == rootEntries else { continue }
            if placedEntries != listedEntries { rootEntries = placedEntries }
            return
        }
    }

    /// Graphite wrote these files: in a vault sorted by modified time they change places, as in Obsidian. The next saves of
    /// the file saved last in its folder, one every few seconds of writing, move nothing and list nothing.
    func placeSavedFiles(_ paths: [VaultPath]) {
        guard vaultSettings.fileSortOrder == .byModifiedTime || vaultSettings.fileSortOrder == .byModifiedTimeReverse else {
            folderListingsAfterSaves.forgetAll()
            return
        }
        let movedPaths = paths.filter { path in !path.isHidden && folderListingsAfterSaves.lastSavedFiles[path.parent] != path }
        guard !movedPaths.isEmpty else { return }
        for path in movedPaths { folderListingsAfterSaves.recordSave(of: path) }
        Task { await refreshListings(changedItems: movedPaths, foldersToListAgain: Set(movedPaths.map(\.parent)), isAfterSaves: true) }
    }

    /// Refreshes what other apps' reported changes touch.
    func applyExternalChanges(_ refresh: ExternalChangeRefresh) async {
        // A file another app wrote may be the newest of its folder now.
        if refresh != .nothingShown { folderListingsAfterSaves.forgetAll() }
        switch refresh {
        case .nothingShown:
            break
        case .items(let files, let folders):
            // The index reads them in its own time, and a rename until then would leave links to the old name in them.
            vaultChangesInTurn.filesWereWritten(files)
            await followCapitalsChanged(in: files + folders)
            // Only the open documents another app is known to have changed are read again;
            // with a whole folder reported, any open document may be inside it.
            await checkOpenDocumentsForExternalChanges(limitedTo: folders.isEmpty ? Set(files) : nil)
            // A provider reports a version it gained or lost as a change to the file.
            conflictVersions.check(files)
            var foldersToListAgain = Set((files + folders).map(\.parent))
            foldersToListAgain.formUnion(folders)
            foldersToListAgain.formUnion(expandedFolders.filter { expandedFolder in folders.contains { folder in expandedFolder.isInside(folder) } })
            await refreshListings(changedItems: files + folders, foldersToListAgain: foldersToListAgain)
            await redrawWhatTheChangesShow(files)
            // A folder may hold anything an open document shows, and a sync reports folders in which nothing changed.
            if !folders.isEmpty, index == nil || !scanFollowUp.waitToRedraw() { drawingVersion += 1 }
            // A note another device made or changed may still be in the cloud: once the index has the report, it is asked for.
            if !files.isEmpty {
                Task(priority: .utility) {
                    await refreshIndexAndRecordChange(for: files)
                    startReadingNotesInTheCloud()
                }
            }
            for folder in folders { startIndexing(.folder(folder)) }
        case .wholeVault:
            await checkOpenDocumentsForExternalChanges()
            conflictVersions.check(tabDocuments.values.compactMap(\.loadedPath))
            await refreshAfterChangeNotNamed()
            startIndexing(.spaced)
        }
    }

    /// Another app changed what cannot be named, as when a sync reports the vault folder alone,
    /// which it can do again and again. Listing the root reads every file's metadata there, and a
    /// redraw rebuilds the open documents, so neither runs for each report: the root is listed at
    /// once only if its date says a name came or went, and otherwise when the scan that follows
    /// finds that something did change (`indexScanFoundChanges`). Expanded folders list themselves.
    private func refreshAfterChangeNotNamed() async {
        guard let store else { return }
        var isRootUnmoved = rootListingInFlight == nil && rootDateAtLastListing != nil
        if isRootUnmoved { isRootUnmoved = await store.listingDate(of: .root) == rootDateAtLastListing }
        guard store === self.store else { return }
        if isRootUnmoved {
            directoryVersion += 1
            scanFollowUp.isRefreshWaiting = true
        } else {
            await refreshDirectory()
            drawingVersion += 1
        }
    }

    /// A scan found the vault different from the index, so what is keyed on the index runs again.
    func indexScanFoundChanges(isAnotherScanQueued: Bool) async {
        recordIndexChange(paths: nil)
        if !sidebarSearch.query.isEmpty { await search(followsChanges: true) }
        let due = scanFollowUp.scanFoundChanges(isAnotherScanQueued: isAnotherScanQueued)
        if due.listsRoot { await listRoot() }
        if due.redraws { drawingVersion += 1 }
    }

    /// Whether a scan of this launch has finished, after waiting for the one under way when the
    /// index is complete from an earlier launch, for as long as a person would wait on a tap.
    func isIndexCompleteAfterRunningScan() async -> Bool {
        // A vault being left waits for nothing (`moveOnceVaultIsRead`).
        guard isIndexUsable, !vaultLeaving.isUnderWay else { return hasCompletedIndexScan }
        await waitForRunningScan()
        return hasCompletedIndexScan
    }

    /// Waits for the first scan under way, for as long as a person would wait on a tap.
    func waitForRunningScan() async {
        guard !hasCompletedIndexScan, isIndexing else { return }
        let (scanEnd, ended) = AsyncStream.makeStream(of: Void.self)
        runningScanWaits.append(ended)
        let timeLimit = Task { [clock] in
            try? await clock.sleep(for: Self.longestWaitForRunningScan) // Cancelled: the scan ended first.
            ended.finish()
        }
        for await _ in scanEnd {}
        timeLimit.cancel()
    }

    private static let longestWaitForRunningScan = Duration.seconds(10)

    // MARK: Coming back to the front

    /// The window stopped being in front.
    func noteLeftFront() {
        timeLeftFront = clock.now
    }

    /// The window came back: the files open in it are checked, then the root is listed and the
    /// settings read only if something says they changed. On a Mac this happens at every switch
    /// between apps, and the file presenter reports changes while the window is behind others.
    func refreshAfterComingToFront() async {
        await checkOpenDocumentsForExternalChanges()
        readMathSnippetsIfChanged()
        guard let store else { return }
        let wasAwayLong = timeLeftFront.map { timeLeft in clock.now - timeLeft >= Self.awayTimeBeforeListingAgain } ?? false
        timeLeftFront = nil
        // A vault still opening has its first listing under way.
        if rootListingInFlight == nil {
            var listsAgain = wasAwayLong || rootDateAtLastListing == nil
            if !listsAgain { listsAgain = await store.listingDate(of: .root) != rootDateAtLastListing }
            if listsAgain { await refreshDirectory() }
        }
        guard store === self.store else { return }
        if await store.settingsFilesRevision() != settingsFilesRevisionAtLastReading { await reloadVaultSettings() }
    }

    // MARK: What a change means for the documents shown

    /// Draws again what the changes show in the open documents. A changed picture, PDF, canvas or media file is drawn
    /// again by each embed of it alone (`EmbeddedFileChanges`): every picture of an open note was drawn again whenever
    /// iCloud reported a change anywhere in the vault (HUNT-426). The open documents are rebuilt whole only for what
    /// cannot be told by name (`changeShowsInWholeOpenDocuments`).
    func redrawWhatTheChangesShow(_ files: [VaultPath]) async {
        let changedContent = files.filter(Self.isShownAsContent)
        embeddedFileChanges.recordChanges(of: changedContent)
        if await changeShowsInWholeOpenDocuments(changedNotes: files.filter { path in DocumentKind(path: path) == .markdown },
                                                 changedContent: changedContent) {
            drawingVersion += 1
        }
    }

    /// Has the embeds of notes Graphite has just saved drawn again: its own writes are not reported as another app's are, so
    /// a note or canvas went on showing an embedded note as it was before it was typed in on the other side. The index has
    /// the saved text by then. A note embedded nowhere counts nothing, so typing in it draws no other view.
    func redrawEmbeds(ofSavedNotes paths: [VaultPath]) async {
        let notes = paths.filter { path in DocumentKind(path: path) == .markdown }
        guard !notes.isEmpty, let index else { return }
        let embeddingNotes = (try? await index.notesEmbedding(notes, throughLevels: 1)) ?? [] // Not known: drawn again with the next save.
        guard !embeddingNotes.isEmpty, self.index === index else { return }
        embeddedFileChanges.recordChanges(of: notes)
    }

    /// Whether what changed shows in an open document in a way its embeds cannot tell by their own file's name, so the
    /// document is rebuilt with every picture in it: a note an open note embeds, directly or through another note; a
    /// picture or PDF an open note shows through an embedded note; or anything while a canvas is open, which may have a
    /// card of it. A note syncing elsewhere in the vault shows in none.
    private func changeShowsInWholeOpenDocuments(changedNotes: [VaultPath], changedContent: [VaultPath]) async -> Bool {
        if await changedNotesShow(changedNotes) { return true }
        return await changedContentShowsThroughEmbeddedNotes(changedContent)
    }

    /// Whether an open canvas may show the changed files, or an open note shows them inside a note it embeds.
    private func changedContentShowsThroughEmbeddedNotes(_ changedContent: [VaultPath]) async -> Bool {
        guard !changedContent.isEmpty else { return false }
        let openDocuments = tabDocuments.values
        if openDocuments.contains(where: { document in document.canvasSession != nil }) { return true }
        let openNotePaths = Set(openDocuments.compactMap(\.markdownSession).map(\.path))
        guard !openNotePaths.isEmpty, let index else { return false }
        // The notes that embed the files, then the open notes that embed those notes.
        let notesShowingThem = (try? await index.notesEmbedding(changedContent, throughLevels: 1)) ?? [] // Not known: not shown through a note.
        guard !notesShowingThem.isEmpty else { return false }
        let notesEmbeddingThose = (try? await index.notesEmbedding(Array(notesShowingThem), // Not known: no note shows them.
                                                                   throughLevels: EmbeddedNoteNames.levelsFollowed)) ?? []
        return !notesEmbeddingThose.isDisjoint(with: openNotePaths)
    }

    private static func isShownAsContent(_ path: VaultPath) -> Bool {
        switch DocumentKind(path: path) {
        case .image, .pdf, .canvas, .media: true
        case .markdown, .base, .other: false
        }
    }

    private func changedNotesShow(_ changedNotes: [VaultPath]) async -> Bool {
        guard !changedNotes.isEmpty else { return false }
        let openDocuments = tabDocuments.values
        if openDocuments.contains(where: { document in document.canvasSession != nil }) { return true }
        let openNotes = openDocuments.compactMap(\.markdownSession).map { session in (path: session.path, text: session.text) }
        // The text as it is now, which the index may not have read yet.
        let embedsNamedInOpenNotes = await Task.detached(priority: .utility) { () -> Bool in
            openNotes.contains { note in EmbeddedNoteNames.anyEmbed(in: note.text, names: changedNotes) }
        }.value
        if embedsNamedInOpenNotes { return true }
        guard let index else { return false }
        let openNotePaths = Set(openNotes.map(\.path))
        guard !openNotePaths.isEmpty else { return false }
        // A note embedded through another note: the index knows who embeds whom.
        let notesEmbeddingThem = (try? await index.notesEmbedding(changedNotes,
            throughLevels: EmbeddedNoteNames.levelsFollowed)) ?? [] // Not known: treated as not embedded; the note reloads when opened.
        return !notesEmbeddingThem.isDisjoint(with: openNotePaths)
    }
}

/// Finds, in a note's text, embeds that name one of the changed notes. A simple text check,
/// since a miss here only delays a redraw of the embed until the next change it sees.
enum EmbeddedNoteNames {
    /// Embeds inside embeds followed from an open note.
    static let levelsFollowed = 4

    static func anyEmbed(in text: String, names notes: [VaultPath]) -> Bool {
        guard text.contains("![") else { return false }
        guard let semantics = try? MarkdownSemantics.parse(text) else { return false } // Text that cannot be parsed shows no embed.
        let embedTargets = semantics.links.lazy.filter(\.isEmbed).map { link in normalized(WikiLinkResolver.pathPart(link.target)) }
        guard !embedTargets.isEmpty else { return false }
        return embedTargets.contains { target in
            notes.contains { note in
                let notePath = normalized(note.rawValue)
                return notePath == target || notePath.hasSuffix("/" + target)
            }
        }
    }

    private static func normalized(_ linkText: String) -> String {
        var text = WikiLinkResolver.comparisonKey(linkText.removingPercentEncoding ?? linkText).lowercased()
        while text.hasPrefix("./") || text.hasPrefix("../") || text.hasPrefix("/") {
            text = String(text.drop { character in character == "." || character == "/" })
        }
        if text.hasSuffix(".md") { text.removeLast(3) }
        return text
    }
}

/// Whether a batch of changes reported by other apps, devices or windows touches the vault's settings or how it looks:
/// Obsidian's settings files, a theme or snippet file, or the folders' looks. Worked out with the refresh, off the main thread.
struct ExternalStyleChanges: Equatable {
    /// One of the settings files a window keeps read (`VaultStore.settingsFilePaths`), the appearance settings among them.
    let changesSettings: Bool
    let changesThemesOrSnippets: Bool
    /// A folder's style or picture came, as from another device or window: the library reads them with a listing.
    let changesFolderLooks: Bool

    init(changedLocations: Set<URL>) {
        changesSettings = changedLocations.contains(where: VaultStore.isSettingsFile)
        changesThemesOrSnippets = changedLocations.contains(where: ObsidianStyleFiles.isStyleFile)
        changesFolderLooks = changedLocations.contains { location in
            location.path.hasSuffix("/" + FolderStyleList.configurationPath) || location.path.contains("/" + FolderPicture.directory + "/")
        }
    }
}

/// What a batch of changes reported by other apps needs refreshed.
enum ExternalChangeRefresh: Equatable {
    /// Only files the vault does not show changed, such as Obsidian's own `.obsidian` files.
    case nothingShown
    /// These files changed, and are refreshed one by one, and these folders, which are
    /// listed and scanned on their own.
    case items(files: [VaultPath], folders: [VaultPath])
    /// Many files, or places that cannot be named changed; one reconciling scan finds what they were.
    case wholeVault

    init(changedLocations: Set<URL>, root: URL, maximumFileCount: Int) {
        // Resolving a path touches the file system for each of its folders, so the root is
        // resolved once, and each location at most once.
        let rootPath = WorkspaceModel.comparablePath(of: root)
        var changedFiles: [VaultPath] = []
        var changedFolders: [VaultPath] = []
        var hasItemLocation = false
        // Every answer other than refreshing items one by one is a whole-vault scan, so the
        // first location that calls for one decides, and the rest are not resolved.
        for location in changedLocations {
            let locationPath = WorkspaceModel.comparablePath(of: location)
            // The vault folder itself is reported along with the items that changed in it,
            // and those items tell what changed.
            guard locationPath != rootPath else { continue }
            hasItemLocation = true
            guard let path = WorkspaceModel.vaultPath(forComparablePath: locationPath, rootPath: rootPath) else {
                self = .wholeVault
                return
            }
            // Hidden folders and files, like `.obsidian` and `.trash`, are neither listed
            // nor indexed, as in Obsidian.
            guard !path.isHidden else { continue }
            if let earlierPath = Self.pathBeforeCapitalsChanged(of: path, reportedName: location.lastPathComponent) { changedFiles.append(earlierPath) }
            if (try? location.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { // Gone, or not readable: a file's change.
                changedFolders.append(path)
            } else {
                changedFiles.append(path)
            }
            if changedFiles.count + changedFolders.count > maximumFileCount {
                self = .wholeVault
                return
            }
        }
        // The vault folder reported alone gives no way to tell what changed.
        guard hasItemLocation else {
            self = .wholeVault
            return
        }
        // A folder reported with others inside it is scanned once, from the outermost.
        let outermostFolders = changedFolders.filter { folder in
            !changedFolders.contains { otherFolder in otherFolder != folder && folder.isInside(otherFolder) }
        }
        self = changedFiles.isEmpty && outermostFolders.isEmpty ? .nothingShown : .items(files: changedFiles.sorted(), folders: outermostFolders.sorted())
    }

    /// The name an item was reported under when it is stored with other capitals: another app renamed `note.md` to
    /// `Note.md`, and both names lead to the item on a volume that ignores capitals. The earlier one is reported as a file
    /// that is gone, or its row would stay beside the new one in the list, the search and the links.
    private static func pathBeforeCapitalsChanged(of path: VaultPath, reportedName: String) -> VaultPath? {
        let storedName = WikiLinkResolver.comparisonKey(path.name), reportedName = WikiLinkResolver.comparisonKey(reportedName)
        guard storedName != reportedName, storedName.lowercased() == reportedName.lowercased() else { return nil }
        return try? path.parent.appending(reportedName) // A name no vault path can hold was never shown.
    }
}
