/**
 * File: WorkspaceNewNoteFromTemplate.swift
 * ----------------------------------------
 * Layer: UI
 * Description: A new note made from a template: the note is created and opened, and the template is inserted in it as
 *              Obsidian's Insert template does.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Asks the window to open the list of note templates whose choice makes a new note (`newNoteFromTemplateRequestCount`).
    func requestNewNoteFromTemplate() {
        newNoteFromTemplateRequestCount += 1
    }

    /// Makes a note in the vault's folder for new notes, named as a new note is ("Untitled"), opens it and fills it from `template`.
    /// The note opens at its top, the cursor at the start of its text (`TemplateInsertion.placingCursorAtTextStart`).
    func createNote(fromTemplate template: VaultPath) async {
        let noteInFront = markdownSession?.path
        await createNote(named: CreationKind.note.untitledName)
        // The note could not be made or opened when the same note is still in front; the reason is already shown, and
        // the template must not go into that note.
        guard let session = markdownSession, session.path != noteInFront else { return }
        await insertTemplate(template, into: session, placesCursorAtTextStart: true)
    }
}
