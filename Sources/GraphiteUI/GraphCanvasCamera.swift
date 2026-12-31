/**
 * File: GraphCanvasCamera.swift
 * -----------------------------
 * Layer: UI
 * Description: How the graph's view moves: pans that coast and are held by a rubber band past the graph, a pinch that
 *              gives past the zoom limits and springs back, travel to another place (Show All, center on a note), and
 *              on the Mac a trackpad's scroll held by the same rubber band.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

extension GraphCanvas {
    // MARK: Gliding pans (the phone and the iPad)

    /// A finger's pans glide: the view is held by a rubber band past the graph's edge and coasts at the finger's speed.
    var glidesPans: Bool { SettingsDevice.current != .mac }

    /// Takes hold of the board where the finger found it: still, or coasting, where it carries on from.
    func beginGlidingPan(in size: CGSize) {
        guard glidesPans else {
            panGlide = nil // What a trackpad's scroll left does not hold a mouse's drag.
            return
        }
        if var coasting = panGlide {
            // The finger caught the board while it coasted or sprang back.
            coasting.hold()
            panGlide = coasting
            panGlideStartPosition = coasting.position
            return
        }
        let glide = newPanGlide(in: size)
        panGlide = glide
        panGlideStartPosition = glide.position
    }

    /// A pan from where the view stands, between the bounds the graph gives it.
    private func newPanGlide(in size: CGSize) -> PanGlide {
        var glide = PanGlide(position: viewport.offset, lower: .init(repeating: -.infinity), upper: .init(repeating: .infinity))
        if let bounds = model.contentBounds() {
            let horizontal = PanGlide.range(contentLower: bounds.lower.x, contentUpper: bounds.upper.x, scale: viewport.scale, viewLength: size.width)
            let vertical = PanGlide.range(contentLower: bounds.lower.y, contentUpper: bounds.upper.y, scale: viewport.scale, viewLength: size.height)
            // The view's origin sits at the middle of the view: the offset is measured from there.
            glide = PanGlide(position: viewport.offset,
                             lower: SIMD2(horizontal.lowerBound - size.width / 2, vertical.lowerBound - size.height / 2),
                             upper: SIMD2(horizontal.upperBound - size.width / 2, vertical.upperBound - size.height / 2))
        }
        return glide
    }

    /// The finger let go: coast on, or go straight to the edge under Reduce Motion.
    func releaseGlidingPan(_ glide: inout PanGlide, velocity: CGSize) {
        if GraphiteMotion.isReduced {
            glide.settleAtOnce()
            showGlidePosition(glide)
            panGlide = nil
            return
        }
        glide.release(velocity: SIMD2(velocity.width, velocity.height))
        lastGlideFrame = nil
        panGlide = glide
    }

    func showGlidePosition(_ glide: PanGlide) {
        var moved = viewport
        moved.move(by: glide.shown - viewport.offset)
        viewport = moved
    }

    /// Moves a coasting pan on to the display's next frame.
    func advanceGlide(to frame: Date) {
        guard var glide = panGlide, glide.isMoving else { return }
        defer { lastGlideFrame = frame }
        guard let lastGlideFrame else { return }
        glide.advance(by: min(frame.timeIntervalSince(lastGlideFrame), 0.05))
        showGlidePosition(glide)
        panGlide = glide.isMoving ? glide : nil
        if !glide.isMoving, isTrackpadGlide { dropsTrackpadMomentum = true }
    }

    func magnifyGesture(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($isPinching) { _, isPinching, _ in isPinching = true }
            .onChanged { value in
                var pinched = pinch ?? beginPinch()
                pinched.magnify(to: value.magnification)
                pinched.anchor = value.startLocation
                pinch = pinched
                // Zooms around the fingers: the point under them stays put.
                viewport.stretch(to: pinched.shownScale, keepingInPlace: pinched.anchor, in: size)
            }
            .onEnded { _ in endPinch(in: size) }
    }

    private func beginPinch() -> PinchZoom {
        let pinched = PinchZoom(shownScale: viewport.scale, limits: GraphViewport.minimumScale...GraphViewport.maximumScale)
        camera = nil
        framing = .free
        panGlide = nil
        return pinched
    }

    /// The fingers lifted: a graph stretched past a zoom limit springs back to it around where they were.
    func endPinch(in size: CGSize) {
        guard let pinched = pinch else { return }
        pinch = nil
        var limited = viewport
        limited.zoom(to: viewport.scale, keepingInPlace: pinched.anchor, in: size)
        guard limited.scale != viewport.scale else { return }
        if GraphiteMotion.isReduced {
            viewport = limited
        } else {
            travel(to: limited, around: pinched.anchor, in: size, role: .thrown)
        }
    }

    // MARK: Travelling

    func travel(to newViewport: GraphViewport, around anchor: CGPoint, in size: CGSize, role: MotionRole) {
        var spring = camera ?? CameraSpring(viewport: viewport, anchor: anchor, in: size)
        spring.move(anchorTo: anchor)
        spring.aim(at: newViewport, in: size, settleSeconds: GraphiteMotion.settleSeconds(for: role))
        camera = spring
        travelSize = size
    }

    func advanceCamera(to frame: Date, in size: CGSize) {
        guard var spring = camera else { return }
        let isMoving = spring.advance(to: frame)
        viewport = spring.graphViewport(in: size)
        camera = isMoving ? spring : nil
    }

    /// A finger or a scroll takes hold of a view on its way. One caught past a zoom limit goes to it.
    func stopCamera(in size: CGSize) {
        let anchor = camera?.anchor
        camera = nil
        guard pinch == nil, isPastZoomLimits else { return }
        viewport.zoom(to: viewport.scale, keepingInPlace: anchor ?? CGPoint(x: size.width / 2, y: size.height / 2), in: size)
    }

    private var isPastZoomLimits: Bool {
        viewport.scale < GraphViewport.minimumScale || viewport.scale > GraphViewport.maximumScale
    }

    /// Where the view rests: a view that goes away on its way comes back where it was going, and one stretched past a
    /// zoom limit comes back within it.
    var restingViewport: GraphViewport {
        if let camera {
            var target = camera
            target.arrive()
            return target.graphViewport(in: travelSize)
        }
        guard isPastZoomLimits else { return viewport }
        var resting = viewport
        resting.zoom(to: viewport.scale, keepingInPlace: .zero, in: .zero)
        return resting
    }

    #if os(macOS)
    // MARK: Scrolling (the Mac)

    func scrolled(_ scroll: GraphMacScroll, in size: CGSize) {
        if scroll.step == .began { dropsTrackpadMomentum = false }
        if dropsTrackpadMomentum && (scroll.step == .coasting || scroll.step == .coastingEnded) { return }
        isTrackpadGlide = true
        let moves = scroll.deltaX != 0 || scroll.deltaY != 0
        if moves {
            framing = .free
            stopCamera(in: size)
        }
        guard let step = scroll.step, !scroll.holdsCommand else {
            guard moves else { return }
            panGlide = nil
            scroll.apply(to: &viewport, in: size)
            return
        }
        let translation = SIMD2<Double>(scroll.deltaX, scroll.deltaY)
        var glide: PanGlide
        if let current = panGlide, step != .began || current.isMoving || current.isPastEdge {
            glide = current
        } else if step == .began || step == .moved {
            glide = newPanGlide(in: size).holdingItsPlace
        } else {
            // What took the view elsewhere ended the pan: momentum still to come moves it plainly.
            viewport.move(by: translation)
            return
        }
        let wasMoving = glide.isMoving
        glide.trackpad(step, by: translation, seconds: scroll.seconds, isReduceMotionOn: GraphiteMotion.isReduced)
        if glide.isMoving, !wasMoving { lastGlideFrame = nil }
        panGlide = step == .coastingEnded && !glide.isMoving ? nil : glide
        showGlidePosition(glide)
    }
    #endif
}
