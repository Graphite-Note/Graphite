/**
 * File: TouchEditorUndoSelection.swift
 * ------------------------------------
 * Layer: UI
 * Description: Undo and Redo of a change made beside the note's text on the iPad and the iPhone, as in its properties, leave
 *              the cursor on the character it is at. The Mac's is MacEditorUndoSelection.swift.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import UIKit

/// The cursor around one change's Undo and Redo. By itself UIKit puts it at the end of the text put back: for a property
/// that is in the frontmatter, which then showed its YAML instead of the properties while the note had the keyboard.
@MainActor
final class TouchEditorUndoSelection {
    private weak var textView: MarkdownTextView?
    /// The cursor and the text as the Undo or Redo under way began.
    private var beforeStep: (selection: NSRange, source: NSString)?

    private init(textView: MarkdownTextView) {
        self.textView = textView
    }

    /// Runs `change`, which edits the text through `textView`, as one step of Undo that leaves the cursor in its place.
    static func recording(in textView: MarkdownTextView, _ change: () -> Void) {
        let undoSelection = TouchEditorUndoSelection(textView: textView)
        // Undo runs a step's actions last to first and Redo first to last, so with one before the text's own and one
        // after it, both have one that runs ahead of the text's and one that runs behind it.
        undoSelection.register()
        change()
        undoSelection.register()
    }

    private func register() {
        // The manager does not keep its targets; the action does.
        textView?.undoManager?.registerUndo(withTarget: self) { [self] _ in reach() }
    }

    /// One of the two actions of the step: the first to run notes the cursor, the second puts it back.
    private func reach() {
        register()
        guard let textView else { return }
        guard let before = beforeStep else {
            beforeStep = (textView.selectedRange, NSString(string: textView.textStorage.string))
            return
        }
        beforeStep = nil
        let source = textView.textStorage.string as NSString
        guard let changedRanges = TextDifference.changedRanges(from: before.source, to: source) else { return }
        let selection = TextDifference.selection(before.selection, from: before.source, to: source, changedAt: changedRanges)
        guard NSMaxRange(selection) <= source.length else { return }
        textView.selectionAfterUndoStep = selection
        textView.selectedRange = selection
        // UIKit selects what it put back only for a change it made itself; otherwise nothing takes this.
        DispatchQueue.main.async { [weak textView] in textView?.selectionAfterUndoStep = nil }
    }

    /// Puts the cursor back once more: UIKit selects the text it put back again as the step has ended, after every action of
    /// the step (seen on iOS 27.2). Answers whether it did, with the new selection reported by then.
    static func putBackAfterStep(in textView: UITextView) -> Bool {
        guard let markdownTextView = textView as? MarkdownTextView, let selection = markdownTextView.selectionAfterUndoStep,
              let undoManager = textView.undoManager, !undoManager.isUndoing, !undoManager.isRedoing else { return false }
        markdownTextView.selectionAfterUndoStep = nil
        guard textView.selectedRange != selection else { return false }
        textView.selectedRange = selection
        return true
    }
}
#endif
