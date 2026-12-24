/**
 * File: PDFTape.swift
 * -------------------
 * Layer: Apple
 * Description: Tape on a PDF page: an opaque strip laid over part of it to hide an answer or a label. It is an ordinary
 *              filled `/Square`, or a thick `/Line` for a slanted strip, that carries Graphite's tape key, so other
 *              applications draw it covering.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import Foundation
import CoreGraphics
import PDFKit
import GraphiteCore

/// Tape is a shape that carries `PDFPageManager.tapeKey`: it is moved, resized, stacked, undone and deleted as every
/// shape is. Whether a strip is uncovered is how a page is looked at, never part of the file (`PDFTapeCovering`).
public extension PDFShape {
    /// The colour of tape until another is chosen, near the masking tape it is named after.
    static let defaultTapeColor = PDFTextColor(red: 242 / 255, green: 200 / 255, blue: 121 / 255)
    /// The least width and height of a strip laid by a drag, in page points: a line of text, so a drag straight along a
    /// line covers it.
    static let thinnestTape: CGFloat = 16
    /// A drag shorter than this, in page points, lays no tape: it was a tap.
    static let shortestTapeDrag: CGFloat = 4
    /// How far a strip may lean, in points over its length, and still be a rectangle rather than a slanted line.
    private static let levelTolerance: CGFloat = 0.5

    /// The strip a drag from `start` to `end` lays: the box between them, at least `thinnestTape` wide and high, grown
    /// evenly about the drag where it is thinner. After a tap it has no visible size.
    static func tape(from start: CGPoint, to end: CGPoint, color: PDFTextColor) -> PDFShape {
        guard hypot(end.x - start.x, end.y - start.y) >= shortestTapeDrag else { return tapeBox(CGRect(origin: start, size: .zero), color: color) }
        let dragged = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        let missingWidth = max(0, thinnestTape - dragged.width), missingHeight = max(0, thinnestTape - dragged.height)
        return tapeBox(dragged.insetBy(dx: -missingWidth / 2, dy: -missingHeight / 2), color: color)
    }

    /// A straight strip `thickness` wide along the segment from `start` to `end`: a rectangle when it is level or upright,
    /// a thick line when it is slanted.
    static func tapeStrip(from start: CGPoint, to end: CGPoint, thickness: CGFloat, color: PDFTextColor) -> PDFShape {
        let box = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        if box.height <= levelTolerance { return tapeBox(box.insetBy(dx: 0, dy: (box.height - thickness) / 2), color: color) }
        if box.width <= levelTolerance { return tapeBox(box.insetBy(dx: (box.width - thickness) / 2, dy: 0), color: color) }
        return PDFShape(kind: .line, start: start, end: end, borderColor: color, lineWidth: Double(thickness), isTape: true)
    }

    private static func tapeBox(_ box: CGRect, color: PDFTextColor) -> PDFShape {
        PDFShape(kind: .rectangle, start: CGPoint(x: box.minX, y: box.minY), end: CGPoint(x: box.maxX, y: box.maxY), borderColor: color, fillColor: color,
                 lineWidth: 0, isTape: true)
    }

    /// The colour a strip covers with.
    var tapeColor: PDFTextColor { fillColor ?? borderColor }

    /// The strip in another colour; its place and thickness stay.
    func recoloringTape(_ color: PDFTextColor) -> PDFShape {
        var recolored = self
        recolored.borderColor = color
        if !kind.isSegment { recolored.fillColor = color }
        return recolored
    }

    /// Whether an annotation is tape.
    static func isTape(_ annotation: PDFAnnotation) -> Bool {
        isShape(annotation) && annotation.value(forAnnotationKey: PDFPageManager.tapeKey) != nil
    }

    /// The edge of the area a strip covers, in page space.
    internal var tapeOutline: CGPath {
        guard kind.isSegment else { return CGPath(rect: boxRectangle, transform: nil) }
        let segment = CGMutablePath()
        segment.move(to: start)
        segment.addLine(to: end)
        return segment.copy(strokingWithWidth: CGFloat(lineWidth), lineCap: .butt, lineJoin: .miter, miterLimit: 10)
    }
}

/// How a strip of tape looks while it is uncovered: a dashed edge and a faint wash of its colour over what it hid, so it
/// is seen and can be covered again.
public enum PDFUncoveredTape {
    private static let washOpacity: CGFloat = 0.12
    private static let edgeWidth: CGFloat = 1
    private static let dashLengths: [CGFloat] = [4, 3]
    /// How far the edge is darkened from the tape's own colour, so a light strip's edge shows on white paper.
    private static let edgeBrightness = 0.6

    /// Draws an uncovered strip into a context whose coordinates are the page's, unturned. False when the annotation is
    /// not an uncovered strip, which its own drawing then shows.
    public static func draw(_ annotation: PDFAnnotation, inPageCoordinates context: CGContext) -> Bool {
        guard annotation.isUncoveredTape, let strip = PDFShape(annotation: annotation) else { return false }
        let color = strip.tapeColor
        context.saveGState()
        defer { context.restoreGState() }
        // Inside the strip's edge, so the annotation's rectangle does not cut the dashes.
        context.addPath(strip.tapeOutline)
        context.clip()
        context.addPath(strip.tapeOutline)
        context.setFillColor(CGColor(srgbRed: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: washOpacity))
        context.fillPath()
        context.addPath(strip.tapeOutline)
        context.setStrokeColor(CGColor(srgbRed: CGFloat(color.red * edgeBrightness), green: CGFloat(color.green * edgeBrightness),
                                       blue: CGFloat(color.blue * edgeBrightness), alpha: 1))
        context.setLineWidth(edgeWidth * 2)
        context.setLineDash(phase: 0, lengths: dashLengths)
        context.strokePath()
        return true
    }
}
