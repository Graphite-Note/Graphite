/**
 * File: ReadingJumpToTheEnd.swift
 * -------------------------------
 * Layer: UI
 * Description: Takes a jump to the end of the reading view to the note's end. SwiftUI's lazy stack takes the blocks it has
 *              not made to be as high as those it has: a note of 23,700 points counted 6,600 at first, and the scroll bar
 *              dragged to its end, or the End key, stopped there with the rest of the text still below.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

import CoreGraphics

/// Tells a jump that reached the end the stack counted from one that reached the note's. A scroll by fingers never counts:
/// it goes through the text, and whoever comes to the counted end that way reads on from there as the stack makes more.
struct ReadingJumpToTheEnd {
    /// Whether the view went down by more than its own height at once, and only down since.
    private var isJumping = false

    /// Follows the view from one offset, and the furthest one there was then, to the next. True when a jump stands where
    /// the end was while the note turns out to be longer.
    mutating func isShort(from oldOffset: CGFloat, end oldEnd: CGFloat, to newOffset: CGFloat, end newEnd: CGFloat, height: CGFloat) -> Bool {
        // Pulled past the end, the view comes back by itself.
        if newOffset < min(oldOffset, oldEnd) - 1 { isJumping = false }
        if height > 0, newOffset - oldOffset > height { isJumping = true }
        guard isJumping, newOffset >= oldEnd - 1, newEnd > oldEnd + 1 else { return false }
        isJumping = false
        return true
    }

    /// The person scrolls by hand, or the view goes to a place of its own, as a heading.
    mutating func end() { isJumping = false }
}
