/**
 * File: ZoomRubberBand.swift
 * --------------------------
 * Layer: UI
 * Description: A pinch past the zoom limits of the canvas board and the graph: the board follows the fingers a little
 *              past the limit, giving less the further they go, and springs back when they lift. The band is on the
 *              logarithm of the scale, so it feels the same zooming out as zooming in. Plain numbers, so it is tested
 *              without a screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation
import CoreGraphics

enum ZoomRubberBand {
    /// The furthest the scale is drawn past a limit, as a natural logarithm: about a third more, or a quarter less.
    static let ceiling = 0.3

    /// What is drawn for a pinch that has asked for `scale`.
    static func shown(_ scale: Double, limits: ClosedRange<Double>) -> Double {
        guard scale.isFinite, scale > 0 else { return limits.lowerBound }
        guard !limits.contains(scale) else { return scale }
        return exp(GestureMotion.rubberBanded(log(scale), lower: log(limits.lowerBound), upper: log(limits.upperBound), ceiling: ceiling))
    }

    /// The scale a pinch would have to ask for to draw `scale`: a pinch that catches a stretched board goes on from
    /// where it is instead of banding what is already banded.
    static func asked(forShown scale: Double, limits: ClosedRange<Double>) -> Double {
        let limit = min(max(scale, limits.lowerBound), limits.upperBound)
        guard scale != limit, scale > 0 else { return scale }
        // The inverse of `GestureMotion.rubberBand`; a band drawn at its ceiling would take an endless pinch.
        let followed = min(abs(log(scale / limit)), ceiling * 0.99)
        let pulled = ceiling * followed / (GestureMotion.rubberBandResistance * (ceiling - followed))
        return limit * exp(scale > limit ? pulled : -pulled)
    }
}

/// A pinch under way: the scale the fingers ask for, and where on the view they are.
struct PinchZoom: Equatable {
    let limits: ClosedRange<Double>
    /// The scale asked for when the pinch began.
    private let startingScale: Double
    /// The scale the fingers ask for now, past the limits or not.
    private(set) var askedScale: Double
    /// The view point the board is zoomed around, and springs back around.
    var anchor = CGPoint.zero

    init(shownScale: Double, limits: ClosedRange<Double>) {
        self.limits = limits
        startingScale = ZoomRubberBand.asked(forShown: shownScale, limits: limits)
        askedScale = startingScale
    }

    /// The fingers spread or closed by `factor` since the last report.
    mutating func magnify(by factor: Double) {
        guard factor.isFinite, factor > 0 else { return }
        askedScale *= factor
    }

    /// The fingers stand at `magnification` times where they began.
    mutating func magnify(to magnification: Double) {
        guard magnification.isFinite, magnification > 0 else { return }
        askedScale = startingScale * magnification
    }

    var shownScale: Double { ZoomRubberBand.shown(askedScale, limits: limits) }
}
