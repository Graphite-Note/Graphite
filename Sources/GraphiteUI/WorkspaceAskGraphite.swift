/**
 * File: WorkspaceAskGraphite.swift
 * --------------------------------
 * Layer: UI
 * Description: What a window's vault does for Ask Graphite: the index a question is answered from, and opening the note of an
 *              answer.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import GraphiteApple
import GraphiteCore

extension WorkspaceModel {
    func makeAskGraphite() -> AskGraphite {
        AskGraphite(answerer: { [weak self] in
            // Before the vault's first scan ended the index has too few of its notes to say that none has the answer.
            guard let self, isIndexUsable, let index else { return nil }
            return VaultAnswerer(notes: index.answerNotes, model: processServices.answerModel, languages: .system)
        })
    }

    /// Opens the note of an answer at the heading the passage stands under.
    func openPassage(_ passage: NotePassage) {
        Task { await open(passage.path, atFragment: passage.headings.last) }
    }
}
