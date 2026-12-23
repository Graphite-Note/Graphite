/**
 * File: HistoryCanvasScribbleErase.swift
 * --------------------------------------
 * Layer: UI
 * Description: Scribble to Erase on Graphite's canvases: a scribble just drawn over ink takes the ink away with it; and the
 *              drawing a stroke just drawn is compared with.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */
#if canImport(UIKit)
import UIKit
import PencilKit
import GraphiteApple

extension HistoryCanvasView {
    /// The drawing a report is compared with to find the stroke just drawn. While reports are held back it is the last one:
    /// the next stroke becomes its shape too, though the history does not know the one before it.
    var drawingBeforeReport: PKDrawing { reportedDrawingHeldBack ?? recordedDrawing }

    /// The drawing without a scribble just drawn over ink and the strokes it covers
    /// (`PencilScribbleErase`), shown at once and felt on Apple Pencil Pro; nil when the stroke
    /// is no such scribble or Scribble to Erase is off. Asked as the canvas reports a stroke,
    /// before a shape is looked for in it, so the erase is the stroke's one step of the history.
    func drawingErasingScribble(_ reportedDrawing: PKDrawing) -> PKDrawing? {
        guard ScribbleErasePreference.isOn(), let scribbleBounds = reportedDrawing.strokes.last?.renderBounds,
              let erasedDrawing = PencilScribbleErase.drawingErasingScribble(in: reportedDrawing, previousDrawing: drawingBeforeReport,
                                                                             screenPointsPerDrawingPoint: screenPointsPerDrawingPoint) else { return nil }
        showReplacingStrokeJustDrawn(erasedDrawing)
        shapeHaptics.play(.scribbleErased, at: CGPoint(x: scribbleBounds.midX * zoomScale, y: scribbleBounds.midY * zoomScale))
        return erasedDrawing
    }
}
#endif
