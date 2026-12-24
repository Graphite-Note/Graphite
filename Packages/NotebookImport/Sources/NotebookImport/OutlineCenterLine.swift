/**
 * File: OutlineCenterLine.swift
 * -----------------------------
 * Layer: Planning
 * Description: Finds the middle line and the widths of ink that is stored only as a filled outline.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import CoreGraphics
import Foundation

/// Goodnotes' older varying-width ink stores an outline per piece of the stroke and a center line in codes that are not
/// worked out (`Docs/Goodnotes-format.md`). PencilKit needs points with widths, so they are measured from the outline:
/// a pen's outline is a ribbon, and folded lengthwise its two sides lie on each other. The middle between the two sides
/// is the center line, and the distance across it the width. The outline itself stays the stroke's look in the PDF.
enum OutlineCenterLine {
    /// About how far apart the points looked at are along an outline, in points, and how many there are at least and most.
    private static let spacingInPoints = 1.0
    private static let fewestPoints = 16
    private static let mostPoints = 256
    /// How far apart the ends of two pieces that meet may be, beyond their half widths: the middle lines end on a point
    /// looked at, up to a spacing short.
    private static let largestGapInPoints = 1.5
    /// How much the ink drawn along the middle line may differ from the area the outline encloses. An outline that is not
    /// a ribbon (one that crosses itself, a star) folds onto ink of another size and is not traced.
    private static let largestAreaDifference = 0.4

    /// A traced piece of a stroke with the outline it was traced from.
    private struct Ribbon {
        var samples: [ImportedStrokeSample]
        var outline: [[CGPoint]]

        mutating func reverse() { samples.reverse() }
    }

    /// The strokes the closed polygons of one source stroke draw, in page points: pieces whose ends meet are one stroke.
    /// Nil when one of them is not a ribbon, so that a stroke is either whole or left out.
    static func strokes(outlining polygons: [[CGPoint]], color: NotebookImportColor) -> [ImportedStroke]? {
        guard !polygons.isEmpty else { return nil }
        var ribbons: [Ribbon] = []
        for polygon in polygons {
            guard let samples = samples(alongMiddleOf: polygon) else { return nil }
            let next = Ribbon(samples: samples, outline: [polygon])
            if let joined = ribbons.last.flatMap({ last in join(last, next, mayReverseFirst: last.outline.count == 1) }) {
                ribbons[ribbons.count - 1] = joined
            } else {
                ribbons.append(next)
            }
        }
        return ribbons.map { ribbon in ImportedStroke(ink: .fountainPen, color: color, samples: ribbon.samples, outline: ribbon.outline) }
    }

    /// The two pieces as one, each turned round where its other end is the one that meets; nil when they are apart.
    private static func join(_ first: Ribbon, _ second: Ribbon, mayReverseFirst: Bool) -> Ribbon? {
        var nearest: (first: Ribbon, second: Ribbon, gap: Double)?
        for reversesFirst in mayReverseFirst ? [false, true] : [false] {
            for reversesSecond in [false, true] {
                var start = first, end = second
                if reversesFirst { start.reverse() }
                if reversesSecond { end.reverse() }
                guard let last = start.samples.last, let next = end.samples.first else { continue }
                let gap = distance(last.location, next.location) - (last.width + next.width) / 2
                if gap < (nearest?.gap ?? largestGapInPoints) { nearest = (start, end, gap) }
            }
        }
        return nearest.map { pair in Ribbon(samples: pair.first.samples + pair.second.samples, outline: pair.first.outline + pair.second.outline) }
    }

    /// The middle line of a ribbon with its widths, without the round ends that a stroke of this width adds by itself.
    private static func samples(alongMiddleOf polygon: [CGPoint]) -> [ImportedStrokeSample]? {
        let points = evenlySpacedPoints(along: polygon)
        guard let fold = bestFold(of: points) else { return nil }
        let halfCount = points.count / 2
        func side(_ step: Int) -> (left: CGPoint, right: CGPoint) {
            (points[(fold + step) % points.count], points[(fold - step + points.count) % points.count])
        }
        let middles = (0...halfCount).map { step in
            let (left, right) = side(step)
            return CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2)
        }
        // Across the middle line: the two points can be a little apart along it.
        let widths = (0...halfCount).map { step in
            let (left, right) = side(step)
            let before = middles[max(step - 1, 0)], after = middles[min(step + 1, halfCount)]
            let length = distance(before, after)
            // Along a flat end the middle stays where it is, and its direction would be a rounding error.
            guard length > 1e-6 else { return distance(left, right) }
            return abs((right.x - left.x) * (after.y - before.y) - (right.y - left.y) * (after.x - before.x)) / length
        }
        var lengths = [0.0]
        for step in 1...halfCount { lengths.append(lengths[step - 1] + distance(middles[step - 1], middles[step])) }
        guard isRibbon(widths: widths, lengths: lengths, area: enclosedArea(of: polygon)) else { return nil }
        let wholeLength = lengths[halfCount]
        // At the two tips the sides are one point, which has no width.
        let kept = (1..<halfCount).filter { step in lengths[step] >= widths[step] / 2 && wholeLength - lengths[step] >= widths[step] / 2 }
        // A dot has no line between its round ends, only its middle.
        let steps = kept.isEmpty ? [halfCount / 2] : kept
        return steps.map { step in
            ImportedStrokeSample(location: middles[step], width: widths[step], force: nil, azimuthRadians: nil, altitudeRadians: nil)
        }
    }

    /// Points at equal distances along the closed polygon, an even number of them; none for a polygon that has no length
    /// or a point that is not a number.
    private static func evenlySpacedPoints(along polygon: [CGPoint]) -> [CGPoint] {
        guard let first = polygon.first else { return [] }
        let corners = polygon + [first]
        let sideLengths = zip(corners, corners.dropFirst()).map { start, end in distance(start, end) }
        let wholeLength = sideLengths.reduce(0, +)
        guard wholeLength.isFinite, wholeLength > 0 else { return [] }
        let pointCount = Int(min(Double(mostPoints), max(Double(fewestPoints), 2 * (wholeLength / spacingInPoints / 2).rounded(.up))))
        var points: [CGPoint] = []
        var sideIndex = 0, lengthBefore = 0.0
        for pointIndex in 0..<pointCount {
            let place = wholeLength * Double(pointIndex) / Double(pointCount)
            while sideIndex < sideLengths.count - 1, lengthBefore + sideLengths[sideIndex] < place {
                lengthBefore += sideLengths[sideIndex]
                sideIndex += 1
            }
            let start = corners[sideIndex], end = corners[sideIndex + 1]
            let fraction = sideLengths[sideIndex] > 0 ? min(1, (place - lengthBefore) / sideLengths[sideIndex]) : 0
            points.append(CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction))
        }
        return points
    }

    /// The point to fold at: the one whose two sides come closest together, which is at a ribbon's end.
    private static func bestFold(of points: [CGPoint]) -> Int? {
        guard points.count >= fewestPoints else { return nil }
        let halfCount = points.count / 2
        var best: (index: Int, total: Double)?
        for fold in 0..<halfCount {
            var total = 0.0
            for step in 1..<halfCount {
                total += distance(points[(fold + step) % points.count], points[(fold - step + points.count) % points.count])
            }
            if total < (best?.total ?? .infinity) { best = (fold, total) }
        }
        return best?.index
    }

    private static func isRibbon(widths: [Double], lengths: [Double], area: Double) -> Bool {
        guard area > 0 else { return false }
        var tracedArea = 0.0
        for step in 1..<widths.count { tracedArea += (widths[step - 1] + widths[step]) / 2 * (lengths[step] - lengths[step - 1]) }
        return abs(tracedArea - area) <= largestAreaDifference * area
    }

    private static func enclosedArea(of polygon: [CGPoint]) -> Double {
        guard let first = polygon.first else { return 0 }
        let twiceTheArea = zip(polygon, polygon.dropFirst() + [first]).reduce(0) { total, side in
            total + side.0.x * side.1.y - side.1.x * side.0.y
        }
        return abs(twiceTheArea) / 2
    }

    private static func distance(_ first: CGPoint, _ second: CGPoint) -> Double { hypot(second.x - first.x, second.y - first.y) }
}
