/**
 * File: SidewaysPanGesture.swift
 * ------------------------------
 * Layer: UI
 * Description: A finger moving sideways over a view inside a scrolling page: it starts only when the finger moves more
 *              across than up or down, so scrolling stays the page's. A tab's card and a property's row are swiped with it.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

struct SidewaysPanGesture: UIGestureRecognizerRepresentable {
    var isEnabled = true
    /// The touches that swipe; a row whose fields take Apple Pencil's handwriting leaves the Pencil out.
    var touchTypes: [UITouch.TouchType] = [.direct, .indirectPointer, .pencil]
    /// Whether a swipe that sets out to this side is wanted: below zero to the left.
    var begins: (_ horizontalVelocity: CGFloat) -> Bool = { _ in true }
    let changed: (CGFloat) -> Void
    /// The finger lifted; a swipe the system took away ends where it began, at rest.
    let ended: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.allowedTouchTypes = touchTypes.map { touchType in NSNumber(value: touchType.rawValue) }
        recognizer.delegate = context.coordinator
        recognizer.isEnabled = isEnabled
        context.coordinator.begins = begins
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        if recognizer.isEnabled != isEnabled { recognizer.isEnabled = isEnabled }
        context.coordinator.begins = begins
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed: changed(translation)
        case .ended: ended(translation, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var begins: (CGFloat) -> Bool = { _ in true }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y) * 1.2 && begins(velocity.x)
        }
    }
}
#endif
