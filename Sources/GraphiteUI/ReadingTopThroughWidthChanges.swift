/**
 * File: ReadingTopThroughWidthChanges.swift
 * -----------------------------------------
 * Layer: UI
 * Description: The reading view at the top of a note stays at its top when its width changes. Showing the Mac's inspector
 *              narrowed the column and SwiftUI's scroll view kept the Properties panel where it was, so the note's title
 *              went out of sight above it (seen 2026-12-14). A view scrolled down the note keeps its own place.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 15/12/2026
 */

import CoreGraphics

struct ReadingWidthAndOffset: Equatable {
    var width: CGFloat
    var verticalOffset: CGFloat

    /// Whether this change of width began at the top, which starts holding the top.
    static func widthChangeStartsAtTop(from old: ReadingWidthAndOffset, to new: ReadingWidthAndOffset) -> Bool {
        abs(old.width - new.width) > 0.5 && old.verticalOffset <= 1
    }

    /// Whether the top is still held after this change. A hold lasts through the passes in which the scroll view settles
    /// its offset for the new width, and ends at the first one that finds the view at the top with its width unchanged,
    /// so a later scroll to a heading is never taken back.
    static func holdsTop(from old: ReadingWidthAndOffset, to new: ReadingWidthAndOffset, wasHolding: Bool) -> Bool {
        if widthChangeStartsAtTop(from: old, to: new) { return true }
        let settledAtTop = abs(old.width - new.width) <= 0.5 && new.verticalOffset <= 1
        return wasHolding && !settledAtTop
    }
}

/// The reading view's hold of its top, fed by the view's own scroll observers: a second `onScrollGeometryChange` on the
/// reading view took the place of the view's own, whose offsets then never reached its saved position. A class, so that
/// following the offsets does not update the view.
@MainActor
final class ReadingTopHold {
    private var last: ReadingWidthAndOffset?
    private var holdsTop = false
    private var handScrollCount = 0
    /// True while the view scrolls to where it starts or to a link's heading, a scroll the hold must not take back.
    var isPaused = false

    /// Follows the view's width and offset, and returns whether the view is to go back to its top. `isEnabled` is false
    /// while the view places a saved position or the text the editor showed. A new `handScrollCount`, a scroll of the
    /// person's own, is never taken back.
    func follow(_ new: ReadingWidthAndOffset, isEnabled: Bool, handScrollCount: Int = 0) -> Bool {
        defer {
            last = new
            self.handScrollCount = handScrollCount
        }
        guard isEnabled, !isPaused, handScrollCount == self.handScrollCount, let last else {
            holdsTop = false
            return false
        }
        holdsTop = ReadingWidthAndOffset.holdsTop(from: last, to: new, wasHolding: holdsTop)
        return holdsTop && new.verticalOffset > 1
    }
}
