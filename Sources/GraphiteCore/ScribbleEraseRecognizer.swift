/**
 * File: ScribbleEraseRecognizer.swift
 * -----------------------------------
 * Layer: Core
 * Description: Tells a scribble drawn over ink to erase it from writing and drawing, and which strokes it covers.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */
import Foundation
import CoreGraphics

/// The area a scribble covers: the convex hull of its points, in the drawing's coordinates.
public struct ScribbleArea: Equatable, Sendable {
    /// The hull's corners, counterclockwise in the mathematical sense; one or two corners
    /// when the scribble went back and forth along a single line.
    public let hullCorners: [CGPoint]
    /// The hull's bounds, without the margin.
    public let bounds: CGRect
    /// How far outside the hull a point still counts as covered, in the drawing's points:
    /// the scribble's ink reaches past the line its points follow.
    public let margin: Double

    /// Whether the point lies inside the hull or within the margin of it.
    public func contains(_ point: CGPoint) -> Bool {
        guard bounds.insetBy(dx: -margin, dy: -margin).contains(point) else { return false }
        if hullCorners.count >= 3, Self.isInsideConvexCorners(hullCorners, point) { return true }
        return Self.distance(from: point, toOutlineOf: hullCorners) <= margin
    }

    /// Whether most of a stroke lies inside the area: at least
    /// `ScribbleEraseRecognizer.minimumCoveredFraction` of its points, which are to be spaced
    /// evenly along the stroke so that the share of points is the share of its length.
    public func coversMostOf(_ strokePoints: [CGPoint]) -> Bool {
        guard !strokePoints.isEmpty else { return false }
        let coveredPointCount = strokePoints.reduce(0) { count, point in contains(point) ? count + 1 : count }
        return Double(coveredPointCount) >= ScribbleEraseRecognizer.minimumCoveredFraction * Double(strokePoints.count)
    }

    private static func isInsideConvexCorners(_ corners: [CGPoint], _ point: CGPoint) -> Bool {
        for (cornerIndex, corner) in corners.enumerated() {
            let nextCorner = corners[(cornerIndex + 1) % corners.count]
            let crossProduct = (nextCorner.x - corner.x) * (point.y - corner.y) - (nextCorner.y - corner.y) * (point.x - corner.x)
            if crossProduct < 0 { return false }
        }
        return true
    }

    private static func distance(from point: CGPoint, toOutlineOf corners: [CGPoint]) -> Double {
        guard let firstCorner = corners.first else { return .infinity }
        guard corners.count > 1 else { return ShapeRecognizer.distance(point, firstCorner) }
        return corners.indices.map { cornerIndex in
            ShapeRecognizer.distance(point, toSegmentFrom: corners[cornerIndex], to: corners[(cornerIndex + 1) % corners.count])
        }.min() ?? .infinity
    }
}

/// Scribble to Erase: a stroke drawn quickly back and forth over ink erases the strokes it
/// covers, as in Goodnotes. Pure geometry on the stroke's points.
///
/// A scribble goes back and forth along one direction: it turns sharply back at least
/// `minimumTurnBackCount` times, its runs from turn to turn are nearly straight, most of its
/// length runs along a common axis, and it is much longer than the area it covers. Handwriting such as "mmm" can look like that too, so the
/// canvas erases only strokes the scribble covers for the most part, and a scribble over no
/// ink stays as drawn. Every distance is in points on the screen, so a scribble reads the same
/// at any zoom.
public enum ScribbleEraseRecognizer {
    /// The spacing at which a stroke is looked at, in points on the screen.
    public static let sampleSpacingOnScreen = 2.0
    /// How far before and after a point the direction is measured to find a turn, on the screen.
    static let turnReachOnScreen = 6.0
    /// A turn back changes the direction by at least this angle within the reach above.
    static let minimumTurnBackDegrees = 120.0
    /// A run between two turns is at least this long on the screen; turns closer than that
    /// are the tremor of one turn.
    static let minimumRunLengthOnScreen = 8.0
    /// Four turns back are five runs, two and a half times back and forth.
    static let minimumTurnBackCount = 4
    /// A run along the scribble's axis is within this angle of it.
    static let maximumRunDeviationDegrees = 40.0
    /// The share of the scribble's length that runs along its axis.
    static let minimumAlignedLengthFraction = 0.7
    /// The runs together are at least this share of the scribble's length in a straight line
    /// from turn to turn: a scribble's runs are nearly straight, the loops of writing are not.
    static let minimumRunStraightness = 0.75
    /// The scribble is at least this many times longer than its bounds' diagonal.
    static let minimumLengthToSizeRatio = 2.5
    /// A smaller scribble is a dot or a tremor, on the screen.
    static let minimumSizeOnScreen = 12.0
    /// How far beyond its points a scribble covers, on the screen.
    static let coveredMarginOnScreen = 4.0
    /// The share of a stroke the scribble must cover to erase it.
    public static let minimumCoveredFraction = 0.6

    /// The area a stroke covers when it is a scribble, or nil when it is not one.
    /// `strokePoints` are in the drawing's coordinates, and `screenPointsPerDrawingPoint`
    /// is how large a point of the drawing shows on the screen.
    public static func scribbleArea(strokePoints: [CGPoint], screenPointsPerDrawingPoint: Double) -> ScribbleArea? {
        guard screenPointsPerDrawingPoint > 0, strokePoints.count >= 2 else { return nil }
        let screenPoints = strokePoints.map { point in
            CGPoint(x: point.x * screenPointsPerDrawingPoint, y: point.y * screenPointsPerDrawingPoint)
        }
        let samples = resampled(ShapeRecognizer.removingRepeatedPoints(screenPoints), spacing: sampleSpacingOnScreen)
        guard isScribble(samples) else { return nil }
        let hullCorners = convexHull(of: samples).map { point in
            CGPoint(x: point.x / screenPointsPerDrawingPoint, y: point.y / screenPointsPerDrawingPoint)
        }
        return ScribbleArea(hullCorners: hullCorners, bounds: boundingBox(of: hullCorners),
                            margin: coveredMarginOnScreen / screenPointsPerDrawingPoint)
    }

    /// Whether points spaced `sampleSpacingOnScreen` apart on the screen are a scribble.
    static func isScribble(_ samples: [CGPoint]) -> Bool {
        let size = boundingBox(of: samples)
        let diagonal = hypot(size.width, size.height)
        guard diagonal >= minimumSizeOnScreen else { return false }
        let length = pathLength(of: samples)
        guard length >= minimumLengthToSizeRatio * diagonal else { return false }
        let turnIndices = turnBackIndices(in: samples)
        guard turnIndices.count >= minimumTurnBackCount else { return false }
        let runEnds = [samples[0]] + turnIndices.map { turnIndex in samples[turnIndex] } + [samples[samples.count - 1]]
        let straightLength = pathLength(of: runEnds)
        guard straightLength >= minimumRunStraightness * length else { return false }
        return runsFollowOneAxis(between: runEnds)
    }

    /// Where the samples turn sharply back, one index for each turn, at its sharpest.
    static func turnBackIndices(in samples: [CGPoint]) -> [Int] {
        let reach = max(1, Int((turnReachOnScreen / sampleSpacingOnScreen).rounded()))
        let minimumRunSampleCount = Int((minimumRunLengthOnScreen / sampleSpacingOnScreen).rounded(.up))
        let turnBackCosine = cos(minimumTurnBackDegrees * .pi / 180)
        guard samples.count > 2 * reach else { return [] }
        var turnIndices: [Int] = []
        var sharpestCosineOfLastTurn = 1.0
        for sampleIndex in reach..<(samples.count - reach) {
            let cosine = cosineOfTurn(from: samples[sampleIndex - reach], through: samples[sampleIndex], to: samples[sampleIndex + reach])
            guard cosine <= turnBackCosine else { continue }
            if let lastTurnIndex = turnIndices.last, sampleIndex - lastTurnIndex < minimumRunSampleCount {
                // Still the same turn: keep its sharpest point.
                if cosine < sharpestCosineOfLastTurn {
                    turnIndices[turnIndices.count - 1] = sampleIndex
                    sharpestCosineOfLastTurn = cosine
                }
                continue
            }
            turnIndices.append(sampleIndex)
            sharpestCosineOfLastTurn = cosine
        }
        return turnIndices
    }

    /// The cosine of the angle between the way in and the way out; -1 for a full turn back.
    private static func cosineOfTurn(from previous: CGPoint, through point: CGPoint, to next: CGPoint) -> Double {
        let incoming = CGVector(dx: point.x - previous.x, dy: point.y - previous.y)
        let outgoing = CGVector(dx: next.x - point.x, dy: next.y - point.y)
        let lengths = hypot(incoming.dx, incoming.dy) * hypot(outgoing.dx, outgoing.dy)
        guard lengths > 0 else { return 1 }
        return (incoming.dx * outgoing.dx + incoming.dy * outgoing.dy) / lengths
    }

    /// Whether most of the length between the run ends follows one axis. The axis is the
    /// mean direction of the runs regardless of their sense, weighted by their length.
    private static func runsFollowOneAxis(between runEnds: [CGPoint]) -> Bool {
        let runs = zip(runEnds, runEnds.dropFirst()).map { start, end in CGVector(dx: end.x - start.x, dy: end.y - start.y) }
        var doubledAngleSum = CGVector(dx: 0, dy: 0)
        var totalLength = 0.0
        for run in runs {
            let length = hypot(run.dx, run.dy)
            let doubledAngle = 2 * atan2(run.dy, run.dx)
            doubledAngleSum.dx += length * cos(doubledAngle)
            doubledAngleSum.dy += length * sin(doubledAngle)
            totalLength += length
        }
        guard totalLength > 0 else { return false }
        let axisAngle = atan2(doubledAngleSum.dy, doubledAngleSum.dx) / 2
        let deviationCosine = cos(maximumRunDeviationDegrees * .pi / 180)
        let alignedLength = runs.reduce(0.0) { alignedLength, run in
            let length = hypot(run.dx, run.dy)
            guard length > 0 else { return alignedLength }
            let cosineToAxis = abs(run.dx * cos(axisAngle) + run.dy * sin(axisAngle)) / length
            return cosineToAxis >= deviationCosine ? alignedLength + length : alignedLength
        }
        return alignedLength >= minimumAlignedLengthFraction * totalLength
    }

    /// The points every `spacing` along the line through `points`, starting at its first point.
    static func resampled(_ points: [CGPoint], spacing: Double) -> [CGPoint] {
        guard var previousPoint = points.first, spacing > 0 else { return points }
        var samples = [previousPoint]
        var distanceSinceLastSample = 0.0
        for point in points.dropFirst() {
            var segmentStart = previousPoint
            var segmentLength = ShapeRecognizer.distance(segmentStart, point)
            while distanceSinceLastSample + segmentLength >= spacing, segmentLength > 0 {
                let fraction = (spacing - distanceSinceLastSample) / segmentLength
                let sample = CGPoint(x: segmentStart.x + (point.x - segmentStart.x) * fraction,
                                     y: segmentStart.y + (point.y - segmentStart.y) * fraction)
                samples.append(sample)
                segmentStart = sample
                segmentLength = ShapeRecognizer.distance(segmentStart, point)
                distanceSinceLastSample = 0
            }
            distanceSinceLastSample += segmentLength
            previousPoint = point
        }
        if distanceSinceLastSample > 0, let lastPoint = points.last { samples.append(lastPoint) }
        return samples
    }

    /// The convex hull of the points, counterclockwise in the mathematical sense (Andrew's monotone chain).
    static func convexHull(of points: [CGPoint]) -> [CGPoint] {
        let sortedPoints = points.sorted { first, second in first.x == second.x ? first.y < second.y : first.x < second.x }
        guard sortedPoints.count > 2 else { return sortedPoints }
        func crossProduct(_ origin: CGPoint, _ first: CGPoint, _ second: CGPoint) -> Double {
            (first.x - origin.x) * (second.y - origin.y) - (first.y - origin.y) * (second.x - origin.x)
        }
        var lowerHull: [CGPoint] = []
        for point in sortedPoints {
            while lowerHull.count >= 2, crossProduct(lowerHull[lowerHull.count - 2], lowerHull[lowerHull.count - 1], point) <= 0 { lowerHull.removeLast() }
            lowerHull.append(point)
        }
        var upperHull: [CGPoint] = []
        for point in sortedPoints.reversed() {
            while upperHull.count >= 2, crossProduct(upperHull[upperHull.count - 2], upperHull[upperHull.count - 1], point) <= 0 { upperHull.removeLast() }
            upperHull.append(point)
        }
        return Array(lowerHull.dropLast() + upperHull.dropLast())
    }

    private static func boundingBox(of points: [CGPoint]) -> CGRect {
        guard let firstPoint = points.first else { return .null }
        return points.reduce(CGRect(origin: firstPoint, size: .zero)) { bounds, point in bounds.union(CGRect(origin: point, size: .zero)) }
    }

    private static func pathLength(of points: [CGPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0.0) { length, segment in length + ShapeRecognizer.distance(segment.0, segment.1) }
    }
}
