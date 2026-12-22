/**
 * File: MarkdownMacTextViewBlockDrops.swift
 * -----------------------------------------
 * Layer: UI
 * Description: What is dropped on a table, a diagram or another block Live Preview draws on the Mac goes beside the
 *              block, not into its hidden source.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension MarkdownMacTextView {
    /// Puts text dropped on a drawn block on lines of its own beside it, a selection dragged from this note moved there
    /// (copied with Option), as one step of Undo. False anywhere else, where AppKit inserts it.
    func insertTextDropped(onDrawnBlockWith draggingInfo: any NSDraggingInfo, at characterIndex: Int) -> Bool {
        guard let place = placeBesideDrawnBlock?(characterIndex), let droppedText = draggingInfo.draggingPasteboard.string(forType: .string),
              let keyCommandOwner else { return false }
        let movesSelection = draggingInfo.draggingSource as? NSTextView === self && draggingInfo.draggingSourceOperationMask.contains(.move)
        guard let edit = DraggedTextMove.edit(dropping: droppedText, takenFrom: movesSelection ? selectedRange() : nil,
                                              onLinesOfItsOwnAt: place, in: string as NSString) else { return false }
        keyCommandOwner.perform(edit, in: self)
        window?.makeFirstResponder(self)
        return true
    }
}

extension NativeMarkdownEditor.Coordinator {
    /// Where something dropped at `characterIndex` goes when a drawn block's source is there: after the block, or before
    /// a block of one line, whose line it is dropped at the start of. Nil outside the drawn blocks, and on the properties.
    func placeBesideDrawnBlock(at characterIndex: Int, in textView: NSTextView) -> Int? {
        let entries = concealedEntries(in: textView)
        guard let index = LivePreviewBlockLookup.index(ofElementContaining: characterIndex, in: entries, range: \.range),
              entries[index].block.kind != .frontmatter else { return nil }
        let blockRange = entries[index].range
        guard characterIndex > blockRange.location else { return characterIndex }
        let source = currentSource(of: textView)
        var contentsEnd = 0
        source.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: NSMaxRange(blockRange) - 1, length: 0))
        return contentsEnd
    }
}
#endif
