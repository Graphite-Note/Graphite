/**
 * File: CanvasSessionMoves.swift
 * ------------------------------
 * Layer: UI
 * Description: An open canvas goes on after something it shows, or its own file, was moved or renamed, with its undo history.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

extension CanvasSession {
    /// Keeps this canvas from being saved while a move may write new paths into its file. Saved meanwhile, the file was another
    /// than the one the move had read, and its cards kept the old path.
    func holdSaves(clock: any ApplicationClock) -> SavesHeldDuringMove {
        let hold = SavesHeldDuringMove(sessions: [], clock: clock)
        moveHold = hold
        return hold
    }

    /// Holds the saves of `canvases`, one hold for each board: what the move wrote is taken in for all its windows at once,
    /// and the save after it would otherwise wait for a window whose turn comes later.
    static func holdSaves(of canvases: [CanvasSession], clock: any ApplicationClock) -> [(canvas: CanvasSession, hold: SavesHeldDuringMove)] {
        var holds: [String: SavesHeldDuringMove] = [:]
        return canvases.map { canvas in
            let hold = holds[canvas.fileKey] ?? canvas.holdSaves(clock: clock)
            canvas.moveHold = hold
            holds[canvas.fileKey] = hold
            return (canvas, hold)
        }
    }

    /// What a move holds the board's saves by. A window that opened the canvas since, or whose vault is another folder, is not
    /// held itself, and what it saved went into the middle of the move.
    var moveHoldOfAnyWindow: SavesHeldDuringMove? { sessionsOfBoard.lazy.compactMap(\.moveHold).first }

    func releaseSaves(heldBy hold: SavesHeldDuringMove) {
        for session in sessionsOfBoard {
            if session.moveHold === hold { session.moveHold = nil }
            if session.errorMessage == Self.stillMovingMessage { session.errorMessage = nil }
        }
        hold.release()
    }

    /// With nothing to save there is nothing to wait for.
    func waitForSavesAndMoves() async throws {
        await waitForSavesInFlight()
        while hasUnsavedChanges, let hold = moveHoldOfAnyWindow {
            try await waitForMove(holding: hold)
            commitTextEdit()
            await waitForSavesInFlight()
        }
    }

    /// As for a note (`MarkdownSession.waitForMove(holding:)`).
    private func waitForMove(holding hold: SavesHeldDuringMove) async throws {
        await keepUnsavedEditsInDraft()
        guard await hold.waitForRelease(within: SavesHeldDuringMove.longestWaitOfSave) else {
            errorMessage = Self.stillMovingMessage
            throw GraphiteError.unavailable(Self.stillMovingMessage)
        }
    }

    private static let stillMovingMessage = "Something this canvas may show is still being moved, so the canvas cannot be saved yet. "
        + "What you changed is kept, and is saved once the move ends."

    /// Takes in what a move made in Graphite wrote into this file. What was changed on the board meanwhile stays and is
    /// saved, and every undo step stays usable, with the new paths in what it brings back.
    /// - Parameters:
    ///   - hold: What the move holds this canvas's saves by. They go on once the new paths are here.
    ///   - isFolder: Whether the item is a folder.
    ///   - isOldNameFree: Whether no file has the item's old name any more.
    ///   - isNewNameUnique: Whether no other file has its new one.
    func takeInMove(of oldPath: VaultPath, to newPath: VaultPath, heldBy hold: SavesHeldDuringMove? = nil,
                    isFolder: Bool = false, isOldNameFree: Bool = false, isNewNameUnique: Bool = false) async {
        guard moveHold == nil || moveHold === hold else { return } // Another move is writing now, and calls this once it is done.
        defer { if let hold { releaseSaves(heldBy: hold) } }
        // An edit made during the move is saved when typing pauses, which may be while the file is read.
        for _ in 0..<3 {
            await waitForSavesInFlight()
            let revisionBeforeRead = revision
            guard let snapshot = try? await store.read(path, maximumBytes: CanvasFile.maximumSourceBytes) else { break } // Said by the check below.
            guard !isSaving, revision == revisionBeforeRead else { continue }
            // Most moves are none of this board's business, and reading a large one twice took a moment in which nothing moved.
            if snapshot.revision == revision, !hasUnsavedChanges, !undoManager.canUndo, !undoManager.canRedo { return }
            commitTextEdit()
            let names = CanvasLinkUpdate.NamesAfterMove(canvasPath: path, isFolder: isFolder, isOldNameFree: isOldNameFree,
                                                        isNewNameUnique: isNewNameUnique)
            // Damaged: for the check below, too.
            guard let update = try? linkUpdate(byMoving: oldPath, to: newPath, names: names, writtenIn: snapshot) else { break } // see above
            takeIn(update, writtenIn: snapshot)
            // A save that ran as the file moved was refused.
            if hasExternalConflict {
                hasExternalConflict = false
                errorMessage = nil
            }
            if let hold { releaseSaves(heldBy: hold) }
            try? await save() // A failure shows in the banner, and the draft keeps the edits.
            return
        }
        if let hold { releaseSaves(heldBy: hold) }
        await checkExternalChange()
    }

    /// What the move changed in the file. Nil when the file has other changes too, or what is open is no longer the text it was
    /// made from.
    private func linkUpdate(byMoving oldPath: VaultPath, to newPath: VaultPath, names: CanvasLinkUpdate.NamesAfterMove,
                            writtenIn snapshot: FileSnapshot) throws -> CanvasLinkUpdate? {
        guard FileRevision.of(savedData) == revision else { return nil }
        let savedFile = file.data == savedData ? file : try CanvasFile(data: savedData)
        let writtenFile = snapshot.data == savedData ? savedFile : try CanvasFile(data: snapshot.data)
        return CanvasLinkUpdate(turning: savedFile, into: writtenFile, byMoving: oldPath, to: newPath, names: names)
    }
}
