/**
 * File: CanvasSessionPanGlide.swift
 * ---------------------------------
 * Layer: UI
 * Description: A pan of the canvas board on the iPhone: held by a rubber band past the edge of the cards, and carried
 *              on at the finger's speed when it lets go (`PanGlide`). The board view's display link moves a coasting
 *              board on, a frame at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import Foundation
import CoreGraphics
import GraphiteCore

extension CanvasSession {
    /// Whether the board is still moving after a pan, which the view follows frame by frame.
    var isGlidingPan: Bool { panGlide?.isMoving == true }

    /// The board's origin on screen, in points: where board point (0, 0) is drawn.
    private var originOnScreen: SIMD2<Double> { SIMD2(-viewport.origin.x * viewport.scale, -viewport.origin.y * viewport.scale) }

    /// Takes hold of the board for a pan: where it is, or, while it coasts or springs back, where it was heading from.
    func beginPanGlide() {
        // Without the glide, what a trackpad's scroll left (`scrollByTrackpad`) does not hold a mouse's drag.
        guard glidesPans else { return stopPanGlide() }
        if var coasting = panGlide, coasting.isMoving {
            coasting.hold()
            panGlide = coasting
            return
        }
        panGlide = newPanGlide()
    }

    /// A pan from where the board stands, between the bounds its cards give it.
    func newPanGlide() -> PanGlide {
        var lower = SIMD2(repeating: -Double.infinity), upper = SIMD2(repeating: Double.infinity)
        let bounds = CanvasGeometry.bounds(of: file.nodes)
        if !bounds.isNull, viewSize.width > 0, viewSize.height > 0 {
            let horizontal = PanGlide.range(contentLower: bounds.minX, contentUpper: bounds.maxX, scale: viewport.scale, viewLength: viewSize.width)
            let vertical = PanGlide.range(contentLower: bounds.minY, contentUpper: bounds.maxY, scale: viewport.scale, viewLength: viewSize.height)
            lower = SIMD2(horizontal.lowerBound, vertical.lowerBound)
            upper = SIMD2(horizontal.upperBound, vertical.upperBound)
        }
        return PanGlide(position: originOnScreen, lower: lower, upper: upper)
    }

    /// Moves the board by what a finger moved: through the glide while there is one, else straight.
    func panBoard(byViewTranslation translation: CGSize) {
        guard var glide = panGlide else {
            viewport.pan(byViewTranslation: translation)
            return
        }
        glide.drag(by: SIMD2(translation.width, translation.height))
        panGlide = glide
        show(glide)
    }

    /// The finger let go at `velocity` points per second. Returns whether the board goes on moving, which the view
    /// then follows frame by frame.
    @discardableResult
    func endPanGlide(velocity: CGSize, isReduceMotionOn: Bool = false) -> Bool {
        guard var glide = panGlide else { return false }
        // A board on its way back from past a zoom limit is not also coasted.
        if camera != nil {
            panGlide = nil
            return false
        }
        if isReduceMotionOn {
            glide.settleAtOnce()
            show(glide)
            panGlide = nil
            return false
        }
        glide.release(velocity: SIMD2(velocity.width, velocity.height))
        panGlide = glide
        return true
    }

    /// Moves a coasting board on by `seconds`. Returns whether it is still moving.
    @discardableResult
    func advancePanGlide(by seconds: Double) -> Bool {
        guard var glide = panGlide, glide.isMoving else { return false }
        let isMoving = glide.advance(by: seconds)
        show(glide)
        panGlide = isMoving ? glide : nil
        return isMoving
    }

    /// Stops the glide where the board is drawn, as when a pinch or a command takes the board elsewhere.
    func stopPanGlide() {
        panGlide = nil
        dropsTrackpadMomentum = false
        if isTrackpadPanReturning { isTrackpadPanReturning = false }
    }

    func show(_ glide: PanGlide) {
        let shown = glide.shown
        viewport.origin = CGPoint(x: -shown.x / viewport.scale, y: -shown.y / viewport.scale)
    }
}
