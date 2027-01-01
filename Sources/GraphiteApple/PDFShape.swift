/**
 * File: PDFShape.swift
 * --------------------
 * Layer: Apple
 * Description: Rectangles, ovals, lines, arrows, polygons and polylines on a PDF page as the standard `/Square`,
 *              `/Circle`, `/Line`, `/Polygon` and `/PolyLine` annotations, read back from any application's file, and
 *              moved or reshaped by a handle.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 01/01/2027
 */
import Foundation
import CoreGraphics
import PDFKit
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The shapes Graphite holds, each a standard annotation that Preview, Acrobat and the
/// iPad's PDFKit show with the appearance PDFKit writes for it.
public enum PDFShapeKind: String, Sendable, Hashable, CaseIterable, Identifiable {
    case rectangle, oval, line, arrow
    /// A closed outline through any number of corners, such as a triangle or a turned rectangle, and an open line through
    /// several points. No tool draws them: they come from an imported notebook or a stroke held into its shape.
    case polygon, polyline
    public var id: String { rawValue }

    /// The kinds a tool draws with one drag from one point to another.
    public static let drawnByDragging: [PDFShapeKind] = [.rectangle, .oval, .line, .arrow]

    public var title: String {
        switch self {
        case .rectangle: "Rectangle"
        case .oval: "Oval"
        case .line: "Line"
        case .arrow: "Arrow"
        case .polygon: "Polygon"
        case .polyline: "Polyline"
        }
    }

    public var annotationSubtype: PDFAnnotationSubtype {
        switch self {
        case .rectangle: .square
        case .oval: .circle
        case .line, .arrow: .line
        // PDFKit has no names for these two, and reads and writes them as any other subtype.
        case .polygon: PDFAnnotationSubtype(rawValue: "/Polygon")
        case .polyline: PDFAnnotationSubtype(rawValue: "/PolyLine")
        }
    }

    /// The subtype without its slash, as PDFKit reads it back.
    public var annotationTypeName: String {
        switch self {
        case .rectangle: "Square"
        case .oval: "Circle"
        case .line, .arrow: "Line"
        case .polygon: "Polygon"
        case .polyline: "PolyLine"
        }
    }

    /// Whether the shape is a segment between two points rather than a box between two corners.
    public var isSegment: Bool { self == .line || self == .arrow }

    /// Whether the shape runs through its own points (`PDFShape.vertices`) rather than filling a box or joining two.
    public var hasVertices: Bool { self == .polygon || self == .polyline }

    /// Whether the shape has an inside that a fill colour paints.
    public var canBeFilled: Bool { self == .rectangle || self == .oval || self == .polygon }

    /// The fewest points a shape with vertices is made of.
    fileprivate var fewestVertices: Int { self == .polygon ? 3 : 2 }
}

/// Why a change of a shape was not made.
public enum PDFShapeError: Error, LocalizedError, Equatable {
    /// The shape the change names is no longer on its page, as after an undo.
    case shapeMissing

    public var errorDescription: String? {
        switch self {
        case .shapeMissing: "This shape no longer exists."
        }
    }
}

/// A handle of a shape: its two points, and for a box the two other corners, named by the
/// point each takes its horizontal and vertical place from.
public enum PDFShapeHandle: Sendable, Hashable, CaseIterable {
    case start, end
    /// The corner at the start's horizontal place and the end's vertical place.
    case startHorizontalEndVertical
    /// The corner at the end's horizontal place and the start's vertical place.
    case endHorizontalStartVertical
}

/// The ends of a line as another application drew them where they are not Graphite's own, which are none or one open
/// arrow at the end: two heads, a closed head, a dot. Kept when the line is changed or put back.
public struct PDFShapeLineEndings: Sendable, Equatable {
    public var start: PDFLineStyle
    public var end: PDFLineStyle
    /// The inside of a closed head (`/IC`); nil leaves it clear.
    public var fillColor: PDFTextColor?

    public init(start: PDFLineStyle, end: PDFLineStyle, fillColor: PDFTextColor? = nil) {
        self.start = start
        self.end = end
        self.fillColor = fillColor
    }
}

/// One shape on a page, in page space. A box (rectangle or oval) fills the rectangle
/// between `start` and `end`; a line or arrow runs from `start` to `end`, the arrow's head at `end`. A polygon or polyline
/// runs through its `vertices`, and `start` and `end` are two corners of the box around them.
public struct PDFShape: Sendable, Equatable {
    /// Stored as the standard `/NM` annotation name so the shape can be found again.
    public var name: String
    public var kind: PDFShapeKind
    public var start: CGPoint
    public var end: CGPoint
    public var borderColor: PDFTextColor
    /// The inside of a box or polygon; nil leaves it clear. A line or polyline has none.
    public var fillColor: PDFTextColor?
    public var lineWidth: Double
    /// The author of a shape read from a file, written again instead of the current user's
    /// name when the shape is moved or put back; nil for a shape Graphite draws.
    public var author: String?
    /// The comment another application wrote on the shape (`/Contents`), kept when the shape is changed or put back.
    public var contents: String?
    /// The lengths of a dashed border's dashes and gaps, as another application drew it; empty for an unbroken one.
    public var dashLengths: [Double]
    /// The ends of another application's line that Graphite draws otherwise; nil for Graphite's own.
    public var lineEndings: PDFShapeLineEndings?
    /// How opaque another application drew the shape. `init(annotation:)` leaves it opaque: `PDFShapeOpacity(of:)` reads
    /// it from the file when the shape is changed.
    public var opacity: PDFShapeOpacity
    /// Whether the shape is tape, an opaque strip that hides what is under it until it is uncovered (`PDFTape.swift`).
    public var isTape: Bool
    /// Where a polygon's corners or a polyline's points are in the box from `start` to `end`, as fractions of its width and
    /// height, so that moving and resizing the box moves and scales them; empty for the other kinds.
    private var vertexFractions: [CGPoint] = []

    /// The most points of a polygon or polyline: an annotation with more is left to PDFKit, as a file may claim any number.
    public static let maximumVertexCount = 4_096

    /// The corners of a polygon or the points of a polyline, in drawing order, in page space; empty for the other kinds.
    public var vertices: [CGPoint] {
        vertexFractions.map { fraction in
            CGPoint(x: start.x + fraction.x * (end.x - start.x), y: start.y + fraction.y * (end.y - start.y))
        }
    }

    /// How far beyond its line a line's rectangle reaches, in points, so readers do not cut its round ends.
    private static let segmentMargin: CGFloat = 1
    /// How long an arrow's head is, at least and per point of line width.
    private static let shortestArrowHead: CGFloat = 6
    private static let arrowHeadPerLineWidth: CGFloat = 4
    /// The least opacity written: PDFKit takes a wholly transparent colour for none, and draws a black line in its place.
    private static let leastWrittenOpacity = 0.01
    /// The width written for a box without a border: a width of zero is the thinnest line a reader can draw.
    private static let widthOfNoBorder: CGFloat = 0.001
    /// A border narrower than this is the one written for none (`widthOfNoBorder`), which a polygon does not draw.
    static let thinnestStrokedWidth: CGFloat = 0.01

    public init(name: String = UUID().uuidString, kind: PDFShapeKind, start: CGPoint, end: CGPoint, borderColor: PDFTextColor,
                fillColor: PDFTextColor? = nil, lineWidth: Double, author: String? = nil, contents: String? = nil, dashLengths: [Double] = [],
                lineEndings: PDFShapeLineEndings? = nil, opacity: PDFShapeOpacity = .opaque, isTape: Bool = false) {
        self.name = name
        self.kind = kind
        self.start = start
        self.end = end
        self.borderColor = borderColor
        self.fillColor = kind.canBeFilled ? fillColor : nil
        self.lineWidth = lineWidth.isFinite ? max(0, lineWidth) : 1
        self.author = author
        self.contents = contents
        self.dashLengths = dashLengths
        self.lineEndings = kind.isSegment ? lineEndings : nil
        self.opacity = opacity
        self.isTape = isTape
        vertexFractions = Self.boxVertexFractions(of: kind)
    }

    /// Without points of its own a polygon is its box, and a polyline the box's diagonal.
    private static func boxVertexFractions(of kind: PDFShapeKind) -> [CGPoint] {
        switch kind {
        case .polygon: [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        case .polyline: [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)]
        case .rectangle, .oval, .line, .arrow: []
        }
    }

    /// A polygon or a polyline through `vertices`; nil for another kind, for too few or too many points (a polygon needs
    /// three, a polyline two) and for one that is not a number.
    public init?(kind: PDFShapeKind, vertices: [CGPoint], name: String = UUID().uuidString, borderColor: PDFTextColor,
                 fillColor: PDFTextColor? = nil, lineWidth: Double, author: String? = nil, contents: String? = nil, dashLengths: [Double] = [],
                 opacity: PDFShapeOpacity = .opaque) {
        guard kind.hasVertices, (kind.fewestVertices...Self.maximumVertexCount).contains(vertices.count),
              vertices.allSatisfy({ point in point.x.isFinite && point.y.isFinite }), let first = vertices.first else { return nil }
        var minimum = first, maximum = first
        for point in vertices {
            minimum = CGPoint(x: min(minimum.x, point.x), y: min(minimum.y, point.y))
            maximum = CGPoint(x: max(maximum.x, point.x), y: max(maximum.y, point.y))
        }
        self.init(name: name, kind: kind, start: minimum, end: maximum, borderColor: borderColor, fillColor: fillColor, lineWidth: lineWidth,
                  author: author, contents: contents, dashLengths: dashLengths, opacity: opacity)
        let width = maximum.x - minimum.x, height = maximum.y - minimum.y
        // Points on one straight upright or level line have no width or height to be a fraction of: they stay on `start`'s.
        vertexFractions = vertices.map { point in
            CGPoint(x: width > 0 ? (point.x - minimum.x) / width : 0, y: height > 0 ? (point.y - minimum.y) / height : 0)
        }
    }

    /// Reads a `/Square`, `/Circle`, `/Line`, `/Polygon` or `/PolyLine` back, Graphite's or another application's;
    /// nil for any other annotation, and for a polygon or polyline Graphite could not write again as it is
    /// (`PDFShapeVertices`). A line with an ending at its start only is read with
    /// its points swapped, so its arrow is at `end`.
    public init?(annotation: PDFAnnotation) {
        let bounds = annotation.bounds
        let lineWidth = Double(annotation.border?.lineWidth ?? 1)
        let writtenBorderColor = Self.textColor(of: annotation.color)
        let borderColor = writtenBorderColor ?? .black
        let name = annotation.persistentName ?? UUID().uuidString
        let author = annotation.userName, contents = annotation.contents
        let border = annotation.border
        let dashLengths = border?.style == .dashed ? (border?.dashPattern as? [NSNumber] ?? []).map(\.doubleValue) : []
        let boxKinds: [PDFShapeKind] = [.rectangle, .oval]
        let interiorColor = annotation.interiorColor.flatMap(Self.textColor(of:))
        if let kind = boxKinds.first(where: { kind in kind.annotationTypeName == annotation.type }) {
            // A filled box without a border colour shows no border, whatever its width.
            self.init(name: name, kind: kind, start: CGPoint(x: bounds.minX, y: bounds.minY), end: CGPoint(x: bounds.maxX, y: bounds.maxY),
                      borderColor: borderColor, fillColor: interiorColor,
                      lineWidth: writtenBorderColor == nil && interiorColor != nil ? 0 : lineWidth, author: author,
                      contents: contents, dashLengths: dashLengths)
        } else if let kind = [PDFShapeKind.polygon, .polyline].first(where: { kind in kind.annotationTypeName == annotation.type }) {
            guard let shape = Self.vertexShape(kind, of: annotation, name: name, lineWidth: lineWidth, dashLengths: dashLengths) else { return nil }
            self = shape
        } else if annotation.type == PDFShapeKind.line.annotationTypeName {
            var start = CGPoint(x: bounds.minX + annotation.startPoint.x, y: bounds.minY + annotation.startPoint.y)
            var end = CGPoint(x: bounds.minX + annotation.endPoint.x, y: bounds.minY + annotation.endPoint.y)
            let hasStartEnding = annotation.startLineStyle != .none, hasEndEnding = annotation.endLineStyle != .none
            var endings = PDFShapeLineEndings(start: annotation.startLineStyle, end: annotation.endLineStyle,
                                              fillColor: annotation.interiorColor.flatMap(Self.textColor(of:)))
            if hasStartEnding && !hasEndEnding {
                swap(&start, &end)
                swap(&endings.start, &endings.end)
            }
            let hasGraphiteEndings = endings.start == .none && (endings.end == .none || endings.end == .openArrow)
            self.init(name: name, kind: hasStartEnding || hasEndEnding ? .arrow : .line, start: start, end: end, borderColor: borderColor,
                      lineWidth: lineWidth, author: author, contents: contents, dashLengths: dashLengths,
                      lineEndings: hasGraphiteEndings ? nil : endings)
        } else {
            return nil
        }
        isTape = Self.isTape(annotation)
    }

    /// A polygon or polyline read from a file; nil for one Graphite could not write again (`PDFShapeVertices`).
    private static func vertexShape(_ kind: PDFShapeKind, of annotation: PDFAnnotation, name: String, lineWidth: Double,
                                    dashLengths: [Double]) -> PDFShape? {
        let borderColor = textColor(of: annotation.color), interiorColor = annotation.interiorColor.flatMap(textColor(of:))
        // A filled polygon without a border colour shows no border, whatever its width.
        let showsNoBorder = borderColor == nil && interiorColor != nil && kind.canBeFilled
        guard let vertices = PDFShapeVertices.points(of: annotation) else { return nil }
        return PDFShape(kind: kind, vertices: vertices, name: name, borderColor: borderColor ?? .black, fillColor: interiorColor,
                        lineWidth: showsNoBorder ? 0 : lineWidth, author: annotation.userName, contents: annotation.contents,
                        dashLengths: dashLengths)
    }

    /// The rectangle a box fills.
    public var boxRectangle: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    /// The annotation's rectangle: a box's own; a line's, polygon's or polyline's around its points, its width and an
    /// arrow's head.
    public var bounds: CGRect {
        guard kind.isSegment || kind.hasVertices else { return boxRectangle }
        let reach = CGFloat(lineWidth) / 2 + Self.segmentMargin + (kind == .arrow ? arrowHeadLength : 0)
        return boxRectangle.insetBy(dx: -reach, dy: -reach)
    }

    private var arrowHeadLength: CGFloat {
        max(Self.shortestArrowHead, CGFloat(lineWidth) * Self.arrowHeadPerLineWidth)
    }

    /// Whether a shape this size is worth keeping: a click without a drag draws none.
    public var hasVisibleSize: Bool {
        let rectangle = boxRectangle
        // A polyline along one level or upright line has a box without height or width, as a line has.
        let isLinear = kind.isSegment || kind == .polyline
        return isLinear ? hypot(rectangle.width, rectangle.height) >= 2 : rectangle.width >= 2 && rectangle.height >= 2
    }

    // MARK: Pointing

    /// Whether a point of the page is on the shape: inside a box or polygon, filled or not, or near a
    /// line or polyline, `tolerance` points beyond its edge.
    public func contains(_ pagePoint: CGPoint, tolerance: CGFloat) -> Bool {
        let halfWidth = CGFloat(lineWidth) / 2
        switch kind {
        case .rectangle:
            return boxRectangle.insetBy(dx: -(halfWidth + tolerance), dy: -(halfWidth + tolerance)).contains(pagePoint)
        case .oval:
            let rectangle = boxRectangle
            let horizontalRadius = rectangle.width / 2 + halfWidth + tolerance, verticalRadius = rectangle.height / 2 + halfWidth + tolerance
            guard horizontalRadius > 0, verticalRadius > 0 else { return false }
            let horizontal = (pagePoint.x - rectangle.midX) / horizontalRadius, vertical = (pagePoint.y - rectangle.midY) / verticalRadius
            return horizontal * horizontal + vertical * vertical <= 1
        case .line, .arrow:
            return Self.distance(from: pagePoint, toSegmentFrom: start, to: end) <= halfWidth + tolerance
        case .polygon, .polyline:
            var points = vertices
            if kind == .polygon {
                if Self.outline(through: points, isClosed: true).contains(pagePoint) { return true }
                if let first = points.first { points.append(first) }
            }
            return zip(points, points.dropFirst()).contains { segment in
                Self.distance(from: pagePoint, toSegmentFrom: segment.0, to: segment.1) <= halfWidth + tolerance
            }
        }
    }

    /// The path through a polygon's or polyline's points.
    static func outline(through points: [CGPoint], isClosed: Bool) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        if isClosed { path.closeSubpath() }
        return path
    }

    /// The handles of the shape and where they are: a line's two points, the four corners of a box or of the box around a
    /// polygon's or polyline's points.
    public var handles: [(handle: PDFShapeHandle, pagePoint: CGPoint)] {
        var placed: [(handle: PDFShapeHandle, pagePoint: CGPoint)] = [(.start, start), (.end, end)]
        if !kind.isSegment {
            placed.append((.startHorizontalEndVertical, CGPoint(x: start.x, y: end.y)))
            placed.append((.endHorizontalStartVertical, CGPoint(x: end.x, y: start.y)))
        }
        return placed
    }

    /// The shape moved by `delta`, in page points.
    public func moved(by delta: CGVector) -> PDFShape {
        var moved = self
        moved.start = CGPoint(x: start.x + delta.dx, y: start.y + delta.dy)
        moved.end = CGPoint(x: end.x + delta.dx, y: end.y + delta.dy)
        return moved
    }

    /// The shape moved by `delta` with its middle kept on the page: past the edge it would be neither drawn nor there to
    /// click, so a drag that ends on the next page would lose it. A shape whose middle is past the edge already, as another
    /// app can leave it, does not jump back; it only goes no further.
    public func moved(by delta: CGVector, keepingMiddleIn pageBox: CGRect) -> PDFShape {
        let middle = CGPoint(x: boxRectangle.midX, y: boxRectangle.midY)
        let room = pageBox.union(CGRect(origin: middle, size: .zero))
        let newMiddle = CGPoint(x: min(max(middle.x + delta.dx, room.minX), room.maxX),
                                y: min(max(middle.y + delta.dy, room.minY), room.maxY))
        return moved(by: CGVector(dx: newMiddle.x - middle.x, dy: newMiddle.y - middle.y))
    }

    /// The shape with one handle dragged to a point of the page; the opposite handle stays.
    public func moving(_ handle: PDFShapeHandle, to pagePoint: CGPoint) -> PDFShape {
        var reshaped = self
        switch handle {
        case .start: reshaped.start = pagePoint
        case .end: reshaped.end = pagePoint
        case .startHorizontalEndVertical:
            reshaped.start.x = pagePoint.x
            reshaped.end.y = pagePoint.y
        case .endHorizontalStartVertical:
            reshaped.end.x = pagePoint.x
            reshaped.start.y = pagePoint.y
        }
        return reshaped
    }

    static func distance(from point: CGPoint, toSegmentFrom start: CGPoint, to end: CGPoint) -> CGFloat {
        let segment = CGVector(dx: end.x - start.x, dy: end.y - start.y)
        let lengthSquared = segment.dx * segment.dx + segment.dy * segment.dy
        guard lengthSquared > 0 else { return hypot(point.x - start.x, point.y - start.y) }
        let fraction = min(1, max(0, ((point.x - start.x) * segment.dx + (point.y - start.y) * segment.dy) / lengthSquared))
        return hypot(point.x - (start.x + segment.dx * fraction), point.y - (start.y + segment.dy * fraction))
    }

    // MARK: The annotation

    /// The standard annotation for this shape. PDFKit writes its appearance (`/AP`) with
    /// the file, so readers that draw only appearances show it too. A shape read from a
    /// file keeps its author; a new one gets `authorName`. `isForWrittenDocument` says the annotation goes into a document
    /// that is written rather than shown: PDFKit draws a polygon or polyline only with Graphite's own drawing, which
    /// differs between the two (`PDFVertexShapeAnnotation`).
    func makeAnnotation(authorName: String?, isForWrittenDocument: Bool = false) -> PDFAnnotation {
        let annotationBounds = bounds
        let annotation: PDFAnnotation
        if kind.hasVertices {
            annotation = PDFVertexShapeAnnotation(bounds: annotationBounds, type: kind.annotationSubtype, drawsAppearance: isForWrittenDocument)
            let coordinates = vertices.flatMap { point in [NSNumber(value: Double(point.x)), NSNumber(value: Double(point.y))] }
            annotation.setValue(coordinates, forAnnotationKey: PDFPageManager.verticesKey)
        } else if isTape {
            annotation = PDFShownShapeAnnotation(bounds: annotationBounds, forType: kind.annotationSubtype, withProperties: nil)
        } else {
            annotation = PDFAnnotation(bounds: annotationBounds, forType: kind.annotationSubtype, withProperties: nil)
        }
        if isTape { annotation.setValue(NSNumber(value: true), forAnnotationKey: PDFPageManager.tapeKey) }
        let border = PDFBorder()
        border.lineWidth = kind.isSegment ? CGFloat(lineWidth) : max(Self.widthOfNoBorder, CGFloat(lineWidth))
        if !dashLengths.isEmpty {
            border.style = .dashed
            border.dashPattern = dashLengths.map { length in NSNumber(value: length) }
        }
        annotation.border = border
        annotation.color = Self.platformColor(borderColor, opacity: opacity.line)
        if let fillColor { annotation.interiorColor = Self.platformColor(fillColor, opacity: opacity.inside) }
        if kind.isSegment {
            // Relative to the rectangle's corner, as PDFKit keeps them; it writes `/L` in page space.
            annotation.startPoint = CGPoint(x: start.x - annotationBounds.minX, y: start.y - annotationBounds.minY)
            annotation.endPoint = CGPoint(x: end.x - annotationBounds.minX, y: end.y - annotationBounds.minY)
            annotation.startLineStyle = lineEndings?.start ?? .none
            annotation.endLineStyle = lineEndings?.end ?? (kind == .arrow ? .openArrow : .none)
            if let headFill = lineEndings?.fillColor { annotation.interiorColor = Self.platformColor(headFill, opacity: opacity.inside) }
        }
        if let contents { annotation.contents = contents }
        PDFAnnotationAuthor.write(author ?? authorName, on: annotation)
        annotation.shouldPrint = true
        annotation.setPersistentName(name)
        return annotation
    }

    /// Whether an annotation is a shape Graphite reads: a `/Square`, `/Circle` or `/Line`, or a `/Polygon` or `/PolyLine`
    /// it can write again as it is (`PDFShapeVertices`).
    public static func isShape(_ annotation: PDFAnnotation) -> Bool {
        // Read once, not for each kind: every stroke of a page is asked.
        guard let annotationType = annotation.type,
              let kind = PDFShapeKind.allCases.first(where: { kind in kind.annotationTypeName == annotationType }) else { return false }
        return !kind.hasVertices || PDFShapeVertices.points(of: annotation) != nil
    }

    #if canImport(UIKit)
    static func platformColor(_ color: PDFTextColor, opacity: Double) -> UIColor {
        UIColor(red: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: CGFloat(max(leastWrittenOpacity, opacity)))
    }

    private static func textColor(of color: UIColor) -> PDFTextColor? { textColor(of: color.cgColor) }
    #else
    static func platformColor(_ color: PDFTextColor, opacity: Double) -> NSColor {
        NSColor(srgbRed: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: CGFloat(max(leastWrittenOpacity, opacity)))
    }

    private static func textColor(of color: NSColor) -> PDFTextColor? { textColor(of: color.cgColor) }
    #endif

    /// A colour in sRGB; nil for a transparent one, which PDFKit gives for a missing `/C` or `/IC`.
    private static func textColor(of color: CGColor) -> PDFTextColor? {
        guard let components = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                               intent: .defaultIntent, options: nil)?.components,
              components.count >= 3, components.count < 4 || components[3] > 0 else { return nil }
        return PDFTextColor(red: Double(components[0]), green: Double(components[1]), blue: Double(components[2]))
    }
}

extension PDFPageManager {
    /// A new annotation rather than new bounds, as for a picture: PDFKit would show one read
    /// from a file with the appearance it was written with. It keeps the former's author.
    static func replaceShape(_ reference: PDFAnnotationReference, with shape: PDFShape, on page: PDFPage, isForWrittenDocument: Bool,
                             authorName: String?) throws {
        guard let annotation = referencedAnnotation(reference, on: page), PDFShape.isShape(annotation) else { throw PDFShapeError.shapeMissing }
        var replacement = shape
        replacement.author = shape.author ?? annotation.userName
        replaceKeepingItsPlace(annotation, on: page, removeFormer: {
            removePopup(of: annotation, from: page)
            page.removeAnnotation(annotation)
        }, addReplacement: {
            page.addAnnotation(replacement.makeAnnotation(authorName: authorName, isForWrittenDocument: isForWrittenDocument))
        })
    }
}
