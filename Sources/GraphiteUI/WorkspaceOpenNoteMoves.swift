/**
 * File: WorkspaceOpenNoteMoves.swift
 * ----------------------------------
 * Layer: UI
 * Description: What a move of a file or folder does to the notes, canvases and PDFs open in any window: their saves wait,
 *              and their live sessions go on at the new place with what they show and their undo history.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

/// The saves of open notes and PDFs, in every window, held from just before their files move until the
/// move is over. A save then cannot aim at the old path, and typing goes on: it is saved at the
/// new place, or at the old one when the move failed.
@MainActor
final class SavesHeldDuringMove {
    /// How long a save waits for a move. A big folder's links can take longer, and the save then fails with the text kept,
    /// which costs nothing but a message.
    static let longestWaitOfSave = Duration.seconds(30)
    /// A task that ends with the hold, which shows as a save running in the sessions it holds.
    let gate: Task<Void, Error>
    private let sessions: [MarkdownSession]
    /// The open notes that stay where they are and whose links the move changes. They need not wait for a move that does not end.
    let linkingNotes: SavesHeldDuringMove?
    private let pdfs: [PDFSession]
    private let gateOpening: AsyncStream<Void>.Continuation
    private var savesInFlight: [Task<Void, Error>] = []
    private let clock: any ApplicationClock
    private let startTime: Duration
    private var isReleased = false
    /// The move is not answered and the others go on (`VaultChangesInTurn.moveItem`): its notes and PDFs are left to this hold.
    /// Another move took them over and waited for this one, and with it every later move.
    private(set) var isUnanswered = false
    /// The notes that already asked about two versions, as in another window, which keeps no move from beginning.
    private let notesInConflict: Set<ObjectIdentifier>
    /// Saves waiting for the release, each with the timer that ends its wait.
    private var waitingSaves: [UUID: (answer: CheckedContinuation<Bool, Never>, timer: Task<Void, Never>)] = [:]

    init(sessions: [MarkdownSession], pdfs: [PDFSession] = [], linkingNotes: SavesHeldDuringMove? = nil, clock: any ApplicationClock) {
        let (gateOpened, gateOpening) = AsyncStream.makeStream(of: Void.self)
        gate = Task<Void, Error> { for await _ in gateOpened {} }
        self.sessions = sessions
        self.pdfs = pdfs
        self.linkingNotes = linkingNotes
        self.clock = clock
        startTime = clock.now
        self.gateOpening = gateOpening
        notesInConflict = Set(sessions.filter(\.hasExternalConflict).map(ObjectIdentifier.init))
        savesInFlight = sessions.compactMap { session in session.holdSaves(by: self) } + pdfs.compactMap { pdf in pdf.holdSaves(by: self) }
    }

    /// Waits for saves that started before the hold, so the file moves with them in it.
    func waitForSavesInFlight() async {
        for save in savesInFlight { _ = try? await save.value } // A failed save reports to whoever started it, and its text stays in the session.
        await linkingNotes?.waitForSavesInFlight()
    }

    /// Waits for the release until `limit` after the hold began, however many saves have waited.
    /// - Returns: Whether the hold is over.
    func waitForRelease(within limit: Duration) async -> Bool {
        guard !isReleased else { return true }
        let timeLeft = startTime + limit - clock.now
        guard timeLeft > .zero else { return false }
        let waitIdentifier = UUID()
        return await withCheckedContinuation { answer in
            let timer = Task { [weak self, clock] in
                do { try await clock.sleep(for: timeLeft) } catch { return } // The hold ended first.
                self?.waitingSaves.removeValue(forKey: waitIdentifier)?.answer.resume(returning: false)
            }
            waitingSaves[waitIdentifier] = (answer, timer)
        }
    }

    /// Whether the note, in any window, waited for the person's answer about two versions before the move.
    func wasInConflict(_ note: MarkdownSession) -> Bool {
        ([note] + note.siblings).contains { session in notesInConflict.contains(ObjectIdentifier(session)) } || linkingNotes?.wasInConflict(note) == true
    }

    /// Lets go of the notes that stay where they are, and leaves the others held for as long as the move takes.
    func moveIsUnanswered() {
        isUnanswered = true
        linkingNotes?.release()
    }

    func release() {
        linkingNotes?.release()
        isReleased = true
        gateOpening.finish()
        for session in sessions { session.releaseSaves(heldBy: self) }
        for pdf in pdfs { pdf.releaseSaves(heldBy: self) }
        for waitingSave in waitingSaves.values {
            waitingSave.timer.cancel()
            waitingSave.answer.resume(returning: true)
        }
        waitingSaves.removeAll()
    }
}

extension WorkspaceModel {
    /// Holds the saves of the open notes inside `path`, which moves, and of `linkingNotes`, which the move rewrites. Those of the
    /// PDFs inside it wait too, every window's: one aimed at the place a PDF is leaving failed, and its changes went to a copy.
    func holdSavesOfOpenNotes(inside path: VaultPath, and linkingNotes: Set<VaultPath> = []) -> SavesHeldDuringMove {
        let movingNotes = Self.withSiblings(openNotesOfEveryWindow(inside: path))
        let linkingNotes = Self.withSiblings(openNotesOfEveryWindow(among: linkingNotes))
            .filter { session in !movingNotes.contains { movingNote in movingNote === session } }
        let pdfs = (openPDFSessions + pdfSessionsOfOtherWindows).filter { pdf in
            pdf.moveHold?.isUnanswered != true && vaultPath(for: pdf.location)?.isInside(path) == true
        }
        return SavesHeldDuringMove(sessions: movingNotes, pdfs: pdfs, linkingNotes: SavesHeldDuringMove(sessions: linkingNotes, clock: clock), clock: clock)
    }

    private static func withSiblings(_ sessions: [MarkdownSession]) -> [MarkdownSession] {
        var sessionsAndSiblings: [ObjectIdentifier: MarkdownSession] = [:]
        for session in sessions.flatMap({ session in [session] + session.siblings }) where session.moveHold?.isUnanswered != true {
            sessionsAndSiblings[ObjectIdentifier(session)] = session
        }
        return Array(sessionsAndSiblings.values)
    }

    /// The open sessions of `notes`, in this window and the others. The notes a rename changes can be thousands, and those open are few.
    func openNotesOfEveryWindow(among notes: Set<VaultPath>) -> [MarkdownSession] {
        guard let root = store?.root, !notes.isEmpty else { return [] }
        return processServices.openNotes.sessions(inFolder: root).filter { session in path(ofOpenNote: session).map(notes.contains) ?? false }
    }

    /// The open notes that go with a moved item, also those only another window shows: typed in and saved there as the item
    /// moved, they kept links to the old place, or the text went to a copy.
    func openNotesOfEveryWindow(inside path: VaultPath) -> [MarkdownSession] {
        guard let root = store?.root else { return [] }
        let openNotes = processServices.openNotes.sessions(inFolder: root).filter { session in self.path(ofOpenNote: session)?.isInside(path) ?? false }
        return openNotes + tabDocuments.values.compactMap(\.markdownSession).filter { session in
            session.path.isInside(path) && !openNotes.contains { openNote in openNote === session }
        }
    }

    /// The same, without the notes of a window whose vault is a folder around this one or inside it: they have other paths there.
    func openNotesOfVaultFolder(inside path: VaultPath) -> [MarkdownSession] {
        guard let folder = store.map({ store in Self.comparablePath(of: store.root) }) else { return [] }
        return openNotesOfEveryWindow(inside: path).filter { session in Self.comparablePath(of: session.vaultRoot) == folder }
    }

    /// Where a note open in any window is in this window's vault, which may be a folder of the other's or hold it; nil outside it.
    func path(ofOpenNote session: MarkdownSession) -> VaultPath? {
        guard let root = store?.root else { return nil }
        return Self.vaultPath(for: session.vaultRoot.appendingPathComponent(session.path.rawValue), root: root)
    }

    /// Moves the open notes inside `oldPath` to their places under `newPath`, those `canFollow`
    /// allows, with the sessions of the same note in other windows and tabs.
    /// - Parameter notesOfOtherWindows: Notes this window has in no tab, which go on too. Their windows change the tabs once
    ///   they hear of the move.
    /// - Returns: The notes that went on at the new place.
    func followMoveInOpenNotes(from oldPath: VaultPath, to newPath: VaultPath, notesOfOtherWindows: [MarkdownSession] = [],
                               canFollow: (MarkdownSession, VaultPath) -> Bool = { _, _ in true }) -> [MarkdownSession] {
        var notesFollowing: [MarkdownSession] = []
        for session in tabDocuments.values.compactMap(\.markdownSession) + notesOfOtherWindows where session.path.isInside(oldPath) {
            guard let newNotePath = try? session.path.replacingPrefix(oldPath, with: newPath) else { continue } // Left behind: its tab loads the file again.
            // The tab of a note left behind opens the file at that place too.
            session.clearWayForFile(at: newNotePath)
            guard canFollow(session, newNotePath), (try? session.followFile(to: newNotePath)) != nil else { // Left behind: its tab loads the file again.
                // The tab must not find this draft there: the text goes to a copy (`EditDuringMove`).
                session.parkDraft(beside: newNotePath)
                continue
            }
            notesFollowing.append(session)
        }
        return notesFollowing
    }

    /// The open notes inside `oldPath` go on at their places under `newPath`, those of every window.
    func followMoveInOpenNotesOfEveryWindow(from oldPath: VaultPath, to newPath: VaultPath) -> [MarkdownSession] {
        followMoveInOpenNotes(from: oldPath, to: newPath, notesOfOtherWindows: openNotesOfVaultFolder(inside: oldPath))
            + followMoveInNotesOfOtherVaultFolders(from: oldPath, to: newPath)
    }

    /// The notes that only a window on a folder of this vault, or on a folder around it, shows go on at the path the new place has
    /// there. Left at the old one until their window heard of the move, their files had changed by then under what was typed. A note
    /// that leaves the vault of its window stays as it is.
    private func followMoveInNotesOfOtherVaultFolders(from oldPath: VaultPath, to newPath: VaultPath) -> [MarkdownSession] {
        guard let root = store?.root else { return [] }
        let folder = Self.comparablePath(of: root)
        return openNotesOfEveryWindow(inside: oldPath).filter { session in
            guard Self.comparablePath(of: session.vaultRoot) != folder,
                  let newLocation = try? path(ofOpenNote: session)?.replacingPrefix(oldPath, with: newPath).url(in: root), // Cannot be named: left.
                  let newNotePath = Self.vaultPath(for: newLocation, root: session.vaultRoot) else { return false }
            return (try? session.followFile(to: newNotePath)) != nil // As above.
        }
    }

    /// Another note's move took the path of `session`. Its tab goes on with the note's text in the
    /// copy made for it. With nothing to keep it shows the moved note, or goes when a tab already does.
    func noteLostItsFile(_ session: MarkdownSession, keptIn copyPath: VaultPath?) {
        guard let (tabID, document) = tabDocuments.first(where: { _, document in document.markdownSession === session }) else { return }
        guard let copyPath else {
            let path = session.path
            document.unload()
            if layout.allTabs.contains(where: { tab in tab.id != tabID && tab.path == path }) {
                changingTabsForFileManagement {
                    layout.closeTab(tabID)
                    removeTabDocuments([tabID])
                }
            }
            return
        }
        let lostName = document.loadedPath?.name ?? ""
        document.loadedPath = copyPath
        changingTabsForFileManagement { layout.show(copyPath, inTab: tabID, recordsHistory: true) }
        messages.tell("Another note was moved to “\(lostName)”, so the text not saved in the tab that showed it was kept as “\(copyPath.name)”.", ofWrittenWork: true)
        Task { await listings.listAgain() }
    }

    /// The PDFs in the tabs of the other windows, whichever vault these have open: one can be a folder of this one's.
    private var pdfSessionsOfOtherWindows: [PDFSession] {
        processServices.openWindows.all.filter { window in window !== openWindow }.flatMap { window in window.openPDFs() }
    }

    func pdfSessionsWithEdits(inside path: VaultPath) -> [PDFSession] {
        openPDFSessions.filter { session in
            session.hasUnsavedChanges && vaultPath(for: session.location)?.isInside(path) == true
        }
    }

    /// The PDFs of a moved item with changes their files do not have, those embedded in open notes included. A tab's PDF that
    /// goes on at the new place (`placeToFollow(ofPDFIn:from:to:)`) takes its changes there.
    func pdfSessionsLeftBehind(inside path: VaultPath, movedTo destination: VaultPath) -> [PDFSession] {
        let tabSessions = pdfSessionsWithEdits(inside: path)
        var sessions = tabSessions
        if let root = folderAccess?.root, let location = try? path.url(in: root) { // Outside the vault: nothing embeds it.
            // A tab's PDF is among those its window shows (`PDFPane`).
            sessions += embeddedPDFSessions.sessionsWithUnsavedChanges(inside: location).filter { session in
                !tabSessions.contains { tabSession in tabSession === session }
            }
        }
        return sessions.filter { session in
            !documents(holding: session).contains { document in placeToFollow(ofPDFIn: document, from: path, to: destination) != nil }
        }
    }

    /// Where the PDF a tab shows goes on after a move, with its view, undo history and unsaved edits; nil for one outside
    /// `oldPath`, or whose session cannot follow (`PDFSession.canFollowFile`), which its tab loads again.
    func placeToFollow(ofPDFIn document: TabDocument, from oldPath: VaultPath, to newPath: VaultPath) -> (path: VaultPath, location: URL)? {
        guard let session = document.pdfSession, let loadedPath = document.loadedPath else { return nil }
        return placeToFollow(of: session, at: loadedPath, from: oldPath, to: newPath)
    }

    private func placeToFollow(of session: PDFSession, at path: VaultPath, from oldPath: VaultPath,
                               to newPath: VaultPath) -> (path: VaultPath, location: URL)? {
        guard let root = folderAccess?.root, path.isInside(oldPath),
              let movedPath = try? path.replacingPrefix(oldPath, with: newPath), // Cannot be named there: loaded again.
              let location = try? movedPath.url(in: root) else { return nil } // As above.
        // The window that moved it may have told the session before, which then saves there already.
        return session.canFollowFile || vaultPath(for: session.location) == movedPath ? (movedPath, location) : nil
    }

    /// The PDFs a tab of this window showed before the file it shows now, which opening them again brings back, and those of the
    /// other windows go on at the new place too.
    private func followMoveInPDFsOutOfSight(from oldPath: VaultPath, to newPath: VaultPath) {
        for document in tabDocuments.values {
            guard let replaced = document.replacedPDF,
                  let place = placeToFollow(of: replaced.session, at: replaced.path, from: oldPath, to: newPath) else { continue }
            replaced.session.followFile(to: place.location)
            document.replacedPDF = ReplacedPDF(path: place.path, session: replaced.session, time: replaced.time, zoom: replaced.zoom)
        }
        // One in another window, whose tab follows once that window hears of the move: saved before, it would aim at the old place.
        for session in pdfSessionsOfOtherWindows {
            guard let path = vaultPath(for: session.location), let place = placeToFollow(of: session, at: path, from: oldPath, to: newPath) else { continue }
            session.followFile(to: place.location)
        }
    }

    /// The tabs of a moved file or folder. A note that followed the file stays as it is shown, and so do a canvas and a PDF.
    /// Any other document goes, and its tab loads the file again from the new place; as every
    /// other way a session goes, it reopens at the line and cursor it left, which
    /// `followMoveInPlaces` carries to the new path.
    func followMoveInOpenDocuments(from oldPath: VaultPath, to newPath: VaultPath) {
        calloutFolds.followMove(from: oldPath, to: newPath)
        for document in tabDocuments.values where document.isOpening {
            // Cannot be named there: the tab says that the file is gone.
            if let requestedPath = document.requestedPath,
               let movedPath = try? requestedPath.replacingPrefix(oldPath, with: newPath) { document.requestedPath = movedPath } // See above.
        }
        for modelCache in tabDocuments.values.map(\.baseModelCache) + [embeddedBaseModelCache] { modelCache.followMove(from: oldPath, to: newPath) }
        let movedDocuments = layout.allTabs.filter { tab in tab.path?.isInside(oldPath) == true }.compactMap { tab in tabDocuments[tab.id] }
        var documentsLeftBehind: [TabDocument] = []
        for document in movedDocuments {
            if let session = document.markdownSession, let loadedPath = document.loadedPath,
               let movedPath = try? loadedPath.replacingPrefix(oldPath, with: newPath), session.path == movedPath { // Cannot be named there: left behind.
                document.loadedPath = movedPath
            } else if let canvas = document.canvasSession, let loadedPath = document.loadedPath,
                      let movedPath = try? loadedPath.replacingPrefix(oldPath, with: newPath) { // see above
                // Another window that heard of the move first has taken this one's canvas along, maybe by a later move too.
                if canvas.path == loadedPath { canvas.followFile(to: movedPath) }
                document.loadedPath = movedPath
            } else if let session = document.pdfSession, let place = placeToFollow(ofPDFIn: document, from: oldPath, to: newPath) {
                session.followFile(to: place.location)
                document.loadedPath = place.path
            } else {
                documentsLeftBehind.append(document)
            }
        }
        followMoveInPDFsOutOfSight(from: oldPath, to: newPath)
        rememberPlaces(of: documentsLeftBehind)
        for document in documentsLeftBehind {
            let movedPath = try? document.loadedPath?.replacingPrefix(oldPath, with: newPath) // Nil when it cannot be named there.
            document.markdownSession?.letGoAfterMove(ofFileTo: movedPath)
            document.unload()
        }
        if let currentVaultIdentifier, let lastOpenedDocument = vaultLibrary.vault(withIdentifier: currentVaultIdentifier)?.lastOpenedDocument,
           lastOpenedDocument.isInside(oldPath),
           let movedPath = try? lastOpenedDocument.replacingPrefix(oldPath, with: newPath) { // Cannot be named there: left for the check at launch.
            vaultLibrary.setLastOpenedDocument(movedPath, inVault: currentVaultIdentifier)
        }
    }

    /// Where a file is that was moved while its tab waited to read it; nil when it is gone, or the tab was asked for another
    /// file since. The links to a moved file are rewritten before the window hears of its new place, which can take a while.
    func newPlace(ofFileMissingAt path: VaultPath, in store: VaultStore, askedForBy requestIdentifier: UUID,
                  in document: TabDocument) async -> VaultPath? {
        guard (try? await store.fileExists(path)) == false else { return nil } // Cannot be looked for: its failure is shown.
        await vaultChangesInTurn.inTurn {}
        guard document.requestIdentifier == requestIdentifier, let movedPath = document.requestedPath, movedPath != path else { return nil }
        return movedPath
    }

    /// Another app changed only the capitals of a name, `note.md` to `Note.md`: tabs, bookmarks and all else kept by path
    /// go on under the new name, as after a rename here. Saves from a tab under the old name do reach the file, but the
    /// index knows it by the new one alone: what was saved stayed out of the search and the links, and renaming the note
    /// from its tab updated no link to it.
    func followCapitalsChanged(in changedItems: [VaultPath]) async {
        guard let store else { return }
        let changedItems = Set(changedItems)
        let newNames = await store.namesBeforeCapitalsChanged(among: changedItems.union(layout.allTabs.compactMap(\.path)), to: changedItems)
        // A folder before what is in it, which goes with it.
        for (oldPath, newPath) in newNames.sorted(by: { leftName, rightName in leftName.key < rightName.key }) {
            // A PDF or canvas is saved first. One still being changed keeps its tab.
            for document in tabDocuments.values where document.markdownSession == nil && document.loadedPath?.isInside(oldPath) == true {
                try? await document.save() // A failure leaves it with unsaved changes, looked at below.
            }
            guard store === self.store else { return }
            let hasUnsavedCanvas = tabDocuments.values.compactMap(\.canvasSession)
                .contains { session in session.hasUnsavedChanges && session.path.isInside(oldPath) }
            guard !hasUnsavedCanvas, pdfSessionsWithEdits(inside: oldPath).isEmpty else { continue }
            _ = followMoveInOpenNotes(from: oldPath, to: newPath)
            moveDrafts(from: oldPath, to: newPath)
            followMoveInExpandedFolders(from: oldPath, to: newPath)
            followMoveInNavigation(from: oldPath, to: newPath)
        }
    }

    /// The same where no change was reported by name: of a whole vault synced at once, or while Graphite was away.
    func followCapitalsOfOpenTabs() async {
        guard let store else { return }
        var namesLeft = Int.max
        while true {
            let storedNames = await store.namesInOtherCapitals(than: Set(layout.allTabs.compactMap(\.path)))
            // A file is looked at again once its folder has the new name. What is still being changed keeps its name.
            guard store === self.store, !storedNames.isEmpty, storedNames.count < namesLeft else { return }
            namesLeft = storedNames.count
            await followCapitalsChanged(in: Array(storedNames))
        }
    }

    /// Saves what the notes that followed a move have not saved yet.
    func saveTextOfNotes(_ notes: [MarkdownSession]) async {
        for note in notes where note.hasUnsavedChanges { try? await note.save() } // A failure shows in the note's banner, and its draft keeps the text.
    }

    /// The file revisions of open notes inside `path`, just before it moves.
    func revisionsOfOpenNotes(inside path: VaultPath) async -> [VaultPath: FileRevision] {
        guard let store else { return [:] }
        var revisions: [VaultPath: FileRevision] = [:]
        for session in tabDocuments.values.compactMap(\.markdownSession) where session.path.isInside(path) {
            // A note that cannot be read now has no revision to write over; text typed into
            // it during the move is kept as a separate copy instead.
            revisions[session.path] = try? await store.read(session.path, maximumBytes: MarkdownSession.maximumEditableBytes).revision
        }
        return revisions
    }

    /// The revisions at the new place of the files of the notes open inside `oldPath`.
    func revisionsOfOpenNotes(inside oldPath: VaultPath, movedTo newPath: VaultPath) async -> [VaultPath: FileRevision] {
        guard let store else { return [:] }
        var revisions: [VaultPath: FileRevision] = [:]
        for session in tabDocuments.values.compactMap(\.markdownSession) where session.path.isInside(oldPath) {
            // No revision, here or below: text not saved goes beside the file.
            guard let newNotePath = try? session.path.replacingPrefix(oldPath, with: newPath) else { continue } // see above
            revisions[newNotePath] = try? await store.revision(of: newNotePath) // see above
        }
        return revisions
    }

    /// The canvases of this vault open in any window.
    var canvasesOfEveryWindow: [CanvasSession] {
        let otherWindows = processServices.openWindows.all.filter { window in window !== openWindow && window.openVaultIdentifier() == currentVaultIdentifier }
        return tabDocuments.values.compactMap(\.canvasSession) + otherWindows.flatMap { window in window.openCanvases() }
    }

    /// One of the item in another window goes on at the new place once that window hears of the move.
    func takeInMove(of path: VaultPath, to destination: VaultPath, on canvases: [(canvas: CanvasSession, hold: SavesHeldDuringMove)]) async {
        guard !canvases.isEmpty else { return }
        let isFolder = isDirectory(destination)
        var isOldNameFree = false, isNewNameUnique = false
        if let index, !isFolder, path.name != destination.name {
            await vaultChangesInTurn.indexRefreshFollowingMoves?.value
            // Unknown: a link of just the name stays as it is.
            isOldNameFree = (try? await index.fileCount(named: path.name)) == 0 // see above
            isNewNameUnique = (try? await index.fileCount(named: destination.name)) == 1 // see above
        }
        for (canvas, hold) in canvases where !canvas.path.isInside(path) {
            await canvas.takeInMove(of: path, to: destination, heldBy: hold, isFolder: isFolder, isOldNameFree: isOldNameFree,
                                    isNewNameUnique: isNewNameUnique)
        }
    }
}
