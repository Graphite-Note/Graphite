/**
 * File: MarkdownEditorTextMove.swift
 * ----------------------------------
 * Layer: UI
 * Description: Text dragged within a note's editor on the iPad and let go elsewhere in the note moves as one step of
 *              the note's history, to the place it was let go; pictures and files dropped from elsewhere are embedded
 *              where they were let go. What is let go on a drawn table or diagram goes beside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// Text a drag took from the note, kept while the drag lasts.
struct DraggedNoteText: Equatable {
    /// Where the text was in the note when the drag began (UTF-16).
    let range: NSRange
    let text: String
    /// Where the drag was let go over the same note (UTF-16), once it is.
    var dropLocation: Int?
    /// Whether `dropLocation` is beside a block Live Preview draws, where the text stands on lines of its own.
    var isDroppedBesideDrawnBlock = false
}

/// UIKit moves text dragged within a text view by editing its text storage directly: no undo is
/// recorded, and UIKit's text input then empties the view's undo history, as for any change it
/// did not make (HUNT-377, iPad simulator, 2026-11-24). Such a drop is therefore taken off
/// UIKit's fast path, as a copy; the editor keeps UIKit from inserting the copy (the paste
/// delegate's `transform`, through which drops of text also pass) and moves the text to the
/// place it was let go itself, as one edit through the text view (`DraggedTextMove`).
extension NativeMarkdownEditor.Coordinator: UITextDropDelegate, UITextPasteDelegate {
    /// Takes the drags of `textView`'s text, which also carry the section they start in
    /// (`MarkdownEditorSectionDrag`), and the drops of that text back into the note, which move it.
    func takeDragsAndDrops(of textView: UITextView) {
        textView.textDragDelegate = self
        textView.textDropDelegate = self
        textView.pasteDelegate = self
    }

    func textDroppableView(_ textDroppableView: any UIView & UITextDroppable, proposalForDrop drop: any UITextDropRequest) -> UITextDropProposal {
        guard drop.isSameView, textDraggedWithinNote != nil else { return drop.suggestedProposal }
        // A copy, which the editor turns into the move: it removes the text from its old place itself, in the same step.
        let proposal = UITextDropProposal(operation: .copy)
        proposal.useFastSameViewOperations = false
        return proposal
    }

    /// Notes where the drop lands: the note's own text moves there; pictures and files from elsewhere are embedded there.
    /// A drawn block's source is hidden under its view, so what is let go on one lands beside it.
    func textDroppableView(_ textDroppableView: any UIView & UITextDroppable, willPerformDrop drop: any UITextDropRequest) {
        guard let textView else { return }
        let isOwnText = drop.isSameView && textDraggedWithinNote != nil
        noteDrop(at: textView.offset(from: textView.beginningOfDocument, to: drop.dropPosition), isOwnText: isOwnText, in: textView)
        insertLiveViews(of: DraggedPDFPlace.places(in: drop.dropSession), in: textView)
    }

    /// Parts of a PDF's pages let go over the note become embeds of them, each on lines of its own at the place, or beside
    /// the drawn block there.
    func insertLiveViews(of draggedPlaces: [DraggedPDFPlace], in textView: MarkdownTextView) {
        guard !draggedPlaces.isEmpty, let location = textView.incomingDropLocation else { return }
        textView.takesDropAsLiveViews = true
        let request = textView.insertionRequest(at: NSRange(location: location, length: 0))
        Task { [weak self, weak textView] in
            var embeds: [String] = []
            for dragged in draggedPlaces { embeds.append(await dragged.actions.embed(dragged.place)) }
            guard let self, let textView else { return }
            self.insert(embeds.joined(separator: "\n\n"), besideDrawnBlockAt: request, in: textView)
        }
    }

    func noteDrop(at location: Int, isOwnText: Bool, in textView: MarkdownTextView) {
        let placeBesideBlock = LivePreviewBlockDropPlace.place(forDropAt: location, amongDrawnBlocks: concealedEntries(in: textView),
                                                               in: currentSource(of: textView))
        if isOwnText {
            textDraggedWithinNote?.dropLocation = placeBesideBlock ?? location
            textDraggedWithinNote?.isDroppedBesideDrawnBlock = placeBesideBlock != nil
            return
        }
        textView.incomingDropLocation = placeBesideBlock ?? location
        textView.insertTextBesideDrawnBlock = placeBesideBlock == nil ? nil : { [weak self, weak textView] text, request in
            guard let self, let textView else { return }
            self.insert(text, besideDrawnBlockAt: request, in: textView)
        }
    }

    /// Puts text from elsewhere on lines of its own where `request` points now: it was read after the drop, and the note
    /// may have changed meanwhile.
    private func insert(_ text: String, besideDrawnBlockAt request: InsertionRequest, in textView: MarkdownTextView) {
        let place = styling.textState.history.insertionTarget(request.range, requestedAt: request.revision)?.location ?? textView.selectedRange.location
        guard let edit = DraggedTextMove.edit(dropping: text, takenFrom: nil, onLinesOfItsOwnAt: place,
                                              in: textView.textStorage.string as NSString) else { return }
        perform(edit, in: textView)
    }

    func textDroppableView(_ textDroppableView: any UIView & UITextDroppable, dropSessionDidEnd session: any UIDropSession) {
        endIncomingDrop()
    }

    func endIncomingDrop() {
        textView?.incomingDropLocation = nil
        textView?.takesDropAsLiveViews = false
        textView?.insertTextBesideDrawnBlock = nil
    }

    /// The note's own text let go over it is moved by the editor, and UIKit inserts no copy of
    /// it; a picture or file is saved and embedded, never inserted as its file's address
    /// (`MarkdownTextView.transformPastedItem`); text is inserted as UIKit does.
    func textPasteConfigurationSupporting(_ textPasteConfigurationSupporting: any UITextPasteConfigurationSupporting, transform item: any UITextPasteItem) {
        guard let location = textDraggedWithinNote?.dropLocation, let textView else {
            guard let markdownTextView = textPasteConfigurationSupporting as? MarkdownTextView else { return item.setDefaultResult() }
            markdownTextView.transformPastedItem(item)
            return
        }
        item.setNoResult()
        _ = moveTextDraggedWithinNote(to: location, in: textView)
    }

    /// A drag let go anywhere else leaves nothing to move.
    func textDraggableView(_ textDraggableView: any UIView & UITextDraggable, dragSessionDidEnd session: any UIDragSession, with operation: UIDropOperation) {
        if textDraggedWithinNote?.dropLocation == nil { textDraggedWithinNote = nil }
    }

    /// Notes the text a drag starts with, for a drop back into the note.
    func recordTextDraggedWithinNote(_ range: NSRange, in textView: UITextView) {
        let text = textView.textStorage.string as NSString
        guard range.length > 0, NSMaxRange(range) <= text.length else {
            textDraggedWithinNote = nil
            return
        }
        textDraggedWithinNote = DraggedNoteText(range: range, text: text.substring(with: range))
    }

    /// Moves the dragged text to `location`, a place in the note as it was when the drag was let
    /// go over it, and answers whether it moved. A note changed since the drag began keeps the
    /// text where it is now: the text the drag took may no longer be there.
    func moveTextDraggedWithinNote(to location: Int, in textView: UITextView) -> Bool {
        guard let dragged = textDraggedWithinNote else { return false }
        textDraggedWithinNote = nil
        let text = textView.textStorage.string as NSString
        guard NSMaxRange(dragged.range) <= text.length, text.substring(with: dragged.range) == dragged.text else { return false }
        let edit = dragged.isDroppedBesideDrawnBlock
            ? DraggedTextMove.edit(dropping: dragged.text, takenFrom: dragged.range, onLinesOfItsOwnAt: location, in: text)
            : configuration.editingBehavior.moveEdit(moving: dragged.range, to: location, in: text)
        guard let edit else { return false }
        perform(edit, in: textView)
        return true
    }
}
#endif
