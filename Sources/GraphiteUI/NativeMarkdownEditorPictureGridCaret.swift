/**
 * File: NativeMarkdownEditorPictureGridCaret.swift
 * ------------------------------------------------
 * Layer: UI
 * Description: The cursor beside the photos of a line: the photos stay drawn while it stands between, above or below them,
 *              and what is typed there gets a line of its own. What a finger, a pointer and the keys of each device do with it
 *              is in PictureGridCaretTouch.swift and PictureGridCaretMac.swift.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 31/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import Accessibility
import GraphiteCore

/// The gap of a line of photos the cursor stands in (Docs/Inline-images-todo.md sections 4 and 6). The note's real selection is at the
/// gap's place in the text, so everything that reads it reads the truth; only the row's Markdown, which a cursor in it shows
/// otherwise, stays concealed meanwhile.
@MainActor
final class PictureGridCaret {
    struct Held: Equatable {
        var gap: PictureGap
        /// Where the gap is in the note's text.
        var location: Int
        /// The length of the text the gap was found in.
        var textLength: Int
        /// Set by a first Backspace: the photo before the gap is marked, and a second one takes it out.
        var isPictureMarked = false
    }

    var held: Held?
    /// Where the line of photos starts whose Markdown shows, as after Edit Source or while it is typed, until the cursor leaves it.
    var sourceLine: Int?
    /// A row that was changed in a gap.
    struct ChangedRow {
        let line: String
        /// Where the row starts, which a change in it leaves where it is.
        let start: Int
        let gap: PictureGap
        /// For a row that typing split, where the new line starts and the length of the text while nothing is on it.
        var openedLine: (location: Int, textLength: Int)?
    }

    /// The row changed last, to stand in its gap again once Undo puts it back.
    var changedRow: ChangedRow?
    /// Set from an Undo that put the row back until the cursor stands in its gap again, once the Undo has ended.
    var awaitsCursorInGap = false
    let mark = PictureMark()
    let drawnCursor = PictureGapCursor()
    /// Where the cursor was last drawn, as the text view draws it again only when the selection changes.
    var shownFrame: CGRect?
    #if os(macOS)
    /// Where a click under way has put the pointer down, in the text view.
    var clickPoint: CGPoint?
    /// Set while a line is made beside the photos, whose Markdown the cursor would show until it is on that line.
    var isMakingRoom = false
    /// The Undo or Redo that has just been made, while the editor takes in its text.
    var historyStepTakenIn: NoteStepsMadeElsewhere.Change?
    /// What follows an Undo or a Redo once all of it is done.
    var afterHistoryStep: (() -> Void)?
    #endif

    static let width: CGFloat = 2
}

extension NativeMarkdownEditor.Coordinator {
    // MARK: Standing in a gap

    /// Puts the cursor in a gap of the grid whose place in the text is `location`. The text view has the keyboard already.
    func standBetweenPictures(in gap: PictureGap, at location: Int, of textView: NoteTextView, keepsCursorInSight: Bool = true) {
        // Photos the cursor stands beside are not shown as their Markdown, nor is another line whose Markdown it has left.
        pictureGridCaret.sourceLine = nil
        holdPictureGap(gap, at: location, textLength: textView.styledTextStorage.length)
        if textView.styledSelection != NSRange(location: location, length: 0) {
            textView.styledSelection = NSRange(location: location, length: 0)
        } else {
            tellKeyboardOfNewGap(in: textView)
        }
        followChangedSelection(in: textView)
        showPictureGridCaret(in: textView)
        if keepsCursorInSight { keepSelectionVisible(in: textView) }
    }

    /// Conceals the row's Markdown for a cursor that is about to stand in `gap`.
    func holdPictureGap(_ gap: PictureGap, at location: Int, textLength: Int) {
        pictureGridCaret.held = PictureGridCaret.Held(gap: gap, location: location, textLength: textLength)
        revealMarkupWhileEditing()
    }

    /// Ends standing in a gap; the markup at the cursor shows again from the next restyle, which the change that ended it brings.
    func leavePictureGap() {
        guard pictureGridCaret.held != nil else { return }
        pictureGridCaret.held = nil
        pictureGridCaret.shownFrame = nil
        pictureGridCaret.mark.removeFromSuperview()
        pictureGridCaret.drawnCursor.hide()
        revealMarkupWhileEditing()
    }

    /// Keeps, moves or ends the hold for a selection that changed: one step in the text to either side, as an arrow key makes, is
    /// the next gap, and a selection that comes to a line of photos stands beside them (`standBesidePicturesIfReached`).
    func followSelectionBetweenPictures(in textView: NoteTextView) {
        // Mid-edit the selection is the edit's.
        guard !isChangingTextItself, !textState.cachesDescribeOldText, !pictureGridCaret.awaitsCursorInGap else { return }
        guard let held = pictureGridCaret.held else { return standBesidePicturesIfReached(in: textView) }
        let selection = textView.styledSelection
        guard selection != NSRange(location: held.location, length: 0) else { return }
        if selection.length == 0, abs(selection.location - held.location) == 1 || pointPressed(in: textView) == nil,
           let line = lineOfPictures(at: held.location, in: currentSource(of: textView)),
           selection.location >= line.content.location, selection.location <= NSMaxRange(line.content) {
            return stepBetweenPictures(from: held, to: selection.location, on: line, in: textView)
        }
        leavePictureGap()
        // Shift and an arrow key select a part of the hidden line, which is never selected: from beside the photos they select them all.
        if selection.length > 0, selection.location == held.location || NSMaxRange(selection) == held.location,
           let line = lineOfPictures(at: held.location, in: currentSource(of: textView)),
           selection.location >= line.content.location, NSMaxRange(selection) <= NSMaxRange(line.content), selection.length < line.content.length {
            textView.styledSelection = line.content
            return
        }
        standBesidePicturesIfReached(in: textView)
    }

    /// Follows a key that moved the cursor within the hidden line, to the gap nearest to `location`: the next one for an arrow key,
    /// one or more for a jump over a word. With no gap left on that side, as before a space the line ends with, the cursor goes on
    /// to the line there.
    private func stepBetweenPictures(from held: PictureGridCaret.Held, to location: Int, on line: (content: NSRange, gapLocations: [Int]),
                                     in textView: NoteTextView) {
        let goesForward = location > held.location
        var gap = PictureGap(nearest: location, among: line.gapLocations)
        if gap.index == held.gap.index { gap = PictureGap(index: gap.index + (goesForward ? 1 : -1), cursorPlace: gap.cursorPlace) }
        if line.gapLocations.indices.contains(gap.index) {
            let nextGap = PictureGap(index: gap.index, pictureCount: line.gapLocations.count - 1)
            return standBetweenPictures(in: nextGap, at: line.gapLocations[nextGap.index], of: textView)
        }
        let locationOutside = goesForward ? NSMaxRange(line.content) + 1 : line.content.location - 1
        guard locationOutside >= 0, locationOutside <= textView.styledTextStorage.length else {
            return standBetweenPictures(in: held.gap, at: held.location, of: textView)
        }
        textView.styledSelection = NSRange(location: locationOutside, length: 0)
    }

    // MARK: Typing

    /// Splits the row at the gap, the cursor on the new line. One Undo takes back the typing that follows and the split
    /// (`followHistoryChangeOfRow`).
    func makeRoomBetweenPictures(in textView: NoteTextView) {
        guard let held = pictureGridCaret.held else { return }
        let source = currentSource(of: textView)
        leavePictureGap()
        guard let edit = PictureLineSplitting.openingLine(at: held.location, in: source) else { return }
        pictureGridCaret.changedRow = PictureGridCaret.ChangedRow(
            line: Self.line(at: held.location, in: source), start: Self.lineStart(at: held.location, in: source), gap: held.gap,
            openedLine: (edit.selectionAfter.location, source.length - edit.range.length + edit.replacement.utf16.count))
        makeRoom(edit, in: textView)
    }

    /// Backspace in a gap: the first marks the photo before it, the second takes that photo out of the note, never one bracket of
    /// its embed. Before the first photo it goes to the end of the line above.
    func deleteBackwardBetweenPictures(in textView: NoteTextView) {
        guard let held = pictureGridCaret.held else { return }
        let source = currentSource(of: textView)
        guard held.gap.index > 0 else {
            let lineStart = source.lineRange(for: NSRange(location: held.location, length: 0)).location
            guard lineStart > 0 else { return }
            var lineAboveEnd = 0
            source.getLineStart(nil, end: nil, contentsEnd: &lineAboveEnd, for: NSRange(location: lineStart - 1, length: 0))
            textView.styledSelection = NSRange(location: lineAboveEnd, length: 0)
            return
        }
        guard held.isPictureMarked else {
            pictureGridCaret.held?.isPictureMarked = true
            return showPictureGridCaret(in: textView)
        }
        guard let edit = PictureGap.removingPicture(beforeGap: held.gap.index, onLineAt: held.location, in: source) else { return }
        let result = source.replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        pictureGridCaret.changedRow = PictureGridCaret.ChangedRow(line: Self.line(at: held.location, in: source),
                                                                   start: Self.lineStart(at: held.location, in: source), gap: held.gap)
        guard let locations = PictureGap.locations(onLineAt: edit.range.location, in: result) else {
            leavePictureGap()
            return perform(edit, in: textView)
        }
        let gap = PictureGap(index: held.gap.index - 1, pictureCount: locations.count - 1)
        // The empty line above or below a photo left alone is where to write on.
        guard case .gap(_, let location) = NoteWritingPlace(gap, among: locations, besideLineAt: edit.range.location, in: result) else {
            leavePictureGap()
            let selection = NSRange(location: gap.emptyLineLocation(besideLineAt: edit.range.location, in: result) ?? edit.selectionAfter.location, length: 0)
            return perform(MarkdownTextEdit(range: edit.range, replacement: edit.replacement, selectionAfter: selection), in: textView)
        }
        pictureGridCaret.held = PictureGridCaret.Held(gap: gap, location: location, textLength: result.length)
        perform(MarkdownTextEdit(range: edit.range, replacement: edit.replacement, selectionAfter: NSRange(location: location, length: 0)), in: textView)
        showPictureGridCaret(in: textView)
    }

    /// Holds the gap again as soon as an Undo has put its row back, before the note is styled: styled first, the row was drawn as
    /// its Markdown and photos as wide as the column for a moment, and a tap in that moment put the cursor into the Markdown.
    func holdGapOfRowPutBack(in textView: NoteTextView) {
        guard isChangingHistory(of: textView), let changedRow = pictureGridCaret.changedRow else { return }
        let source = textView.styledTextStorage.string as NSString
        guard changedRow.start <= source.length, Self.line(at: changedRow.start, in: source) == changedRow.line,
              let locations = PictureGap.locations(onLineAt: changedRow.start, in: source), locations.indices.contains(changedRow.gap.index) else { return }
        pictureGridCaret.held = PictureGridCaret.Held(gap: changedRow.gap, location: locations[changedRow.gap.index], textLength: source.length)
        pictureGridCaret.awaitsCursorInGap = true
        revealMarkupWhileEditing()
    }

    /// After the note's text changed: text that came into the gap by a way of typing nobody asked about moves to its own line, a
    /// row an Undo put back has the cursor in its gap again, and any other change ends the hold.
    func followTextChangeBetweenPictures(in textView: NoteTextView) {
        let isHistoryChange = isChangingHistory(of: textView)
        if isHistoryChange {
            followHistoryChangeOfRow(in: textView)
        } else if pictureGridCaret.held == nil {
            // A line of photos being typed shows its Markdown until the cursor leaves it.
            showSourceOfPictures(at: textView.styledSelection.location, in: textView)
        }
        keepPictureGapIfStillThere(isHistoryChange: isHistoryChange, in: textView)
    }

    /// Ends the hold when the changed text has the gap no more, or the cursor is elsewhere. Text that came into it is moved.
    func keepPictureGapIfStillThere(isHistoryChange: Bool, in textView: NoteTextView) {
        guard let held = pictureGridCaret.held, !pictureGridCaret.awaitsCursorInGap else { return }
        let source = currentSource(of: textView)
        let selection = textView.styledSelection
        if !isChangingTextItself, !isHistoryChange, !textView.isComposingText, selection.length == 0, selection.location > held.location,
           source.length - held.textLength == selection.location - held.location,
           let edit = PictureLineSplitting.movingToItsLine(NSRange(location: held.location, length: selection.location - held.location), in: source) {
            leavePictureGap()
            return perform(edit, in: textView)
        }
        if selection == NSRange(location: held.location, length: 0), let locations = PictureGap.locations(onLineAt: held.location, in: source),
           locations.indices.contains(held.gap.index), locations[held.gap.index] == held.location { return }
        leavePictureGap()
    }

    /// Goes on after an Undo or a Redo once it has ended, as the system then selects the text it put back: an Undo that took back
    /// what was typed between two photos goes on to the split, when the system kept the typing as a step of its own, and a row
    /// that is back has the cursor in its gap again. A Redo made in the gap ends behind the text it wrote.
    func followHistoryChangeOfRow(in textView: NoteTextView) {
        guard pictureGridCaret.changedRow != nil else { return }
        let isUndo = isUndoing(in: textView)
        let wasInGap = pictureGridCaret.held != nil
        afterHistoryStep { [weak self, weak textView] in
            guard let self, let textView else { return }
            let heldAgain = pictureGridCaret.awaitsCursorInGap ? pictureGridCaret.held : nil
            pictureGridCaret.awaitsCursorInGap = false
            guard hasKeyboard(textView), !textState.cachesDescribeOldText, let changedRow = pictureGridCaret.changedRow else {
                if heldAgain != nil { leavePictureGap() }
                return
            }
            if let heldAgain { return standBetweenPictures(in: heldAgain.gap, at: heldAgain.location, of: textView) }
            let source = currentSource(of: textView)
            let location = textView.styledSelection.location
            if isUndo, let openedLine = changedRow.openedLine, openedLine == (location, source.length), Self.line(at: location, in: source).isEmpty {
                textView.undoManager?.undo()
                return
            }
            guard location <= source.length else { return }
            if !isUndo, wasInGap, let openedLine = changedRow.openedLine, Self.lineStart(at: location, in: source) == openedLine.location {
                // A Redo of the split and of what was typed left the cursor after the second letter.
                let lineEnd = openedLine.location + (Self.line(at: location, in: source) as NSString).length
                textView.styledSelection = NSRange(location: lineEnd, length: 0)
                return
            }
            guard Self.line(at: location, in: source) == changedRow.line,
                  let locations = PictureGap.locations(onLineAt: location, in: source), locations.indices.contains(changedRow.gap.index) else { return }
            standBetweenPictures(in: changedRow.gap, at: locations[changedRow.gap.index], of: textView)
        }
    }

    private static func lineStart(at location: Int, in source: NSString) -> Int {
        source.lineRange(for: NSRange(location: location, length: 0)).location
    }

    private static func line(at location: Int, in source: NSString) -> String {
        source.substring(with: source.lineRange(for: NSRange(location: location, length: 0))).trimmingCharacters(in: .newlines)
    }

    // MARK: Drawing

    /// Where the cursor in a gap is drawn, in the text view; nil when `location` is not the gap's, or its grid is off the screen.
    func pictureGridCaretFrame(at location: Int, in textView: NoteTextView) -> CGRect? {
        guard let held = pictureGridCaret.held, location == held.location else { return nil }
        return cursorFrame(of: held, among: pictureFrames(ofLineAt: held.location, in: textView), in: textView)
    }

    private func cursorFrame(of held: PictureGridCaret.Held, among frames: [CGRect], in textView: NoteTextView) -> CGRect? {
        // Nothing is written below the last line of a note, so a cursor of the text's height has room there.
        let endsNote = held.gap.cursorPlace == .below && held.location == textView.styledTextStorage.length
        let line = styling.ordinaryLine
        let photosBottom = frames.map(\.maxY).max() ?? 0
        let blockBottom = pictureBlock(ofLineAt: held.location, in: textView)?.view.frame.maxY ?? photosBottom
        // What is typed there has an empty line above it (`PictureLineSplitting`).
        let lineAfterNote = PictureGap.LineAfterNote(distance: blockBottom - photosBottom + line.height + line.spacing, height: line.textHeight)
        return held.gap.cursorFrame(among: frames, width: PictureGridCaret.width, spacing: PictureGridLayout.spacing,
                                    runsFromRightToLeft: environment?.runsFromRightToLeft ?? false, lineAfterNote: endsNote ? lineAfterNote : nil)
    }

    /// Draws the cursor and the marked photo where the grid is now, as after a layout pass that moved it.
    func showPictureGridCaret(in textView: NoteTextView) {
        guard let held = pictureGridCaret.held else { return }
        let frames = pictureFrames(ofLineAt: held.location, in: textView)
        let cursorFrame = cursorFrame(of: held, among: frames, in: textView)
        if cursorFrame != pictureGridCaret.shownFrame {
            pictureGridCaret.shownFrame = cursorFrame
            drawCursorBesidePictures(at: cursorFrame, in: textView)
        }
        let mark = pictureGridCaret.mark
        guard held.isPictureMarked, frames.indices.contains(held.gap.index - 1) else { return mark.removeFromSuperview() }
        mark.frame = frames[held.gap.index - 1]
        drawPictureMark(mark, in: textView)
        if mark.superview !== textView { textView.addSubview(mark) }
    }

    /// The photos of the line at `location`, in the text view: as they told the block's menu, or, while one is still looked up,
    /// as a grid lays them out. A line that tells of neither counts as one picture, so the cursor never goes without a place.
    func pictureFrames(ofLineAt location: Int, in textView: NoteTextView) -> [CGRect] {
        guard let locations = PictureGap.locations(onLineAt: location, in: currentSource(of: textView)),
              let (entry, view) = pictureBlock(ofLineAt: location, in: textView) else { return [] }
        let pictureCount = locations.count - 1
        let frames: [CGRect]
        if let framesOfLine = Self.menuContext(ofBlockView: view)?.drawnPictures?.framesOfLine(pictureCount: pictureCount) {
            frames = framesOfLine
        } else if SettingsDevice.current == .phone, case .imageLine(let pieces) = entry.block.kind, PictureRows.pictures(in: pieces) != nil {
            frames = PictureGridView.tileFrames(count: pictureCount, inBlockOfWidth: view.bounds.width)
        } else {
            frames = Array(repeating: view.bounds, count: pictureCount)
        }
        return frames.map { frame in textView.convert(frame, from: view) }
    }

    /// The block of the photos of the line at `location` and its view, which covers the room the text keeps for it.
    private func pictureBlock(ofLineAt location: Int, in textView: NoteTextView) -> (entry: LivePreviewBlockEntry, view: RenderedBlockTextView)? {
        guard let entry = textState.blockEntries.first(where: { entry in NSLocationInRange(location, entry.range) || NSMaxRange(entry.range) == location }),
              let view = styling.renderedBlocks.placedView(ofBlockWithKey: entry.key), view.superview === textView else { return nil }
        return (entry, view)
    }
}

extension EditorCommand {
    /// Whether the command writes at the cursor, and so gets a line of its own between two photos.
    var writesAtCursor: Bool {
        switch self {
        case .heading, .wrap, .bulletList, .numberedList, .task, .lineBreakInItem, .insertWikilink, .insertTag, .insertMarkdownLink, .insertTable,
             .insertBase, .quote, .insertCodeBlock, .insertCallout, .insertMathBlock, .insertEmbedBlock, .insertEmbed, .insertFootnote, .textColor,
             .highlightColor, .insertMath:
            true
        case .undo, .redo, .indent, .outdent, .moveLinesUp, .moveLinesDown, .attach, .draw, .find, .findAndReplace, .dismissKeyboard, .followLink,
             .tableCell, .removeLink, .toggleFold, .deleteBlock, .deleteSelection, .key, .mathSnippet:
            false
        }
    }
}

extension CALayer {
    /// Blinks from now on as the system's cursor does, unless the person has asked for one that does not.
    func blinkAsTextCursor() {
        removeAllAnimations()
        guard !AccessibilitySettings.prefersNonBlinkingTextInsertionIndicator else { return }
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0, 0, 1]
        blink.keyTimes = [0, 0.5, 0.65, 0.85, 1]
        blink.duration = 1
        blink.repeatCount = .infinity
        add(blink, forKey: nil)
    }
}
