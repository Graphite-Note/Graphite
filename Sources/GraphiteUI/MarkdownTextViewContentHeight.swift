/**
 * File: MarkdownTextViewContentHeight.swift
 * -----------------------------------------
 * Layer: UI
 * Description: Keeps the note's text view scrollable to the end of its text on the iPhone and the iPad, when UIKit
 *              missed that TextKit found the text higher again, and at that end once the scroll bar was dragged there.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

#if canImport(UIKit)
import UIKit

extension MarkdownTextView {
    /// How far the content's height may fall short of the text's: UIKit rounds it up to whole points.
    private static let contentHeightAllowance: CGFloat = 1

    /// Makes the content as high as TextKit says the text is, if it is lower. A rendered block that takes its measured
    /// height while the note scrolls has its lines laid out again, and for a frame TextKit counts the text without what is
    /// below them: 2,083 points in place of 3,560 in a note of tables. UIKit took the lower height and was not told of the
    /// next one, so the note ended in the middle of a table however often it was scrolled.
    ///
    /// Never lower: a height that falls is UIKit's to follow, and one that falls for a frame only would stop a scroll.
    func reachEndOfText() {
        guard let textLayoutManager else { return }
        let textHeight = textLayoutManager.usageBoundsForTextContainer.maxY + textContainerInset.top + textContainerInset.bottom
        guard textHeight > contentSize.height + Self.contentHeightAllowance else { return }
        contentSize.height = textHeight.rounded(.up)
    }

    /// Keeps the note's end in sight after a finger brought the scroll bar there, while the blocks near it take their
    /// measured heights: the last words were left up to 2,800 points below the screen.
    func followEndAfterScrollBar() {
        let end = max(-adjustedContentInset.top, contentSize.height + adjustedContentInset.bottom - bounds.height)
        scrollBarDrag.follow(offset: contentOffset.y, end: end, height: bounds.height, isTracking: isTracking)
        guard isScrolledFromCursor, !isTracking, scrollBarDrag.isAtEnd, contentOffset.y < end - 1 else { return }
        setContentOffset(CGPoint(x: contentOffset.x, y: end), animated: false)
    }
}
#endif
