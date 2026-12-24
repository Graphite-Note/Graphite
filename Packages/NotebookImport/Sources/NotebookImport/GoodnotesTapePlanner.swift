import CoreGraphics
import Foundation

/// Turns Goodnotes tape into Graphite's. Goodnotes stores tape as a stroke whose center line has a width at each point
/// (`Docs/Goodnotes-format.md`); Graphite's tape is one straight strip of one width. A tape whose center line runs
/// straight on at one width fits; a curved one, one that goes back over itself, or one in another layout does not, and is
/// left out and counted.
enum GoodnotesTapePlanner {
    /// How far a straight strip's center line may stray from the segment between its ends, in points.
    static let straightnessToleranceInPoints = 0.75
    /// How far a point's width may be from the strip's widest, as a part of it.
    static let widthTolerance = 0.1
    /// A strip shorter than this, in points, is no strip.
    static let shortestLengthInPoints = 1.0

    /// The strip of a tape stroke, in page points with the stroke's offset; nil when it is not one straight strip.
    static func tape(for stroke: GoodnotesStroke) -> ImportedTape? {
        guard stroke.isTape, stroke.shape == nil, case .varyingWidth(let path) = stroke.path, let centerLine = path.centerLine else { return nil }
        let points = [centerLine.start] + centerLine.curves.flatMap { curve in [curve.control, curve.end] }
        guard points.allSatisfy({ point in point.point.x.isFinite && point.point.y.isFinite && point.width.isFinite }),
              stroke.offset.dx.isFinite, stroke.offset.dy.isFinite, let last = points.last else { return nil }
        let widest = points.map(\.width).max() ?? 0
        guard widest > 0, points.allSatisfy({ point in widest - point.width <= widest * widthTolerance }) else { return nil }
        let start = pagePoint(centerLine.start, offset: stroke.offset), end = pagePoint(last, offset: stroke.offset)
        guard isStraight(points.map { point in pagePoint(point, offset: stroke.offset) }, from: start, to: end) else { return nil }
        return ImportedTape(start: start, end: end, thickness: widest * GoodnotesPagePlanner.pointsPerUnit, color: stroke.color)
    }

    private static func pagePoint(_ point: GoodnotesWidthPoint, offset: CGVector) -> CGPoint {
        CGPoint(x: (point.point.x + offset.dx) * GoodnotesPagePlanner.pointsPerUnit, y: (point.point.y + offset.dy) * GoodnotesPagePlanner.pointsPerUnit)
    }

    /// Whether every point is on the segment and none goes back along it, within the tolerance. A quadratic curve stays
    /// within its three points, so its control points answer for it.
    private static func isStraight(_ points: [CGPoint], from start: CGPoint, to end: CGPoint) -> Bool {
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length >= shortestLengthInPoints else { return false }
        let direction = CGVector(dx: (end.x - start.x) / length, dy: (end.y - start.y) / length)
        var furthest = 0.0
        for point in points {
            let along = (point.x - start.x) * direction.dx + (point.y - start.y) * direction.dy
            let aside = (point.x - start.x) * direction.dy - (point.y - start.y) * direction.dx
            guard abs(aside) <= straightnessToleranceInPoints, along >= furthest - straightnessToleranceInPoints,
                  along <= length + straightnessToleranceInPoints else { return false }
            furthest = max(furthest, along)
        }
        return true
    }
}
