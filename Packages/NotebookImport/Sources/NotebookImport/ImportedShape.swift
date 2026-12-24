/**
 * File: ImportedShape.swift
 * -------------------------
 * Layer: Planning
 * Description: A shape of an imported page that Graphite keeps as an editable shape, and the pictures, shapes and text
 *              boxes of a page as one list in drawing order.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation

/// A shape Graphite can keep as one of its own editable shapes: an upright rectangle or ellipse, a straight line, a closed
/// polygon (a rectangle at an angle is one) or an open line with corners. Positions are page points, y downwards, like
/// every position of an `ImportedPagePlan`.
public struct ImportedShape: Sendable, Equatable {
    public enum Kind: Sendable, Hashable, CaseIterable {
        case rectangle, oval, line, polygon, polyline
    }

    /// The smallest side of a box and the shortest line Graphite keeps (`PDFShape.hasVisibleSize`), in points.
    static let smallestSizeInPoints = 2.0
    /// The most corners of a polygon or polyline Graphite keeps (`PDFShape.maximumVertexCount`).
    public static let mostVertices = 4_096

    public let kind: Kind
    /// Two opposite corners of a box, of the box around a polygon or polyline, or the ends of a line, on the middle of
    /// the drawn border: the border reaches half its width beyond them, as both source apps draw it.
    public let start: CGPoint
    public let end: CGPoint
    /// The corners of a polygon or the points of a polyline, in drawing order; empty for the other kinds.
    public let vertices: [CGPoint]
    public let lineColor: NotebookImportColor
    /// Zero for a box or polygon without a border.
    public let lineWidth: Double
    /// The inside of a box or polygon; nil leaves it clear. A line or polyline has none.
    public let fillColor: NotebookImportColor?
    /// The dashes and gaps of the border in points; empty for an unbroken one.
    public let dashLengths: [Double]

    public init(kind: Kind, start: CGPoint, end: CGPoint, lineColor: NotebookImportColor, lineWidth: Double,
                fillColor: NotebookImportColor? = nil) {
        self.init(kind: kind, start: start, end: end, appearance: Appearance(lineColor: lineColor, lineWidth: lineWidth, fillColor: fillColor))
    }

    /// How a shape is drawn, apart from where.
    public struct Appearance: Sendable, Equatable {
        public var lineColor: NotebookImportColor
        public var lineWidth: Double
        public var fillColor: NotebookImportColor?
        public var dashLengths: [Double]

        public init(lineColor: NotebookImportColor, lineWidth: Double, fillColor: NotebookImportColor? = nil, dashLengths: [Double] = []) {
            self.lineColor = lineColor
            self.lineWidth = lineWidth
            self.fillColor = fillColor
            self.dashLengths = dashLengths
        }
    }

    /// A rectangle, an oval or a line between `start` and `end`. A polygon or polyline comes from its points
    /// (`init(vertices:isClosed:appearance:)`); made here, it is its box or the box's diagonal, as `PDFShape` makes it.
    public init(kind: Kind, start: CGPoint, end: CGPoint, appearance: Appearance) {
        let vertices: [CGPoint] = switch kind {
        case .polygon: [start, CGPoint(x: end.x, y: start.y), end, CGPoint(x: start.x, y: end.y)]
        case .polyline: [start, end]
        case .rectangle, .oval, .line: []
        }
        self.init(kind: kind, start: start, end: end, vertices: vertices, appearance: appearance)
    }

    /// A closed polygon, or an open line with corners, through `vertices`, of which there is at least one.
    public init(vertices: [CGPoint], isClosed: Bool, appearance: Appearance) {
        var box = CGRect.null
        for vertex in vertices { box = box.union(CGRect(origin: vertex, size: .zero)) }
        self.init(kind: isClosed ? .polygon : .polyline, start: CGPoint(x: box.minX, y: box.minY), end: CGPoint(x: box.maxX, y: box.maxY),
                  vertices: vertices, appearance: appearance)
    }

    private init(kind: Kind, start: CGPoint, end: CGPoint, vertices: [CGPoint], appearance: Appearance) {
        self.kind = kind
        self.start = start
        self.end = end
        self.vertices = vertices
        lineColor = appearance.lineColor
        lineWidth = appearance.lineWidth
        fillColor = kind == .line || kind == .polyline ? nil : appearance.fillColor
        dashLengths = appearance.dashLengths
    }

    /// False when a damaged source places it, or makes its line, beyond `ImportedStroke.greatestDistanceInPoints`.
    var isNearThePage: Bool {
        ImportedStroke.isUsable(start) && ImportedStroke.isUsable(end) && vertices.allSatisfy(ImportedStroke.isUsable)
            && (0...ImportedStroke.greatestDistanceInPoints).contains(lineWidth)
    }

    /// The rectangle between the two points, the border's outer half not included.
    public var box: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }
}

/// A picture, a shape or a text box of a page. Graphite stacks all of them with the page's ink, which is one layer.
public enum ImportedPageObject: Sendable, Equatable {
    case picture(ImportedPicture)
    case shape(ImportedShape)
    case textBox(ImportedTextBox)

    public enum Kind: Sendable, Hashable, CaseIterable {
        case picture, shape, textBox
    }

    public var kind: Kind {
        switch self {
        case .picture: .picture
        case .shape: .shape
        case .textBox: .textBox
        }
    }
}

/// Why a shape arrived as ink along its outline instead of as an editable shape.
public enum ImportShapeAsInkReason: Sendable, Hashable, CaseIterable {
    /// An ellipse at an angle: Graphite's stand upright.
    case turned
    /// A polygon or a line with more corners than a Graphite shape holds (`ImportedShape.mostVertices`).
    case manyCorners
    /// An arc or a curved line.
    case curved
    /// Drawn with a highlighter, which belongs with the page's other highlighting.
    case highlighter
    /// Smaller than the smallest shape Graphite keeps, or without a width.
    case tooSmall
    /// A line that runs past the page's top or bottom edge, onto another page.
    case crossesPages
}
