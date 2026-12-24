/**
 * File: PDFVertexShapeAnnotation.swift
 * ------------------------------------
 * Layer: Apple
 * Description: The `/Polygon` and `/PolyLine` annotations of PDF shapes: the points of one Graphite can write again, and
 *              the annotation that draws a shape Graphite makes, for which PDFKit has no drawing of its own.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation
import PDFKit

/// The points of a `/Polygon` or `/PolyLine` annotation.
enum PDFShapeVertices {
    private static let intentKey = PDFAnnotationKey(rawValue: "/IT")
    private static let borderEffectKey = PDFAnnotationKey(rawValue: "/BE")
    /// The border effect's style for a cloudy border (`/BE << /S /C >>`).
    private static let cloudyStyle = "/C"

    /// The points in drawing order, in page space. Nil for one written again it would not be what it is: a cloud or a
    /// measurement (`/IT`), a cloudy border (`/BE`), ends with arrowheads or dots (`/LE`). PDFKit shows those from
    /// their appearance, and Graphite does not take them for shapes. Nil too without whole, finite pairs of numbers,
    /// at most `PDFShape.maximumVertexCount` of them.
    static func points(of annotation: PDFAnnotation) -> [CGPoint]? {
        guard annotation.value(forAnnotationKey: intentKey) == nil, !hasCloudyBorder(annotation),
              annotation.startLineStyle == .none, annotation.endLineStyle == .none,
              let numbers = annotation.value(forAnnotationKey: PDFPageManager.verticesKey) as? [NSNumber],
              numbers.count.isMultiple(of: 2), numbers.count >= 4, numbers.count <= PDFShape.maximumVertexCount * 2 else { return nil }
        let coordinates = numbers.map(\.doubleValue)
        guard coordinates.allSatisfy(\.isFinite) else { return nil }
        return stride(from: 0, to: coordinates.count, by: 2).map { index in CGPoint(x: coordinates[index], y: coordinates[index + 1]) }
    }

    private static func hasCloudyBorder(_ annotation: PDFAnnotation) -> Bool {
        let effect = annotation.value(forAnnotationKey: borderEffectKey) as? NSDictionary
        return effect?["/S"] as? String == cloudyStyle
    }
}

/// A polygon or polyline Graphite adds. PDFKit draws these two only from an appearance they have, so a new one draws
/// itself, from the annotation's own values: on a shown page with the page's transform, and into a written document as the
/// appearance (`/AP`) other readers show. PDFKit gives a subclass no way to tell the two apart, so each annotation is made
/// for one of them (`drawsAppearance`), as for Graphite's ink (`PDFOutlinedInkAnnotation`). One read from the file has its
/// appearance, and is an ordinary annotation.
final class PDFVertexShapeAnnotation: PDFAnnotation {
    /// False, as zeroed by a copy through Objective-C until `copy(with:)` sets it, draws on a shown page.
    private var drawsAppearance = false

    init(bounds: CGRect, type: PDFAnnotationSubtype, drawsAppearance: Bool) {
        self.drawsAppearance = drawsAppearance
        super.init(bounds: bounds, forType: type, withProperties: nil)
    }

    override init(bounds: CGRect, forType annotationType: PDFAnnotationSubtype, withProperties properties: [AnyHashable: Any]?) {
        super.init(bounds: bounds, forType: annotationType, withProperties: properties)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func copy(with zone: NSZone? = nil) -> Any {
        let copiedAnnotation = super.copy(with: zone)
        (copiedAnnotation as? PDFVertexShapeAnnotation)?.drawsAppearance = drawsAppearance
        return copiedAnnotation
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard let page, let points = PDFShapeVertices.points(of: self) else {
            super.draw(with: box, in: context)
            return
        }
        context.saveGState()
        defer { context.restoreGState() }
        if drawsAppearance {
            // The points are in page space, but PDFKit generates the appearance with the MediaBox's origin as the origin.
            let mediaBoxOrigin = page.bounds(for: .mediaBox).origin
            context.translateBy(x: -mediaBoxOrigin.x, y: -mediaBoxOrigin.y)
        } else {
            page.transform(context, for: box)
        }
        let isClosed = type == PDFShapeKind.polygon.annotationTypeName
        let outline = PDFShape.outline(through: points, isClosed: isClosed)
        if isClosed, let fillColor = interiorColor?.cgColor, fillColor.alpha > 0 {
            context.addPath(outline)
            context.setFillColor(fillColor)
            context.fillPath()
        }
        stroke(outline, in: context)
    }

    private func stroke(_ outline: CGPath, in context: CGContext) {
        let width = border?.lineWidth ?? 1
        guard width >= PDFShape.thinnestStrokedWidth, color.cgColor.alpha > 0 else { return }
        context.addPath(outline)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        // Round, so a sharp corner reaches no further past its point than half the width, inside the annotation's rectangle.
        context.setLineJoin(.round)
        let dashes = border?.style == .dashed ? (border?.dashPattern as? [NSNumber] ?? []).map { length in CGFloat(length.doubleValue) } : []
        if dashes.contains(where: { length in length > 0 }) {
            context.setLineDash(phase: 0, lengths: dashes)
        } else {
            context.setLineCap(.round)
        }
        context.strokePath()
    }
}
