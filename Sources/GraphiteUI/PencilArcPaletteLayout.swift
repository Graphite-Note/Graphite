/**
 * File: PencilArcPaletteLayout.swift
 * ----------------------------------
 * Layer: UI
 * Description: Where the items of Apple Pencil's squeeze palette lie: on arcs around the Pencil's tip, on the side
 *              away from the hand holding it, turned or flipped to stay inside the window.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

import CoreGraphics
import Foundation

/// The squeeze palette's items on arcs around the Pencil's tip, as Apple Notes' palette is:
/// the tools on the inner arc, the sizes, colors, Undo and Redo on the outer one. The arcs
/// open on the side away from the hand, given by where the Pencil's barrel points, and turn
/// or flip where they would leave the window, as near its edges.
struct PencilArcPaletteLayout: Equatable {
    /// The diameter of an item.
    static let itemSide: CGFloat = 40
    /// The room between two items of one arc, along the arc.
    static let itemSpacing: CGFloat = 6
    /// From the tip to the middle of the inner arc's items.
    static let innerRadius: CGFloat = 76
    /// From one arc's items to the next arc's, middle to middle.
    static let ringSpacing: CGFloat = 50
    /// The widest an arc opens, in radians, a half circle: an arc with more items is drawn
    /// farther from the tip, so that no item lies behind the tip, on the hand's side.
    static let widestArc: CGFloat = .pi
    /// The least room between an item and the window's edge.
    static let edgeMargin: CGFloat = 8
    /// Where a right hand holds the Pencil when nothing says otherwise: its barrel points
    /// down and to the right of the tip.
    static let rightHandBarrelDirection = CGVector(dx: 1, dy: 1)

    /// Where the arcs are centered: the Pencil's tip, moved inward when the palette could not
    /// fit around it.
    let center: CGPoint
    /// The direction the arcs open toward, in radians, in the window's coordinates (y down).
    let openingAngle: CGFloat
    /// The middle of each item, innermost arc first, each arc in order along it.
    let itemCenters: [[CGPoint]]

    /// The frame of every item, innermost arc first.
    var itemFrames: [CGRect] {
        itemCenters.flatMap { ring in
            ring.map { center in
                CGRect(x: center.x - Self.itemSide / 2, y: center.y - Self.itemSide / 2, width: Self.itemSide, height: Self.itemSide)
            }
        }
    }

    /// Whether `point` is on an item, which then takes its touch; elsewhere the touch goes to the page.
    func isOnItem(_ point: CGPoint) -> Bool {
        let reach = Self.itemSide / 2 + 2
        return itemCenters.joined().contains { center in hypot(point.x - center.x, point.y - center.y) <= reach }
    }

    /// The palette's arcs around `tip`.
    /// - Parameters:
    ///   - ringItemCounts: How many items each arc holds, innermost first.
    ///   - tip: Where the Pencil's tip is, or was last seen, in the window's coordinates.
    ///   - barrelDirection: Where the Pencil's barrel points from its tip, toward the hand;
    ///     nil when unknown, which is taken for a right hand.
    ///   - preferredOpeningAngle: The direction to open toward when no hand is known to avoid,
    ///     as below the tool bar when the Pencil has not been seen; it overrides `barrelDirection`.
    ///   - bounds: The window's bounds, which every item stays inside.
    static func layout(ringItemCounts: [Int], tip: CGPoint, barrelDirection: CGVector?, preferredOpeningAngle: CGFloat? = nil,
                       bounds: CGRect) -> PencilArcPaletteLayout {
        let radii = ringRadii(for: ringItemCounts)
        let preferredAngle = preferredOpeningAngle ?? openingAngle(awayFrom: barrelDirection ?? rightHandBarrelDirection)
        let room = bounds.insetBy(dx: edgeMargin, dy: edgeMargin)
        let candidates = candidateAngles(around: preferredAngle)
        var leastOverflow: (layout: PencilArcPaletteLayout, overflow: CGVector)?
        for angle in candidates {
            let candidate = PencilArcPaletteLayout(center: tip, openingAngle: angle,
                                                   itemCenters: centers(ringItemCounts: ringItemCounts, radii: radii, center: tip, openingAngle: angle))
            let overflow = candidate.overflow(outside: room)
            if overflow == .zero { return candidate }
            if leastOverflow.map({ least in magnitude(overflow) < magnitude(least.overflow) }) ?? true {
                leastOverflow = (candidate, overflow)
            }
        }
        // Nowhere around the tip fits, as in a corner, where half circles cannot open, or a
        // window smaller than the palette: the arcs open the way that leaves the least
        // outside, moved inward by that much.
        guard let leastOverflow else { return PencilArcPaletteLayout(center: tip, openingAngle: preferredAngle, itemCenters: []) }
        let movedCenter = CGPoint(x: tip.x + leastOverflow.overflow.dx, y: tip.y + leastOverflow.overflow.dy)
        return PencilArcPaletteLayout(center: movedCenter, openingAngle: leastOverflow.layout.openingAngle,
                                      itemCenters: centers(ringItemCounts: ringItemCounts, radii: radii, center: movedCenter,
                                                           openingAngle: leastOverflow.layout.openingAngle))
    }

    /// The direction opposite the barrel, so that the hand does not cover the palette.
    static func openingAngle(awayFrom barrelDirection: CGVector) -> CGFloat {
        guard barrelDirection.dx.isFinite, barrelDirection.dy.isFinite, barrelDirection.dx != 0 || barrelDirection.dy != 0 else {
            return openingAngle(awayFrom: rightHandBarrelDirection)
        }
        return atan2(-barrelDirection.dy, -barrelDirection.dx)
    }

    /// The preferred direction, then its mirror images (the other hand, the other side of a
    /// horizontal edge), the opposite one, straight away from each edge, and steps of 30
    /// degrees on either side of the preferred one.
    private static func candidateAngles(around preferredAngle: CGFloat) -> [CGFloat] {
        var angles = [preferredAngle, .pi - preferredAngle, -preferredAngle, preferredAngle + .pi, .pi / 2, -.pi / 2, 0, .pi]
        for step in 1...6 {
            let turn = CGFloat(step) * .pi / 6
            angles.append(preferredAngle + turn)
            angles.append(preferredAngle - turn)
        }
        return angles
    }

    /// Each arc's radius: one ring farther out than the one inside it, and far enough out
    /// that its items open no wider than `widestArc`.
    private static func ringRadii(for ringItemCounts: [Int]) -> [CGFloat] {
        var radii: [CGFloat] = []
        for (ringIndex, itemCount) in ringItemCounts.enumerated() {
            let nearest = ringIndex == 0 ? innerRadius : radii[ringIndex - 1] + ringSpacing
            let arcLength = CGFloat(max(itemCount - 1, 0)) * (itemSide + itemSpacing)
            radii.append(max(nearest, arcLength / widestArc))
        }
        return radii
    }

    private static func centers(ringItemCounts: [Int], radii: [CGFloat], center: CGPoint, openingAngle: CGFloat) -> [[CGPoint]] {
        zip(ringItemCounts, radii).map { itemCount, radius in
            let step = (itemSide + itemSpacing) / radius
            return (0..<itemCount).map { itemIndex in
                let angle = openingAngle + (CGFloat(itemIndex) - CGFloat(itemCount - 1) / 2) * step
                return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            }
        }
    }

    /// How far the items reach outside `room`, as the move that brings them back in.
    private func overflow(outside room: CGRect) -> CGVector {
        let frames = itemFrames
        guard let first = frames.first else { return .zero }
        let union = frames.dropFirst().reduce(first) { union, frame in union.union(frame) }
        let dx = max(room.minX - union.minX, 0) - max(union.maxX - room.maxX, 0)
        let dy = max(room.minY - union.minY, 0) - max(union.maxY - room.maxY, 0)
        return CGVector(dx: dx, dy: dy)
    }

    private static func magnitude(_ vector: CGVector) -> CGFloat { hypot(vector.dx, vector.dy) }
}
