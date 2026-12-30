/**
 * File: DrawingBeingEdited.swift
 * ------------------------------
 * Layer: UI
 * Description: The drawing in a window's full-screen editor, and the text its note had when a new one was begun.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import Foundation
import CoreGraphics
import Observation

@MainActor @Observable
final class DrawingBeingEdited {
    /// What the editor on screen was opened with; nil while none is.
    var request: DrawingEditorRequest? {
        didSet {
            guard let request, request.id != oldValue?.id else { return }
            zoomsFromSource = sourceFrame != nil && !GraphiteMotion.isReduced
        }
    }
    /// Whether the editor on screen grew out of the drawing's place. Set once as it opens and left alone while it is
    /// open: a change of Reduce Motion must not give the editor another identity, which would lose its new strokes.
    @ObservationIgnored private(set) var zoomsFromSource = false
    /// Where the drawing is drawn in its note, in the window, for the editor to grow out of and return into. It stays
    /// after the editor closes, as the way back needs it; nil for a drawing with no place on screen.
    var sourceFrame: CGRect?
    /// The note's text when the new drawing's editor opened, for placing its embed.
    @ObservationIgnored private var newDrawingsNote: (requestIdentifier: UUID, text: String)?

    /// Opens the editor for a new drawing that goes into a note with `noteText`.
    func beginNew(_ request: DrawingEditorRequest, inNoteWith noteText: String) {
        newDrawingsNote = (request.id, noteText)
        sourceFrame = nil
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
