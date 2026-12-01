/**
 * File: PanGlide.swift
 * --------------------
 * Layer: UI
 * Description: The motion of a pan on Graphite's own boards (the graph and the canvas): the board follows the finger,
 *              pulled against a rubber band past the edge of its content; when the finger lets go the board coasts on
 *              at the finger's speed, slowing as a scroll view does, and a board left past its edge springs back.
 *              Plain numbers, so it is tested without a screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import CoreGraphics

/// Where a pan puts a board, and where it carries it after the finger lets go. `position` is where the board's
/// origin sits on screen along each axis, as an unbanded pan would put it; `shown` is what is drawn, which is
/// rubber-banded past `lower` and `upper` (`GestureMotion.rubberBanded`).
struct PanGlide: Equatable {
    /// The most the board is drawn past its edge, in points.
    static let rubberBandCeiling = 48.0
    /// How much of its content must stay in view when the board is pushed furthest, in points.
    static let contentMarginPoints = 96.0
    /// The spring that brings a board back from past its edge, as an angular frequency: it settles in about half a
    /// second without swinging back (critical damping).
    static let springFrequency = 12.0
    /// A coast slower than this, in points per second, has stopped.
    static let stoppedSpeed = 4.0
    /// A board this close to its edge, in points, is at it.
    static let stoppedOvershoot = 0.25
    /// The longest step of the integration, in seconds, so a late frame does not skip over the edge.
    private static let longestStep = 1.0 / 120

    /// Where the board's origin sits, before the rubber band.
    private(set) var position: SIMD2<Double>
    private(set) var velocity = SIMD2<Double>.zero
    /// The furthest the board goes without being pulled back, along each axis.
    let lower: SIMD2<Double>
    let upper: SIMD2<Double>
    /// Whether the board is moving on its own after the finger let go.
    private(set) var isMoving = false

    init(position: SIMD2<Double>, lower: SIMD2<Double> = SIMD2(repeating: -.infinity), upper: SIMD2<Double> = SIMD2(repeating: .infinity)) {
        self.position = position
        self.lower = lower
        self.upper = upper
    }

    /// What is drawn: the position, held between the bounds by the rubber band.
    var shown: SIMD2<Double> {
        SIMD2(GestureMotion.rubberBanded(position.x, lower: lower.x, upper: upper.x, ceiling: Self.rubberBandCeiling),
              GestureMotion.rubberBanded(position.y, lower: lower.y, upper: upper.y, ceiling: Self.rubberBandCeiling))
    }

    /// The finger took hold: nothing moves on its own any more, and the board continues from where it is.
    mutating func hold() {
        velocity = .zero
        isMoving = false
    }

    /// The finger moved the board by `translation` points.
    mutating func drag(by translation: SIMD2<Double>) {
        hold()
        position += translation
    }

    /// Sets the position the finger has pulled the board to, from where the pan began.
    mutating func drag(to newPosition: SIMD2<Double>) {
        hold()
        position = newPosition
    }

    /// The finger let go at `velocity` points per second: the board coasts on from here.
    mutating func release(velocity: SIMD2<Double>) {
        self.velocity = velocity
        isMoving = true
    }

    /// The finger let go and the board goes straight to the nearest place it may rest, as when Reduce Motion is on.
    mutating func settleAtOnce() {
        position = SIMD2(min(max(position.x, lower.x), upper.x), min(max(position.y, lower.y), upper.y))
        hold()
    }

    /// Moves the board on by `seconds`. Returns whether it is still moving.
    @discardableResult
    mutating func advance(by seconds: Double) -> Bool {
        guard isMoving else { return false }
        var remaining = max(seconds, 0)
        while remaining > 0 {
            let step = min(remaining, Self.longestStep)
            remaining -= step
            var x = Axis(position: position.x, velocity: velocity.x, lower: lower.x, upper: upper.x)
            var y = Axis(position: position.y, velocity: velocity.y, lower: lower.y, upper: upper.y)
            x.advance(by: step)
            y.advance(by: step)
            position = SIMD2(x.position, y.position)
            velocity = SIMD2(x.velocity, y.velocity)
        }
        if Axis(position: position.x, velocity: velocity.x, lower: lower.x, upper: upper.x).hasStopped
            && Axis(position: position.y, velocity: velocity.y, lower: lower.y, upper: upper.y).hasStopped {
            settleAtOnce()
        }
        return isMoving
    }

    /// One axis: it slows as a scroll view does inside its bounds, and is pulled back by a critically damped spring
    /// past them.
    private struct Axis {
        var position: Double
        var velocity: Double
        let lower: Double
        let upper: Double

        var overshoot: Double { position < lower ? position - lower : (position > upper ? position - upper : 0) }

        var hasStopped: Bool { abs(velocity) < PanGlide.stoppedSpeed && abs(overshoot) < PanGlide.stoppedOvershoot }

        mutating func advance(by step: Double) {
            let pastTheEdge = overshoot
            if pastTheEdge == 0 {
                velocity *= pow(GestureMotion.normalDecelerationRate, step * 1000)
            } else {
                let frequency = PanGlide.springFrequency
                velocity += (-frequency * frequency * pastTheEdge - 2 * frequency * velocity) * step
            }
            position += velocity * step
        }
    }

    // MARK: Where a board may go

    /// Where a board's origin may sit along one axis so that its content, which spans `contentLower` to `contentUpper`
    /// in the board's own units at `scale` points per unit, keeps `margin` points in a view `viewLength` points long.
    /// A view too short for the margin gets the one place where the content is centered.
    static func range(contentLower: Double, contentUpper: Double, scale: Double, viewLength: Double,
                      margin: Double = contentMarginPoints) -> ClosedRange<Double> {
        let lowest = margin - contentUpper * scale
        let highest = viewLength - margin - contentLower * scale
        guard lowest <= highest else {
            let middle = (lowest + highest) / 2
            return middle...middle
        }
        return lowest...highest
    }
}
