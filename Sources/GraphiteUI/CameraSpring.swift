/**
 * File: CameraSpring.swift
 * ------------------------
 * Layer: UI
 * Description: A board's camera on its way somewhere: the canvas board's zoom commands, the graph's Show All and center
 *              on a note, and the spring back after a pinch past the limits. A critically damped spring that keeps its
 *              speed when it is aimed somewhere else, stepped by the display's frames. Plain numbers, so it is tested
 *              without a screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation
import CoreGraphics
import GraphiteCore

/// The camera is told as a scale and the board point under one point of the view (`anchor`). The scale moves evenly to
/// the eye, by its logarithm. With the board point held the same, the board zooms around the anchor without it moving.
struct CameraSpring: Equatable {
    /// A camera this close to its place, as a share of the scale and in points on screen, is there.
    static let arrivedScale = 0.001
    static let arrivedPoints = 0.25
    /// And moving slower than this, per second, has stopped.
    static let stoppedScaleSpeed = 0.01
    static let stoppedPointsSpeed = 4.0
    /// A frame counted as this long when there is no frame before it, and never longer than the second.
    private static let firstFrameSeconds = 1.0 / 60
    private static let longestFrameSeconds = 0.05

    /// The logarithm of the scale, then the board point under the anchor.
    private(set) var position: SIMD3<Double>
    private(set) var velocity = SIMD3<Double>.zero
    private(set) var target: SIMD3<Double>
    private(set) var anchor: CGPoint
    private var angularFrequency = 0.0
    private var lastFrame: Date?

    init(scale: Double, point: SIMD2<Double>, anchor: CGPoint) {
        position = SIMD3(log(scale), point.x, point.y)
        target = position
        self.anchor = anchor
    }

    var scale: Double { exp(position.x) }
    var point: SIMD2<Double> { SIMD2(position.y, position.z) }
    var targetScale: Double { exp(target.x) }
    var targetPoint: SIMD2<Double> { SIMD2(target.y, target.z) }

    /// Tells the camera by the board point under another point of the view, so that a place can be aimed at around it.
    mutating func move(anchorTo newAnchor: CGPoint) {
        let shift = SIMD2(Double(newAnchor.x - anchor.x), Double(newAnchor.y - anchor.y))
        position.y += shift.x / scale
        position.z += shift.y / scale
        target.y += shift.x / targetScale
        target.z += shift.y / targetScale
        anchor = newAnchor
    }

    /// Sends the camera to a place, from where it is and with the speed it has. It settles in about `settleSeconds`.
    mutating func aim(scale newScale: Double, point newPoint: SIMD2<Double>, settleSeconds: Double) {
        target = SIMD3(log(newScale), newPoint.x, newPoint.y)
        angularFrequency = 2 * .pi / max(settleSeconds, 0.001)
    }

    /// Puts the camera where it is going, for a view that is left before it gets there.
    mutating func arrive() {
        position = target
        velocity = .zero
    }

    /// Moves the camera on to the display's frame at `frame`. Returns whether it is still moving.
    @discardableResult
    mutating func advance(to frame: Date) -> Bool {
        let seconds = lastFrame.map { last in min(max(frame.timeIntervalSince(last), 0), Self.longestFrameSeconds) } ?? Self.firstFrameSeconds
        lastFrame = frame
        return advance(by: seconds)
    }

    /// Returns whether the camera is still moving.
    @discardableResult
    mutating func advance(by seconds: Double) -> Bool {
        // The exact path of a critically damped spring, so a late frame cannot throw it off.
        let distance = position - target
        let decay = exp(-angularFrequency * seconds)
        let carried = (velocity + angularFrequency * distance) * seconds
        position = target + (distance + carried) * decay
        velocity = (velocity - angularFrequency * carried) * decay
        let remaining = position - target
        let isThere = abs(remaining.x) < Self.arrivedScale && abs(velocity.x) < Self.stoppedScaleSpeed
            && max(abs(remaining.y), abs(remaining.z)) * scale < Self.arrivedPoints
            && max(abs(velocity.y), abs(velocity.z)) * scale < Self.stoppedPointsSpeed
        if isThere {
            position = target
            velocity = .zero
        }
        return !isThere
    }
}

// MARK: The graph's camera

extension CameraSpring {
    /// A camera standing where the graph view is, told around `anchor`.
    init(viewport: GraphViewport, anchor: CGPoint, in size: CGSize) {
        self.init(scale: viewport.scale, point: viewport.graphPosition(anchor, in: size), anchor: anchor)
    }

    mutating func aim(at viewport: GraphViewport, in size: CGSize, settleSeconds: Double) {
        aim(scale: viewport.scale, point: viewport.graphPosition(anchor, in: size), settleSeconds: settleSeconds)
    }

    func graphViewport(in size: CGSize) -> GraphViewport {
        let offset = SIMD2(Double(anchor.x - size.width / 2), Double(anchor.y - size.height / 2)) - point * scale
        return GraphViewport(scale: scale, offset: offset)
    }
}
