/**
 * File: ImportedShape.swift
 * -------------------------
 * Layer: Planning
 * Description: A shape of an imported page that Graphite keeps as an editable shape, and the pictures and shapes of a
 *              page as one list in drawing order.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import CoreGraphics
import Foundation

/// A shape Graphite can keep as one of its own editable shapes: an upright rectangle or ellipse, or a straight line.
/// Positions are page points, y downwards, like every position of an `ImportedPagePlan`.
public struct ImportedShape: Sendable, Equatable {
    public enum Kind: Sendable, Hashable, CaseIterable {
        case rectangle, oval, line
    }

    /// The smallest side of a box and the shortest line Graphite keeps (`PDFShape.hasVisibleSize`), in points.
    static let smallestSizeInPoints = 2.0

    public let kind: Kind
    /// Two opposite corners of a box, or the ends of a line, on the middle of the drawn border: the border reaches half
    /// its width beyond them, as both source apps draw it.
    public let start: CGPoint
    public let end: CGPoint
    public let lineColor: NotebookImportColor
    /// Zero for a box without a border.
    public let lineWidth: Double
    /// The inside of a box; nil leaves it clear. A line has none.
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

    public init(kind: Kind, start: CGPoint, end: CGPoint, appearance: Appearance) {
        self.kind = kind
        self.start = start
        self.end = end
        lineColor = appearance.lineColor
        lineWidth = appearance.lineWidth
        fillColor = kind == .line ? nil : appearance.fillColor
        dashLengths = appearance.dashLengths
    }

    /// False when a damaged source places it, or makes its line, beyond `ImportedStroke.greatestDistanceInPoints`.
    var isNearThePage: Bool {
        ImportedStroke.isUsable(start) && ImportedStroke.isUsable(end) && (0...ImportedStroke.greatestDistanceInPoints).contains(lineWidth)
    }

    /// The rectangle between the two points, the border's outer half not included.
    public var box: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }
}

/// A picture or a shape of a page. Graphite stacks both with the page's ink, which is one layer.
public enum ImportedPageObject: Sendable, Equatable {
    case picture(ImportedPicture)
    case shape(ImportedShape)

    public enum Kind: Sendable, Hashable, CaseIterable {
        case picture, shape
    }

    public var kind: Kind {
        switch self {
        case .picture: .picture
        case .shape: .shape
        }
    }
}

/// Why a shape arrived as ink along its outline instead of as an editable shape.
public enum ImportShapeAsInkReason: Sendable, Hashable, CaseIterable {
    /// A rectangle or an ellipse at an angle: Graphite's stand upright.
    case turned
    /// A polygon or a line with several corners.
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
