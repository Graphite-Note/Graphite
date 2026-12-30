/**
 * File: CanvasSessionCamera.swift
 * -------------------------------
 * Layer: UI
 * Description: How the canvas board's view moves: a zoom command travels there on a spring (at once on the Mac and under
 *              Reduce Motion), a pinch gives past the zoom limits and springs back (`ZoomRubberBand`), and on the Mac a
 *              trackpad's scroll is held by a rubber band past the cards (`PanGlide`).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation
import CoreGraphics
import GraphiteCore

extension CanvasSession {
    private static var zoomLimits: ClosedRange<Double> { Double(CanvasViewport.minimumScale)...Double(CanvasViewport.maximumScale) }

    private var viewCenter: CGPoint { CGPoint(x: viewSize.width / 2, y: viewSize.height / 2) }

    /// Where the view is going, or where it is when it is not on its way: a command given during another goes on from
    /// where that one ends.
    var restingViewport: CanvasViewport {
        guard let camera else { return viewport }
        return Self.boardViewport(scale: camera.targetScale, point: camera.targetPoint, anchor: camera.anchor)
    }

    /// Sets the part of the board on screen, at once or on a spring. The spring moves the viewport itself, so cards,
    /// connections and the grid stay together.
    func setViewport(_ newViewport: CanvasViewport, animated: Bool) {
        panGlide = nil
        // Zooming is a command: it moves on the iPhone and the iPad, unless Reduce Motion is on.
        guard animated, viewSize.width > 0, viewSize.height > 0, GraphiteMotion.commandAnimation(for: .surface) != nil else {
            stopViewportAnimation()
            viewport = newViewport
            return
        }
        travel(to: newViewport, around: viewCenter, settleSeconds: GraphiteMotion.settleSeconds(for: .surface))
    }

    private func travel(to newViewport: CanvasViewport, around anchor: CGPoint, settleSeconds: Double) {
        var spring = camera ?? CameraSpring(scale: viewport.scale, point: Self.point(of: viewport, under: anchor), anchor: anchor)
        spring.move(anchorTo: anchor)
        spring.aim(scale: newViewport.scale, point: Self.point(of: newViewport, under: anchor), settleSeconds: settleSeconds)
        camera = spring
        if !isCameraMoving { isCameraMoving = true }
    }

    /// Stops a board on its way, as when a finger takes hold of it. A board caught past its zoom limits goes to them.
    func stopViewportAnimation() {
        camera = nil
        if isCameraMoving { isCameraMoving = false }
        guard pinchZoom == nil, viewport.scale != CanvasViewport.clampedScale(viewport.scale) else { return }
        var limited = viewport
        limited.stretch(to: CanvasViewport.clampedScale(viewport.scale), around: viewCenter)
        viewport = limited
    }

    private static func point(of viewport: CanvasViewport, under anchor: CGPoint) -> SIMD2<Double> {
        let boardPoint = viewport.boardPoint(forViewPoint: anchor)
        return SIMD2(Double(boardPoint.x), Double(boardPoint.y))
    }

    private static func boardViewport(scale: Double, point: SIMD2<Double>, anchor: CGPoint) -> CanvasViewport {
        var viewport = CanvasViewport()
        viewport.scale = scale // As it is: a board springing back from past a limit is past it on the way.
        viewport.origin = CGPoint(x: point.x - anchor.x / scale, y: point.y - anchor.y / scale)
        return viewport
    }

    // MARK: Frames

    /// Moves the board on to the display's next frame: its camera, and on the Mac a trackpad's pan coming back from past
    /// the cards (the iPhone's and iPad's coasting pans have their own display link).
    func advanceFrame(to frame: Date) {
        if var spring = camera {
            let isMoving = spring.advance(to: frame)
            viewport = Self.boardViewport(scale: spring.scale, point: spring.point, anchor: spring.anchor)
            camera = isMoving ? spring : nil
            if !isMoving { isCameraMoving = false }
        }
        guard isTrackpadPanReturning else { return }
        let seconds = lastReturnFrame.map { last in min(max(frame.timeIntervalSince(last), 0), 0.05) } ?? 1.0 / 60
        lastReturnFrame = frame
        guard !advancePanGlide(by: seconds) else { return }
        isTrackpadPanReturning = false
        dropsTrackpadMomentum = true
    }

    // MARK: Pinch

    func beginPinch() {
        pinchZoom = PinchZoom(shownScale: viewport.scale, limits: Self.zoomLimits)
        stopViewportAnimation()
        stopPanGlide()
    }

    /// The fingers spread or closed by `factor`; the board point between them stays under them.
    func continuePinch(by factor: CGFloat, around viewPoint: CGPoint) {
        guard var pinch = pinchZoom else { return }
        pinch.magnify(by: factor)
        pinch.anchor = viewPoint
        pinchZoom = pinch
        var zoomed = viewport
        zoomed.stretch(to: pinch.shownScale, around: viewPoint)
        viewport = zoomed
    }

    /// The fingers lifted: a board stretched past a limit springs back to it around where they were.
    func endPinch() {
        guard let pinch = pinchZoom else { return }
        pinchZoom = nil
        let limitedScale = CanvasViewport.clampedScale(viewport.scale)
        guard viewport.scale != limitedScale else { return }
        var limited = viewport
        limited.stretch(to: limitedScale, around: pinch.anchor)
        if GraphiteMotion.isReduced {
            viewport = limited
        } else {
            stopPanGlide()
            travel(to: limited, around: pinch.anchor, settleSeconds: GraphiteMotion.settleSeconds(for: .thrown))
        }
    }

    // MARK: A trackpad's scroll (the Mac)

    /// Moves the board by a trackpad's scroll, which gives past the cards and comes back (`PanGlide.trackpad`).
    func scrollByTrackpad(by translation: CGSize, step: TrackpadScrollStep, seconds: Double) {
        if step == .began {
            stopViewportAnimation()
            dropsTrackpadMomentum = false
        }
        guard !(dropsTrackpadMomentum && (step == .coasting || step == .coastingEnded)) else { return }
        var glide: PanGlide
        if let current = panGlide, step != .began || current.isMoving || current.isPastEdge {
            glide = current
        } else if step == .began || step == .moved {
            glide = newPanGlide().holdingItsPlace
        } else {
            // What took the board elsewhere ended the pan: momentum still to come moves it plainly.
            viewport.pan(byViewTranslation: translation)
            return
        }
        glide.trackpad(step, by: SIMD2(translation.width, translation.height), seconds: seconds, isReduceMotionOn: GraphiteMotion.isReduced)
        panGlide = glide
        show(glide)
        if glide.isMoving, !isTrackpadPanReturning { lastReturnFrame = nil }
        isTrackpadPanReturning = glide.isMoving
        if step == .coastingEnded, !glide.isMoving { panGlide = nil }
    }
}
