/**
 * File: GoodnotesStrokePlanner.swift
 * ----------------------------------
 * Layer: Planning
 * Description: Plans one Goodnotes stroke as an editable shape or as sampled ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import CoreGraphics
import Foundation

/// Plans one Goodnotes stroke: an editable shape where it was drawn as one that Graphite has (`GoodnotesShapePlanner`),
/// or the strokes Graphite writes, one per subpath, in page points, the lasso offset applied. Ball pen and highlighter
/// keep one width; the fountain and brush pens take the width stored at each center-line point and keep Goodnotes'
/// outline for the PDF appearance; the older varying-width ink is measured from its outline (`OutlineCenterLine`); the
/// pencil keeps the Pencil's force, azimuth and altitude. Any other shape is ink along its outline, and tape that is not
/// one straight strip (`GoodnotesTapePlanner`) is counted in the report instead.
enum GoodnotesStrokePlanner {
    /// How far a sampled piece may depart from the curve, in points.
    static let flatteningToleranceInPoints = 0.1

    enum Content: Equatable {
        case shape(ImportedShape)
        /// As sampled, points of a damaged document far outside the page included (`ImportReportTally.usableStrokes`). Empty for
        /// a stroke that is left out and counted.
        case ink([ImportedStroke])
    }

    private struct PageTransform {
        let offset: CGVector

        func point(_ unitPoint: CGPoint) -> CGPoint {
            CGPoint(x: (unitPoint.x + offset.dx) * GoodnotesPagePlanner.pointsPerUnit, y: (unitPoint.y + offset.dy) * GoodnotesPagePlanner.pointsPerUnit)
        }

        func length(_ unitLength: Double) -> Double { unitLength * GoodnotesPagePlanner.pointsPerUnit }
    }

    static func content(of stroke: GoodnotesStroke, tally: inout ImportReportTally) -> Content {
        if let shape = stroke.shape { return shapeContent(shape, of: stroke, tally: &tally) }
        return .ink(strokes(for: stroke, tally: &tally))
    }

    private static func shapeContent(_ shape: GoodnotesShape, of stroke: GoodnotesStroke, tally: inout ImportReportTally) -> Content {
        let width = unitWidth(of: shape, path: stroke.path)
        let isDashed = if case .constantWidth(let path) = stroke.path { !path.dashPattern.isEmpty } else { false }
        switch GoodnotesShapePlanner.outline(shape, unitWidth: width, of: stroke) {
        case .editable(let editableShape):
            if isDashed, editableShape.dashLengths.isEmpty { tally.count(.dashes) }
            return .shape(editableShape)
        case .ink(let reason):
            guard let geometry = shape.geometry, let width else { return .ink([]) }
            tally.count(.shapeAsInk(reason))
            if stroke.isHighlighter { tally.count(.highlighter) }
            if isDashed { tally.count(.dashes) }
            return .ink([shapeStroke(geometry, width: width, stroke: stroke)])
        case .notDrawable:
            tally.count(.element(.shape))
            return .ink([])
        }
    }

    /// The shape's own width, or the one width its path stores.
    static func unitWidth(of shape: GoodnotesShape, path: GoodnotesStrokePath) -> Double? { shape.width ?? pathWidth(path) }

    private static func strokes(for stroke: GoodnotesStroke, tally: inout ImportReportTally) -> [ImportedStroke] {
        if stroke.isTape {
            tally.count(.tape)
            return []
        }
        let transform = PageTransform(offset: stroke.offset)
        switch stroke.path {
        case .constantWidth(let path):
            if stroke.isHighlighter { tally.count(.highlighter) }
            if !path.dashPattern.isEmpty { tally.count(.dashes) }
            return constantWidthStrokes(path, ink: stroke.isHighlighter ? .highlighter : .monoline, color: stroke.color, transform: transform)
        case .varyingWidth(let path):
            guard let centerLine = path.centerLine else {
                return tracedStrokes(path.outline, color: stroke.color, transform: transform, tally: &tally)
            }
            return [varyingWidthStroke(centerLine, outline: path.outline, color: stroke.color, transform: transform)]
        case .olderVaryingWidth(let path):
            return tracedStrokes(path.outline, color: stroke.color, transform: transform, tally: &tally)
        case .pencil(let path):
            tally.count(.pencil)
            return pencilStrokes(path, color: stroke.color, transform: transform)
        case .unknownLayout:
            tally.count(.element(.strokeInUnknownLayout))
            return []
        }
    }

    private static func constantWidthStrokes(_ path: GoodnotesConstantWidthPath, ink: ImportedStroke.Ink, color: NotebookImportColor,
                                             transform: PageTransform) -> [ImportedStroke] {
        let width = transform.length(path.width)
        return path.subpaths.map { subpath in
            var current = transform.point(subpath.start)
            var samples = [ImportedStrokeSample(location: current, width: width, force: nil, azimuthRadians: nil, altitudeRadians: nil)]
            for curve in subpath.curves {
                let control = transform.point(curve.control), end = transform.point(curve.end)
                for parameter in BezierFlattening.quadraticParameters(start: current, control: control, end: end, tolerance: flatteningToleranceInPoints) {
                    samples.append(ImportedStrokeSample(location: BezierFlattening.quadraticPoint(start: current, control: control, end: end, at: parameter),
                                                        width: width, force: nil, azimuthRadians: nil, altitudeRadians: nil))
                }
                current = end
            }
            return ImportedStroke(ink: ink, color: color, samples: samples, outline: nil)
        }
    }

    /// The width at each sample follows the same quadratic as the position, between the widths stored at the
    /// curve's start, control and end points.
    private static func varyingWidthStroke(_ centerLine: GoodnotesCenterLine, outline: [[GoodnotesOutlineCommand]], color: NotebookImportColor,
                                           transform: PageTransform) -> ImportedStroke {
        var current = (point: transform.point(centerLine.start.point), width: transform.length(centerLine.start.width))
        var samples = [ImportedStrokeSample(location: current.point, width: current.width, force: nil, azimuthRadians: nil, altitudeRadians: nil)]
        for curve in centerLine.curves {
            let control = (point: transform.point(curve.control.point), width: transform.length(curve.control.width))
            let end = (point: transform.point(curve.end.point), width: transform.length(curve.end.width))
            for parameter in BezierFlattening.quadraticParameters(start: current.point, control: control.point, end: end.point,
                                                                  tolerance: flatteningToleranceInPoints) {
                samples.append(ImportedStrokeSample(
                    location: BezierFlattening.quadraticPoint(start: current.point, control: control.point, end: end.point, at: parameter),
                    width: BezierFlattening.quadraticValue(current.width, control.width, end.width, at: parameter),
                    force: nil, azimuthRadians: nil, altitudeRadians: nil))
            }
            current = end
        }
        return ImportedStroke(ink: .fountainPen, color: color, samples: samples,
                              outline: GoodnotesOutlineFlattening.subpaths(outline, transform: transform.point, length: transform.length))
    }

    /// Ink whose center line cannot be read, traced from its outline; left out and counted when that is not a pen's.
    private static func tracedStrokes(_ outline: [[GoodnotesOutlineCommand]], color: NotebookImportColor, transform: PageTransform,
                                      tally: inout ImportReportTally) -> [ImportedStroke] {
        let polygons = GoodnotesOutlineFlattening.subpaths(outline, transform: transform.point, length: transform.length)
        guard let strokes = OutlineCenterLine.strokes(outlining: polygons, color: color) else {
            tally.count(.olderVaryingWidthInkLeftOut)
            return []
        }
        tally.count(.olderVaryingWidthInkTraced)
        return strokes
    }

    private static func pencilStrokes(_ path: GoodnotesPencilPath, color: NotebookImportColor, transform: PageTransform) -> [ImportedStroke] {
        let width = transform.length(path.width)
        return path.subpaths.map { subpath in
            var current = subpath.start
            var samples = [pencilSample(current, width: width, transform: transform)]
            for curve in subpath.curves {
                let start = transform.point(current.point), control = transform.point(curve.control.point), end = transform.point(curve.end.point)
                for parameter in BezierFlattening.quadraticParameters(start: start, control: control, end: end, tolerance: flatteningToleranceInPoints) {
                    samples.append(ImportedStrokeSample(
                        location: BezierFlattening.quadraticPoint(start: start, control: control, end: end, at: parameter), width: width,
                        force: BezierFlattening.quadraticValue(current.force, curve.control.force, curve.end.force, at: parameter),
                        azimuthRadians: azimuth(from: current.azimuthRadians, control: curve.control.azimuthRadians, end: curve.end.azimuthRadians,
                                                at: parameter),
                        altitudeRadians: BezierFlattening.quadraticValue(current.altitudeRadians, curve.control.altitudeRadians,
                                                                         curve.end.altitudeRadians, at: parameter)))
                }
                current = curve.end
            }
            return ImportedStroke(ink: .pencil, color: color, samples: samples, outline: nil)
        }
    }

    /// A shape's outline as one stroke of the shape's width, in page points with the stroke's offset.
    private static func shapeStroke(_ geometry: GoodnotesShape.Geometry, width: Double, stroke: GoodnotesStroke) -> ImportedStroke {
        let tolerance = flatteningToleranceInPoints / GoodnotesPagePlanner.pointsPerUnit
        let unitPoints: [CGPoint] = switch geometry {
        case .polyline(let points): ShapeOutlineSampling.polyline(points, closed: false)
        case .arcThroughThreePoints(let first, let second, let third): ShapeOutlineSampling.arc(through: first, second, third, tolerance: tolerance)
        case .rectangle(let center, let size, let angleRadians): ShapeOutlineSampling.rectangle(center: center, size: size, angleRadians: angleRadians)
        case .ellipse(let center, let radii, let angleRadians):
            ShapeOutlineSampling.ellipse(center: center, radii: radii, angleRadians: angleRadians, tolerance: tolerance)
        }
        let transform = PageTransform(offset: stroke.offset)
        let samples = unitPoints.map { point in
            ImportedStrokeSample(location: transform.point(point), width: transform.length(width), force: nil, azimuthRadians: nil, altitudeRadians: nil)
        }
        return ImportedStroke(ink: stroke.isHighlighter ? .highlighter : .monoline, color: stroke.color, samples: samples, outline: nil)
    }

    /// The one width a path stores, for a shape that stores none of its own; nil for a path with a width per point or
    /// a layout not known.
    private static func pathWidth(_ path: GoodnotesStrokePath) -> Double? {
        switch path {
        case .constantWidth(let path): path.width
        case .olderVaryingWidth(let path): path.width
        case .pencil(let path): path.width
        case .varyingWidth, .unknownLayout: nil
        }
    }

    /// Azimuths run from −π to π, so a turn across ±π is taken the short way round before interpolating.
    private static func azimuth(from start: Double, control: Double, end: Double, at parameter: Double) -> Double {
        let unwrappedControl = start + remainder(control - start, 2 * Double.pi)
        let unwrappedEnd = unwrappedControl + remainder(end - unwrappedControl, 2 * Double.pi)
        return remainder(BezierFlattening.quadraticValue(start, unwrappedControl, unwrappedEnd, at: parameter), 2 * Double.pi)
    }

    private static func pencilSample(_ sample: GoodnotesPencilSample, width: Double, transform: PageTransform) -> ImportedStrokeSample {
        ImportedStrokeSample(location: transform.point(sample.point), width: width, force: sample.force, azimuthRadians: sample.azimuthRadians,
                             altitudeRadians: sample.altitudeRadians)
    }
}
