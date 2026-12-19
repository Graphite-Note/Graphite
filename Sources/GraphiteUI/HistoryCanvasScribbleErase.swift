/**
 * File: HistoryCanvasScribbleErase.swift
 * --------------------------------------
 * Layer: UI
 * Description: Scribble to Erase on Graphite's canvases: a scribble just drawn over ink takes the ink away with it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */
#if canImport(UIKit)
import UIKit
import PencilKit
import GraphiteApple

extension HistoryCanvasView {
    /// The drawing without a scribble just drawn over ink and the strokes it covers
    /// (`PencilScribbleErase`), shown at once and felt on Apple Pencil Pro; nil when the stroke
    /// is no such scribble or Scribble to Erase is off. Asked as the canvas reports a stroke,
    /// before a shape is looked for in it, so the erase is the stroke's one step of the history.
    func drawingErasingScribble(_ reportedDrawing: PKDrawing) -> PKDrawing? {
        guard ScribbleErasePreference.isOn(), let scribbleBounds = reportedDrawing.strokes.last?.renderBounds,
              let erasedDrawing = PencilScribbleErase.drawingErasingScribble(in: reportedDrawing, previousDrawing: recordedDrawing,
                                                                             screenPointsPerDrawingPoint: screenPointsPerDrawingPoint) else { return nil }
        showReplacingStrokeJustDrawn(erasedDrawing)
        shapeHaptics.play(.scribbleErased, at: CGPoint(x: scribbleBounds.midX * zoomScale, y: scribbleBounds.midY * zoomScale))
        return erasedDrawing
    }
}
#endif
