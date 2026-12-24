/**
 * File: NotabilityShapeSampling.swift
 * -----------------------------------
 * Layer: Planning
 * Description: Plans a Notability shape as an editable line or as ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import CoreGraphics
import Foundation

/// A Notability shape (`Docs/Notability-format.md`, Shapes) as ink: a straight line from start to end, or a quadratic
/// Bézier through the control point, at the shape's width, in page points, cut at the page's top and bottom edges as
/// a curve is (`NotabilityCurveSampling`). A straight line wholly on the page is one of Graphite's editable shapes
/// instead; the others arrive as ink drawn just before the curve they precede.
enum NotabilityShapeSampling {
    /// The shape as an editable line, or the reason it is drawn as ink.
    enum Plan: Equatable {
        case editable(ImportedShape)
        case ink(ImportShapeAsInkReason)
    }

    /// Nil when the shape is not a line, or stores no width or a place that is not a number.
    static func plan(for shape: NotabilityShape, transform: (CGPoint) -> CGPoint, pointsPerUnit: Double, pageHeightInPoints: Double) -> Plan? {
        guard shape.kind == .line, let unitWidth = shape.width, unitWidth.isFinite, unitWidth > 0 else { return nil }
        let start = transform(shape.start), end = transform(shape.end)
        guard [start.x, start.y, end.x, end.y].allSatisfy(\.isFinite) else { return nil }
        guard shape.quadraticControlPoint == nil else { return .ink(.curved) }
        guard min(start.y, end.y) >= 0, max(start.y, end.y) <= pageHeightInPoints else { return .ink(.crossesPages) }
        guard hypot(end.x - start.x, end.y - start.y) >= ImportedShape.smallestSizeInPoints else { return .ink(.tooSmall) }
        return .editable(ImportedShape(kind: .line, start: start, end: end, lineColor: shape.color, lineWidth: unitWidth * pointsPerUnit))
    }

    /// Nil when the shape is not a line or stores no width; no stroke when none of it is on the page. Points of a damaged
    /// note far outside the page are still in them (`ImportReportTally.usableStrokes`).
    static func strokes(for shape: NotabilityShape, transform: (CGPoint) -> CGPoint, pointsPerUnit: Double,
                        pageHeightInPoints: Double) -> [ImportedStroke]? {
        guard shape.kind == .line, let unitWidth = shape.width, unitWidth.isFinite, unitWidth > 0 else { return nil }
        let start = transform(shape.start), end = transform(shape.end)
        let points: [CGPoint]
        if let control = shape.quadraticControlPoint.map(transform) {
            points = [start] + BezierFlattening.quadraticParameters(start: start, control: control, end: end,
                                                                    tolerance: NotabilityCurveSampling.flatteningToleranceInPoints).map { parameter in
                BezierFlattening.quadraticPoint(start: start, control: control, end: end, at: parameter)
            }
        } else {
            points = ShapeOutlineSampling.polyline([start, end], closed: false)
        }
        let width = unitWidth * pointsPerUnit
        let samples = points.map { point in
            ImportedStrokeSample(location: point, width: width, force: nil, azimuthRadians: nil, altitudeRadians: nil)
        }
        return NotabilityCurveSampling.pieces(of: samples, pageHeightInPoints: pageHeightInPoints).map { piece in
            ImportedStroke(ink: .monoline, color: shape.color, samples: piece, outline: nil)
        }
    }
}
