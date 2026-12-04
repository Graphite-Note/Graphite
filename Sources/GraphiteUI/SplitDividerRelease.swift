/**
 * File: SplitDividerRelease.swift
 * -------------------------------
 * Layer: UI
 * Description: Where the divider between the two sides goes when the finger lets go of it on the iPad and the iPhone:
 *              the nearest of a third, a half and two thirds of where the finger was taking it, or, pulled past the
 *              range a split may have and flicked on, the side it was pulled over closes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import CoreGraphics

/// One side of the split: the left or top one, or the right or bottom one.
enum SplitSide: Equatable {
    case first
    case second
}

/// What the divider does when the finger lets go of it, decided from where it was going rather than where it stopped,
/// as the system's split view decides (`GestureMotion`): a quick flick counts as much as the whole drag.
enum SplitDividerRelease: Equatable {
    /// The divider lands on this share of the length for the first side.
    case settle(fraction: Double)
    /// The side closes with its tabs, as Close This Side does.
    case close(SplitSide)

    /// The places the divider rests at: a third, a half and two thirds, as iPadOS's own split view.
    static let restingFractions: [Double] = [1.0 / 3, 0.5, 2.0 / 3]
    /// How close to an edge, as a share of the length, the release must be carried for the side there to close.
    static let closingFraction = 0.1
    /// How far past the range a split may have the divider follows a finger, in points, giving less the further it
    /// pulls: the sign that pulling on closes the side.
    static let overshootCeilingPoints: Double = 48

    /// - Parameters:
    ///   - fraction: Where the divider was when the finger let go, as a share of the length for the first side; past
    ///     `allowedRange` when the finger pulled it over its end.
    ///   - velocityPointsPerSecond: The finger's speed along the split, positive toward the second side.
    ///   - availableLength: The length the two sides share, in points.
    ///   - allowedRange: The shares a split may have (`TabLayout.splitFractionRange`).
    static func decide(releasedAt fraction: Double, velocityPointsPerSecond: Double, availableLength: Double,
                       allowedRange: ClosedRange<Double>) -> SplitDividerRelease {
        let projected = projectedFraction(releasedAt: fraction, velocityPointsPerSecond: velocityPointsPerSecond,
                                          availableLength: availableLength)
        // Only a divider already pulled past the range closes a side: a flick from the middle lands on a third.
        if fraction < allowedRange.lowerBound && projected <= closingFraction { return .close(.first) }
        if fraction > allowedRange.upperBound && projected >= 1 - closingFraction { return .close(.second) }
        return .settle(fraction: nearestRestingFraction(to: projected, allowedRange: allowedRange))
    }

    /// Where the divider would coast to from the release, at a scroll view's deceleration.
    static func projectedFraction(releasedAt fraction: Double, velocityPointsPerSecond: Double, availableLength: Double) -> Double {
        fraction + GestureMotion.projectedDistance(velocity: velocityPointsPerSecond) / max(availableLength, 1)
    }

    /// The resting place nearest `fraction` among those the range allows; the range's nearer end if it allows none.
    static func nearestRestingFraction(to fraction: Double, allowedRange: ClosedRange<Double>) -> Double {
        let allowed = restingFractions.filter { restingFraction in allowedRange.contains(restingFraction) }
        guard let nearest = allowed.min(by: { first, second in abs(first - fraction) < abs(second - fraction) }) else {
            return min(max(fraction, allowedRange.lowerBound), allowedRange.upperBound)
        }
        return nearest
    }

    /// The speed the landing spring starts with, relative to the distance it travels, so the divider goes on at the
    /// finger's speed (`GraphiteMotion.thrown(relativeVelocity:)`).
    static func springVelocity(from fraction: Double, to restingFraction: Double, velocityPointsPerSecond: Double,
                               availableLength: Double) -> Double {
        GestureMotion.relativeVelocity(velocity: CGVector(dx: velocityPointsPerSecond, dy: 0),
                                       from: CGPoint(x: fraction * availableLength, y: 0),
                                       to: CGPoint(x: restingFraction * availableLength, y: 0))
    }
}
