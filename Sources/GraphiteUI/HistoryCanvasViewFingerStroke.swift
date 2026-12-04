/**
 * File: HistoryCanvasViewFingerStroke.swift
 * -----------------------------------------
 * Layer: UI
 * Description: With finger drawing, the stroke a first finger began is taken back when a second finger lands, so
 *              a two-finger tap that undoes, a scroll or a pinch never leaves a dot on the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */
#if canImport(UIKit)
import UIKit
import PencilKit

extension HistoryCanvasView {
    /// With finger drawing, a second finger landing is a scroll, a pinch or a tap that undoes
    /// (`TouchUndoTaps`): the stroke the first finger began, shown yet or not, is taken back at
    /// once, so a two-finger tap never leaves a dot. A stroke while Apple Pencil is down is left alone.
    func takeBackFingerStroke() {
        let recognizer = drawingGestureRecognizer
        guard drawingPolicy == .anyInput, !PencilActivity.isPencilTouching(at: PencilActivity.now),
              recognizer.state != .possible || recognizer.numberOfTouches > 0 else { return }
        // Turning the recognizer off and on cancels its touches: PencilKit drops the stroke in progress.
        recognizer.isEnabled = false
        recognizer.isEnabled = true
    }
}
#endif
