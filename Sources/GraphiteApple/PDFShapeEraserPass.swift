/**
 * File: PDFShapeEraserPass.swift
 * ------------------------------
 * Layer: Apple
 * Description: What the object eraser takes of a PDF page's shapes: whether a point touches a shape's outline, and the
 *              shapes of a page that one pass of the eraser has touched.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */
import CoreGraphics
import PDFKit

extension PDFShape {
    /// Whether the eraser at a point of the page is within `reach` of the shape's outline. Unlike a tap (`contains`), the
    /// inside of a box is not on it, filled or not, so writing in or on a box is erased without the box.
    public func isTouched(at pagePoint: CGPoint, reach: CGFloat) -> Bool {
        let showsBorder = lineWidth >= Double(Self.thinnestStrokedWidth) || kind.isSegment
        guard fillColor != nil || showsBorder else { return false }
        let margin = CGFloat(lineWidth) / 2 + reach
        switch kind {
        case .rectangle:
            guard boxRectangle.insetBy(dx: -margin, dy: -margin).contains(pagePoint) else { return false }
            let isWellInside = boxRectangle.width > 2 * margin && boxRectangle.height > 2 * margin
                && boxRectangle.insetBy(dx: margin, dy: margin).contains(pagePoint)
            return !isWellInside
        case .oval:
            guard contains(pagePoint, tolerance: reach) else { return false }
            let horizontalRadius = boxRectangle.width / 2 - margin, verticalRadius = boxRectangle.height / 2 - margin
            guard horizontalRadius > 0, verticalRadius > 0 else { return true }
            let horizontal = (pagePoint.x - boxRectangle.midX) / horizontalRadius, vertical = (pagePoint.y - boxRectangle.midY) / verticalRadius
            return horizontal * horizontal + vertical * vertical >= 1
        case .line, .arrow:
            return contains(pagePoint, tolerance: reach)
        case .polygon, .polyline:
            var points = vertices
            if kind == .polygon, let first = points.first { points.append(first) }
            return zip(points, points.dropFirst()).contains { segment in
                Self.distance(from: pagePoint, toSegmentFrom: segment.0, to: segment.1) <= margin
            }
        }
    }
}

extension PDFShape {
    /// Whether a tap of the lasso at a point of the page is on what the shape shows: near its outline, or inside it where
    /// it is filled.
    public func isTouchedOrFilled(at pagePoint: CGPoint, reach: CGFloat) -> Bool {
        if isTouched(at: pagePoint, reach: reach) { return true }
        guard fillColor != nil, !kind.isSegment else { return false }
        // The fill of an open polyline closes it.
        if kind == .polyline { return Self.outline(through: vertices, isClosed: true).contains(pagePoint) }
        return contains(pagePoint, tolerance: reach)
    }
}

/// The shapes of one page that one pass of the object eraser can take, read once as the pass begins, and those it has
/// touched. Tape is left alone: it hides what is written under it, and erasing there is not meant for it.
@MainActor
public struct PDFShapeEraserPass {
    private var untouched: [(annotation: PDFAnnotation, shape: PDFShape)]
    /// The shapes the pass went over, in the order it did.
    public private(set) var touched: [PDFAnnotation] = []

    /// - Parameter isShown: Whether the annotation is on screen; one that is not is left alone.
    public init(page: PDFPage, isShown: (PDFAnnotation) -> Bool) {
        untouched = page.annotations.compactMap { annotation in
            guard PDFShape.isShape(annotation), isShown(annotation), let shape = PDFShape(annotation: annotation), !shape.isTape else { return nil }
            return (annotation, shape)
        }
    }

    /// Whether there is nothing on the page the pass could take.
    public var hasNothingToTake: Bool { untouched.isEmpty && touched.isEmpty }

    /// The shapes the eraser at a point of the page touches that it had not before.
    public mutating func touch(at pagePoint: CGPoint, reach: CGFloat) -> [PDFAnnotation] {
        let newlyTouched = untouched.filter { entry in entry.shape.isTouched(at: pagePoint, reach: reach) }.map(\.annotation)
        guard !newlyTouched.isEmpty else { return [] }
        untouched.removeAll { entry in newlyTouched.contains { annotation in annotation === entry.annotation } }
        touched += newlyTouched
        return newlyTouched
    }
}
