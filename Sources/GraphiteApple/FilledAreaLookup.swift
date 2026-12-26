/**
 * File: FilledAreaLookup.swift
 * ----------------------------
 * Layer: Apple
 * Description: Says for many points whether a filled path holds them, reading the path once.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */
import CoreGraphics

/// A filled path, by the nonzero rule, asked about many points.
///
/// `CGPath.contains` walks the whole path for every point. What the pixel eraser leaves of a stroke is a path of hundreds
/// of curves after a few passes over one word, and a stroke is asked about at every half point of its length: 150
/// milliseconds for one stroke. Here the path is read once, as straight edges sorted into rows, and a point is compared
/// with the edges of its own row.
struct FilledAreaLookup {
    /// An edge between two heights, `direction` 1 when it was drawn towards the larger one and -1 when back.
    private struct Edge {
        let top: CGPoint
        let bottom: CGPoint
        let direction: Int
    }

    private let bounds: CGRect
    private let rowHeight: CGFloat
    /// The edges that reach into each row, from the top of `bounds` down.
    private var edgesByRow: [[Edge]]

    /// How many edges a row holds on average, were each in one row only.
    private static let edgesPerRow = 4
    private static let mostRows = 2_048

    /// - Parameter tolerance: How far a straight edge may lie from the curve it stands for, in the path's own units.
    init(_ path: CGPath, tolerance: CGFloat = 0.01) {
        let edges = Self.edges(of: path.flattened(threshold: tolerance))
        bounds = path.boundingBoxOfPath
        let rowCount = min(max(edges.count / Self.edgesPerRow, 1), Self.mostRows)
        rowHeight = bounds.height / CGFloat(rowCount)
        edgesByRow = Array(repeating: [], count: rowCount)
        guard rowHeight > 0, rowHeight.isFinite else { return }
        for edge in edges {
            for row in self.row(at: edge.top.y)...self.row(at: edge.bottom.y) { edgesByRow[row].append(edge) }
        }
    }

    func contains(_ point: CGPoint) -> Bool {
        guard rowHeight > 0, rowHeight.isFinite, bounds.contains(point) else { return false }
        var windings = 0
        for edge in edgesByRow[row(at: point.y)] where edge.top.y <= point.y && point.y < edge.bottom.y {
            let share = (point.y - edge.top.y) / (edge.bottom.y - edge.top.y)
            if edge.top.x + (edge.bottom.x - edge.top.x) * share > point.x { windings += edge.direction }
        }
        return windings != 0
    }

    private func row(at height: CGFloat) -> Int {
        min(max(Int((height - bounds.minY) / rowHeight), 0), edgesByRow.count - 1)
    }

    /// The edges of a path of straight lines. Each part is closed, as filling closes it; a level edge bounds no height.
    private static func edges(of path: CGPath) -> [Edge] {
        var edges: [Edge] = []
        var partStart = CGPoint.zero, lastPoint = CGPoint.zero
        func addEdge(to point: CGPoint) {
            if lastPoint.y < point.y {
                edges.append(Edge(top: lastPoint, bottom: point, direction: 1))
            } else if lastPoint.y > point.y {
                edges.append(Edge(top: point, bottom: lastPoint, direction: -1))
            }
            lastPoint = point
        }
        path.applyWithBlock { element in
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint:
                addEdge(to: partStart)
                partStart = points[0]
                lastPoint = points[0]
            case .addLineToPoint: addEdge(to: points[0])
            // A flattened path has no curves; were there one, its end is where it goes.
            case .addQuadCurveToPoint: addEdge(to: points[1])
            case .addCurveToPoint: addEdge(to: points[2])
            case .closeSubpath: addEdge(to: partStart)
            @unknown default: break
            }
        }
        addEdge(to: partStart)
        return edges
    }
}
