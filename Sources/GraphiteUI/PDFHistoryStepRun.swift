/**
 * File: PDFHistoryStepRun.swift
 * -----------------------------
 * Layer: UI
 * Description: Several changes of one object of a PDF page made in a row, as with an arrow key pressed again and again,
 *              kept as one step of the PDF's history.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import PencilKit

/// The one step of the history that a run of changes of the same object makes (`PDFSession.registerStep(named:joining:)`).
/// The first change registers it; each later one only changes where Redo goes. Undo takes the object back to where it was
/// before the first.
///
/// The changes of a run must be of one object known by its name, with no other change of the PDF between them: the first
/// change's undo finds the object by its name wherever the later ones took it. Ink has no name, so each change of a run of
/// ink replaces the ones before it by one from the drawing the run began with (`takeDrawingBefore`).
@MainActor
final class PDFHistoryStepRun {
    typealias Change = (PDFSession) throws -> Void

    private var undoFirst: Change?
    private var redoFirst: Change?
    private var redoLast: Change?
    private var isInHistory = false
    private var drawingBefore: PKDrawing?

    /// Takes one more change into the run. Returns whether the history has no step of the run yet and needs one.
    func add(undo: @escaping Change, redo: @escaping Change) -> Bool {
        if undoFirst == nil {
            undoFirst = undo
            redoFirst = redo
        } else {
            redoLast = redo
        }
        defer { isInHistory = true }
        return !isInHistory
    }

    /// The drawing the run began with, in place of `drawing`, the one before the change being made. What the run held is
    /// let go of: the change from that drawing says all of it. A change back to that very drawing leaves the run's step with
    /// nothing to do.
    func takeDrawingBefore(_ drawing: PKDrawing) -> PKDrawing {
        undoFirst = nil
        redoFirst = nil
        let before = drawingBefore ?? drawing
        drawingBefore = before
        return before
    }

    func undo(in session: PDFSession) throws {
        try undoFirst?(session)
    }

    /// Makes the first change and then the last: another application's object got the name the last one finds it by with the
    /// first.
    func redo(in session: PDFSession) throws {
        try redoFirst?(session)
        try redoLast?(session)
    }
}
