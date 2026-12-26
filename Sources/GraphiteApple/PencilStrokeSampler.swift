/**
 * File: PencilStrokeSampler.swift
 * -------------------------------
 * Layer: Apple
 * Description: Reads PencilKit strokes as geometry that other formats can store.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 26/12/2026
 */
import CoreGraphics
import PencilKit
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Reads PencilKit strokes as geometry that other formats can store.
public enum PencilStrokeSampler {
    private static let sampleSpacing: CGFloat = 1

    /// The visible pieces of a stroke's center line in drawing coordinates. Parts removed
    /// by the pixel eraser are separate pieces, so they are never bridged by a straight
    /// line. The pieces are cut where the center line leaves `visibleArea(of:)`, not at
    /// `maskedPathRanges`, which misplaces the gaps of any moved stroke.
    public static func visibleSegments(of stroke: PKStroke) -> [[VectorStrokeSample]] {
        let samples = centerLineSamples(of: stroke)
        guard let visibleArea = visibleArea(of: stroke).map({ area in FilledAreaLookup(area) }) else { return samples.isEmpty ? [] : [samples] }
        var segments: [[VectorStrokeSample]] = []
        var currentSegment: [VectorStrokeSample] = []
        for sample in samples {
            if visibleArea.contains(sample.point) {
                currentSegment.append(sample)
            } else if !currentSegment.isEmpty {
                segments.append(currentSegment)
                currentSegment = []
            }
        }
        if !currentSegment.isEmpty { segments.append(currentSegment) }
        return segments
    }

    /// Ink color as it appears on white paper. Dynamic colors resolve in light mode
    /// because exported drawings do not change with the viewer's appearance.
    public static func color(of stroke: PKStroke) -> VectorInkColor {
        let components = lightAppearanceComponents(of: stroke.ink.color)
        let opacities = stroke.path.map(\.opacity)
        let averageOpacity = opacities.isEmpty ? 1 : opacities.reduce(0, +) / CGFloat(opacities.count)
        return VectorInkColor(clampingRed: Double(components.red), green: Double(components.green), blue: Double(components.blue),
                              alpha: Double(components.alpha * min(max(averageOpacity, 0), 1)))
    }

    #if canImport(UIKit)
    /// A tool's ink color as it appears on white paper, for what is made in that color without a stroke, as a shape.
    public static func color(ofInkColored color: UIColor) -> VectorInkColor {
        let components = lightAppearanceComponents(of: color)
        return VectorInkColor(clampingRed: Double(components.red), green: Double(components.green), blue: Double(components.blue),
                              alpha: Double(components.alpha))
    }

    private static func lightAppearanceComponents(of color: UIColor) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        let resolvedColor = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 1
        if !resolvedColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha),
           let components = standardComponents(of: resolvedColor.cgColor) {
            // A color UIKit cannot express as RGB (a pattern, for example) is converted by
            // Core Graphics instead of silently becoming black.
            return components
        }
        return (red, green, blue, alpha)
    }
    #else
    /// AppKit resolves a dynamic color in the current drawing appearance, so the light one is made current.
    private static func lightAppearanceComponents(of color: NSColor) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        var resolvedColor: NSColor?
        if let lightAppearance = NSAppearance(named: .aqua) {
            lightAppearance.performAsCurrentDrawingAppearance { resolvedColor = color.usingColorSpace(.extendedSRGB) }
        }
        if let rgbColor = resolvedColor ?? color.usingColorSpace(.extendedSRGB) {
            return (rgbColor.redComponent, rgbColor.greenComponent, rgbColor.blueComponent, rgbColor.alphaComponent)
        }
        return standardComponents(of: color.cgColor) ?? (0, 0, 0, 1)
    }
    #endif

    private static func standardComponents(of color: CGColor) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat)? {
        guard let standardColorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let convertedColor = color.converted(to: standardColorSpace, intent: .defaultIntent, options: nil),
              let components = convertedColor.components, components.count == 4 else { return nil }
        return (components[0], components[1], components[2], components[3])
    }

    /// Where a stroke the pixel eraser touched is still visible, in drawing coordinates,
    /// or nil when nothing was erased. PencilKit draws the mask in the stroke's own space,
    /// moved with the stroke's transform. (`maskedPathRanges` compares the untransformed
    /// mask with the transformed path, so it misplaces the gaps of any moved stroke, and
    /// every stroke is moved when a drawing is cropped for export.)
    public static func visibleArea(of stroke: PKStroke) -> CGPath? {
        guard let mask = stroke.mask else { return nil }
        var transform = stroke.transform
        // Callers fill and test the area with the nonzero rule; a normalized path has no
        // overlaps, so it covers the same region under either rule.
        #if canImport(UIKit)
        let usesEvenOddRule = mask.usesEvenOddFillRule
        #else
        let usesEvenOddRule = mask.windingRule == .evenOdd
        #endif
        let maskPath = usesEvenOddRule ? mask.cgPath.normalized(using: .evenOdd) : mask.cgPath
        return maskPath.copy(using: &transform)
    }

    /// Whether a stroke shows ink within `reach` of a point of the drawing: as wide as it is drawn, and not where the
    /// pixel eraser took it.
    public static func showsInk(of stroke: PKStroke, within reach: CGFloat, of drawingPoint: CGPoint) -> Bool {
        let isNearStroke = centerLineSamples(of: stroke).contains { sample in
            hypot(sample.point.x - drawingPoint.x, sample.point.y - drawingPoint.y) <= CGFloat(sample.width) / 2 + reach
        }
        return isNearStroke && isVisible(stroke, within: reach, of: drawingPoint)
    }

    /// Whether the pixel eraser left any of the paper within `reach` of a point of the drawing to the stroke.
    public static func isVisible(_ stroke: PKStroke, within reach: CGFloat, of drawingPoint: CGPoint) -> Bool {
        guard let visibleArea = visibleArea(of: stroke) else { return true }
        let reachedArea = CGPath(ellipseIn: CGRect(x: drawingPoint.x - reach, y: drawingPoint.y - reach, width: reach * 2, height: reach * 2), transform: nil)
        return visibleArea.contains(drawingPoint, using: .winding) || visibleArea.intersects(reachedArea, using: .winding)
    }

    /// Those of a stroke's `points`, in drawing coordinates, where it still shows. The pixel eraser leaves each piece of a
    /// stroke the whole path, so without this a scribble or a loop over the empty paper of an erased part takes what is left
    /// elsewhere, and one over the rest does not. When none of them shows, because the piece is shorter than the points are
    /// apart or lies beside the center line, the points of the center line whose ink reaches into it; none for a stroke that
    /// shows no ink at all.
    public static func visiblePoints(among points: [CGPoint], of stroke: PKStroke) -> [CGPoint] {
        guard let visibleArea = visibleArea(of: stroke) else { return points }
        let areaLookup = FilledAreaLookup(visibleArea)
        let visiblePoints = points.filter { point in areaLookup.contains(point) }
        guard visiblePoints.isEmpty else { return visiblePoints }
        let areaBounds = visibleArea.boundingBoxOfPath
        return centerLineSamples(of: stroke).filter { sample in
            // At least as wide as the samples are apart, so that none lies between two of them.
            let reach = max(CGFloat(sample.width), sampleSpacing) / 2
            let inkBounds = CGRect(origin: sample.point, size: .zero).insetBy(dx: -reach, dy: -reach)
            return areaBounds.intersects(inkBounds) && visibleArea.intersects(CGPath(ellipseIn: inkBounds, transform: nil), using: .winding)
        }.map(\.point)
    }

    /// The whole center line in drawing coordinates, erased parts included, each sample as wide as PencilKit draws
    /// it: a point's size is not its drawn width (`PencilInkRenderedWidth`; a pen point of size 3 is drawn 2 points
    /// wide, one of size 8 12 points), so PDF ink and vector drawings would otherwise be thicker or thinner than the
    /// canvas showed. For an ink whose drawn width turns with its nib, the width follows the nib's angle to the stroke.
    static func centerLineSamples(of stroke: PKStroke) -> [VectorStrokeSample] {
        let transform = stroke.transform
        let widthScale = abs(transform.a * transform.d - transform.b * transform.c).squareRoot()
        let inkType = stroke.ink.inkType
        // A dot, such as the dot of an "i", has a single point, from which PencilKit
        // interpolates none: its own point is where its ink is.
        let interpolatedPoints = Array(stroke.path.interpolatedPoints(in: nil, by: .distance(sampleSpacing)))
        let strokePoints = interpolatedPoints.isEmpty ? Array(stroke.path) : interpolatedPoints
        return strokePoints.indices.map { pointIndex in
            let strokePoint = strokePoints[pointIndex]
            let earlier = strokePoints[max(pointIndex - 1, 0)].location, later = strokePoints[min(pointIndex + 1, strokePoints.count - 1)].location
            // A dot has no direction; it draws as a nib across its way does.
            let nibAcrossness = earlier == later ? 1 : abs(sin(Double(strokePoint.azimuth) - atan2(Double(later.y - earlier.y), Double(later.x - earlier.x))))
            let drawnWidth = PencilInkRenderedWidth.drawnWidth(forPointSize: Double(strokePoint.size.width), inkType: inkType, nibAcrossness: nibAcrossness)
            return VectorStrokeSample(point: strokePoint.location.applying(transform), width: drawnWidth * Double(widthScale))
        }
    }

    /// The width PencilKit draws a point of this size across its way, for what shows a stroke
    /// before it is one, as a shape while the Pencil rests.
    public static func drawnWidth(ofPointSize pointSize: CGFloat, inkType: PKInkingTool.InkType) -> CGFloat {
        CGFloat(PencilInkRenderedWidth.drawnWidth(forPointSize: Double(pointSize), inkType: inkType, nibAcrossness: 1))
    }

    /// The size of a point PencilKit draws `drawnWidth` points wide, for ink made from a width: a pen point of size 1
    /// draws nothing, so a width written as the size vanishes on the iPad's canvas and in the saved outline.
    public static func pointSize(forDrawnWidth drawnWidth: CGFloat, inkType: PKInkingTool.InkType) -> CGFloat {
        CGFloat(PencilInkRenderedWidth.pointSize(forDrawnWidth: Double(drawnWidth), inkType: inkType))
    }

    /// The size of a point that draws `scale` times as wide as one of `pointSize`, for ink
    /// resized with the word it is part of.
    public static func pointSize(_ pointSize: CGFloat, forDrawnWidthScaledBy scale: CGFloat, inkType: PKInkingTool.InkType) -> CGFloat {
        CGFloat(PencilInkRenderedWidth.pointSize(Double(pointSize), forDrawnWidthScaledBy: Double(scale), inkType: inkType))
    }
}

public enum PencilVectorConverter {
    /// `drawing` must already be in export coordinates: origin at the top-left corner.
    public static func vectorDrawing(from drawing: PKDrawing, size: CGSize, background: DrawingBackground) -> VectorDrawing {
        let shapes = drawing.strokes.compactMap { stroke in
            let color = PencilStrokeSampler.color(of: stroke)
            guard let visibleArea = PencilStrokeSampler.visibleArea(of: stroke) else {
                return StrokeOutliner.shape(forSegments: PencilStrokeSampler.visibleSegments(of: stroke), color: color)
            }
            // The whole outline clipped to the eraser mask matches PencilKit's rendering,
            // including erasures that only trim the edge of a wide stroke.
            return StrokeOutliner.shape(forSegments: [PencilStrokeSampler.centerLineSamples(of: stroke)], color: color, clippedTo: visibleArea)
        }
        return VectorDrawing(size: size, background: background, shapes: shapes)
    }
}
