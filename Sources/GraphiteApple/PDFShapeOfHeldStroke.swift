/**
 * File: PDFShapeOfHeldStroke.swift
 * --------------------------------
 * Layer: Apple
 * Description: The shape of a PDF page a pen stroke held into its shape becomes: an upright rectangle, a polygon, an oval,
 *              a line or an arrow, in the pen's color and width.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation
import GraphiteCore

extension PDFShape {
    /// How far, in the drawing's points, the side of an upright rectangle may stray, and two radii differ in a circle.
    private static let uprightTolerance: CGFloat = 0.01
    /// How far, in radians, an oval's angle may be from upright or level.
    private static let uprightAngleTolerance = 0.001

    /// Whether a PDF page keeps a stroke's shape as a shape of its own: every one but an arc, with a head or without, and an
    /// oval at an angle, which no shape of a page holds.
    public static func holds(_ recognized: RecognizedShape) -> Bool {
        switch recognized {
        case .line, .arrow: true
        case .polygon(let corners): (3...maximumVertexCount).contains(corners.count)
        case .ellipse(_, let horizontalRadius, let verticalRadius, let rotation):
            uprightRadii(horizontalRadius: horizontalRadius, verticalRadius: verticalRadius, rotation: rotation) != nil
        case .arc, .curvedArrow: false
        }
    }

    /// The shape a stroke held into `recognized`, given in the drawing's coordinates, becomes on a page; nil where the page
    /// holds no such shape (`holds`). `width` is the pen's drawn width in the drawing's points.
    public init?(held recognized: RecognizedShape, coordinates: PageCoordinates, color: VectorInkColor, width: CGFloat) {
        let borderColor = PDFTextColor(red: color.red, green: color.green, blue: color.blue)
        let opacity = PDFShapeOpacity(line: color.alpha, inside: color.alpha)
        let lineWidth = Double(width * coordinates.cropBox.width / coordinates.overlaySize.width)
        func box(_ kind: PDFShapeKind, _ rectangle: CGRect) -> PDFShape {
            PDFShape(kind: kind, start: coordinates.pdfPoint(fromOverlay: CGPoint(x: rectangle.minX, y: rectangle.minY)),
                     end: coordinates.pdfPoint(fromOverlay: CGPoint(x: rectangle.maxX, y: rectangle.maxY)),
                     borderColor: borderColor, lineWidth: lineWidth, opacity: opacity)
        }
        func segment(_ kind: PDFShapeKind, _ start: CGPoint, _ end: CGPoint) -> PDFShape {
            PDFShape(kind: kind, start: coordinates.pdfPoint(fromOverlay: start), end: coordinates.pdfPoint(fromOverlay: end),
                     borderColor: borderColor, lineWidth: lineWidth, opacity: opacity)
        }
        guard Self.holds(recognized) else { return nil }
        switch recognized {
        case .line(let start, let end):
            self = segment(.line, start, end)
        case .arrow(let start, let end):
            self = segment(.arrow, start, end)
        case .ellipse(let center, let horizontalRadius, let verticalRadius, let rotation):
            guard let radii = Self.uprightRadii(horizontalRadius: horizontalRadius, verticalRadius: verticalRadius,
                                                rotation: rotation) else { return nil }
            self = box(.oval, CGRect(x: center.x - radii.width, y: center.y - radii.height, width: 2 * radii.width, height: 2 * radii.height))
        case .polygon(let corners):
            if let rectangle = Self.uprightRectangle(corners) {
                self = box(.rectangle, rectangle)
            } else {
                guard let polygon = PDFShape(kind: .polygon, vertices: corners.map(coordinates.pdfPoint(fromOverlay:)),
                                             borderColor: borderColor, lineWidth: lineWidth, opacity: opacity) else { return nil }
                self = polygon
            }
        case .arc, .curvedArrow:
            return nil
        }
    }

    /// The horizontal and vertical radius of an oval that stands upright or lies level, or of a circle; nil at any other angle.
    private static func uprightRadii(horizontalRadius: Double, verticalRadius: Double, rotation: Double) -> CGSize? {
        if abs(horizontalRadius - verticalRadius) < uprightTolerance { return CGSize(width: horizontalRadius, height: verticalRadius) }
        let quarterTurns = (rotation / (.pi / 2)).rounded()
        guard abs(rotation - quarterTurns * .pi / 2) < uprightAngleTolerance else { return nil }
        let isOnItsSide = Int(quarterTurns) % 2 != 0
        return isOnItsSide ? CGSize(width: verticalRadius, height: horizontalRadius) : CGSize(width: horizontalRadius, height: verticalRadius)
    }

    /// The rectangle four corners make when its sides are level and upright; nil otherwise.
    private static func uprightRectangle(_ corners: [CGPoint]) -> CGRect? {
        guard corners.count == 4 else { return nil }
        let sides = corners.indices.map { index in
            (start: corners[index], end: corners[(index + 1) % corners.count])
        }
        let isLevel = sides.map { side in abs(side.end.y - side.start.y) < uprightTolerance }
        let isUpright = sides.map { side in abs(side.end.x - side.start.x) < uprightTolerance }
        // Level and upright sides take turns, so the outline does not cross itself.
        guard sides.indices.allSatisfy({ index in isLevel[index] != isUpright[index] && isLevel[index] != isLevel[(index + 1) % sides.count] })
        else { return nil }
        let horizontals = corners.map(\.x), verticals = corners.map(\.y)
        guard let minimumX = horizontals.min(), let maximumX = horizontals.max(),
              let minimumY = verticals.min(), let maximumY = verticals.max() else { return nil }
        return CGRect(x: minimumX, y: minimumY, width: maximumX - minimumX, height: maximumY - minimumY)
    }
}
