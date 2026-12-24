/**
 * File: PDFAnnotationCoordinatorArrivedVersion.swift
 * --------------------------------------------------
 * Layer: UI
 * Description: A PDF's canvases while another device's version of the PDF arrives: whether ink is in hand on them, and the
 *              ink they show that goes on the pages taken.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

#if canImport(UIKit)
import PDFKit
import PencilKit
import GraphiteApple

extension PDFAnnotationCoordinator: PDFInkView {
    /// A view kept for its hidden tab has none: the system ended its touches as it left the screen.
    var hasInkInHand: Bool {
        !isDetached && !isParked && canvasesByPage.values.contains { canvas in canvas.hasInkInHand }
    }

    func takeInkNotYetRecorded() -> [PDFInkNotYetRecorded] {
        guard !isDetached else { return [] }
        return canvasesByPage.values.compactMap { canvas in
            guard canvas.mayHoldUnrecordedInk, !canvas.isRestoringStoredInk, let page = canvas.page,
                  editingCanvas(for: page) === canvas,
                  // Every stroke is compared: more than the last one may have been drawn or erased since.
                  let change = PencilDrawingChange(from: canvas.recordedDrawing, to: canvas.drawing) else { return nil }
            let recordedDrawing = canvas.recordedDrawing
            canvas.recordedDrawing = canvas.drawing
            canvas.mayHoldUnrecordedInk = false
            return PDFInkNotYetRecorded(page: page, change: change, overlaySize: canvas.drawingSize) { [weak self] in
                // Let go of as the pages were shown again, a canvas records nothing.
                guard let self, editingCanvas(for: page) === canvas else { return false }
                canvas.recordedDrawing = recordedDrawing
                canvas.mayHoldUnrecordedInk = true
                recordUnrecordedInk(of: canvas)
                return true
            }
        }
    }

    /// Ink ended, or may have: the version held back for it is taken once PencilKit has ended the use of the tool, which it
    /// reports in the same turn or the next. The session outlives a view that is going away.
    func takeVersionWaitingForInkOnTheNextTurn() {
        guard session.versionWaitingForInk.version != nil else { return }
        Task { @MainActor [session] in session.takeVersionWaitingForInk() }
    }

    /// Whether a change a canvas reported waits for the version held back, to be recorded on the page that version brings:
    /// recorded here, it would be an edit of this device, and the two versions a conflict. The stroke becomes its shape now,
    /// which is asked once.
    func waitsForTheVersionHeldBack(_ canvas: PDFPageCanvasView) -> Bool {
        guard session.versionWaitingForInk.version != nil else { return false }
        canvas.reportedDrawingHeldBack = canvas.drawingAfterShapeRecognition(shapeToolIsOn: drawsShapes)
        takeVersionWaitingForInkOnTheNextTurn()
        return true
    }
}

extension PDFPageCanvasView {
    /// How long an ended stroke may take to arrive; one that never does holds nothing back longer.
    private static let strokeArrivalSeconds: TimeInterval = 1

    /// Whether a stroke, a pass of the eraser, a drag of the lasso's selection or of a held shape is under way, a stroke that
    /// ended is still to arrive, or strokes drawn while the page's stored ink is read wait to go after it.
    var hasInkInHand: Bool {
        if hasStrokeUnderWay || awaitsArrivingStroke || isDraggingInkSelection || holdsInkForErasingPass
            || (isRestoringStoredInk && !drawing.strokes.isEmpty) { return true }
        // The health check ends a held shape whose touch was lost, on the pages on screen.
        if isDraggingHeldShape, window != nil { return true }
        // A stroke of a touch that another recognizer handed PencilKit counts for ten seconds by its report alone.
        if toolUseBeginTime != nil, PencilActivity.isPencilTouching(at: PencilActivity.now) { return true }
        guard let strokeExpectedSince else { return false }
        return PencilActivity.now - strokeExpectedSince < Self.strokeArrivalSeconds
    }
}
#endif
