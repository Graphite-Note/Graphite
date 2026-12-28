/**
 * File: ScrollBarDragToTheEnd.swift
 * ---------------------------------
 * Layer: UI
 * Description: Remembers that a finger brought the editor's scroll bar to the note's end. The tables and formulas there
 *              take their measured heights only then, and the note's end moves on below the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

import CoreGraphics

/// Follows the editor from layout pass to layout pass. A fling never counts: it goes through the text, and whoever comes
/// to the end that way reads on from there.
struct ScrollBarDragToTheEnd {
    /// Whether the note's end is where the finger left the view, and nothing has scrolled it up since.
    private(set) var isAtEnd = false
    /// Whether the view went on by more than its own height at once under the finger, which only the scroll bar does.
    private var isBarDragged = false
    private var wasTracking = false
    private var offset: CGFloat = 0
    private var end: CGFloat = 0

    /// Takes in where the view is, and how far it can scroll. Pulled past the end, it comes back by itself.
    mutating func follow(offset newOffset: CGFloat, end newEnd: CGFloat, height: CGFloat, isTracking: Bool) {
        if isTracking, !wasTracking {
            isBarDragged = false
        } else if isTracking, newOffset - offset > height {
            isBarDragged = true
        }
        if isTracking, isBarDragged, newOffset >= newEnd - 1 {
            isAtEnd = true
        } else if newOffset < min(offset, end, newEnd) - 1 {
            isAtEnd = false
        }
        (offset, end, wasTracking) = (newOffset, newEnd, isTracking)
    }
}
