/**
 * File: GestureMotion.swift
 * -------------------------
 * Layer: UI
 * Description: The arithmetic of a gesture that ends in motion: where a flick was going, the speed
 *              a spring starts with, and the rubber band past an edge, which gives less the further
 *              the finger pulls and never more than its ceiling.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import CoreGraphics

/// Decisions made when a finger lets go, from plain numbers. A gesture that decides from where
/// the finger stopped treats a quick flick as a short drag. Deciding from where it was going
/// makes a flick count as much as the whole drag, as the system's own sliders do.
enum GestureMotion {
    /// The deceleration of a scroll view with normal deceleration (`UIScrollView.DecelerationRate.normal`),
    /// the share of speed kept each millisecond.
    static let normalDecelerationRate = 0.998
    /// How strongly the rubber band resists, the constant iOS's own scroll views use.
    static let rubberBandResistance = 0.55

    /// How far a movement at `velocity` points per second coasts before it stops, at a
    /// deceleration rate per millisecond.
    static func projectedDistance(velocity: Double, decelerationRate: Double = normalDecelerationRate) -> Double {
        guard decelerationRate > 0, decelerationRate < 1 else { return 0 }
        return velocity / 1000 * decelerationRate / (1 - decelerationRate)
    }

    /// Where a point moving at a velocity comes to rest.
    static func projectedPoint(from point: CGPoint, velocity: CGVector, decelerationRate: Double = normalDecelerationRate) -> CGPoint {
        CGPoint(x: point.x + projectedDistance(velocity: velocity.dx, decelerationRate: decelerationRate),
                y: point.y + projectedDistance(velocity: velocity.dy, decelerationRate: decelerationRate))
    }

    /// The velocity a spring starts with, relative to the distance it travels: the speed at
    /// release divided by the distance left, which is the unit SwiftUI's springs take. Zero
    /// when nothing is left to travel.
    static func relativeVelocity(velocity: CGVector, from start: CGPoint, to end: CGPoint) -> Double {
        let distanceX = end.x - start.x
        let distanceY = end.y - start.y
        let distance = (distanceX * distanceX + distanceY * distanceY).squareRoot()
        guard distance > 0.5 else { return 0 }
        // The share of the speed that points toward the destination.
        let speedTowardEnd = (velocity.dx * distanceX + velocity.dy * distanceY) / distance
        return speedTowardEnd / distance
    }

    /// How far something follows a finger that has pulled `overshoot` points past an edge.
    /// It follows less the further the finger goes, and never more than `ceiling` points
    /// however far it pulls, so it can never be dragged away whole.
    static func rubberBand(overshoot: Double, ceiling: Double, resistance: Double = rubberBandResistance) -> Double {
        guard ceiling > 0, overshoot != 0 else { return 0 }
        let pulled = abs(overshoot)
        let followed = (1 - 1 / (pulled * resistance / ceiling + 1)) * ceiling
        return overshoot < 0 ? -followed : followed
    }

    /// A position held between `lower` and `upper`, rubber-banded where it goes past either,
    /// with the band's ceiling at `ceiling` points.
    static func rubberBanded(_ position: Double, lower: Double, upper: Double, ceiling: Double) -> Double {
        if position < lower { return lower + rubberBand(overshoot: position - lower, ceiling: ceiling) }
        if position > upper { return upper + rubberBand(overshoot: position - upper, ceiling: ceiling) }
        return position
    }
}
