/**
 * File: DrawingBeingEdited.swift
 * ------------------------------
 * Layer: UI
 * Description: The drawing in a window's full-screen editor, and the text its note had when a new one was begun.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import Observation

@MainActor @Observable
final class DrawingBeingEdited {
    /// What the editor on screen was opened with; nil while none is.
    var request: DrawingEditorRequest?
    /// The note's text when the new drawing's editor opened, for placing its embed.
    @ObservationIgnored private var newDrawingsNote: (requestIdentifier: UUID, text: String)?

    /// Opens the editor for a new drawing that goes into a note with `noteText`.
    func beginNew(_ request: DrawingEditorRequest, inNoteWith noteText: String) {
        newDrawingsNote = (request.id, noteText)
        self.request = request
    }

    /// The note's text as the editor of `request` opened; nil for a drawing not begun here, as one recovered from its draft.
    func noteTextAtStart(of request: DrawingEditorRequest) -> String? {
        newDrawingsNote?.requestIdentifier == request.id ? newDrawingsNote?.text : nil
    }

    /// The drawing is saved, so its embed is placed no more.
    func forgetNoteText(of request: DrawingEditorRequest) {
        if newDrawingsNote?.requestIdentifier == request.id { newDrawingsNote = nil }
    }
}
