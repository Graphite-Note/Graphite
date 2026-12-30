/**
 * File: CanvasSessionOneBoard.swift
 * ---------------------------------
 * Layer: UI
 * Description: The windows that show one canvas are one board: how a window joins it, how all go on when the file is moved
 *              or renamed, and how two boards found to be of one file become one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

extension CanvasSession {
    /// The board's session in every window, this one first.
    var sessionsOfBoard: [CanvasSession] { [self] + siblings }

    /// Open in another window already: this one shows the board as it is there, edits not saved yet included. What this one
    /// read may be older, as a save there ended meanwhile, or newer; the file says which (`WorkspaceModel.openCanvasSession`).
    func join(_ openSession: CanvasSession) {
        openSession.takeInTyping()
        showBoard(of: openSession)
    }

    private func takeInTyping() {
        commitTextEdit()
        bringInTypingOfOtherWindows()
    }

    /// The canvas's file is now at `newPath`: the board goes on there, with its undo history and what is being typed, in every
    /// window. One of a window whose vault does not hold the new place stays.
    func followFile(to newPath: VaultPath) {
        guard newPath != path else { return }
        guard let newLocation = try? newPath.url(in: store.root) else { return takeMovedFile(at: newPath, fileKey: fileKey) } // No place to share.
        let newFileKey = OpenCanvasFiles.key(for: newLocation), sessionsFollowing = sessionsOfBoard
        let boardThere = newFileKey == fileKey ? nil : openCanvases?.sessions(ofFile: newFileKey).first
        boardThere?.standApart(besideBoardOf: self)
        for session in sessionsFollowing {
            guard let pathInItsVault = session === self ? newPath : WorkspaceModel.vaultPath(for: newLocation, root: session.store.root) else { continue }
            session.takeMovedFile(at: pathInItsVault, fileKey: newFileKey)
        }
        guard let boardThere else { return }
        if boardThere.revision == revision, boardThere.becomeOneBoard(with: self, whereFileIs: revision) { return }
        Task { await boardThere.goBackToFileOrStayApart() }
    }

    // MARK: Two boards at one place

    /// A board already open where another one's file arrives is of that file too, opened under the new name before this window
    /// heard of it, or of a file that is gone. Until the file tells, it has a key and a draft of its own, so nothing of one
    /// reaches the other. Should the app end meanwhile, the next launch makes a copy from the draft, as from a note's
    /// (`MarkdownSession.parkDraft(beside:)`).
    private func standApart(besideBoardOf arrivingSession: CanvasSession) {
        takeInTyping()
        let keyOfItsOwn = "apart " + UUID().uuidString, parkedName = "\(path.stem) unsaved \(UUID().uuidString.prefix(8)).canvas"
        for session in sessionsOfBoard {
            let fileKeyLeft = session.fileKey
            session.takeMovedFile(at: session.path, fileKey: keyOfItsOwn)
            session.fileKeyLeft = fileKeyLeft
            guard let parkedPath = try? session.path.parent.appending(parkedName) else { continue } // Cannot be named there: it stays.
            // The arriving board's draft has taken the place of this one's, which is written anew.
            if arrivingSession.draftChangeVersion == nil { session.draftKeeper?.moveDraft(to: parkedPath) } else { session.draftChangeVersion = nil }
            session.draftKeeper = session.draftKeeper?.following(to: parkedPath)
        }
    }

    /// Reads which board the file holds. This one goes back to it, unless it has edits made over another file.
    private func goBackToFileOrStayApart() async {
        for _ in 0..<Self.maximumLooksAtFile {
            guard let fileKeyLeft else { return } // It went on elsewhere, or back.
            guard let boardOfFile = openCanvases?.sessions(ofFile: fileKeyLeft).first else { break }
            if let hold = moveHoldOfAnyWindow ?? boardOfFile.moveHoldOfAnyWindow {
                guard await hold.waitForRelease(within: SavesHeldDuringMove.longestWaitOfSave) else { break }
            }
            await waitForSavesInFlight()
            await boardOfFile.waitForSavesInFlight()
            guard let snapshot = try? await store.read(path, maximumBytes: CanvasFile.maximumSourceBytes) else { break } // Said by the check below.
            guard self.fileKeyLeft == fileKeyLeft, boardOfFile.fileKey == fileKeyLeft,
                  !(sessionsOfBoard + boardOfFile.sessionsOfBoard).contains(where: \.isSaving) else { continue }
            guard !hasUnsavedChanges || snapshot.revision == revision else { break }
            if becomeOneBoard(with: boardOfFile, whereFileIs: snapshot.revision) { return await checkExternalChange() }
            // Both were edited: these edits go into the file, and those of the other board are asked about.
            guard (try? await save()) != nil else { break } // The banner says why.
        }
        await keepUnsavedEditsInDraft()
        await checkExternalChange()
    }

    private static let maximumLooksAtFile = 5

    /// Standing apart, the board now shows what the file holds and has no edits: it is one with the board of the file again.
    func goBackToFile(asReadIn snapshot: FileSnapshot) {
        guard let fileKeyLeft else { return }
        if let boardOfFile = openCanvases?.sessions(ofFile: fileKeyLeft).first {
            _ = becomeOneBoard(with: boardOfFile, whereFileIs: snapshot.revision) // Never refused: there are no edits here.
        } else {
            for session in sessionsOfBoard { session.takeBackFileKey() }
        }
    }

    /// Makes this board, which stands apart, and that of the file one. It shows the edits not saved yet, or the version the
    /// file has.
    /// - Returns: False where both have edits, neither of which can be given up; both are then as they were.
    private func becomeOneBoard(with boardOfFile: CanvasSession, whereFileIs revisionOfFile: FileRevision) -> Bool {
        takeInTyping()
        boardOfFile.takeInTyping()
        let isEditedHere = hasUnsavedChanges, isEditedThere = boardOfFile.hasUnsavedChanges
        guard !isEditedHere || !isEditedThere else { return false }
        let sessionsHere = sessionsOfBoard, sessionsThere = boardOfFile.sessionsOfBoard
        for session in sessionsHere { session.takeBackFileKey() }
        // The same bytes: each window keeps its undo steps, which fit them.
        guard isEditedHere || isEditedThere || revision != boardOfFile.revision else { return true }
        let isShownHere = isEditedHere || !isEditedThere && revision == revisionOfFile
        for session in isShownHere ? sessionsThere : sessionsHere { session.showBoard(of: isShownHere ? self : boardOfFile) }
        return true
    }

    private func takeBackFileKey() {
        guard let fileKeyLeft else { return }
        takeMovedFile(at: path, fileKey: fileKeyLeft)
        self.fileKeyLeft = nil
        if draftChangeVersion != nil { draftKeeper?.moveDraft(to: path) }
        draftKeeper = draftKeeper?.following(to: path)
    }
}
