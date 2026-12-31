/**
 * File: NativeMarkdownEditorMacTasks.swift
 * ----------------------------------------
 * Layer: UI
 * Description: The drawn task boxes of the Mac's note editor: finding the one under a click, and ticking it.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// Checks or unchecks the drawn task box at a clicked character, through the text view
    /// so it can be undone. On the selection's lines the box shows as `[ ]`, and a click
    /// there places the cursor.
    func toggleTask(atCharacter characterIndex: Int, in textView: NSTextView) -> Bool {
        guard let checkboxRange = taskCheckbox(atCharacter: characterIndex, in: textView), let textStorage = textView.textStorage else { return false }
        let source = currentSource(of: textView)
        let stateRange = NSRange(location: checkboxRange.location + 1, length: 1)
        guard NSMaxRange(stateRange) <= source.length else { return false }
        let newState = source.substring(with: stateRange) == " " ? "x" : " "
        let edit = MarkdownTextEdit(range: stateRange, replacement: newState, selectionAfter: textView.selectedRange()).addingNextOccurrences(in: source)
        keepingCursorBesidePictures(in: textView) {
            isMakingCommandEdit = true
            defer { isMakingCommandEdit = false }
            // The cursor stays where the person writes, also in an Undo of the tick.
            MacEditorUndoSelection.recording(in: textView, undoManager: noteUndoManager, editedRange: edit.range) {
                guard textView.shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return false }
                textStorage.replaceCharacters(in: edit.range, with: edit.replacement)
                textView.didChangeText()
                if NSMaxRange(edit.selectionAfter) <= textStorage.length { textView.setSelectedRange(edit.selectionAfter) }
                return true
            }
        }
        return true
    }

    /// The drawn task box at a character. On the selection's lines the box shows as `[ ]`,
    /// and a click there places the cursor.
    func taskCheckbox(atCharacter characterIndex: Int, in textView: NSTextView) -> NSRange? {
        guard configuration.mode == .livePreview, !textState.cachesDescribeOldText, !textView.hasMarkedText() else { return nil }
        let source = currentSource(of: textView)
        guard characterIndex <= source.length else { return nil }
        let lineRange = source.lineRange(for: NSRange(location: characterIndex, length: 0))
        if let revealedMarkup, revealedMarkup.showsLineMarker(at: lineRange.location) { return nil }
        return LivePreviewTapTargets.taskCheckboxRange(at: characterIndex, in: source)
    }
}
#endif
