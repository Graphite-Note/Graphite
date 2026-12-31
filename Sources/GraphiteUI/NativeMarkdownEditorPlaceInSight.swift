/**
 * File: NativeMarkdownEditorPlaceInSight.swift
 * --------------------------------------------
 * Layer: UI
 * Description: The iPad's and the iPhone's note editor scrolling to the cursor or to a place in its text, only when that
 *              place is out of sight.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

#if canImport(UIKit)
import UIKit

extension NativeMarkdownEditor.Coordinator {
    /// Scrolls only when the cursor is outside the visible part of the note.
    func keepSelectionVisible(in textView: UITextView) {
        guard let end = textView.selectedTextRange?.end, let caret = caret(at: end, in: textView) else { return }
        guard !isInSight(caret, in: textView) else { return }
        (textView as? MarkdownTextView)?.isScrolledFromCursor = false
        textView.scrollRectToVisible(caret.insetBy(dx: 0, dy: -40), animated: false)
    }

    /// Scrolls to `range` unless both its ends are in sight. UIKit's scroll to the note's last line also brings in all the
    /// room kept below the text (`EditorRoomBelowText`): a property added with the cursor at the end of a short note pushed
    /// the note's start under the navigation bar (HUNT-1911).
    func bringIntoSight(_ range: NSRange, in textView: UITextView) {
        textView.layoutIfNeeded()
        if let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
           let end = textView.position(from: start, offset: range.length),
           let startCaret = caret(at: start, in: textView), let endCaret = caret(at: end, in: textView),
           isInSight(startCaret, in: textView), isInSight(endCaret, in: textView) { return }
        (textView as? MarkdownTextView)?.isScrolledFromCursor = false
        textView.scrollRangeToVisible(range)
    }

    /// Goes at once to a place that may be far away, unless it is in sight. Text there is laid out only as it is scrolled to, and
    /// turns out higher or lower than estimated, so it is looked for again: UIKit's own scroll ended up to 300 points short.
    func bringFarPlaceIntoSight(_ location: Int, in textView: UITextView) {
        (textView as? MarkdownTextView)?.isScrolledFromCursor = false
        for _ in 0..<5 {
            textView.layoutIfNeeded()
            let covered = textView.adjustedContentInset
            guard let position = textView.position(from: textView.beginningOfDocument, offset: location),
                  let caret = caret(at: position, in: textView), !isInSight(caret, in: textView),
                  let offset = KeyboardRoom.offset(showing: caret.insetBy(dx: 0, dy: -28), currentOffset: textView.contentOffset.y,
                                                   viewHeight: textView.bounds.height, coveredTop: covered.top, coveredBottom: covered.bottom) else { return }
            textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: offset), animated: false)
        }
    }

    /// Where the cursor stands at `position`; nil while its text has no place.
    private func caret(at position: UITextPosition, in textView: UITextView) -> CGRect? {
        let caret = textView.caretRect(for: position)
        return caret.isNull || caret.isInfinite ? nil : caret
    }

    /// Whether `caret` is in the part of the note the bars and the keyboard leave free.
    private func isInSight(_ caret: CGRect, in textView: UITextView) -> Bool {
        textView.bounds.inset(by: textView.adjustedContentInset).contains(caret)
    }
}
#endif
