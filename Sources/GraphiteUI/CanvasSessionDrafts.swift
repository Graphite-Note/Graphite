/**
 * File: CanvasSessionDrafts.swift
 * -------------------------------
 * Layer: UI
 * Description: A canvas's edits kept in a draft outside the vault while they cannot reach the file.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

extension CanvasSession {
    /// Writes the canvas as edited to the draft outside the vault, as a note does.
    /// - Returns: Whether the edits are safe: saved in the file or in the draft.
    @discardableResult
    func keepUnsavedEditsInDraft() async -> Bool {
        commitTextEdit()
        guard hasUnsavedChanges else { return true }
        guard let draftKeeper else { return false }
        // A canvas has one draft for all its windows: the choice made in another one may have removed what was kept from here.
        if draftChangeVersion == changeVersion, await draftKeeper.storedDraft()?.contents == file.data { return true }
        let versionToKeep = changeVersion
        guard await draftKeeper.keep(file.data, madeOver: revision) else { return false }
        markDraftKept(isComplete: changeVersion == versionToKeep)
        // Saved while the draft was written, as for a note.
        if !hasUnsavedChanges { discardDraft() }
        return true
    }

    /// Shows the edits an ended app could not save, as `MarkdownSession.restore` does.
    /// - Returns: Whether the canvas now shows the draft's edits.
    func restore(_ draft: UnsavedDocumentDraft) -> Bool {
        guard !hasUnsavedChanges, let draftFile = try? CanvasFile(data: draft.contents) /* A damaged draft restores nothing and stays on disk. */ else { return false }
        guard draft.contents != savedData else {
            draftKeeper?.remove()
            return false
        }
        let isFileNewer = draft.baseRevision != revision
        takeDraft(draftFile, madeOver: draft.baseRevision)
        markDraftKept(isComplete: true)
        if isFileNewer { showConflict() } else { scheduleAutosave() }
        return true
    }

    /// The draft is that of every window that has the canvas open, as their edits are the same: the last one to save them
    /// removes it, also once the window that kept them is closed.
    /// - Parameter isComplete: False when an edit came while the draft was written.
    private func markDraftKept(isComplete: Bool) {
        for session in sessionsOfBoard { session.draftChangeVersion = isComplete ? session.changeVersion : session.changeVersion - 1 }
    }

    func discardDraft() {
        for session in sessionsOfBoard where session.draftChangeVersion != nil {
            session.draftKeeper?.remove()
            session.draftChangeVersion = nil
        }
    }
}
