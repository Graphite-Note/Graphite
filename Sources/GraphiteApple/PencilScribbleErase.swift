/**
 * File: PencilScribbleErase.swift
 * -------------------------------
 * Layer: Apple
 * Description: Scribble to Erase on a PencilKit drawing: a scribble just drawn over strokes takes them away with it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */
import Foundation
import PencilKit
import GraphiteCore

/// Scribble to Erase on a PencilKit drawing: a stroke just drawn that is a scribble
/// (`ScribbleEraseRecognizer`) erases the strokes it covers for the most part, and goes itself.
public enum PencilScribbleErase {
    /// The drawing without its last stroke and the strokes that stroke covers, when it is the
    /// one stroke `drawing` adds after `previousDrawing`'s, drawn with an ink other than the
    /// highlighter, a scribble at `screenPointsPerDrawingPoint`, over at least one stroke.
    /// Nil otherwise, and the stroke stays as drawn. The other strokes keep their order.
    public static func drawingErasingScribble(in drawing: PKDrawing, previousDrawing: PKDrawing,
                                              screenPointsPerDrawingPoint: CGFloat) -> PKDrawing? {
        // The stroke alone tells whether it is a scribble: an ordinary stroke costs the same on a full page as on an empty one.
        let strokes = drawing.strokes
        guard screenPointsPerDrawingPoint > 0, let scribble = strokes.last, scribble.ink.inkType != .marker else { return nil }
        let sampleDistance = ScribbleEraseRecognizer.sampleSpacingOnScreen / screenPointsPerDrawingPoint
        guard let area = ScribbleEraseRecognizer.scribbleArea(strokePoints: points(of: scribble, every: sampleDistance),
                                                              screenPointsPerDrawingPoint: screenPointsPerDrawingPoint),
              PencilDrawingChange(appendingLastStrokeOf: drawing, to: previousDrawing) != nil else { return nil }
        let reach = area.bounds.insetBy(dx: -area.margin, dy: -area.margin)
        let earlierStrokes = strokes.dropLast()
        let keptStrokes = earlierStrokes.filter { stroke in
            guard stroke.renderBounds.intersects(reach) else { return true }
            let strokePoints = points(of: stroke, every: sampleDistance)
            return !area.coversMostOf(PencilStrokeSampler.visiblePoints(among: strokePoints, of: stroke))
        }
        guard keptStrokes.count < earlierStrokes.count else { return nil }
        return PKDrawing(strokes: keptStrokes)
    }

    /// The stroke's points every `distance` along it, in the drawing's coordinates, erased parts included.
    static func points(of stroke: PKStroke, every distance: CGFloat) -> [CGPoint] {
        stroke.path.interpolatedPoints(by: .distance(distance)).map { point in point.location.applying(stroke.transform) }
    }
}
