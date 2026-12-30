/**
 * File: NativeMarkdownEditorCursorAtPictures.swift
 * ------------------------------------------------
 * Layer: UI
 * Description: A cursor that comes to a line of photos on the iPhone and the iPad stands beside them, whatever brought it there:
 *              a tap in the page around them, an arrow key, or photos just added. Only Edit Source and a search show their Markdown.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// The time between a note taking the keyboard and its cursor standing where the tap put it. The old cursor reveals no markup
/// meanwhile: a layout pass then hid the photos it was in, for as long as the keyboard took to come.
struct EditingBeginning {
    /// The tap that began it, in the text view, however long ago that is once the first keyboard has loaded; nil without one.
    let touchPoint: CGPoint?
}

extension NativeMarkdownEditor.Coordinator {
    /// Stands beside the photos of the line the selection has come to (Docs/Inline-images-todo.md section 6). In the line's text,
    /// the cursor turned every photo of it into one as wide as the column, a source among them, and the note jumped: a tap below
    /// the last photo of a note, right above the first, or in the margin beside them did that.
    ///
    /// Not while the line's Markdown shows already, nor for a selection of the whole line or of more than it, which is a
    /// selection to cut or copy.
    func standBesidePicturesIfReached(in textView: UITextView) {
        guard isLivePreview, isEditing, pictureGridCaret.held == nil, !isPerformingEdit, !isApplyingInsertion, textView.markedTextRange == nil,
              !textState.cachesDescribeOldText, !pictureGridCaret.awaitsCursorInGap else { return }
        let source = currentSource(of: textView)
        let selection = textView.selectedRange
        guard let line = lineOfPictures(at: selection.location, in: source), NSMaxRange(selection) <= NSMaxRange(line.content),
              selection.length == 0 || selection.length < line.content.length else { return pictureGridCaret.sourceLine = nil }
        guard pictureGridCaret.sourceLine != line.content.location else { return }
        if let touch = editingBeginning?.touchPoint ?? (textView as? MarkdownTextView)?.recentTouchPoint,
           let place = place(besideLineAt: line.content.location, nearest: touch, in: textView) {
            return stand(at: place, of: textView)
        }
        let gap = PictureGap(nearest: selection.location, among: line.gapLocations)
        stand(at: .gap(gap, location: line.gapLocations[gap.index]), of: textView)
    }

    /// Where a tap in the margin beside the photos the cursor stands at already moves it; nil when the tap is elsewhere, or where
    /// the cursor is. The system tells nothing of a tap that leaves the selection as it is, and all the margin right of a grid is
    /// the end of its line's hidden text: with the cursor below the photos, a tap beside one of them did nothing.
    func placeOfTapBesideHeldPictures(at point: CGPoint, in textView: UITextView) -> NoteWritingPlace? {
        guard let held = pictureGridCaret.held, let position = textView.closestPosition(to: point),
              let line = lineOfPictures(at: held.location, in: currentSource(of: textView)) else { return nil }
        let location = textView.offset(from: textView.beginningOfDocument, to: position)
        guard location >= line.content.location, location <= NSMaxRange(line.content),
              let place = place(besideLineAt: line.content.location, nearest: point, in: textView),
              place != .gap(held.gap, location: held.location) else { return nil }
        return place
    }

    private func place(besideLineAt location: Int, nearest point: CGPoint, in textView: UITextView) -> NoteWritingPlace? {
        PictureCaretPlace(nearest: point, pictureFrames: pictureFrames(ofLineAt: location, in: textView),
                          runsFromRightToLeft: environment?.runsFromRightToLeft ?? false)
            .map { place in NoteWritingPlace(place, besideLineAt: location, in: currentSource(of: textView)) }
    }

    /// Photos just added leave the cursor behind the last of them, in their line's text: it goes below them.
    func standBelowInsertedPictures(in textView: UITextView) {
        let source = currentSource(of: textView)
        guard isLivePreview, isEditing, let line = lineOfPictures(at: textView.selectedRange.location, in: source) else { return }
        let below = PictureCaretPlace(pictureIndex: line.gapLocations.count - 2, side: .below)
        stand(at: NoteWritingPlace(below, besideLineAt: line.content.location, in: source), of: textView)
    }

    /// The Markdown of the line of photos at `location` shows from now on, until the cursor leaves it; no line's does when there
    /// is none.
    func showSourceOfPictures(at location: Int, in textView: UITextView) {
        pictureGridCaret.sourceLine = lineOfPictures(at: location, in: currentSource(of: textView))?.content.location
    }

    /// Holds a gap of the photos an edit has brought the cursor to, as a Backspace on the empty line below them does, before the note
    /// is styled: their Markdown showed otherwise, and the note jumped. A line of photos the edit itself made is one being typed,
    /// and one whose Markdown shows already keeps showing it.
    func holdGapOfPicturesReached(byEditIn textView: UITextView) -> Bool {
        guard isLivePreview, isEditing, pictureGridCaret.held == nil, pictureGridCaret.sourceLine == nil, textView.markedTextRange == nil,
              textView.undoManager?.isUndoing != true, textView.undoManager?.isRedoing != true, textState.cachesDescribeOldText,
              textView.selectedRange.length == 0 else { return false }
        let source = textView.textStorage.mutableString, location = textView.selectedRange.location
        guard let gapLocations = PictureGap.locations(onLineAt: location, in: source) else { return false }
        let line = source.substring(with: source.lineRange(for: NSRange(location: location, length: 0))).trimmingCharacters(in: .newlines)
        // The blocks still are the ones of the text before the edit.
        guard textState.blockEntries.contains(where: { entry in
            entry.block.kind.showsPicturesOfALine && entry.block.sourceLines.trimmingCharacters(in: .newlines) == line
        }) else { return false }
        let gap = PictureGap(nearest: location, among: gapLocations)
        holdPictureGap(gap, at: gapLocations[gap.index], textLength: source.length)
        return true
    }

    /// Stands in `gap` again after another app or window changed the text around its photos, the note staying where it is.
    func standAgain(in gap: PictureGap, of textView: UITextView) {
        guard isLivePreview, isEditing, !textState.cachesDescribeOldText, textView.selectedRange.length == 0,
              let line = lineOfPictures(at: textView.selectedRange.location, in: currentSource(of: textView)),
              line.gapLocations.indices.contains(gap.index), line.gapLocations[gap.index] == textView.selectedRange.location else { return }
        standBetweenPictures(in: gap, at: line.gapLocations[gap.index], of: textView, keepsCursorInSight: false)
    }

    /// Source mode has no photos to stand beside: back in Live Preview the cursor stands beside those of its line again.
    func standBesidePicturesAfterSourceMode(in textView: UITextView) {
        guard isLivePreview else { return }
        pictureGridCaret.sourceLine = nil
        standBesidePicturesIfReached(in: textView)
    }

    func stand(at place: NoteWritingPlace, of textView: UITextView) {
        switch place {
        case .gap(let gap, let location): standBetweenPictures(in: gap, at: location, of: textView)
        case .caret(let location): textView.selectedRange = NSRange(location: location, length: 0)
        case .newLine: break
        }
    }

    /// The line at `location` without its line break, and where its gaps are, when it holds photos and nothing else. Only a line the
    /// note draws as photos: the same words in a code block or a comment are text.
    func lineOfPictures(at location: Int, in source: NSString) -> (content: NSRange, gapLocations: [Int])? {
        guard let gapLocations = PictureGap.locations(onLineAt: location, in: source) else { return nil }
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        guard textState.blockEntries.contains(where: { entry in entry.block.kind.showsPicturesOfALine && NSLocationInRange(line.location, entry.range) })
        else { return nil }
        return (NSRange(location: line.location, length: BlockHandleEditing.contentEnd(of: line, in: source) - line.location), gapLocations)
    }
}
#endif
