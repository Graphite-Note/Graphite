/**
 * File: MarkdownMacTextViewPieces.swift
 * -------------------------------------
 * Layer: UI
 * Description: Keys, Cut and Paste on a selection of several pieces in the Mac's note editor, each one edit for all pieces.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

/// AppKit edits the pieces of a selection one after another at places it noted before. A list counted again after the first
/// of them moved the text there, and AppKit then took away other characters than were selected.
extension MarkdownMacTextView {
    /// Puts `insertedText` in place of the first piece and takes out the others, as TextEdit does. False for a selection of
    /// one piece, which goes the usual way.
    func replaceSelectedPieces(with insertedText: String) -> Bool {
        guard selectedRanges.count > 1, isEditable, !hasMarkedText(), let coordinator = delegate as? NativeMarkdownEditor.Coordinator else { return false }
        coordinator.replaceSelectedPieces(with: insertedText, in: self)
        return true
    }

    /// `replaceSelectedPieces(with:)` for a paste that waited for an answer, while its place is still the first piece's.
    func replaceSelectedPieces(with pastedText: String, pastedAt range: NSRange) -> Bool {
        selectedRange() == range && replaceSelectedPieces(with: pastedText)
    }

    override func deleteBackward(_ sender: Any?) { if !replaceSelectedPieces(with: "") { super.deleteBackward(sender) } }
    override func deleteForward(_ sender: Any?) {
        if !replaceSelectedPieces(with: ""), !deleteForwardBetweenPictures() { super.deleteForward(sender) }
    }
    override func deleteWordBackward(_ sender: Any?) { if !replaceSelectedPieces(with: "") { super.deleteWordBackward(sender) } }
    override func deleteWordForward(_ sender: Any?) { if !replaceSelectedPieces(with: "") { super.deleteWordForward(sender) } }
    override func deleteToBeginningOfLine(_ sender: Any?) { if !replaceSelectedPieces(with: "") { super.deleteToBeginningOfLine(sender) } }
    override func deleteToEndOfLine(_ sender: Any?) { if !replaceSelectedPieces(with: "") { super.deleteToEndOfLine(sender) } }
    override func deleteToBeginningOfParagraph(_ sender: Any?) { if !replaceSelectedPieces(with: "") { super.deleteToBeginningOfParagraph(sender) } }
    override func deleteToEndOfParagraph(_ sender: Any?) { if !replaceSelectedPieces(with: "") { super.deleteToEndOfParagraph(sender) } }
    override func delete(_ sender: Any?) { if !replaceSelectedPieces(with: "") { super.delete(sender) } }

    override func cut(_ sender: Any?) {
        guard selectedRanges.count > 1, isEditable, !hasMarkedText() else { return super.cut(sender) }
        copy(sender)
        delete(sender)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        if pastingPasteboard.string(forType: .string) != nil { makeRoomBetweenPictures() }
        if let pastedText = pastingPasteboard.string(forType: .string), replaceSelectedPieces(with: pastedText) { return }
        super.pasteAsPlainText(sender)
    }

    /// Tab moves the lines of every piece one level in.
    override func insertTab(_ sender: Any?) {
        if selectedRanges.count > 1, !hasMarkedText(), let coordinator = delegate as? NativeMarkdownEditor.Coordinator,
           coordinator.configuration.editingBehavior.continuesLists, coordinator.runOnEachSelection(.indent, in: self) { return }
        super.insertTab(sender)
    }

    /// A web address pasted over selected text links the text to it, as in Obsidian.
    func linkSelectedText(to pastedText: String) -> Bool {
        if let keyCommandOwner, keyCommandOwner.linkSelectedPieces(to: pastedText, in: self) { return true }
        guard selectedRanges.count == 1, selectedRange().length > 0,
              let edit = MarkdownEditing.linkingSelection(to: pastedText, in: string as NSString, selection: selectedRange()) else { return false }
        if shouldChangeText(in: edit.range, replacementString: edit.replacement) {
            replaceCharacters(in: edit.range, with: edit.replacement)
            didChangeText()
            setSelectedRange(edit.selectionAfter)
        }
        return true
    }
}

extension NativeMarkdownEditor.Coordinator {
    fileprivate func replaceSelectedPieces(with insertedText: String, in textView: NSTextView) {
        let pieces = textView.selectedRanges.map(\.rangeValue)
        for piece in pieces { unfoldSections(touchedByEditReplacing: piece, in: textView) }
        let behavior = configuration.editingBehavior, source = currentSource(of: textView)
        // Tabs in pasted lines would make the note's properties unreadable.
        let writtenText = pieces.first.flatMap { first in
            MarkdownEditing.writingTabsAsSpacesInProperties(replacing: first, with: insertedText, in: source)?.replacement
        } ?? insertedText
        guard let edit = MarkdownEditing.replacing(pieces: pieces, with: writtenText, in: source,
                                                   renumberingListsWithTabSize: behavior.continuesLists ? behavior.tabSize : nil) else { return }
        perform(edit, in: textView)
    }

    /// Makes a link of the words of every piece that can be one, for an address pasted over them. False when none can.
    func linkSelectedPieces(to address: String, in textView: NSTextView) -> Bool {
        let source = currentSource(of: textView)
        let pieces = textView.selectedRanges.map(\.rangeValue)
        guard pieces.count > 1 else { return false }
        let (edits, selectionsAfter) = SelectedPiecesEditing.edits(linkingEachOf: pieces, in: source) { piece in
            MarkdownEditing.linkingSelection(to: address, in: source, selection: piece)
        }
        return !edits.isEmpty && make(edits, selecting: selectionsAfter, in: textView)
    }
}
#endif
