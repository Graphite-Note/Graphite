/**
 * File: MarkdownSessionFileChanges.swift
 * --------------------------------------
 * Layer: UI
 * Description: What a note's session does when its file was written elsewhere while a save ran, or by Graphite itself.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

extension MarkdownSession {
    /// Lets go of a save that has ended. A file reported meanwhile is looked at then, from every place that shows the note.
    func end(_ save: Task<Void, Error>) {
        if activeSave == save { activeSave = nil }
        guard wasFileReportedDuringSave else { return }
        wasFileReportedDuringSave = false
        Task { for session in [self] + siblings { await session.checkExternalChange() } }
    }

    /// A plugin of this window, or a rename that updated the note's links, wrote its file, usually from the text shown a
    /// moment ago: characters typed since stay with that change instead of ending in a question about two versions,
    /// unless both changed the same place.
    /// - Parameter settlesRefusedSave: Whether a conflict there already is taken for a save that write refused, as one is
    ///   that began while a rename went through many notes. A conflict from before stays the person's to settle.
    func takeInWriteMadeByGraphite(settlesRefusedSave: Bool = false) async {
        // Asked in one pane or window, the question can be unknown to the others until they look at the file.
        let keepsTypedText = settlesRefusedSave || !([self] + siblings).contains(where: \.hasExternalConflict)
        // A save started just before or meanwhile ends first: the check leaves the note alone while one runs.
        for _ in 0..<3 {
            try? await waitForSavesInFlight() // One the plugin's write came before is refused, and made again by the check.
            await checkExternalChange(keepsTypedText: keepsTypedText)
            guard ([self] + siblings).contains(where: \.isSaving) else { break }
        }
        showTextFromElsewhere?()
    }
}
