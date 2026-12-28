/**
 * File: NativeMarkdownEditorPlaceInSight.swift
 * --------------------------------------------
 * Layer: UI
 * Description: The iPad's and the iPhone's note editor scrolling to the cursor or to a place in its text, only when that
 *              place is out of sight.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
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
