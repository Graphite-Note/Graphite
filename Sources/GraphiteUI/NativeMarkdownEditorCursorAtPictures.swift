/**
 * File: NativeMarkdownEditorCursorAtPictures.swift
 * ------------------------------------------------
 * Layer: UI
 * Description: A cursor that comes to a line of photos stands beside them, whatever brought it there: a tap or a click in the page
 *              around them, an arrow key, or photos just added. Only Edit Source and a search show their Markdown.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// Stands beside the photos of the line the selection has come to (Docs/Inline-images-todo.md section 6). In the line's text,
    /// the cursor turned every photo of it into one as wide as the column, a source among them, and the note jumped: a tap below
    /// the last photo of a note, right above the first, or in the margin beside them did that.
    ///
    /// Not while the line's Markdown shows already, nor for a selection of the whole line or of more than it, which is a
    /// selection to cut or copy.
    func standBesidePicturesIfReached(in textView: NoteTextView) {
        guard isLivePreview, isEditing, pictureGridCaret.held == nil, !isChangingTextItself, !textView.isComposingText,
              !textState.cachesDescribeOldText, !pictureGridCaret.awaitsCursorInGap else { return }
        let source = currentSource(of: textView)
        let selection = textView.styledSelection
        guard let line = lineOfPictures(at: selection.location, in: source), NSMaxRange(selection) <= NSMaxRange(line.content),
              selection.length == 0 || selection.length < line.content.length else { return pictureGridCaret.sourceLine = nil }
        guard pictureGridCaret.sourceLine != line.content.location else { return }
        if let touch = pointPressed(in: textView), let place = place(besideLineAt: line.content.location, nearest: touch, in: textView) {
            return stand(at: place, of: textView)
        }
        let gap = PictureGap(nearest: selection.location, among: line.gapLocations)
        stand(at: .gap(gap, location: line.gapLocations[gap.index]), of: textView)
    }

    func place(besideLineAt location: Int, nearest point: CGPoint, in textView: NoteTextView) -> NoteWritingPlace? {
        PictureCaretPlace(nearest: point, pictureFrames: pictureFrames(ofLineAt: location, in: textView),
                          runsFromRightToLeft: environment?.runsFromRightToLeft ?? false)
            .map { place in NoteWritingPlace(place, besideLineAt: location, in: currentSource(of: textView)) }
    }

    /// Photos just added leave the cursor behind the last of them, in their line's text: it goes below them.
    func standBelowInsertedPictures(in textView: NoteTextView) {
        let source = currentSource(of: textView)
        guard isLivePreview, isEditing, let line = lineOfPictures(at: textView.styledSelection.location, in: source) else { return }
        let below = PictureCaretPlace(pictureIndex: line.gapLocations.count - 2, side: .below)
        stand(at: NoteWritingPlace(below, besideLineAt: line.content.location, in: source), of: textView)
    }

    /// The Markdown of the line of photos at `location` shows from now on, until the cursor leaves it; no line's does when there
    /// is none.
    func showSourceOfPictures(at location: Int, in textView: NoteTextView) {
        pictureGridCaret.sourceLine = lineOfPictures(at: location, in: currentSource(of: textView))?.content.location
    }

    /// Holds a gap of the photos an edit has brought the cursor to, as a Backspace on the empty line below them does, before the note
    /// is styled: their Markdown showed otherwise, and the note jumped. A line of photos the edit itself made is one being typed,
    /// and one whose Markdown shows already keeps showing it.
    func holdGapOfPicturesReached(byEditIn textView: NoteTextView) -> Bool {
        guard isLivePreview, isEditing, pictureGridCaret.held == nil, pictureGridCaret.sourceLine == nil, !textView.isComposingText,
              !isChangingHistory(of: textView), textState.cachesDescribeOldText,
              textView.styledSelection.length == 0 else { return false }
        let source = textView.styledTextStorage.mutableString, location = textView.styledSelection.location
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
    func standAgain(in gap: PictureGap, of textView: NoteTextView) {
        guard isLivePreview, isEditing, !textState.cachesDescribeOldText, textView.styledSelection.length == 0,
              let line = lineOfPictures(at: textView.styledSelection.location, in: currentSource(of: textView)),
              line.gapLocations.indices.contains(gap.index), line.gapLocations[gap.index] == textView.styledSelection.location else { return }
        standBetweenPictures(in: gap, at: line.gapLocations[gap.index], of: textView, keepsCursorInSight: false)
    }

    /// Source mode has no photos to stand beside: back in Live Preview the cursor stands beside those of its line again.
    func standBesidePicturesAfterSourceMode(in textView: NoteTextView) {
        guard isLivePreview else { return }
        pictureGridCaret.sourceLine = nil
        standBesidePicturesIfReached(in: textView)
    }

    func stand(at place: NoteWritingPlace, of textView: NoteTextView) {
        switch place {
        case .gap(let gap, let location): standBetweenPictures(in: gap, at: location, of: textView)
        case .caret(let location): textView.styledSelection = NSRange(location: location, length: 0)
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
