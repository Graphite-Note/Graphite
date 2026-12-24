/**
 * File: WorkspaceFileManagement.swift
 * -----------------------------------
 * Layer: UI
 * Description: File explorer actions: new folders, moves with link updates, moves made elsewhere, copies and deletion.
 *
 * Authors: Bahey Shalash
 * Version: 0.38
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

/// A move that changes links, waiting for the person to choose whether to update them.
struct PendingMove: Identifiable {
    let id = UUID()
    let path: VaultPath
    let destination: VaultPath
    let plan: LinkUpdatePlan
    /// The vault the move was planned in, where its answer must act.
    let fileOperations: VaultFileOperations
    /// Moves asked for while this question is open, such as the other items of a
    /// multi-item drop. They run in order once it is answered.
    let queuedMoves = QueuedMoves()
}

/// What a request to move or rename an item came to.
enum FileMoveOutcome: Equatable {
    /// The item is at its new place.
    case moved
    case refused(FileMoveRefusal)
    /// The person is asked whether to update links; the answer completes the move.
    case awaitingAnswer
    /// Another move's question is open; this move runs once it is answered.
    case queued
}

/// Why a move did not happen.
enum FileMoveRefusal: Equatable {
    case noVaultOpen
    case alreadyMoving
    case destinationTaken(VaultPath)
    case vaultStillBeingRead(movedName: String)
    /// Another vault opened in the window before the item moved.
    case vaultClosed(movedName: String)
    /// The person dismissed the "Update links?" question without answering it.
    case cancelled(movedName: String)
    /// Notes name the item in Wikilinks, which cannot hold `newName`.
    case nameBreaksWikilinks(newName: String, movedName: String)
    case failed(message: String)

    var message: String {
        switch self {
        case .noVaultOpen: "No vault is open."
        case .alreadyMoving: "The item is already being moved."
        case .destinationTaken(let destination): "“\(destination.rawValue)” already exists."
        case .vaultStillBeingRead(let movedName): "Graphite is still reading the vault, so the links to “\(movedName)” cannot be updated yet. Try again when reading has finished."
        case .vaultClosed(let movedName): "“\(movedName)” was not moved, because its vault is no longer open here."
        case .cancelled(let movedName): "“\(movedName)” was not renamed."
        case .nameBreaksWikilinks(let newName, let movedName):
            "“\(newName)” cannot be used, because notes link to “\(movedName)” with Wikilinks, and a Wikilink cannot hold # ^ [ ] or |. Nothing was moved."
        case .failed(let message): message
        }
    }
}

/// Shared by every copy of a `PendingMove`: the dialog answers with the copy it was
/// shown with, which may predate the moves queued behind it.
final class QueuedMoves {
    private(set) var requests: [(path: VaultPath, destination: VaultPath)] = []

    func append(_ path: VaultPath, to destination: VaultPath) {
        guard !requests.contains(where: { request in request.path == path && request.destination == destination }) else { return }
        requests.append((path, destination))
    }

    func removeAll() -> [(path: VaultPath, destination: VaultPath)] {
        defer { requests.removeAll() }
        return requests
    }
}

/// Changes made to an open note or canvas while its file was moving, for its new place.
struct EditDuringMove {
    let newPath: VaultPath
    /// The whole file as the open document would save it.
    let data: Data
    /// The extension of the copy kept beside the moved file when it changed during the move.
    let copyExtension: String
    /// The file as it was just before the move, which the changes were made over;
    /// nil when it could not be read then.
    let revisionBeforeMove: FileRevision?
    /// The draft of the text, which goes once the text is in a file.
    var draftKeeper: DocumentDraftKeeper?
}

/// File explorer actions: new folders, renaming and moving with link updates, copies,
/// and deletion, following the vault's Obsidian settings.
extension WorkspaceModel {
    /// The PDFs whose pages link to a note of the move, or to a recording their ink was written during, and the drawings
    /// written during one, read from the index before anything moves (the index records them, `PDFTypedAnnotationText.indexedText`
    /// and `DrawingInkRecordings.indexedText`).
    func filesLinkingFromInk(toFilesOf moves: [VaultPath: VaultPath]) async -> Set<VaultPath> {
        guard let index else { return [] }
        let movedFiles = Set(moves.keys.filter(Self.canBeLinkedByPDFPages))
        let linking = (try? await index.linkingNotes(toAnyOf: movedFiles)) ?? [] // Unanswered: the files stay, as an unfound link does.
        return linking.filter { source in DrawingFormat(fileExtension: source.fileExtension) != nil }
    }

    var fileOperations: VaultFileOperations? {
        guard let store, let index else { return nil }
        return VaultFileOperations(store: store, index: index)
    }

    func createFolder(named name: String, in directory: VaultPath) async {
        guard let store else { return }
        do {
            let folder = try await store.createFolder(named: name, in: directory)
            guard store === self.store else { return } // Another vault opened meanwhile, with folders of its own.
            if !directory.rawValue.isEmpty { expandedFolders.insert(directory) }
            expandedFolders.insert(folder)
            await refreshDirectory()
        } catch { errorMessage.report(error) }
    }

    /// Renames a file (keeping its extension) or a folder.
    func rename(_ path: VaultPath, to newName: String) async {
        let isFolder = isDirectory(path)
        let trimmedName = newName.trimmingCharacters(in: .whitespaces)
        if let problem = FileNameRules.problem(with: trimmedName, isNote: !isFolder && DocumentKind(path: path) == .markdown) {
            errorMessage = problem
            return
        }
        let fileExtension = (path.name as NSString).pathExtension
        let fileName = isFolder || fileExtension.isEmpty ? trimmedName : trimmedName + "." + fileExtension
        guard fileName != path.name else { return }
        do { await move(path, to: try path.parent.appending(fileName)) }
        catch { errorMessage.report(error) }
    }

    /// Moves a file or folder into `folder`, keeping its name.
    func move(_ path: VaultPath, into folder: VaultPath) async {
        guard !folder.isInside(path), folder != path.parent else { return }
        do { await move(path, to: try folder.appending(path.name)) }
        catch { errorMessage.report(error) }
    }

    /// The move itself of `move(_:to:asking:)`.
    func planMove(_ path: VaultPath, to destination: VaultPath, asking ask: ((PendingMove) -> Void)?) async -> FileMoveOutcome {
        // Without them, a vault may be left before its index has opened.
        guard let fileOperations else { return vaultLeaving.isUnderWay ? moveOnceVaultIsRead(path, to: destination) : .refused(.noVaultOpen) }
        guard !pathsBeingMoved.contains(path) else {
            notice = FileMoveRefusal.alreadyMoving.message
            return .refused(.alreadyMoving)
        }
        // A drop of several items asks one question at a time; the rest wait for its answer,
        // and their links are planned only once the earlier moves are done.
        if let pendingMove {
            if pendingMove.path == path { return .awaitingAnswer }
            pendingMove.queuedMoves.append(path, to: destination)
            return .queued
        }
        if isTakenByAnotherItem(destination, movingFrom: path) {
            let refusal = FileMoveRefusal.destinationTaken(destination)
            errorMessage = refusal.message
            return .refused(refusal)
        }
        // The move is shown as under way from here: waiting for the index below can take seconds after a launch,
        // in which the item kept its old name with no sign that the rename had been taken.
        pathsBeingMoved.insert(path)
        let stopShowingProgress = startShowingMoveProgress(of: path)
        defer {
            pathsBeingMoved.remove(path)
            stopShowingProgress()
        }
        // Notes linking to the item are found through the index. Before a scan this launch
        // finishes, some would be missed and their links silently left broken. An index
        // complete from an earlier launch is checked in moments, so that is waited for.
        guard await isIndexCompleteAfterRunningScan() else {
            if vaultLeaving.isUnderWay { return moveOnceVaultIsRead(path, to: destination) }
            let refusal = FileMoveRefusal.vaultStillBeingRead(movedName: path.name)
            errorMessage = refusal.message
            return .refused(refusal)
        }
        return await planAndCompleteMove(of: path, to: destination, through: fileOperations, asking: ask)
    }

    /// Whether the window still has the vault `fileOperations` acts on. Paths mean nothing in
    /// another one, where the same path can name another file.
    private func isVaultOpen(_ fileOperations: VaultFileOperations) -> Bool {
        store === fileOperations.store
    }

    private func completeMove(_ path: VaultPath, to destination: VaultPath, plan: LinkUpdatePlan, updatesLinks: Bool,
                              through fileOperations: VaultFileOperations) async -> FileMoveOutcome {
        guard isVaultOpen(fileOperations) else { return refuseMoveInClosedVault(of: path) }
        let vaultIdentifier = currentVaultIdentifier
        let stopShowingProgress = startShowingMoveProgress(of: path)
        defer { stopShowingProgress() }
        do {
            // Changes made while the question was open are saved before anything moves.
            try await saveOpenDocuments()
            await saveDocumentsOfOtherWindows()
            guard isVaultOpen(fileOperations) else { return refuseMoveInClosedVault(of: path) }
            // Before anything can suspend: from here until the file has its new place, no save
            // aims at the old path. Typing goes on, and is saved once the move is over.
            let heldSaves = holdSavesOfOpenNotes(inside: path)
            defer { heldSaves.release() }
            await heldSaves.waitForSavesInFlight()
            let revisionsBeforeMove = await revisionsOfOpenDocuments(inside: path)
            let linkingFiles = updatesLinks ? await filesLinkingFromInk(toFilesOf: plan.moves) : []
            // Told first: the links are rewritten after the item has moved, and the file list may be read again meanwhile.
            fileTreeNaming?.itemIsMoved(path, to: destination)
            let report = try await fileOperations.move(path, to: destination, applying: updatesLinks ? plan : nil)
            guard isVaultOpen(fileOperations) else {
                return finishMoveInClosedVault(vaultIdentifier, report, from: path, to: destination, updatesLinks: updatesLinks)
            }
            // A note goes on at the new place in its own session, undo history included; one
            // whose file the move itself rewrote under typing is left behind, below.
            let notesFollowing = followMoveInOpenNotes(from: path, to: destination) { session, newPath in
                !session.hasUnsavedChanges || !report.updatedNotes.contains(newPath)
            }
            // After those notes put aside the drafts that must not reach the new place.
            moveDrafts(from: path, to: destination)
            // Read before the tabs let go of their sessions, with no suspension in between,
            // so every keystroke made during the move is kept.
            let editsDuringMove = unsavedEdits(inside: path, movedTo: destination, revisionsBeforeMove: revisionsBeforeMove)
            let pdfsEditedDuringMove = pdfSessionsLeftBehind(inside: path)
            expandedFolders = Set(expandedFolders.map { folder in (try? folder.replacingPrefix(path, with: destination)) ?? folder })
            // Tabs whose session could not follow load their files again from the new place.
            followMoveInNavigation(from: path, to: destination)
            heldSaves.release()
            await saveTextOfNotes(notesFollowing)
            let (keptEditPaths, editProblems) = await saveEditsMadeDuringMove(editsDuringMove, in: fileOperations.store)
            let (keptPDFPaths, pdfProblems) = await savePDFEditsMadeDuringMove(pdfsEditedDuringMove, from: path, to: destination, in: fileOperations.store)
            // Without link updates the report lists only the moved item itself; the plan
            // lists every indexed file inside a moved folder.
            let movedFiles = report.moves.merging(plan.moves) { reportedDestination, _ in reportedDestination }
            let relinked = updatesLinks ? await relinkPDFsAndDrawings(linkingFiles, after: movedFiles) : (written: [], problems: [])
            refreshIndexFollowingMove(Array(movedFiles.keys) + Array(movedFiles.values) + report.updatedNotes + keptEditPaths + keptPDFPaths + relinked.written)
            await checkOpenDocuments(changedByMove: Set(report.updatedNotes + keptEditPaths))
            await refreshDirectory()
            redrawEmbedsOfMovedFiles(Array(movedFiles.keys) + Array(movedFiles.values), in: fileOperations.store)
            tellAbout(report, problems: editProblems + pdfProblems + relinked.problems, movedItemName: destination.name, updatesLinks: updatesLinks)
            fileUndo.present(.move(from: path, to: destination))
            await readAgainRelinkedPDFs(relinked.written)
            return .moved
        } catch {
            errorMessage.report(error)
            return .refused(.failed(message: error.localizedDescription))
        }
    }

    /// Another vault opened as this one's file moved. Its paths mean nothing to the tabs and
    /// sessions here now, so only what is kept for the vault it left follows.
    func finishMoveInClosedVault(_ vaultIdentifier: UUID?, _ report: MoveReport, from path: VaultPath, to destination: VaultPath,
                                 updatesLinks: Bool) -> FileMoveOutcome {
        if let vaultIdentifier { followMoveInWhatIsKept(forVault: vaultIdentifier, from: path, to: destination) }
        tellAbout(report, problems: [], movedItemName: destination.name, updatesLinks: updatesLinks)
        return .moved
    }

    func pdfSessionsWithEdits(inside path: VaultPath) -> [PDFSession] {
        openPDFSessions.filter { session in
            session.hasUnsavedChanges && vaultPath(for: session.location)?.isInside(path) == true
        }
    }

    /// The PDFs of a moved item with changes their files do not have, those embedded in open notes included.
    func pdfSessionsLeftBehind(inside path: VaultPath) -> [PDFSession] {
        let tabSessions = pdfSessionsWithEdits(inside: path)
        guard let root = folderAccess?.root, let location = try? path.url(in: root) else { return tabSessions } // Outside the vault: nothing embeds it.
        return tabSessions + embeddedPDFSessions.sessionsWithUnsavedChanges(inside: location).filter { session in
            !tabSessions.contains { tabSession in tabSession === session }
        }
    }

    /// Open documents whose files the move wrote read them again. Typing went on meanwhile, and stays with the links the
    /// move changed: Graphite's own writing asked the person which of two versions to keep. A move of a note many others
    /// link to outlasts the pause an autosave waits for, so its save may have been refused by now. Nothing was in conflict
    /// before: a move starts only once every open document is saved.
    private func checkOpenDocuments(changedByMove changedNotes: Set<VaultPath>) async {
        for document in tabDocuments.values {
            if let session = document.markdownSession, changedNotes.contains(session.path) { await session.takeInWriteMadeByGraphite(settlesRefusedSave: true) }
            if let session = document.canvasSession, changedNotes.contains(session.path) { await session.checkExternalChange() }
        }
    }

    private func tellAbout(_ report: MoveReport, problems: [String], movedItemName: String, updatesLinks: Bool) {
        var problems = problems
        if !report.failures.isEmpty { problems.append(Self.describeNotesNotUpdated(report.failures, movedItemName: movedItemName)) }
        if !problems.isEmpty { errorMessage = problems.joined(separator: "\n\n") }
        if !report.notesNotChecked.isEmpty, updatesLinks {
            notice = Self.describeNotesNotChecked(report.notesNotChecked, movedItemName: movedItemName)
        }
    }

    /// The file revisions of open notes and canvases inside `path`, just before it moves.
    private func revisionsOfOpenDocuments(inside path: VaultPath) async -> [VaultPath: FileRevision] {
        guard let store else { return [:] }
        var revisions: [VaultPath: FileRevision] = [:]
        for session in tabDocuments.values.compactMap(\.markdownSession) where session.path.isInside(path) {
            // A note that cannot be read now has no revision to write over; text typed into
            // it during the move is kept as a separate copy instead.
            revisions[session.path] = try? await store.read(session.path, maximumBytes: MarkdownSession.maximumEditableBytes).revision
        }
        for session in tabDocuments.values.compactMap(\.canvasSession) where session.path.isInside(path) {
            // As for a note: a canvas that cannot be read now is kept as a separate copy.
            revisions[session.path] = try? await store.read(session.path, maximumBytes: CanvasFile.maximumSourceBytes).revision
        }
        return revisions
    }

    private func planAndCompleteMove(of path: VaultPath, to destination: VaultPath, through fileOperations: VaultFileOperations,
                                     asking ask: ((PendingMove) -> Void)?) async -> FileMoveOutcome {
        do {
            // The save below writes them too, which would come too late for the list.
            for document in tabDocuments.values { document.markdownSession?.takeInEverythingTyped() }
            let editedNotePaths = tabDocuments.values.compactMap(\.markdownSession).filter(\.hasUnsavedChanges).map(\.path)
                + tabDocuments.values.compactMap(\.canvasSession).filter(\.hasUnsavedChanges).map(\.path)
            try await saveOpenDocuments()
            let savedNotePaths = editedNotePaths + (await saveDocumentsOfOtherWindows())
            // The item's PDFs of other windows too. One that cannot be saved does not hold up the move: its window keeps it.
            try? await saveEditsInEveryWindow(of: [path])
            guard isVaultOpen(fileOperations) else { return refuseMoveInClosedVault(of: path) }
            // Links just typed into those notes, or put on a page of an open PDF, are planned only once the index has read them.
            let savedPaths = savedNotePaths + openPDFsToIndex(beforeMoving: path)
            if let index, let root = folderAccess?.root, !savedPaths.isEmpty { try await index.refresh(paths: savedPaths, root: root) }
            // The index must know where the last move put things, or the notes it moved would
            // be looked for at their old paths and their links silently left broken.
            await indexRefreshFollowingMoves?.value
            let plan = try await fileOperations.linkUpdates(forMoving: path, to: destination)
            if plan.hasNameThatBreaksWikilinks {
                // Nothing has moved yet, so no link is broken.
                let refusal = FileMoveRefusal.nameBreaksWikilinks(newName: destination.name, movedName: path.name)
                errorMessage = refusal.message
                return .refused(refusal)
            }
            guard isVaultOpen(fileOperations) else { return refuseMoveInClosedVault(of: path) }
            if let pendingMove {
                // Another move asked its question while this one was being planned.
                pendingMove.queuedMoves.append(path, to: destination)
                return .queued
            }
            let asksAboutLinks = plan.changedLinkCount > 0 && !vaultSettings.updatesLinksAutomatically
            if asksAboutLinks, !vaultLeaving.isUnderWay {
                let question = PendingMove(path: path, destination: destination, plan: plan, fileOperations: fileOperations)
                if let ask { ask(question) } else { pendingMove = question }
                return .awaitingAnswer
            }
            let outcome = await changingSeveralFiles { await completeMove(path, to: destination, plan: plan, updatesLinks: true, through: fileOperations) }
            // The question would have gone with the vault, and the typed name with it.
            if asksAboutLinks, outcome == .moved { vaultLeaving.notice = Self.linksUpdatedUnasked(renaming: path, to: destination, inVaultNamed: title) }
            return outcome
        } catch {
            errorMessage.report(error)
            return .refused(.failed(message: error.localizedDescription))
        }
    }

    /// What `resolve(_:updatesLinks:alwaysUpdates:asking:)` does with the answer.
    func carryOutAnswer(to pendingMove: PendingMove, updatesLinks: Bool, alwaysUpdates: Bool, asking ask: ((PendingMove) -> Void)?) async {
        if self.pendingMove?.id == pendingMove.id { self.pendingMove = nil }
        // Marked before the first suspension, so whoever waits for one of these moves never
        // sees it neither asked about nor moving while the answer is carried out.
        let answeredPaths = Set([pendingMove.path] + pendingMove.queuedMoves.requests.map { request in request.path })
        pathsMovingAfterAnswer.formUnion(answeredPaths)
        defer { pathsMovingAfterAnswer.subtract(answeredPaths) }
        if alwaysUpdates {
            var settings = vaultSettings
            settings.updatesLinksAutomatically = true
            await updateVaultSettings(settings)
        }
        // Written on a PDF in another window while the question was open; one that cannot be saved is as in `planAndCompleteMove`.
        if isVaultOpen(pendingMove.fileOperations) { try? await saveEditsInEveryWindow(of: [pendingMove.path]) }
        answeredMoveOutcomes[pendingMove.path] = await changingSeveralFiles {
            await completeMove(pendingMove.path, to: pendingMove.destination, plan: pendingMove.plan, updatesLinks: updatesLinks,
                               through: pendingMove.fileOperations)
        }
        guard isVaultOpen(pendingMove.fileOperations) else { return } // The moves queued behind it name paths of that vault.
        // A queued move that needs its own question asks it, and the rest queue behind that one.
        for request in pendingMove.queuedMoves.removeAll() {
            let outcome = await move(request.path, to: request.destination, asking: ask)
            // A move that asks its own question is answered by a later `resolve`.
            if outcome != .awaitingAnswer && outcome != .queued { answeredMoveOutcomes[request.path] = outcome }
        }
    }

    /// How long a move runs before it says so. A big folder's links are planned and rewritten
    /// before the file tree changes, which otherwise looks as if nothing is happening.
    private static let moveProgressDelay = Duration.seconds(1)

    /// Says that `path` is being moved, once that has taken a moment.
    /// - Returns: What to call as the move ends; another message by then stays.
    func startShowingMoveProgress(of path: VaultPath) -> () -> Void {
        let message = "Moving “\(path.name)”…"
        let showing = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.moveProgressDelay) } catch { return }
            self?.notice = message
        }
        return { [weak self] in
            showing.cancel()
            if self?.notice == message { self?.notice = nil }
        }
    }

    /// Whether another file or folder already has `destination`'s name. A change of
    /// capitals alone names the same item on a case-insensitive volume, and is allowed.
    func isTakenByAnotherItem(_ destination: VaultPath, movingFrom path: VaultPath) -> Bool {
        guard let root = folderAccess?.root, let destinationLocation = try? destination.url(in: root),
              FileManager.default.fileExists(atPath: destinationLocation.path) else { return false }
        guard let sourceLocation = try? path.url(in: root),
              let sourceIdentifier = try? sourceLocation.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
              let destinationIdentifier = try? destinationLocation.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        else { return true }
        return !sourceIdentifier.isEqual(destinationIdentifier)
    }

    /// The notes shown by name in the message; a folder move can leave many more.
    private static let maximumListedNotesNotUpdated = 20

    /// Which notes kept their old links, each with the reason `VaultFileOperations` gave.
    static func describeNotesNotUpdated(_ failures: [VaultPath: LinkUpdateFailure], movedItemName: String) -> String {
        let notes = failures.keys.sorted()
        var listedNotes = notes.prefix(maximumListedNotesNotUpdated).map { note in
            "“\(note.name)” (\(failures[note]?.explanation ?? "it could not be updated"))"
        }
        if notes.count > maximumListedNotesNotUpdated { listedNotes.append("\(notes.count - maximumListedNotesNotUpdated) more") }
        let noteCount = notes.count == 1 ? "1 note" : "\(notes.count) notes"
        return "“\(movedItemName)” was moved, but the links to it in \(noteCount) were not updated: " + listedNotes.joined(separator: "; ") + "."
    }

    /// Notes in the cloud could not be looked at. A notice, not an alert: a vault with
    /// many such notes would otherwise stop the work at every rename.
    static func describeNotesNotChecked(_ notes: [VaultPath], movedItemName: String) -> String {
        let noteCount = notes.count == 1 ? "1 note is" : "\(notes.count.formatted()) notes are"
        return "\(noteCount) in the cloud and not on this device, so links to “\(movedItemName)” in them could not be updated. "
            + "They may still name it as it was."
    }

    func duplicate(_ path: VaultPath) async {
        guard let store else { return }
        do {
            try await saveOpenDocuments()
            try await saveEditsInEveryWindow(of: [path])
            guard store === self.store else { return } // Another vault opened meanwhile, where the path is another item's.
            let filesInFolder = isDirectory(path) ? (try await index?.paths(inside: path) ?? []) : []
            let copy = try await store.duplicate(path)
            guard store === self.store else { return }
            // A copied folder's files are indexed one by one; the folder itself has no row.
            let copiedFiles = filesInFolder.isEmpty ? [copy] : filesInFolder.compactMap { file in try? file.replacingPrefix(path, with: copy) }
            refreshIndexAfterFileChanges(copiedFiles)
            if !isDirectory(copy) { await open(copy) }
            await showInListings(copy)
        } catch { errorMessage.report(error) }
    }

    /// Makes a copy of each item beside it, as Make a Copy does for one, without opening any of
    /// the copies. An item whose copy fails is named in the message; the others are still copied.
    func duplicate(_ paths: [VaultPath]) async {
        guard let store, !paths.isEmpty else { return }
        do {
            try await saveOpenDocuments()
            try await saveEditsInEveryWindow(of: paths)
        } catch {
            errorMessage = "Open documents could not be saved before copying, so nothing was copied."
            return
        }
        guard store === self.store else { return } // Another vault opened meanwhile, where the paths are other items'.
        var copiedFiles: [VaultPath] = []
        var failedNames: [String] = []
        let folders = Set(paths.filter(isDirectory)), index = index
        for path in paths {
            do {
                let filesInFolder = folders.contains(path) ? (try await index?.paths(inside: path) ?? []) : []
                let copy = try await store.duplicate(path)
                // A copied file's path is always valid.
                let copiedInside = filesInFolder.compactMap { file in try? file.replacingPrefix(path, with: copy) } // Not valid: not indexed here.
                copiedFiles += filesInFolder.isEmpty ? [copy] : copiedInside
            } catch {
                failedNames.append("“\(path.name)”")
            }
        }
        if store === self.store {
            refreshIndexAfterFileChanges(copiedFiles)
            await refreshDirectory()
        }
        if !failedNames.isEmpty { errorMessage = "Could not make a copy of " + failedNames.joined(separator: ", ") + "." }
    }

    func delete(_ path: VaultPath) async {
        guard let store else { return }
        do {
            // Edits still waiting for autosave are saved first: the copy in the trash is then
            // complete, and a deletion that fails loses nothing. The tabs close only once the
            // deletion succeeds (`forgetInNavigation`); a save attempted after that finds the
            // file gone and fails rather than bringing it back.
            try await saveEditsInEveryWindow(of: [path])
            guard self.store === store else { return } // Another vault was opened meanwhile, where the path is another item's.
            let removedFiles = isDirectory(path) ? (try await index?.paths(inside: path) ?? []) : [path]
            // Copies first, with any unsaved edits: the vault's settings may delete permanently.
            let notesWithoutCopy = await snapshotBeforeDeleting(removedFiles)
            let (outcome, trashedLocation) = try await store.deleteKeepingRestorePoint(path, method: vaultSettings.deletionMethod)
            fileTreeNaming?.itemLeftItsFolder(path)
            offerUndoOfDeletion(of: path, removedFiles: removedFiles, outcome: outcome, trashedLocation: trashedLocation)
            await forgetDrafts(inside: path)
            expandedFolders = expandedFolders.filter { folder in !folder.isInside(path) }
            forgetInNavigation(path)
            refreshIndexAfterFileChanges(removedFiles)
            await showInListings(path)
            if case .movedToVaultTrash = outcome, vaultSettings.deletionMethod == .systemTrash {
                notice = "This storage has no system trash, so “\(path.name)” was moved to the vault's .trash folder instead."
            }
            if notesWithoutCopy > 0 {
                notice = "File recovery kept copies of \(Self.maximumNotesCopiedBeforeDeletion) of the notes in “\(path.name)”, the most it copies at once; "
                    + "\(notesWithoutCopy.formatted()) more have none."
            }
        } catch { errorMessage.report(error) }
    }

    func collapseAllFolders() {
        expandedFolders.removeAll()
    }

    func isDirectory(_ path: VaultPath) -> Bool {
        guard let root = folderAccess?.root, let location = try? path.url(in: root) else { return false }
        return (try? location.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// Saves the open notes and PDFs of `path` or of files inside it, those community plugins show in views of their own,
    /// and the PDFs of them that notes show. The first failure is thrown after all were tried, as by `saveOpenDocuments`.
    func saveDocuments(inside path: VaultPath) async throws {
        await communityPlugins.saveFileViews(inside: path) // First: saved even when a note cannot be.
        var firstFailure: (any Error)?
        for document in tabDocuments.values where document.loadedPath?.isInside(path) == true {
            do { try await document.save() } catch { firstFailure = firstFailure ?? error }
        }
        if let root = folderAccess?.root { await embeddedPDFSessions.save(inside: try path.url(in: root)) }
        if let firstFailure { throw firstFailure }
    }
}
