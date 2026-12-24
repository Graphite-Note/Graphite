/**
 * File: WindowTouchObserver.swift
 * -------------------------------
 * Layer: UI
 * Description: Reports where touches begin in the window, so a touch on one side of a split gives that side the focus.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// Reports where touches begin anywhere in the window, without taking part in gesture
/// recognition: the recognizer fails at once and never delays or cancels a touch.
struct WindowTouchObserver: UIViewRepresentable {
    let touchBegan: (CGPoint) -> Void

    func makeUIView(context: Context) -> ObserverAnchorView {
        let view = ObserverAnchorView()
        view.isUserInteractionEnabled = false
        view.touchBegan = touchBegan
        return view
    }

    func updateUIView(_ view: ObserverAnchorView, context: Context) {
        view.touchBegan = touchBegan
    }

    static func dismantleUIView(_ view: ObserverAnchorView, coordinator: ()) {
        view.removeRecognizer()
    }

    final class ObserverAnchorView: UIView {
        var touchBegan: ((CGPoint) -> Void)? {
            didSet { recognizer.touchBegan = touchBegan }
        }
        private let recognizer = PassiveTouchRecognizer()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            recognizer.view?.removeGestureRecognizer(recognizer)
            window?.addGestureRecognizer(recognizer)
        }

        func removeRecognizer() {
            recognizer.view?.removeGestureRecognizer(recognizer)
        }
    }

    final class PassiveTouchRecognizer: UIGestureRecognizer {
        var touchBegan: ((CGPoint) -> Void)?

        override init(target: Any? = nil, action: Selector? = nil) {
            super.init(target: target, action: action)
            cancelsTouchesInView = false
            delaysTouchesBegan = false
            delaysTouchesEnded = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            defer { state = .failed }
            // Only touches on the window's own content: a sheet, a menu, or a popover in
            // front of the panes does not focus the side beneath it.
            guard let touch = touches.first, let window = view as? UIWindow, let rootViewController = window.rootViewController,
                  rootViewController.presentedViewController == nil,
                  let touchedView = touch.view, touchedView.isDescendant(of: rootViewController.view) else { return }
            touchBegan?(touch.location(in: window))
        }

        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }
}
#endif
