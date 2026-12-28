/**
 * File: PDFTouchSequenceObserver.swift
 * ------------------------------------
 * Layer: UI
 * Description: Follows every touch of a window, a finger's or Apple Pencil's, without taking part, for the PDF's health
 *              monitor.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */
#if canImport(UIKit)
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Follows every touch sequence of a window without taking part: it never recognizes, never
/// prevents another recognizer and never delays or cancels a touch.
final class PDFTouchSequenceObserver: UIGestureRecognizer {
    var sequenceBegan: (([UITouch]) -> Void)?
    var sequenceMoved: (([UITouch]) -> Void)?
    var sequenceEnded: (() -> Void)?
    /// A touch of Apple Pencil landed, moved, lifted or was cancelled, whatever else is on the screen.
    var pencilTouchChanged: ((UITouch) -> Void)?
    /// A touch landed, of a finger or of the Pencil.
    var touchLanded: ((UITouch) -> Void)?
    private var activeTouches = Set<UITouch>()

    /// Whether a touch the window delivered is still down, in the window.
    var hasTouchDown: Bool {
        activeTouches.contains { touch in touch.phase != .ended && touch.phase != .cancelled && touch.window != nil }
    }

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func shouldRequireFailure(of otherGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func shouldBeRequiredToFail(by otherGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    /// When Apple Pencil was last seen on the screen, on the uptime clock.
    private(set) var lastPencilTouchTime: TimeInterval = -.infinity

    private func notePencil(in touches: Set<UITouch>) {
        for touch in touches where touch.type == .pencil {
            lastPencilTouchTime = ProcessInfo.processInfo.systemUptime
            pencilTouchChanged?(touch)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { touchLanded?(touch) }
        notePencil(in: touches)
        let isNewSequence = activeTouches.isEmpty
        activeTouches.formUnion(touches)
        if isNewSequence { sequenceBegan?(Array(activeTouches)) } else { sequenceMoved?(Array(activeTouches)) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        notePencil(in: touches)
        sequenceMoved?(Array(activeTouches))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches) }

    override func reset() {
        super.reset()
        if !activeTouches.isEmpty { sequenceEnded?() }
        activeTouches.removeAll()
    }

    private func finish(_ touches: Set<UITouch>) {
        notePencil(in: touches)
        sequenceMoved?(Array(activeTouches))
        activeTouches.subtract(touches)
        guard activeTouches.isEmpty else { return }
        sequenceEnded?()
        // Never recognizing, it fails once the sequence is over, so UIKit resets it.
        state = .failed
    }
}
#endif
