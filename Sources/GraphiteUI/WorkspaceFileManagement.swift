/**
 * File: WorkspaceFileManagement.swift
 * -----------------------------------
 * Layer: UI
 * Description: File explorer actions: new folders, and moves and renames with link updates.
 *
 * Authors: Bahey Shalash
 * Version: 0.46
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

/// A move that changes links, waiting for the person to choose whether to update them.
struct PendingMove: Identifiable {
    let id = UUID()
    let request: RequestedMove
    let plan: LinkUpdatePlan
    /// The vault the move was planned in, where its answer must act.
    let fileOperations: VaultFileOperations
    /// Moves asked for while this question is open, such as the other items of a
    /// multi-item drop. They run in order once it is answered.
    let queuedMoves = QueuedMoves()
    var path: VaultPath { request.askedPath }
    var destination: VaultPath { request.askedDestination }
}

/// A move whose links were read, with the saves held that would change what was read.
@MainActor
struct PlannedMove {
    var links: LinkUpdatePlan
    let heldNotes: SavesHeldDuringMove
    let heldCanvases: [(canvas: CanvasSession, hold: SavesHeldDuringMove)]

    func releaseSaves() {
        heldNotes.release()
        releaseCanvases()
    }

    /// All but the notes that move: they would be saved at their old place.
    func releaseSavesOfWhatStays() {
        heldNotes.moveIsUnanswered()
        releaseCanvases()
    }

    private func releaseCanvases() {
        for (canvas, hold) in heldCanvases { canvas.releaseSaves(heldBy: hold) }
    }
}

/// An item on its way to its new place, with the plan it moves by.
struct MoveBeingMade {
    /// Where the item was, and where it goes. The request's own paths follow the move itself.
    let path: VaultPath
    let destination: VaultPath
    let updatesLinks: Bool
    let planned: PlannedMove
    let fileOperations: VaultFileOperations
}

/// What must be read before an item moves, as its files are no longer at their old places afterwards.
struct ReadBeforeMove {
    /// The files of the open notes inside the item, which text typed during the move was typed over.
    let revisionsOfOpenNotes: [VaultPath: FileRevision]
    /// The PDFs and drawings whose ink links to a file of the move.
    let filesLinkingFromInk: Set<VaultPath>
}

/// The open documents of a moved item as it reached its new place, with what they had not saved.
struct TypedDuringMove {
    /// The notes that went on at the new place, which save there.
    let notesFollowing: [MarkdownSession]
    /// The text of the notes that could not.
    let edits: [EditDuringMove]
    /// The PDFs that could not.
    let pdfs: [PDFSession]
}

/// File explorer actions: new folders, and renaming and moving with link updates, following the vault's Obsidian settings.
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
            await showInListings(folder)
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
    func planMove(_ request: RequestedMove, asking ask: ((PendingMove) -> Void)?) async -> FileMoveOutcome {
        let path = request.path, destination = request.destination
        // Without them, a vault may be left before its index has opened.
        guard let fileOperations else { return vaultLeaving.isUnderWay ? moveOnceVaultIsRead(path, to: destination) : .refused(.noVaultOpen) }
        guard !movesUnderWay.paths.contains(path) else {
            notice = FileMoveRefusal.alreadyMoving.message
            return .refused(.alreadyMoving)
        }
        // A drop of several items asks one question at a time; the rest wait for its answer,
        // and their links are planned only once the earlier moves are done.
        if let outcome = linkUpdateQuestions.outcomeWhileAsking(request) { return outcome }
        if isTakenByAnotherItem(destination, movingFrom: path) {
            return refuse(with: .destinationTaken(destination))
        }
        // The move is shown as under way from here: waiting for the index below can take seconds after a launch,
        // in which the item kept its old name with no sign that the rename had been taken.
        return await movesUnderWay.including(path) {
            await vaultChangesInTurn.inTurn { await planMoveInTurn(request, ofItemAt: path, through: fileOperations, asking: ask) }
        }
    }

    /// Plans a move whose turn has come, once the index can tell which notes link to its item.
    /// - Parameter path: Where the item was when the move began to wait for its turn, by which a refusal names it.
    private func planMoveInTurn(_ request: RequestedMove, ofItemAt path: VaultPath, through fileOperations: VaultFileOperations,
                                asking ask: ((PendingMove) -> Void)?) async -> FileMoveOutcome {
        guard isVaultOpen(fileOperations) else { return refuseMoveInClosedVault(of: path) } // What follows asks about the vault open now.
        // Notes linking to the item are found through the index. Before a scan this launch
        // finishes, some would be missed and their links silently left broken. An index
        // complete from an earlier launch is checked in moments, so that is waited for.
        guard await isIndexCompleteAfterRunningScan() else {
            if vaultLeaving.isUnderWay { return moveOnceVaultIsRead(request.path, to: request.destination) }
            return refuse(with: .vaultStillBeingRead(movedName: path.name))
        }
        return await planAndCompleteMove(of: request, through: fileOperations, asking: ask)
    }

    /// Whether the window still has the vault `fileOperations` acts on. Paths mean nothing in
    /// another one, where the same path can name another file.
    private func isVaultOpen(_ fileOperations: VaultFileOperations) -> Bool {
        store === fileOperations.store
    }

    /// How often a move is planned again for what was typed since the last plan. One plan takes moments, so the first almost
    /// always does; someone typing on without a pause does not keep the move from being made.
    private static let maximumPlansForNotesTypedInMeanwhile = 3

    /// Saves the changes made while the move was planned, or its question was open. The plan holds those notes' text of before:
    /// applied, it would leave their links on the old name, so the links are read again.
    /// - Returns: Nil once another vault is open; with the plan, the open documents that could not be saved, none of the item's.
    private func planOnceAllIsSaved(_ firstPlan: LinkUpdatePlan, updatesLinks: Bool, for request: RequestedMove, through fileOperations: VaultFileOperations)
        async throws -> (plan: LinkUpdatePlan, unsavedDocuments: [UnsavedOpenDocument])? {
        var plan = firstPlan
        var unsavedDocuments: [UnsavedOpenDocument] = []
        for _ in 0..<Self.maximumPlansForNotesTypedInMeanwhile {
            unsavedDocuments = try await saveOpenDocuments(beforeChanging: request.itemsToSaveFirst)
            await saveDocumentsOfOtherWindows()
            guard isVaultOpen(fileOperations) else { return nil }
            guard updatesLinks, !vaultChangesInTurn.filesWrittenSincePlan.isEmpty else { break }
            plan = try await linkPlan(for: request, through: fileOperations)
        }
        return isVaultOpen(fileOperations) ? (plan, unsavedDocuments) : nil
    }

    /// The plan for the notes as they are saved, with their saves held from then on.
    /// - Returns: Nil once another vault is open.
    private func planHoldingSaves(updating firstPlan: LinkUpdatePlan, updatesLinks: Bool, for request: RequestedMove,
                                  through fileOperations: VaultFileOperations) async throws -> PlannedMove? {
        guard let (plan, unsavedDocuments) = try await planOnceAllIsSaved(firstPlan, updatesLinks: updatesLinks, for: request, through: fileOperations)
        else { return nil }
        // Before anything can suspend. The notes whose links change wait too: a save of theirs now would make another version
        // than the one the plan rewrites.
        let heldNotes = holdSavesOfOpenNotes(inside: request.path, and: updatesLinks ? Set(plan.updates.map(\.path)) : [])
        let heldCanvases = canvasesOfEveryWindow.map { canvas in (canvas: canvas, hold: canvas.holdSaves(clock: clock)) }
        var plannedMove = PlannedMove(links: plan, heldNotes: heldNotes, heldCanvases: heldCanvases)
        var isKept = false
        defer { if !isKept { plannedMove.releaseSaves() } }
        await heldNotes.waitForSavesInFlight()
        for (canvas, _) in heldCanvases { await canvas.waitForSavesInFlight() }
        // A note its tab has just left for another is not held, and may still be being saved.
        for session in processServices.openNotes.sessions(inFolder: fileOperations.store.root) where session.moveHold == nil {
            _ = try? await session.activeSave?.value // A failure is told by the note, whose file is then as it was.
        }
        if updatesLinks, isVaultOpen(fileOperations), !vaultChangesInTurn.filesWrittenSincePlan.isEmpty {
            plannedMove.links = try await linkPlan(for: request, through: fileOperations)
        }
        if updatesLinks, isVaultOpen(fileOperations) {
            try await refuseMove(changingLinksBy: plannedMove.links, in: unsavedDocuments, through: fileOperations)
        }
        guard isVaultOpen(fileOperations) else { return nil }
        isKept = true
        return plannedMove
    }

    /// Refuses a move that would leave links on the old name in open documents which could not be saved: a plan is made from
    /// the files, and the links it changes there would be put back by the document's next save.
    private func refuseMove(changingLinksBy plan: LinkUpdatePlan, in unsavedDocuments: [UnsavedOpenDocument],
                            through fileOperations: VaultFileOperations) async throws {
        var documentsInTheWay: [UnsavedOpenDocument] = []
        for unsaved in unsavedDocuments {
            guard let contents = unsaved.document.contentsWithLinks else { continue }
            if try await fileOperations.plan(plan, changesLinksIn: contents, of: unsaved.path) { documentsInTheWay.append(unsaved) }
        }
        try Self.refuseChange(heldUpBy: documentsInTheWay)
    }

    /// The link changes the move needs, as the notes are now.
    private func linkPlan(for request: RequestedMove, through fileOperations: VaultFileOperations) async throws -> LinkUpdatePlan {
        // Links just typed into notes, or put on a page of an open PDF, are planned only once the index has read them.
        let writtenFiles = vaultChangesInTurn.planningBegins(for: request) + openPDFsToIndex(beforeMoving: request.path)
        if !writtenFiles.isEmpty { try await fileOperations.index.refresh(paths: writtenFiles, root: fileOperations.store.root) }
        // The index must know where the last move put things, or the notes it moved would
        // be looked for at their old paths and their links silently left broken.
        await vaultChangesInTurn.indexRefreshFollowingMoves?.value
        return try await fileOperations.linkUpdates(forMoving: request.path, to: request.destination, givingBack: request.textsBeforeMove)
    }

    /// Moves the item with its links, and takes everything open and remembered of it along.
    private func completeMove(_ request: RequestedMove, plan firstPlan: LinkUpdatePlan, updatesLinks: Bool,
                              through fileOperations: VaultFileOperations) async -> FileMoveOutcome {
        let path = request.path, destination = request.destination
        guard isVaultOpen(fileOperations) else { return refuseMoveInClosedVault(of: path) }
        let vaultIdentifier = currentVaultIdentifier
        let stopShowingProgress = movesUnderWay.startShowingProgress(of: path)
        defer { stopShowingProgress() }
        do {
            let changesInTurn = vaultChangesInTurn // Another vault, with its own, may open during the move.
            // Until the file has its new place, no save aims at the old path. Typing goes on, and is saved once the move is over.
            guard let plannedMove = try await planHoldingSaves(updating: firstPlan, updatesLinks: updatesLinks, for: request, through: fileOperations)
            else { return refuseMoveInClosedVault(of: path) }
            defer { plannedMove.releaseSaves() }
            guard !(updatesLinks && plannedMove.links.hasNameThatBreaksWikilinks) else {
                return refuseNameThatBreaksWikilinks(movingFrom: path, to: destination)
            }
            let move = MoveBeingMade(path: path, destination: destination, updatesLinks: updatesLinks, planned: plannedMove, fileOperations: fileOperations)
            let readBefore = await readBeforeMove(move)
            let report = try await moveItem(move, inTurnOf: changesInTurn)
            guard isVaultOpen(fileOperations) else {
                return finishMoveInClosedVault(vaultIdentifier, report, from: path, to: destination, updatesLinks: updatesLinks)
            }
            await followMove(move, report: report, readBefore: readBefore)
            return .moved
        } catch {
            return refuse(for: error)
        }
    }

    private func readBeforeMove(_ move: MoveBeingMade) async -> ReadBeforeMove {
        let revisions = await revisionsOfOpenNotes(inside: move.path)
        let linkingFiles = move.updatesLinks ? await filesLinkingFromInk(toFilesOf: move.planned.links.moves) : []
        return ReadBeforeMove(revisionsOfOpenNotes: revisions, filesLinkingFromInk: linkingFiles)
    }

    /// Moves the item on the disk and rewrites the links to it, and tells the moves that wait where it is now.
    private func moveItem(_ move: MoveBeingMade, inTurnOf changesInTurn: VaultChangesInTurn) async throws -> MoveReport {
        // Told first: the links are rewritten after the item has moved, and the file list may be read again meanwhile.
        fileTreeNaming?.itemIsMoved(move.path, to: move.destination)
        let report = try await changesInTurn.moveItem(clock: clock, whenUnanswered: move.planned.releaseSavesOfWhatStays) { itemDidMove in
            try await move.fileOperations.move(move.path, to: move.destination, applying: move.updatesLinks ? move.planned.links : nil, didMove: itemDidMove)
        }
        changesInTurn.itemMoved(from: move.path, to: move.destination)
        return report
    }

    /// Takes all that the window and the others have of the item to its new place, and tells what could not go along.
    private func followMove(_ move: MoveBeingMade, report: MoveReport, readBefore: ReadBeforeMove) async {
        let path = move.path, destination = move.destination, store = move.fileOperations.store
        let typedDuringMove = takeOpenDocumentsAlong(with: move, revisionsBeforeMove: readBefore.revisionsOfOpenNotes)
        move.planned.heldNotes.release()
        // First: a note typed in whose links the move changed would be saved over the version before them, and be refused.
        await checkOpenNotes(changedByMove: Set(report.updatedNotes), heldBy: move.planned.heldNotes)
        await saveTextOfNotes(typedDuringMove.notesFollowing)
        let savedEdits = await EditsMadeDuringMove(store: store).save(typedDuringMove.edits)
        let savedPDFs = await savePDFEditsMadeDuringMove(typedDuringMove.pdfs, from: path, to: destination, in: store)
        // Without link updates the report lists only the moved item itself; the plan
        // lists every indexed file inside a moved folder.
        let movedFiles = report.moves.merging(move.planned.links.moves) { reportedDestination, _ in reportedDestination }
        let relinked = move.updatesLinks ? await relinkPDFsAndDrawings(readBefore.filesLinkingFromInk, after: movedFiles) : (written: [], problems: [])
        let filesOfMove = Array(movedFiles.keys) + Array(movedFiles.values)
        refreshIndexFollowingMove(filesOfMove + report.updatedNotes + savedEdits.writtenPaths + savedPDFs.writtenPaths + relinked.written)
        // A base or a link can have written a note just before its file moved, and looked for its tab at the old place.
        await checkOpenNotes(changedByMove: Set(savedEdits.writtenPaths + typedDuringMove.notesFollowing.compactMap(self.path(ofOpenNote:))),
                             heldBy: move.planned.heldNotes)
        await takeInMove(of: path, to: destination, on: move.planned.heldCanvases)
        await refreshDirectoryAndTellOthers(ofMoveFrom: path, to: destination)
        redrawEmbedsOfMovedFiles(filesOfMove, in: store)
        tellAbout(report, problems: savedEdits.problems + savedPDFs.problems + relinked.problems, movedItemName: destination.name,
                  updatesLinks: move.updatesLinks)
        offerUndoOfMove(.move(from: path, to: destination, textsBefore: report.textsBeforeMove), to: destination)
        await readAgainRelinkedPDFs(relinked.written)
    }

    /// Shows the item's open documents, folders and tabs at the new place. All in one turn, with no suspension, so that every
    /// keystroke made during the move is kept.
    private func takeOpenDocumentsAlong(with move: MoveBeingMade, revisionsBeforeMove: [VaultPath: FileRevision]) -> TypedDuringMove {
        let path = move.path, destination = move.destination
        // A note goes on at the new place in its own session, undo history and text typed meanwhile included.
        let notesFollowing = followMoveInOpenNotesOfEveryWindow(from: path, to: destination)
        // After those notes put aside the drafts that must not reach the new place.
        moveDrafts(from: path, to: destination)
        // Read before the tabs let go of their sessions.
        let typedDuringMove = TypedDuringMove(notesFollowing: notesFollowing,
                                              edits: unsavedEdits(inside: path, movedTo: destination, revisionsBeforeMove: revisionsBeforeMove),
                                              pdfs: pdfSessionsLeftBehind(inside: path, movedTo: destination))
        followMoveInExpandedFolders(from: path, to: destination)
        // Tabs whose session could not follow load their files again from the new place.
        followMoveInNavigation(from: path, to: destination)
        return typedDuringMove
    }

    /// Folders open in the file tree stay open under their new paths. One that cannot be named there keeps its path.
    func followMoveInExpandedFolders(from oldPath: VaultPath, to newPath: VaultPath) {
        expandedFolders = Set(expandedFolders.map { folder in (try? folder.replacingPrefix(oldPath, with: newPath)) ?? folder }) // As said above.
    }

    /// Another vault opened as this one's file moved. Its paths mean nothing to the tabs and
    /// sessions here now, so only what is kept for the vault it left follows.
    func finishMoveInClosedVault(_ vaultIdentifier: UUID?, _ report: MoveReport, from path: VaultPath, to destination: VaultPath,
                                 updatesLinks: Bool) -> FileMoveOutcome {
        if let vaultIdentifier { followMoveInWhatIsKept(forVault: vaultIdentifier, from: path, to: destination) }
        tellAbout(report, problems: [], movedItemName: destination.name, updatesLinks: updatesLinks)
        return .moved
    }

    /// Open notes whose files the move wrote read them again. Typing went on meanwhile, and stays with the links the
    /// move changed: Graphite's own writing asked the person which of two versions to keep. A move of a note many others
    /// link to outlasts the pause an autosave waits for, so its save may have been refused by now. The notes other windows
    /// show are among them: such a window otherwise hears of the change only from the disk, and what was typed there first
    /// asked about two versions. One that asked before the move, which only another window's can, goes on asking.
    private func checkOpenNotes(changedByMove changedNotes: Set<VaultPath>, heldBy hold: SavesHeldDuringMove) async {
        for session in openNotesOfEveryWindow(among: changedNotes) {
            await session.takeInWriteMadeByGraphite(settlesRefusedSave: !hold.wasInConflict(session))
        }
    }

    private func tellAbout(_ report: MoveReport, problems: [String], movedItemName: String, updatesLinks: Bool) {
        var problems = problems
        if !report.failures.isEmpty { problems.append(MoveMessages.notesNotUpdated(report.failures.mapValues(\.explanation), movedItemName: movedItemName)) }
        if !problems.isEmpty { messages.tell(problems.joined(separator: "\n\n"), ofWrittenWork: true) }
        if !report.notesNotChecked.isEmpty, updatesLinks {
            notice = MoveMessages.notesNotChecked(report.notesNotChecked, movedItemName: movedItemName)
        }
    }

    private func planAndCompleteMove(of request: RequestedMove, through fileOperations: VaultFileOperations,
                                     asking ask: ((PendingMove) -> Void)?) async -> FileMoveOutcome {
        // Where the moves before it left them. Another window may have given the item this very name.
        let path = request.path, destination = request.destination
        guard path != destination else { return .moved }
        guard !request.isItemDeleted else { return refuse(with: .itemDeleted(movedName: path.name)) }
        if request.isOvertaken, isTakenByAnotherItem(destination, movingFrom: path) {
            return refuse(with: .destinationTaken(destination))
        }
        do {
            try await saveOpenDocuments(beforeChanging: request.itemsToSaveFirst) // Whether another is in the way is known with the links.
            await saveDocumentsOfOtherWindows()
            // The item's PDFs of other windows too. One that cannot be saved does not hold up the move: its window keeps it.
            try? await saveEditsInEveryWindow(of: [path])
            guard isVaultOpen(fileOperations) else { return refuseMoveInClosedVault(of: path) }
            let plan = try await linkPlan(for: request, through: fileOperations)
            if plan.hasNameThatBreaksWikilinks { return refuseNameThatBreaksWikilinks(movingFrom: path, to: destination) }
            guard isVaultOpen(fileOperations) else { return refuseMoveInClosedVault(of: path) }
            // Another move may have asked its question while this one was being planned.
            if linkUpdateQuestions.queueBehindCurrent(request) { return .queued }
            let asksAboutLinks = plan.changedLinkCount > 0 && !vaultSettings.updatesLinksAutomatically
            if asksAboutLinks, !vaultLeaving.isUnderWay {
                let question = PendingMove(request: request, plan: plan, fileOperations: fileOperations)
                if let ask { ask(question) } else { linkUpdateQuestions.current = question }
                return .awaitingAnswer
            }
            let outcome = await workUnderWay.changingFiles(in: folderAccess) {
                await completeMove(request, plan: plan, updatesLinks: true, through: fileOperations)
            }
            // The question would have gone with the vault, and the typed name with it.
            if asksAboutLinks, outcome == .moved {
                vaultLeaving.notice = MoveMessages.linksUpdatedUnasked(renaming: path, to: destination, inVaultNamed: title)
            }
            return outcome
        } catch {
            return refuse(for: error)
        }
    }

    private func refuse(with refusal: FileMoveRefusal) -> FileMoveOutcome {
        errorMessage = refusal.message
        return .refused(refusal)
    }

    private func refuse(for error: any Error) -> FileMoveOutcome {
        errorMessage.report(error)
        return .refused(.failed(message: error.messageForPerson))
    }

    /// Nothing has moved yet, so no link is broken.
    private func refuseNameThatBreaksWikilinks(movingFrom path: VaultPath, to destination: VaultPath) -> FileMoveOutcome {
        return refuse(with: .nameBreaksWikilinks(newName: destination.name, movedName: path.name))
    }

    /// What `resolve(_:updatesLinks:alwaysUpdates:asking:)` does with the answer.
    func carryOutAnswer(to question: PendingMove, updatesLinks: Bool, alwaysUpdates: Bool, asking ask: ((PendingMove) -> Void)?) async {
        await linkUpdateQuestions.answering(question) {
            if alwaysUpdates { await updateLinksAutomaticallyFromNowOn() }
            // Written on a PDF in another window while the question was open; one that cannot be saved is as in `planAndCompleteMove`.
            if isVaultOpen(question.fileOperations) { try? await saveEditsInEveryWindow(of: [question.path]) }
            let outcome = await vaultChangesInTurn.inTurn {
                await workUnderWay.changingFiles(in: folderAccess) { await completeAnsweredMove(question, updatesLinks: updatesLinks) }
            }
            linkUpdateQuestions.record(outcome, ofMoveOf: question.path)
            guard isVaultOpen(question.fileOperations) else { return } // The moves queued behind it name paths of that vault.
            await makeMovesQueued(behind: question, asking: ask)
        }
    }

    private func updateLinksAutomaticallyFromNowOn() async {
        var settings = vaultSettings
        settings.updatesLinksAutomatically = true
        await updateVaultSettings(settings)
    }

    /// One that needs its own question asks it, and the rest queue behind that one.
    private func makeMovesQueued(behind question: PendingMove, asking ask: ((PendingMove) -> Void)?) async {
        for request in question.queuedMoves.removeAll() {
            let outcome = await planMove(request, asking: ask)
            // A move that asks its own question is answered by a later `resolve`.
            if outcome != .awaitingAnswer && outcome != .queued { linkUpdateQuestions.record(outcome, ofMoveOf: request.askedPath) }
        }
    }

    private func completeAnsweredMove(_ pendingMove: PendingMove, updatesLinks: Bool) async -> FileMoveOutcome {
        let request = pendingMove.request
        var plan = pendingMove.plan
        guard !request.isItemDeleted else { return refuse(with: .itemDeleted(movedName: request.path.name)) }
        // Something moved in another window while the question was open: the notes may have other text, and other places.
        if request.isOvertaken, isVaultOpen(pendingMove.fileOperations) {
            do {
                plan = try await linkPlan(for: request, through: pendingMove.fileOperations)
            } catch {
                return refuse(for: error)
            }
        }
        return await completeMove(request, plan: plan, updatesLinks: updatesLinks, through: pendingMove.fileOperations)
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
