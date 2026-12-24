/**
 * File: PDFAnnotationCoordinatorHeldShapes.swift
 * ----------------------------------------------
 * Layer: UI
 * Description: A pen stroke held into its shape on a PDF page is added as a shape of the page, editable afterwards,
 *              instead of as ink; and the ink of an eraser's pass that may take such shapes is recorded with them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import PDFKit
import GraphiteCore
import GraphiteApple

extension PDFAnnotationCoordinator {
    /// Records what the object eraser's pass took of a canvas's ink, held back while it went (`PDFPageEraser`).
    func recordErasingPass(of canvas: PDFPageCanvasView) {
        guard canvas.delegate === self, canvas.changeSinceRecorded(to: canvas.drawing) != nil,
              !waitsForTheVersionHeldBack(canvas) else { return }
        canvas.recordsErasedInk = true
        recordDrawing(of: canvas)
    }

    /// Whether the shape a held stroke shows on the canvas's page is added as a shape of the page. Not while another
    /// device's version of the PDF waits for the ink: a shape added now would be an edit of this device, and the two
    /// versions a conflict (`waitsForTheVersionHeldBack`). Nor while Graphite records: a shape has no date to be replayed by.
    func canKeepApart(_ shape: RecognizedShape, from canvas: PDFPageCanvasView) -> Bool {
        PDFShape.holds(shape) && canvas.page != nil && !session.isProtected && session.versionWaitingForInk.version == nil
            && !session.isWritingRecorded
    }

    /// Adds the shape, given in the drawing's coordinates, over everything on the page, as one step ("Add Rectangle").
    /// False when it was not added, and the canvas keeps it as a stroke.
    func keepApart(_ shape: RecognizedShape, color: UIColor, width: CGFloat, from canvas: PDFPageCanvasView) -> Bool {
        guard canKeepApart(shape, from: canvas), let page = canvas.page else { return false }
        do {
            let coordinates = try PageCoordinates(cropBox: page.bounds(for: .cropBox), overlaySize: canvas.drawingSize)
            guard let pageShape = PDFShape(held: shape, coordinates: coordinates, color: PencilStrokeSampler.color(ofInkColored: color),
                                           width: width) else { return false }
            try session.addShape(pageShape, on: page)
        } catch {
            session.errorMessage.report(error)
            return false
        }
        // PencilKit's stroke was discarded, so none is to come.
        canvas.strokeExpectedSince = nil
        applyHeldStoredInkOnTheNextTurn(on: canvas)
        return true
    }
}
#endif
