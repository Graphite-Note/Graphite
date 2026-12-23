/**
 * File: PencilTapRecognizer.swift
 * -------------------------------
 * Layer: UI
 * Description: Recognizes a short tap of Apple Pencil or a finger on a canvas, without a drag.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import UIKit

/// A touch that lifts within a moment and a few points of where it landed: a tap of the text tool.
/// A drag is not a tap, so moving across the page places nothing.
final class PencilTapRecognizer: UIGestureRecognizer {
    static let maximumMovement: CGFloat = 14
    static let maximumDuration: TimeInterval = 0.8
    private weak var trackedTouch: UITouch?
    private var startLocation: CGPoint = .zero
    private var startTimestamp: TimeInterval = 0

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard trackedTouch == nil, let touch = touches.first, touches.count == 1 else {
            state = .failed
            return
        }
        trackedTouch = touch
        startLocation = touch.location(in: nil)
        startTimestamp = touch.timestamp
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch, touches.contains(trackedTouch) else { return }
        let location = trackedTouch.location(in: nil)
        if hypot(location.x - startLocation.x, location.y - startLocation.y) > Self.maximumMovement { state = .failed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch, touches.contains(trackedTouch) else { return }
        state = trackedTouch.timestamp - startTimestamp <= Self.maximumDuration ? .ended : .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .failed
    }

    override func reset() {
        super.reset()
        trackedTouch = nil
    }

    override func location(in view: UIView?) -> CGPoint {
        guard let view else { return startLocation }
        return view.convert(startLocation, from: nil)
    }
}
#endif
