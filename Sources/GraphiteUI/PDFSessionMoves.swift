/**
 * File: PDFSessionMoves.swift
 * ---------------------------
 * Layer: UI
 * Description: An open PDF whose file is moved or renamed: its saves wait for the move, and it goes on at the new place.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

extension PDFSession {
    /// Whether the session can go on at the PDF's new place (`followFile(to:)`). One being saved is still writing at the old
    /// one, and one in conflict has edits made on another version than the file that moved.
    var canFollowFile: Bool { !isSaving && !hasExternalConflict }

    /// Keeps the PDF from being saved until the move is over.
    /// - Returns: The save that began before, so the file moves with it.
    func holdSaves(by hold: SavesHeldDuringMove) -> Task<Void, Error>? {
        moveHold = hold
        return runningSave
    }

    func releaseSaves(heldBy hold: SavesHeldDuringMove) {
        guard moveHold === hold else { return }
        moveHold = nil
        if errorMessage == Self.stillMovingMessage { errorMessage = nil }
        if hasUnsavedChanges { scheduleAutosave() }
        lookAtFileReportedDuringSave()
    }

    /// As for a note (`MarkdownSession.waitForMove(holding:)`).
    func waitForMove(holding hold: SavesHeldDuringMove) async throws {
        guard await hold.waitForRelease(within: Self.longestWaitForMove) else {
            errorMessage = Self.stillMovingMessage
            throw GraphiteError.unavailable(Self.stillMovingMessage)
        }
    }

    private static let longestWaitForMove = Duration.seconds(30)
    private static let stillMovingMessage = "This PDF is still being moved, so it cannot be saved yet. What you changed is kept, "
        + "and is saved once the move ends."
}
