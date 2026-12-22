/**
 * File: MarkdownMacTextViewBlockDrops.swift
 * -----------------------------------------
 * Layer: UI
 * Description: What is dropped on a table, a diagram or another block Live Preview draws on the Mac goes beside the
 *              block, not into its hidden source; lines dragged within a note move as one edit.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension MarkdownMacTextView {
    /// Moves text dragged within the note to `location` as one edit, the numbered lists at both places counted again. False
    /// for any other drop, a copy with Option and text of one line, which AppKit moves.
    ///
    /// AppKit inserts the text first and then takes it from its old place. Counting the list again after the insertion
    /// rewrote the lines between the two places, and AppKit then took away other text than was dragged.
    func moveLinesDraggedWithinNote(with draggingInfo: any NSDraggingInfo, to location: Int) -> Bool {
        guard isMovingOwnText(with: draggingInfo), let keyCommandOwner else { return false }
        let dragged = selectedRange(), text = string as NSString
        if selectedRanges.count > 1 { return movePiecesDraggedWithinNote(draggingInfo, to: location, with: keyCommandOwner) }
        guard NSMaxRange(dragged) <= text.length, text.substring(with: dragged).contains(where: \.isNewline) else { return false }
        // Let go on itself, the text stays.
        if let edit = keyCommandOwner.configuration.editingBehavior.moveEdit(moving: dragged, to: location, in: text) {
            keyCommandOwner.performMovingLines(edit, in: self)
        }
        window?.makeFirstResponder(self)
        return true
    }

    /// Moves a dragged selection of several pieces; by itself AppKit leaves them at their old places too.
    private func movePiecesDraggedWithinNote(_ draggingInfo: any NSDraggingInfo, to location: Int, with coordinator: NativeMarkdownEditor.Coordinator) -> Bool {
        guard let draggedText = draggingInfo.draggingPasteboard.string(forType: .string) else { return false }
        let behavior = coordinator.configuration.editingBehavior
        if let edit = DraggedTextMove.edit(movingEachOf: selectedRanges.map(\.rangeValue), as: draggedText, to: location, in: string as NSString,
                                           renumberingListsWithTabSize: behavior.continuesLists ? behavior.tabSize : nil) {
            coordinator.performMovingLines(edit, in: self)
        }
        window?.makeFirstResponder(self)
        return true
    }

    /// Whether a drop moves text of this note, rather than copying it (with Option) or bringing other text. A text view
    /// offers its text as `.copy` and `.generic`, never as `.move`, and moves it within itself for `.generic`.
    private func isMovingOwnText(with draggingInfo: any NSDraggingInfo) -> Bool {
        draggingInfo.draggingSource as? NSTextView === self && !draggingInfo.draggingSourceOperationMask.isDisjoint(with: [.generic, .move])
    }

    /// Lets AppKit make a drop. Text of this note moves without the lists being counted meanwhile: AppKit takes it from its old
    /// place after it inserted it.
    func performingDrop(_ draggingInfo: any NSDraggingInfo, _ drop: () -> Bool) -> Bool {
        guard isMovingOwnText(with: draggingInfo), let keyCommandOwner, !keyCommandOwner.isMakingCommandEdit else { return drop() }
        keyCommandOwner.isMakingCommandEdit = true
        defer { keyCommandOwner.isMakingCommandEdit = false }
        return drop()
    }

    /// Puts text dropped on a drawn block on lines of its own beside it, a selection dragged from this note moved there
    /// (copied with Option), as one step of Undo. False anywhere else, where AppKit inserts it.
    func insertTextDropped(onDrawnBlockWith draggingInfo: any NSDraggingInfo, at characterIndex: Int) -> Bool {
        guard let place = placeBesideDrawnBlock?(characterIndex), let droppedText = draggingInfo.draggingPasteboard.string(forType: .string),
              let keyCommandOwner else { return false }
        let movedRanges = isMovingOwnText(with: draggingInfo) ? selectedRanges.map(\.rangeValue) : []
        // Without an edit the text was let go on itself; AppKit would write it into the block's source.
        if let edit = DraggedTextMove.edit(dropping: droppedText, takenFromEachOf: movedRanges, onLinesOfItsOwnAt: place, in: string as NSString) {
            keyCommandOwner.perform(edit, in: self)
        }
        window?.makeFirstResponder(self)
        return true
    }
}

extension NativeMarkdownEditor.Coordinator {
    /// Where something dropped at `characterIndex` goes when a drawn block's source is there; see `LivePreviewBlockDropPlace`.
    func placeBesideDrawnBlock(at characterIndex: Int, in textView: NSTextView) -> Int? {
        LivePreviewBlockDropPlace.place(forDropAt: characterIndex, amongDrawnBlocks: concealedEntries(in: textView), in: currentSource(of: textView))
    }
}
#endif
