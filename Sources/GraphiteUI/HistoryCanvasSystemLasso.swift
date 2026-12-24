/**
 * File: HistoryCanvasSystemLasso.swift
 * ------------------------------------
 * Layer: UI
 * Description: What a canvas does about PencilKit's own lasso: ends its selection before the drawing changes under it, and
 *              holds a pen in its place while one of Graphite's tools is in use.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */
#if canImport(UIKit)
import PencilKit

/// PencilKit's own lasso on the canvas.
extension HistoryCanvasView {
    /// Whether one of Graphite's own tools, or arranging pictures, has the canvas in place of PencilKit's drawing.
    var usesGraphiteTool: Bool { isDrawingSuspended || selectsInk || pointsWithLaser || placesTextBoxes || marksText || laysTape }

    /// Whether Graphite's lasso takes no touches though it is chosen, as while a drawing's writing is replayed.
    @objc var refusesTools: Bool { false }

    /// PencilKit's own lasso goes on taking the touches while drawing is off, so a canvas holds a pen instead of it:
    /// with the palette on its lasso, Select Ink looked chosen and PencilKit's lasso still selected.
    static let toolWhileGraphitesIsInUse = PKInkingTool(.pen)

    /// PencilKit keeps lasso-selected strokes in a view of their own, which would go on
    /// showing them where they were when the drawing changes under it. Changing the tool
    /// ends the selection.
    func endLassoSelection() {
        guard let lassoTool = tool as? PKLassoTool else { return }
        tool = PKInkingTool(.pen)
        tool = lassoTool
    }
}
#endif
