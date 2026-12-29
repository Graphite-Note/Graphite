/**
 * File: WorkspaceDirectoryListing.swift
 * -------------------------------------
 * Layer: UI
 * Description: What another app's reported changes refresh in the window, what coming back to the front reads again, and
 *              telling the other windows' file lists (`VaultListings`) of an item made or deleted.
 *
 * Authors: Bahey Shalash
 * Version: 0.17
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// How long a window can be away before coming back lists the root whatever its date says:
    /// the date moves when a name is added or removed, not when a file is edited, and a sort by
    /// date reads those too.
    static let awayTimeBeforeListingAgain = Duration.seconds(300)

    /// A file or folder Graphite just made or deleted at `path`: the listings of the folders above it, which may be new as
    /// well, follow, in every window. Another window otherwise hears of it only from the disk, whose reports can be missed.
    func showInListings(_ path: VaultPath) async {
        if let root = folderAccess?.root, let location = try? path.url(in: root) { // Else it was found in no folder.
            for window in processServices.openWindows.all where window !== openWindow { window.showInListings(location) }
        }
        await listings.refreshFolders(above: path)
    }

    /// Another window made or deleted the item. That window does not wait for this one's lists.
    func showItemOfAnotherWindowInListings(at location: URL) {
        guard let path = vaultPath(for: location) else { return } // It is of another vault.
        Task { await listings.refreshFolders(above: path) }
    }

    /// Refreshes what other apps' reported changes touch.
    func applyExternalChanges(_ refresh: ExternalChangeRefresh) async {
        if refresh != .nothingShown { listings.forgetSaves() }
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
            await listings.refresh(changedItems: files + folders, foldersToListAgain: foldersToListAgain)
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
        let isRootUnmoved = await listings.isRootUnmoved()
        guard store === self.store else { return }
        if isRootUnmoved {
            listings.haveEveryFolderListItself()
            scanFollowUp.isRefreshWaiting = true
        } else {
            await listings.listAgain()
            drawingVersion += 1
        }
    }

    /// A scan found the vault different from the index, so what is keyed on the index runs again.
    func indexScanFoundChanges(isAnotherScanQueued: Bool) async {
        recordIndexChange(paths: nil)
        if !sidebarSearch.query.isEmpty { await search(followsChanges: true) }
        let due = scanFollowUp.scanFoundChanges(isAnotherScanQueued: isAnotherScanQueued)
        if due.listsRoot { await listings.listRoot() }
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
        await listings.listAgainAfterAbsence(wasLong: wasAwayLong)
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
