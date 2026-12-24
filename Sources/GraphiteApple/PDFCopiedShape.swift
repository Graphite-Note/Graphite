/**
 * File: PDFCopiedShape.swift
 * --------------------------
 * Layer: Apple
 * Description: A page's shape as the lasso copies, duplicates and pastes it, in a page canvas's drawing coordinates,
 *              and the ink stroke it becomes where there are no page shapes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation
import GraphiteCore
import PDFKit
import PencilKit

extension PDFShapeKind: Codable {}

extension PDFShape {
    /// Where the lasso's frame put a shape of a page: `transform`, in the drawing's coordinates, scales evenly and moves, so
    /// a polygon's corners keep their places in its box. The line is as much wider as the shape is larger, as ink's is.
    public func placed(by transform: CGAffineTransform, coordinates: PageCoordinates) -> PDFShape {
        func placed(_ point: CGPoint) -> CGPoint {
            coordinates.pdfPoint(fromOverlay: coordinates.overlayPoint(fromPDF: point).applying(transform))
        }
        var shape = self
        shape.start = placed(start)
        shape.end = placed(end)
        let scale = abs(transform.a * transform.d - transform.b * transform.c).squareRoot()
        if abs(scale - 1) >= 0.001 { shape.lineWidth = lineWidth * Double(scale) }
        return shape
    }

    /// The shape in another colour, as the lasso's swatches give ink one: its line, or the inside of one that shows no
    /// line, and of tape, which is its inside.
    public func colored(_ color: PDFTextColor) -> PDFShape {
        var shape = self
        if isTape || (fillColor != nil && lineWidth < Double(Self.thinnestStrokedWidth) && !kind.isSegment) {
            shape.fillColor = color
        } else {
            shape.borderColor = color
        }
        return shape
    }
}

/// A shape apart from its page. Its points are in the drawing's coordinates, which count downward from the top-left corner
/// of the unturned page in the page's points, as ink's do, so it pastes beside ink where it lay beside it.
public struct PDFCopiedShape: Codable, Equatable, Sendable {
    public var kind: PDFShapeKind
    /// A polygon's corners or a polyline's points; the two points that place any other kind.
    public var points: [CGPoint]
    public var borderColor: PDFTextColor
    public var fillColor: PDFTextColor?
    public var lineWidth: Double
    public var dashLengths: [Double]
    public var lineOpacity: Double
    public var insideOpacity: Double
    public var isTape: Bool
    public var contents: String?
    /// Another application's line ends, as `PDFLineStyle`'s numbers; nil for Graphite's own.
    var startLineEnding: Int?
    var endLineEnding: Int?

    /// The spacing of the points along the outline of the stroke a shape becomes, in points.
    private static let inkPointSpacing: Double = 4

    /// - Parameter opacity: As `PDFShapeOpacity(of:)` reads it from the shape's annotation.
    public init(_ shape: PDFShape, opacity: PDFShapeOpacity, coordinates: PageCoordinates) {
        kind = shape.kind
        points = (shape.kind.hasVertices ? shape.vertices : [shape.start, shape.end]).map(coordinates.overlayPoint(fromPDF:))
        borderColor = shape.borderColor
        fillColor = shape.fillColor
        lineWidth = shape.lineWidth
        dashLengths = shape.dashLengths
        lineOpacity = opacity.line
        insideOpacity = opacity.inside
        isTape = shape.isTape
        contents = shape.contents
        startLineEnding = shape.lineEndings?.start.rawValue
        endLineEnding = shape.lineEndings?.end.rawValue
    }

    /// The shape on a page, with a name of its own unless one is given; nil for points no shape can be made of.
    public func shape(named name: String = UUID().uuidString, coordinates: PageCoordinates) -> PDFShape? {
        let pagePoints = points.map(coordinates.pdfPoint(fromOverlay:))
        guard pagePoints.allSatisfy({ point in point.x.isFinite && point.y.isFinite }) else { return nil }
        let opacity = PDFShapeOpacity(line: lineOpacity, inside: insideOpacity)
        if kind.hasVertices {
            return PDFShape(kind: kind, vertices: pagePoints, name: name, borderColor: borderColor, fillColor: fillColor,
                            lineWidth: lineWidth, contents: contents, dashLengths: dashLengths, opacity: opacity)
        }
        guard pagePoints.count == 2, let start = pagePoints.first, let end = pagePoints.last else { return nil }
        var endings: PDFShapeLineEndings?
        if let startLineEnding, let endLineEnding, let startStyle = PDFLineStyle(rawValue: startLineEnding),
           let endStyle = PDFLineStyle(rawValue: endLineEnding) {
            endings = PDFShapeLineEndings(start: startStyle, end: endStyle)
        }
        return PDFShape(name: name, kind: kind, start: start, end: end, borderColor: borderColor, fillColor: fillColor, lineWidth: lineWidth,
                        contents: contents, dashLengths: dashLengths, lineEndings: endings, opacity: opacity, isTape: isTape)
    }

    /// Moved and resized as the lasso's frame was; the transform scales evenly, and the line is as much wider as the shape
    /// is larger, as ink's is.
    public func transformed(by transform: CGAffineTransform) -> PDFCopiedShape {
        var transformed = self
        transformed.points = points.map { point in point.applying(transform) }
        let scale = abs(transform.a * transform.d - transform.b * transform.c).squareRoot()
        if abs(scale - 1) >= 0.001 { transformed.lineWidth = lineWidth * Double(scale) }
        return transformed
    }

    /// The upright rectangle the shape covers, its line included, in the drawing's coordinates.
    public var drawingBounds: CGRect {
        points.reduce(CGRect.null) { bounds, point in bounds.union(CGRect(origin: point, size: .zero)) }
            .insetBy(dx: -CGFloat(lineWidth) / 2, dy: -CGFloat(lineWidth) / 2)
    }

    /// The points along the outline, as a stroke that draws the shape goes.
    private var outlinePoints: [CGPoint] {
        guard let first = points.first, let last = points.last else { return [] }
        let box = CGRect(x: min(first.x, last.x), y: min(first.y, last.y), width: abs(last.x - first.x), height: abs(last.y - first.y))
        let recognized: RecognizedShape
        switch kind {
        case .rectangle:
            recognized = .polygon(corners: [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
                                            CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)])
        case .oval:
            recognized = .ellipse(center: CGPoint(x: box.midX, y: box.midY), horizontalRadius: Double(box.width / 2),
                                  verticalRadius: Double(box.height / 2), rotation: 0)
        case .line: recognized = .line(start: first, end: last)
        case .arrow: recognized = .arrow(start: first, end: last)
        case .polygon: recognized = .polygon(corners: points)
        case .polyline:
            return zip(points, points.dropFirst()).flatMap { segment in
                RecognizedShape.line(start: segment.0, end: segment.1).outlinePoints(spacing: Self.inkPointSpacing)
            }
        }
        return recognized.outlinePoints(spacing: Self.inkPointSpacing)
    }

    /// The shape as a pen stroke, for a drawing and for other applications, which hold no page shapes: its outline in its
    /// colour and width, without its fill or dashes. Nil for a shape without points.
    public func inkStroke(creationDate: Date) -> PKStroke? {
        let locations = outlinePoints
        guard locations.count >= 2 else { return nil }
        let side = PencilStrokeSampler.pointSize(forDrawnWidth: CGFloat(max(lineWidth, 1)), inkType: .pen)
        let strokePoints = locations.enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) / 60, size: CGSize(width: side, height: side), opacity: 1,
                          force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: PDFShape.platformColor(borderColor, opacity: lineOpacity)),
                        path: PKStrokePath(controlPoints: strokePoints, creationDate: creationDate))
    }
}
