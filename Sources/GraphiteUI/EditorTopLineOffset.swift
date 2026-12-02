/**
 * File: EditorTopLineOffset.swift
 * -------------------------------
 * Layer: UI
 * Description: Where the iPad's and iPhone's note editor scrolls to put a line at its top: 12 points below the top edge,
 *              except the note's first line, which is the note's top, with the cover, the icon and the inline title
 *              above it in view.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import CoreGraphics

/// The vertical content offset a jump to a line scrolls to.
enum EditorTopLineOffset {
    /// The room left above a line a jump brings to the top.
    static let roomAboveLine: CGFloat = 12

    /// The offset showing the line at `lineTop` (in the text container) at the top of the view, `distanceIntoLine` past
    /// its start. The note's first character with nothing scrolled past it is the view's very top (`-coveredTop`): the
    /// cover, the icon and the inline title are drawn above the text, inside the text's top inset, and putting the first
    /// line at the top scrolled them under the phone's bar, as a note opened from a link or switched from Reading showed.
    static func offset(showingLineAt lineTop: CGFloat, characterLocation: Int, distanceIntoLine: CGFloat,
                       textTopInset: CGFloat, coveredTop: CGFloat) -> CGFloat {
        if characterLocation == 0, distanceIntoLine <= 0 { return -coveredTop }
        return lineTop + textTopInset - roomAboveLine + distanceIntoLine - coveredTop
    }
}
