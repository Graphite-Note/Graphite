/**
 * File: PanGlideTrackpad.swift
 * ----------------------------
 * Layer: UI
 * Description: A Mac trackpad's scroll over the graph or the canvas board, held by the same rubber band as a finger's pan
 *              (`PanGlide`): past the content it resists, and when the fingers lift, or their momentum carries past the
 *              edge, it springs back, as a Mac scroll view does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation
#if os(macOS)
import AppKit
#endif

/// Where a trackpad's scroll is: the fingers on it, or the momentum after they left.
enum TrackpadScrollStep: Equatable {
    case began, moved, lifted, coasting, coastingEnded
}

#if os(macOS)
extension TrackpadScrollStep {
    /// Nil for a scroll without phases, as a mouse's wheel makes.
    init?(phase: NSEvent.Phase, momentumPhase: NSEvent.Phase) {
        if !momentumPhase.isEmpty {
            self = momentumPhase.contains(.ended) || momentumPhase.contains(.cancelled) ? .coastingEnded : .coasting
        } else if phase.contains(.mayBegin) || phase.contains(.began) {
            self = .began
        } else if phase.contains(.ended) || phase.contains(.cancelled) {
            self = .lifted
        } else if phase.contains(.changed) || phase.contains(.stationary) {
            self = .moved
        } else {
            return nil
        }
    }
}
#endif

extension PanGlide {
    /// Momentum's events are counted this far apart at least and at most, to tell its speed.
    private static var eventSeconds: ClosedRange<Double> { 1.0 / 120...1.0 / 30 }

    var isPastEdge: Bool { shown != position }

    /// The same pan with bounds that take in where it stands: a board already far past its content does not jump to the
    /// edge at the first scroll, it only goes no further out.
    var holdingItsPlace: PanGlide {
        PanGlide(position: position, lower: pointwiseMin(lower, position), upper: pointwiseMax(upper, position))
    }

    mutating func trackpad(_ step: TrackpadScrollStep, by translation: SIMD2<Double>, seconds: Double, isReduceMotionOn: Bool) {
        switch step {
        case .began, .moved:
            drag(by: translation)
        case .lifted:
            drag(by: translation)
            springBack(velocity: .zero, isReduceMotionOn: isReduceMotionOn)
        case .coasting:
            // Once the board springs back, the momentum still arriving has nothing left to move.
            guard !isMoving else { return }
            drag(by: translation)
            let interval = min(max(seconds, Self.eventSeconds.lowerBound), Self.eventSeconds.upperBound)
            springBack(velocity: translation / interval, isReduceMotionOn: isReduceMotionOn)
        case .coastingEnded:
            break
        }
    }

    private mutating func springBack(velocity: SIMD2<Double>, isReduceMotionOn: Bool) {
        guard isPastEdge else { return }
        if isReduceMotionOn { settleAtOnce() } else { release(velocity: velocity) }
    }
}
