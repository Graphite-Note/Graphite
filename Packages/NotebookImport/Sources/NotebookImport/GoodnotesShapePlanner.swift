/**
 * File: GoodnotesShapePlanner.swift
 * ---------------------------------
 * Layer: Planning
 * Description: Decides which Goodnotes shapes and fills become editable shapes, and what keeps the others as ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import CoreGraphics
import Foundation

/// Plans a Goodnotes shape (`Docs/Goodnotes-format.md`, Shapes) as one of Graphite's editable shapes where Graphite can
/// draw it the same: a rectangle or an ellipse that stands upright, and a line of two points. Goodnotes stores the middle
/// of the border, so `ImportedShape` keeps it. Every other shape stays ink along its outline, with the reason.
///
/// A fill is an element of its own that names the stroke it fills. Where both are the same upright box they become one
/// filled shape, at the fill's place in the drawing order, since the fill is what covers ink; a fill alone becomes a box
/// without a border.
enum GoodnotesShapePlanner {
    /// How far a corner may move, in points, when an angle that is almost upright is taken as upright.
    static let largestCornerMoveInPoints = 0.1
    /// How far a fill's box may be from its outline's to be the same box, in points.
    static let largestFillOffsetInPoints = 0.5

    enum Outline: Equatable {
        case editable(ImportedShape)
        case ink(ImportShapeAsInkReason)
        /// No geometry, no width or a value that is not a number: nothing to draw.
        case notDrawable
    }

    /// The fills of a page that share a shape with their outline.
    struct FilledOutlines {
        var shapeByFillIdentifier: [String: ImportedShape] = [:]
        /// The outline strokes those shapes already draw.
        var outlineIdentifiers: Set<String> = []
    }

    private enum Placement {
        case placed(kind: ImportedShape.Kind, start: CGPoint, end: CGPoint)
        case ink(ImportShapeAsInkReason)
        case notDrawable
    }

    /// `unitWidth` is the shape's width in Goodnotes units, its own or its path's.
    static func outline(_ shape: GoodnotesShape, unitWidth: Double?, of stroke: GoodnotesStroke) -> Outline {
        guard let geometry = shape.geometry, let unitWidth, unitWidth.isFinite else { return .notDrawable }
        switch placement(of: geometry, offset: stroke.offset) {
        case .notDrawable: return .notDrawable
        case .ink(let reason): return .ink(stroke.isHighlighter ? .highlighter : reason)
        case .placed(let kind, let start, let end):
            guard !stroke.isHighlighter else { return .ink(.highlighter) }
            guard unitWidth > 0 else { return .ink(.tooSmall) }
            let appearance = ImportedShape.Appearance(lineColor: stroke.color, lineWidth: unitWidth * GoodnotesPagePlanner.pointsPerUnit,
                                                      dashLengths: dashLengths(of: stroke.path))
            return .editable(ImportedShape(kind: kind, start: start, end: end, appearance: appearance))
        }
    }

    /// A fill as a box without a border; nil for a fill Graphite has no shape for (a polygon, a turned box).
    static func borderlessShape(for fill: GoodnotesShapeFill) -> ImportedShape? {
        guard let geometry = fill.shape?.geometry, case .placed(let kind, let start, let end) = placement(of: geometry, offset: fill.offset),
              kind != .line else { return nil }
        return ImportedShape(kind: kind, start: start, end: end, lineColor: fill.color, lineWidth: 0, fillColor: fill.color)
    }

    /// The fills whose one outline is the same editable box. A fill of several outlines, or of one drawn as ink, is left
    /// to `borderlessShape(for:)`; an outline two fills name is drawn with the first.
    static func filledOutlines(among elements: [GoodnotesElement]) -> FilledOutlines {
        var filled = FilledOutlines()
        let fills = elements.compactMap { element in
            if case .shapeFill(let fill) = element.content { (identifier: element.identifier, fill: fill) } else { nil }
        }
        guard !fills.isEmpty else { return filled }
        var outlineByIdentifier: [String: ImportedShape] = [:]
        for element in elements {
            guard case .stroke(let stroke) = element.content, let shape = stroke.shape,
                  case .editable(let outline) = outline(shape, unitWidth: GoodnotesStrokePlanner.unitWidth(of: shape, path: stroke.path), of: stroke)
            else { continue }
            outlineByIdentifier[element.identifier] = outline
        }
        for (identifier, fill) in fills {
            guard fill.outlineStrokeIdentifiers.count == 1, let outlineIdentifier = fill.outlineStrokeIdentifiers.first,
                  !filled.outlineIdentifiers.contains(outlineIdentifier), let outline = outlineByIdentifier[outlineIdentifier],
                  let inside = borderlessShape(for: fill), inside.kind == outline.kind, isSameBox(inside.box, outline.box) else { continue }
            let appearance = ImportedShape.Appearance(lineColor: outline.lineColor, lineWidth: outline.lineWidth, fillColor: fill.color,
                                                      dashLengths: outline.dashLengths)
            filled.shapeByFillIdentifier[identifier] = ImportedShape(kind: outline.kind, start: outline.start, end: outline.end, appearance: appearance)
            filled.outlineIdentifiers.insert(outlineIdentifier)
        }
        return filled
    }

    private static func isSameBox(_ first: CGRect, _ second: CGRect) -> Bool {
        [first.minX - second.minX, first.minY - second.minY, first.maxX - second.maxX, first.maxY - second.maxY].allSatisfy { distance in
            abs(distance) <= largestFillOffsetInPoints
        }
    }

    private static func placement(of geometry: GoodnotesShape.Geometry, offset: CGVector) -> Placement {
        let scale = GoodnotesPagePlanner.pointsPerUnit
        func pagePoint(_ point: CGPoint) -> CGPoint { CGPoint(x: (point.x + offset.dx) * scale, y: (point.y + offset.dy) * scale) }
        switch geometry {
        case .polyline(let points): return linePlacement(points.map(pagePoint))
        case .arcThroughThreePoints(let first, let second, let third):
            return [first, second, third].map(pagePoint).allSatisfy(isFinite) ? .ink(.curved) : .notDrawable
        case .rectangle(let center, let size, let angleRadians):
            let size = CGSize(width: abs(size.width) * scale, height: abs(size.height) * scale)
            return boxPlacement(.rectangle, center: pagePoint(center), size: size, angleRadians: angleRadians)
        case .ellipse(let center, let radii, let angleRadians):
            let size = CGSize(width: abs(radii.width) * 2 * scale, height: abs(radii.height) * 2 * scale)
            // A circle is the same at every angle.
            let isCircle = abs(size.width - size.height) / 2 <= largestCornerMoveInPoints
            return boxPlacement(.oval, center: pagePoint(center), size: size, angleRadians: isCircle && angleRadians.isFinite ? 0 : angleRadians)
        }
    }

    private static func linePlacement(_ points: [CGPoint]) -> Placement {
        guard let first = points.first, let last = points.last, points.allSatisfy(isFinite) else { return .notDrawable }
        guard points.count <= 2 else { return .ink(.manyCorners) }
        guard hypot(last.x - first.x, last.y - first.y) >= ImportedShape.smallestSizeInPoints else { return .ink(.tooSmall) }
        return .placed(kind: .line, start: first, end: last)
    }

    /// An upright box, or one turned by quarter turns, whose sides then change places.
    private static func boxPlacement(_ kind: ImportedShape.Kind, center: CGPoint, size: CGSize, angleRadians: Double) -> Placement {
        guard isFinite(center), size.width.isFinite, size.height.isFinite, angleRadians.isFinite else { return .notDrawable }
        let quarterTurns = (angleRadians / (Double.pi / 2)).rounded()
        let angleLeft = angleRadians - quarterTurns * Double.pi / 2
        guard abs(sin(angleLeft)) * hypot(size.width, size.height) / 2 <= largestCornerMoveInPoints else { return .ink(.turned) }
        let isOnItsSide = abs(quarterTurns.truncatingRemainder(dividingBy: 2)) == 1
        let width = isOnItsSide ? size.height : size.width, height = isOnItsSide ? size.width : size.height
        guard min(width, height) >= ImportedShape.smallestSizeInPoints else { return .ink(.tooSmall) }
        return .placed(kind: kind, start: CGPoint(x: center.x - width / 2, y: center.y - height / 2),
                       end: CGPoint(x: center.x + width / 2, y: center.y + height / 2))
    }

    /// The path's dash and gap in points. A pattern with a length that is not above zero is drawn unbroken: a dash of no
    /// length would leave nothing of the border.
    private static func dashLengths(of path: GoodnotesStrokePath) -> [Double] {
        guard case .constantWidth(let path) = path, path.dashPattern.allSatisfy({ length in length.isFinite && length > 0 }) else { return [] }
        return path.dashPattern.map { length in length * GoodnotesPagePlanner.pointsPerUnit }
    }

    private static func isFinite(_ point: CGPoint) -> Bool { point.x.isFinite && point.y.isFinite }
}
