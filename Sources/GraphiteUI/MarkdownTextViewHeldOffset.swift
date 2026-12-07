/**
 * File: MarkdownTextViewHeldOffset.swift
 * --------------------------------------
 * Layer: UI
 * Description: Keeps the note's text view at one scroll offset for a moment after an embed is dropped, against the
 *              scrolling UIKit does by itself as it lays the moved lines out again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

#if canImport(UIKit)
import UIKit

extension MarkdownTextView {
    /// Keeps the scroll offset at `offset` for `seconds`, or until a finger scrolls the note. After a drop UIKit
    /// scrolled the note by itself as it laid the moved lines out again: over 500 points on the iPhone after a picture
    /// carried up, a PDF's height on the iPad after a PDF carried up.
    func holdContentOffset(_ offset: CGPoint, for seconds: CFTimeInterval) {
        heldContentOffset = (offset, CACurrentMediaTime() + seconds)
        contentOffset = offset
    }

    /// The held offset when the bounds moved away from it while the hold lasts; the hold ends at its time or once a
    /// finger scrolls.
    func offsetStillHeld() -> CGPoint? {
        guard let held = heldContentOffset else { return nil }
        guard CACurrentMediaTime() < held.until, !isTracking, !isDecelerating else {
            heldContentOffset = nil
            return nil
        }
        return bounds.origin == held.offset ? nil : held.offset
    }
}
#endif
