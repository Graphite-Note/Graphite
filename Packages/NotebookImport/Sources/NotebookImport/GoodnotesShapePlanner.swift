/**
 * File: GoodnotesShapePlanner.swift
 * ---------------------------------
 * Layer: Planning
 * Description: Decides which Goodnotes shapes and fills become editable shapes, and what keeps the others as ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation

/// Plans a Goodnotes shape (`Docs/Goodnotes-format.md`, Shapes) as one of Graphite's editable shapes where Graphite can
/// draw it the same: a rectangle, an ellipse that stands upright, a line, a polygon (also a rectangle at an angle) and an
/// open line with corners. Goodnotes stores the middle of the border, so `ImportedShape` keeps it. Every other shape, an
/// arc or an ellipse at an angle, stays ink along its outline, with the reason.
///
/// A fill is an element of its own that names the stroke it fills. Where both are the same box or the same polygon they
/// become one filled shape, at the fill's place in the drawing order, since the fill is what covers ink; a fill alone
/// becomes a shape without a border.
enum GoodnotesShapePlanner {
    /// How far a corner may move, in points, when an angle that is almost upright is taken as upright.
    static let largestCornerMoveInPoints = 0.1
    /// How far a fill's box or corners may be from its outline's to be the same, in points.
    static let largestFillOffsetInPoints = 0.5
    /// A line with corners whose last point is this near its first is closed, a polygon; in points.
    static let largestClosingGapInPoints = 0.5
    /// Points nearer each other than this are one corner.
    private static let smallestCornerDistanceInPoints = 0.01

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
        case placed(Geometry)
        case ink(ImportShapeAsInkReason)
        case notDrawable

        /// Where an editable shape is, without how it is drawn.
        enum Geometry {
            /// A rectangle, an oval or a line.
            case between(ImportedShape.Kind, start: CGPoint, end: CGPoint)
            case through([CGPoint], isClosed: Bool)

            func shape(_ appearance: ImportedShape.Appearance) -> ImportedShape {
                switch self {
                case .between(let kind, let start, let end): ImportedShape(kind: kind, start: start, end: end, appearance: appearance)
                case .through(let vertices, let isClosed): ImportedShape(vertices: vertices, isClosed: isClosed, appearance: appearance)
                }
            }
        }
    }

    /// `unitWidth` is the shape's width in Goodnotes units, its own or its path's.
    static func outline(_ shape: GoodnotesShape, unitWidth: Double?, of stroke: GoodnotesStroke) -> Outline {
        guard let geometry = shape.geometry, let unitWidth, unitWidth.isFinite else { return .notDrawable }
        switch placement(of: geometry, offset: stroke.offset, isArea: false) {
        case .notDrawable: return .notDrawable
        case .ink(let reason): return .ink(stroke.isHighlighter ? .highlighter : reason)
        case .placed(let placedGeometry):
            guard !stroke.isHighlighter else { return .ink(.highlighter) }
            guard unitWidth > 0 else { return .ink(.tooSmall) }
            let appearance = ImportedShape.Appearance(lineColor: stroke.color, lineWidth: unitWidth * GoodnotesPagePlanner.pointsPerUnit,
                                                      dashLengths: dashLengths(of: stroke.path))
            return .editable(placedGeometry.shape(appearance))
        }
    }

    /// A fill as a shape without a border; nil for a fill Graphite has no shape for (an ellipse at an angle, an arc).
    static func borderlessShape(for fill: GoodnotesShapeFill) -> ImportedShape? {
        guard let geometry = fill.shape?.geometry, case .placed(let placedGeometry) = placement(of: geometry, offset: fill.offset, isArea: true)
        else { return nil }
        let shape = placedGeometry.shape(ImportedShape.Appearance(lineColor: fill.color, lineWidth: 0, fillColor: fill.color))
        return shape.kind == .line ? nil : shape
    }

    /// The fills whose one outline is the same editable box or polygon. A fill of several outlines, or of one drawn as ink, is left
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
                  let inside = borderlessShape(for: fill), inside.kind == outline.kind, isSameBox(inside.box, outline.box),
                  hasSameCorners(inside, outline) else { continue }
            let appearance = ImportedShape.Appearance(lineColor: outline.lineColor, lineWidth: outline.lineWidth, fillColor: fill.color,
                                                      dashLengths: outline.dashLengths)
            filled.shapeByFillIdentifier[identifier] = outline.kind == .polygon
                ? ImportedShape(vertices: outline.vertices, isClosed: true, appearance: appearance)
                : ImportedShape(kind: outline.kind, start: outline.start, end: outline.end, appearance: appearance)
            filled.outlineIdentifiers.insert(outlineIdentifier)
        }
        return filled
    }

    private static func isSameBox(_ first: CGRect, _ second: CGRect) -> Bool {
        [first.minX - second.minX, first.minY - second.minY, first.maxX - second.maxX, first.maxY - second.maxY].allSatisfy { distance in
            abs(distance) <= largestFillOffsetInPoints
        }
    }

    /// Whether two polygons have the same corners, wherever each begins; true for shapes without corners.
    private static func hasSameCorners(_ first: ImportedShape, _ second: ImportedShape) -> Bool {
        first.vertices.count == second.vertices.count && first.vertices.allSatisfy { corner in
            second.vertices.contains { other in hypot(corner.x - other.x, corner.y - other.y) <= largestFillOffsetInPoints }
        }
    }

    /// - Parameter isArea: The geometry is a fill's, whose line with corners is closed wherever it ends.
    private static func placement(of geometry: GoodnotesShape.Geometry, offset: CGVector, isArea: Bool) -> Placement {
        let scale = GoodnotesPagePlanner.pointsPerUnit
        func pagePoint(_ point: CGPoint) -> CGPoint { CGPoint(x: (point.x + offset.dx) * scale, y: (point.y + offset.dy) * scale) }
        switch geometry {
        case .polyline(let points): return linePlacement(points.map(pagePoint), isArea: isArea)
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

    /// A line between two corners, a polygon through the corners of a line that comes back to its start, or an open line
    /// with corners.
    private static func linePlacement(_ points: [CGPoint], isArea: Bool) -> Placement {
        guard !points.isEmpty, points.allSatisfy(isFinite) else { return .notDrawable }
        func isSameCorner(_ first: CGPoint, _ second: CGPoint, within distance: Double) -> Bool {
            hypot(first.x - second.x, first.y - second.y) <= distance
        }
        var corners: [CGPoint] = []
        for point in points where corners.last.map({ previous in !isSameCorner(previous, point, within: smallestCornerDistanceInPoints) }) ?? true {
            corners.append(point)
        }
        var isClosed = isArea
        if corners.count > 2, let first = corners.first, let last = corners.last, isSameCorner(first, last, within: largestClosingGapInPoints) {
            corners.removeLast()
            isClosed = true
        }
        guard let first = corners.first, let last = corners.last, corners.count > 1 else { return .ink(.tooSmall) }
        guard corners.count > 2 else {
            guard hypot(last.x - first.x, last.y - first.y) >= ImportedShape.smallestSizeInPoints else { return .ink(.tooSmall) }
            return .placed(.between(.line, start: first, end: last))
        }
        guard corners.count <= ImportedShape.mostVertices else { return .ink(.manyCorners) }
        var box = CGRect.null
        for corner in corners { box = box.union(CGRect(origin: corner, size: .zero)) }
        // A polygon needs an inside; a line along one level or upright line has a length alone.
        let isLargeEnough = isClosed ? min(box.width, box.height) >= ImportedShape.smallestSizeInPoints
            : hypot(box.width, box.height) >= ImportedShape.smallestSizeInPoints
        return isLargeEnough ? .placed(.through(corners, isClosed: isClosed)) : .ink(.tooSmall)
    }

    /// An upright box, or one turned by quarter turns, whose sides then change places; a rectangle at another angle is a
    /// polygon through its corners.
    private static func boxPlacement(_ kind: ImportedShape.Kind, center: CGPoint, size: CGSize, angleRadians: Double) -> Placement {
        guard isFinite(center), size.width.isFinite, size.height.isFinite, angleRadians.isFinite else { return .notDrawable }
        let quarterTurns = (angleRadians / (Double.pi / 2)).rounded()
        let angleLeft = angleRadians - quarterTurns * Double.pi / 2
        guard abs(sin(angleLeft)) * hypot(size.width, size.height) / 2 <= largestCornerMoveInPoints else {
            guard kind == .rectangle else { return .ink(.turned) }
            guard min(size.width, size.height) >= ImportedShape.smallestSizeInPoints else { return .ink(.tooSmall) }
            return .placed(.through(corners(center: center, size: size, angleRadians: angleRadians), isClosed: true))
        }
        let isOnItsSide = abs(quarterTurns.truncatingRemainder(dividingBy: 2)) == 1
        let width = isOnItsSide ? size.height : size.width, height = isOnItsSide ? size.width : size.height
        guard min(width, height) >= ImportedShape.smallestSizeInPoints else { return .ink(.tooSmall) }
        return .placed(.between(kind, start: CGPoint(x: center.x - width / 2, y: center.y - height / 2),
                                end: CGPoint(x: center.x + width / 2, y: center.y + height / 2)))
    }

    /// The corners of a rectangle turned clockwise about its center, as the page is seen (y downwards), the direction of
    /// every angle of a Goodnotes page.
    private static func corners(center: CGPoint, size: CGSize, angleRadians: Double) -> [CGPoint] {
        let cosine = cos(angleRadians), sine = sin(angleRadians)
        return [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)].map { horizontalSide, verticalSide in
            let across = horizontalSide * size.width / 2, down = verticalSide * size.height / 2
            return CGPoint(x: center.x + across * cosine - down * sine, y: center.y + across * sine + down * cosine)
        }
    }

    /// The path's dash and gap in points. A pattern with a length that is not above zero is drawn unbroken: a dash of no
    /// length would leave nothing of the border.
    private static func dashLengths(of path: GoodnotesStrokePath) -> [Double] {
        guard case .constantWidth(let path) = path, path.dashPattern.allSatisfy({ length in length.isFinite && length > 0 }) else { return [] }
        return path.dashPattern.map { length in length * GoodnotesPagePlanner.pointsPerUnit }
    }

    private static func isFinite(_ point: CGPoint) -> Bool { point.x.isFinite && point.y.isFinite }
}
