/**
 * File: NativeMarkdownEditorPictureGridCaret.swift
 * ------------------------------------------------
 * Layer: UI
 * Description: The cursor beside the photos of a line on the iPhone and the iPad: the photos stay drawn while it stands between,
 *              above or below them, and what is typed there gets a line of its own.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import Accessibility
import UIKit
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

    fileprivate(set) var held: Held?
    /// Where the line of photos starts whose Markdown shows, as after Edit Source or while it is typed, until the cursor leaves it.
    var sourceLine: Int?
    /// A row that was changed in a gap.
    fileprivate struct ChangedRow {
        let line: String
        /// Where the row starts, which a change in it leaves where it is.
        let start: Int
        let gap: PictureGap
        /// For a row that typing split, where the new line starts and the length of the text while nothing is on it.
        var openedLine: (location: Int, textLength: Int)?
    }

    /// The row changed last, to stand in its gap again once Undo puts it back.
    fileprivate var changedRow: ChangedRow?
    /// Set from an Undo that put the row back until the cursor stands in its gap again, one turn later.
    fileprivate(set) var awaitsCursorInGap = false
    fileprivate let mark = UIView()
    fileprivate let lyingCursor = LyingPictureCursor()
    /// Where the cursor was last drawn, as the text view draws it again only when the selection changes.
    fileprivate var shownFrame: CGRect?

    static let width: CGFloat = 2
}

extension NativeMarkdownEditor.Coordinator {
    // MARK: Standing in a gap

    /// Puts the cursor in a gap of the grid whose place in the text is `location`. The text view has the keyboard already.
    func standBetweenPictures(in gap: PictureGap, at location: Int, of textView: UITextView, keepsCursorInSight: Bool = true) {
        // Photos the cursor stands beside are not shown as their Markdown, nor is another line whose Markdown it has left.
        pictureGridCaret.sourceLine = nil
        holdPictureGap(gap, at: location, textLength: textView.textStorage.length)
        if textView.selectedRange != NSRange(location: location, length: 0) {
            textView.selectedRange = NSRange(location: location, length: 0)
        } else {
            // The keyboard asks what is before the cursor (`text(in:)`) only when the cursor moved, and that answer has just changed.
            textView.inputDelegate?.selectionWillChange(textView)
            textView.inputDelegate?.selectionDidChange(textView)
        }
        textViewDidChangeSelection(textView)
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
        pictureGridCaret.lyingCursor.hide()
        revealMarkupWhileEditing()
    }

    /// Keeps, moves or ends the hold for a selection that changed: one step in the text to either side, as an arrow key makes, is
    /// the next gap, and a selection that comes to a line of photos stands beside them (`standBesidePicturesIfReached`).
    func followSelectionBetweenPictures(in textView: UITextView) {
        // Mid-edit the selection is the edit's.
        guard !isPerformingEdit, !isApplyingInsertion, !textState.cachesDescribeOldText, !pictureGridCaret.awaitsCursorInGap else { return }
        guard let held = pictureGridCaret.held else { return standBesidePicturesIfReached(in: textView) }
        let selection = textView.selectedRange
        guard selection != NSRange(location: held.location, length: 0) else { return }
        let step = selection.location - held.location
        if selection.length == 0, abs(step) == 1, let locations = PictureGap.locations(onLineAt: held.location, in: currentSource(of: textView)),
           locations.indices.contains(held.gap.index + step) {
            let nextGap = PictureGap(index: held.gap.index + step, pictureCount: locations.count - 1)
            return standBetweenPictures(in: nextGap, at: locations[nextGap.index], of: textView)
        }
        leavePictureGap()
        // Shift and an arrow key select a part of the hidden line, which is never selected: from beside the photos they select them all.
        if selection.length > 0, selection.location == held.location || NSMaxRange(selection) == held.location,
           let line = lineOfPictures(at: held.location, in: currentSource(of: textView)),
           selection.location >= line.content.location, NSMaxRange(selection) <= NSMaxRange(line.content), selection.length < line.content.length {
            textView.selectedRange = line.content
            return
        }
        standBesidePicturesIfReached(in: textView)
    }

    // MARK: Typing

    /// Splits the row at the gap, the cursor on the new line. One Undo takes back the typing that follows and the split
    /// (`followHistoryChangeOfRow`).
    func makeRoomBetweenPictures(in textView: UITextView) {
        guard let held = pictureGridCaret.held else { return }
        let source = currentSource(of: textView)
        leavePictureGap()
        guard let edit = PictureLineSplitting.openingLine(at: held.location, in: source) else { return }
        pictureGridCaret.changedRow = PictureGridCaret.ChangedRow(
            line: Self.line(at: held.location, in: source), start: Self.lineStart(at: held.location, in: source), gap: held.gap,
            openedLine: (edit.selectionAfter.location, source.length - edit.range.length + edit.replacement.utf16.count))
        makeRoom(edit, in: textView)
    }

    /// Makes the edit that opens a line beside a picture, the note staying where it was while the cursor is in sight: followed
    /// before the photos had their new height, the cursor after a row's end took the photos off the top of the screen.
    func makeRoom(_ edit: MarkdownTextEdit, in textView: UITextView) {
        let contentOffset = textView.contentOffset
        perform(edit, in: textView, revealsSelection: false)
        returnToScrollPlace(contentOffset, afterFillingEmptyNote: false, in: textView)
    }

    /// Whether text about to change is let through, asked before any typing help, which would work on the row's Markdown; nil when
    /// the cursor stands in no gap. What is typed is, as the text view makes the room when it writes it
    /// (`MarkdownTextView.insertText`); a deletion of any kind is the gap's Backspace.
    func answerToChangeBetweenPictures(replacingWith replacement: String, in textView: UITextView) -> Bool? {
        guard pictureGridCaret.held != nil, !isPerformingEdit, !isChangingHistory(of: textView) else { return nil }
        guard replacement.isEmpty else { return true }
        deleteBackwardBetweenPictures(in: textView)
        return false
    }

    /// Backspace in a gap: the first marks the photo before it, the second takes that photo out of the note, never one bracket of
    /// its embed. Before the first photo it goes to the end of the line above.
    func deleteBackwardBetweenPictures(in textView: UITextView) {
        guard let held = pictureGridCaret.held else { return }
        let source = currentSource(of: textView)
        guard held.gap.index > 0 else {
            let lineStart = source.lineRange(for: NSRange(location: held.location, length: 0)).location
            guard lineStart > 0 else { return }
            var lineAboveEnd = 0
            source.getLineStart(nil, end: nil, contentsEnd: &lineAboveEnd, for: NSRange(location: lineStart - 1, length: 0))
            textView.selectedRange = NSRange(location: lineAboveEnd, length: 0)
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
    func holdGapOfRowPutBack(in textView: UITextView) {
        guard isChangingHistory(of: textView), let changedRow = pictureGridCaret.changedRow else { return }
        let source = textView.textStorage.string as NSString
        guard changedRow.start <= source.length, Self.line(at: changedRow.start, in: source) == changedRow.line,
              let locations = PictureGap.locations(onLineAt: changedRow.start, in: source), locations.indices.contains(changedRow.gap.index) else { return }
        pictureGridCaret.held = PictureGridCaret.Held(gap: changedRow.gap, location: locations[changedRow.gap.index], textLength: source.length)
        pictureGridCaret.awaitsCursorInGap = true
        revealMarkupWhileEditing()
    }

    /// After the note's text changed: text that came into the gap by a way of typing nobody asked about moves to its own line, a
    /// row an Undo put back has the cursor in its gap again, and any other change ends the hold.
    func followTextChangeBetweenPictures(in textView: UITextView) {
        let isHistoryChange = isChangingHistory(of: textView)
        if isHistoryChange {
            followHistoryChangeOfRow(in: textView)
        } else if pictureGridCaret.held == nil {
            // A line of photos being typed shows its Markdown until the cursor leaves it.
            showSourceOfPictures(at: textView.selectedRange.location, in: textView)
        }
        guard let held = pictureGridCaret.held, !pictureGridCaret.awaitsCursorInGap else { return }
        let source = currentSource(of: textView)
        let selection = textView.selectedRange
        if !isPerformingEdit, !isHistoryChange, textView.markedTextRange == nil, selection.length == 0, selection.location > held.location,
           source.length - held.textLength == selection.location - held.location,
           let edit = PictureLineSplitting.movingToItsLine(NSRange(location: held.location, length: selection.location - held.location), in: source) {
            leavePictureGap()
            return perform(edit, in: textView)
        }
        if selection == NSRange(location: held.location, length: 0), let locations = PictureGap.locations(onLineAt: held.location, in: source),
           locations.indices.contains(held.gap.index), locations[held.gap.index] == held.location { return }
        leavePictureGap()
    }

    private func isChangingHistory(of textView: UITextView) -> Bool {
        textView.undoManager?.isUndoing == true || textView.undoManager?.isRedoing == true
    }

    /// Goes on after an Undo or a Redo once it has ended, as the system then selects the text it put back: an Undo that took back
    /// what was typed between two photos goes on to the split, when the system kept the typing as a step of its own, and a row
    /// that is back has the cursor in its gap again. A Redo made in the gap ends behind the text it wrote.
    private func followHistoryChangeOfRow(in textView: UITextView) {
        guard pictureGridCaret.changedRow != nil else { return }
        let isUndo = textView.undoManager?.isUndoing == true
        let wasInGap = pictureGridCaret.held != nil
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView else { return }
            let heldAgain = pictureGridCaret.awaitsCursorInGap ? pictureGridCaret.held : nil
            pictureGridCaret.awaitsCursorInGap = false
            guard textView.isFirstResponder, !textState.cachesDescribeOldText, let changedRow = pictureGridCaret.changedRow else {
                if heldAgain != nil { leavePictureGap() }
                return
            }
            if let heldAgain { return standBetweenPictures(in: heldAgain.gap, at: heldAgain.location, of: textView) }
            let source = currentSource(of: textView)
            let location = textView.selectedRange.location
            if isUndo, let openedLine = changedRow.openedLine, openedLine == (location, source.length), Self.line(at: location, in: source).isEmpty {
                textView.undoManager?.undo()
                return
            }
            guard location <= source.length else { return }
            if !isUndo, wasInGap, let openedLine = changedRow.openedLine, Self.lineStart(at: location, in: source) == openedLine.location {
                // A Redo of the split and of what was typed left the cursor after the second letter.
                let lineEnd = openedLine.location + (Self.line(at: location, in: source) as NSString).length
                textView.selectedRange = NSRange(location: lineEnd, length: 0)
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

    /// Where the cursor in a gap is drawn, in the text view; nil when `position` is not the gap's, or its grid is off the screen.
    func pictureGridCaretFrame(for position: UITextPosition, in textView: UITextView) -> CGRect? {
        guard let held = pictureGridCaret.held, textView.offset(from: textView.beginningOfDocument, to: position) == held.location else { return nil }
        return cursorFrame(of: held, among: pictureFrames(ofLineAt: held.location, in: textView), in: textView)
    }

    private func cursorFrame(of held: PictureGridCaret.Held, among frames: [CGRect], in textView: UITextView) -> CGRect? {
        // Nothing is written below the last line of a note, so a cursor of the text's height has room there.
        let endsNote = held.gap.cursorPlace == .below && held.location == textView.textStorage.length
        let line = styling.ordinaryLine
        let photosBottom = frames.map(\.maxY).max() ?? 0
        let blockBottom = pictureBlock(ofLineAt: held.location, in: textView)?.view.frame.maxY ?? photosBottom
        // What is typed there has an empty line above it (`PictureLineSplitting`).
        let lineAfterNote = PictureGap.LineAfterNote(distance: blockBottom - photosBottom + line.height + line.spacing, height: line.textHeight)
        return held.gap.cursorFrame(among: frames, width: PictureGridCaret.width, spacing: PictureGridLayout.spacing,
                                    runsFromRightToLeft: environment?.runsFromRightToLeft ?? false, lineAfterNote: endsNote ? lineAfterNote : nil)
    }

    /// Draws the cursor and the marked photo where the grid is now, as after a layout pass that moved it.
    func showPictureGridCaret(in textView: UITextView) {
        guard let held = pictureGridCaret.held else { return }
        let frames = pictureFrames(ofLineAt: held.location, in: textView)
        let cursorFrame = cursorFrame(of: held, among: frames, in: textView)
        if cursorFrame != pictureGridCaret.shownFrame {
            pictureGridCaret.shownFrame = cursorFrame
            for interaction in textView.interactions { (interaction as? UITextSelectionDisplayInteraction)?.setNeedsSelectionUpdate() }
            pictureGridCaret.lyingCursor.show(at: cursorFrame, in: textView)
        }
        let mark = pictureGridCaret.mark
        guard held.isPictureMarked, frames.indices.contains(held.gap.index - 1) else { return mark.removeFromSuperview() }
        mark.isUserInteractionEnabled = false
        mark.backgroundColor = textView.tintColor.withAlphaComponent(0.25)
        mark.layer.borderColor = textView.tintColor.cgColor
        mark.layer.borderWidth = 3
        mark.layer.cornerRadius = PictureGridLayout.tileCornerRadius
        mark.frame = frames[held.gap.index - 1]
        if mark.superview !== textView { textView.addSubview(mark) }
    }

    /// The photos of the line at `location`, in the text view: as they told the block's menu, or, while one is still looked up,
    /// as a grid lays them out. A line that tells of neither counts as one picture, so the cursor never goes without a place.
    func pictureFrames(ofLineAt location: Int, in textView: UITextView) -> [CGRect] {
        guard let locations = PictureGap.locations(onLineAt: location, in: currentSource(of: textView)),
              let (entry, view) = pictureBlock(ofLineAt: location, in: textView) else { return [] }
        let pictureCount = locations.count - 1
        let frames: [CGRect]
        if let framesOfLine = RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.framesOfLine(pictureCount: pictureCount) {
            frames = framesOfLine
        } else if SettingsDevice.current == .phone, case .imageLine(let pieces) = entry.block.kind, PictureRows.pictures(in: pieces) != nil {
            frames = PictureGridView.tileFrames(count: pictureCount, inBlockOfWidth: view.bounds.width)
        } else {
            frames = Array(repeating: view.bounds, count: pictureCount)
        }
        return frames.map { frame in textView.convert(frame, from: view) }
    }

    /// The block of the photos of the line at `location` and its view, which covers the room the text keeps for it.
    private func pictureBlock(ofLineAt location: Int, in textView: UITextView) -> (entry: LivePreviewBlockEntry, view: UIView)? {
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

/// The ways of typing that write into the note without asking it first: each makes the room in a gap itself.
extension MarkdownTextView {
    private var gridCaretCoordinator: NativeMarkdownEditor.Coordinator? {
        guard let coordinator = delegate as? NativeMarkdownEditor.Coordinator, coordinator.pictureGridCaret.held != nil,
              !coordinator.isPerformingEdit else { return nil }
        return coordinator
    }

    /// Makes the room before a paste, which then goes where the note's cursor is.
    func makeRoomBetweenPictures() {
        gridCaretCoordinator?.makeRoomBetweenPictures(in: self)
    }

    /// Tells the keyboard that a line ends before the gap, as what is typed there starts one. It counts letters right before the
    /// cursor to the word being typed, and with the photo's `…jpg]]` there it took every word after the second for a slip of
    /// that one word and corrected it away. It also starts the line with a capital, like any other.
    override func text(in range: UITextRange) -> String? {
        let text = super.text(in: range)
        guard let text, !text.isEmpty, let held = gridCaretCoordinator?.pictureGridCaret.held,
              offset(from: beginningOfDocument, to: range.end) == held.location else { return text }
        return text + "\n"
    }

    override func insertText(_ text: String) {
        guard let coordinator = gridCaretCoordinator else { return super.insertText(text) }
        coordinator.makeRoomBetweenPictures(in: self)
        // Return only makes the room, and a space would start the line with one.
        guard !text.allSatisfy(\.isWhitespace), coordinator.textView(self, shouldChangeTextIn: selectedRange, replacementText: text) else { return }
        super.insertText(text)
    }

    override func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        if markedText?.isEmpty == false { makeRoomBetweenPictures() }
        super.setMarkedText(markedText, selectedRange: selectedRange)
    }

    /// What the phone's Japanese keyboard calls instead, without the method above.
    override func setAttributedMarkedText(_ markedText: NSAttributedString?, selectedRange: NSRange) {
        if let markedText, markedText.length > 0 { makeRoomBetweenPictures() }
        super.setAttributedMarkedText(markedText, selectedRange: selectedRange)
    }

    override func deleteBackward() {
        guard let coordinator = gridCaretCoordinator else { return super.deleteBackward() }
        coordinator.deleteBackwardBetweenPictures(in: self)
    }

    /// The system's cursor as high as a photo while it stands in a gap, and of no width where the cursor lies flat, which
    /// Graphite draws itself (`LyingPictureCursor`).
    override func caretRect(for position: UITextPosition) -> CGRect {
        guard let frame = (delegate as? NativeMarkdownEditor.Coordinator)?.pictureGridCaretFrame(for: position, in: self) else {
            return super.caretRect(for: position)
        }
        return LyingPictureCursor.draws(frame) ? CGRect(x: frame.minX, y: frame.minY, width: 0, height: frame.height) : frame
    }

    /// The system adds its cursor only once the text view has the keyboard, which may be after the flat one is shown.
    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        if subview is any UITextCursorView { gridCaretCoordinator?.pictureGridCaret.lyingCursor.hideSystemCursor() }
    }

    /// Where the cursor beside photos is drawn, when the system scrolls to its place in the text, which is hidden at the top of
    /// the photos: below a photo higher than the room above the keyboard, that brought the cursor behind the keyboard again.
    ///
    /// The room around it is the one `showEditedPlace` keeps. The system asks for 40 points above and below a cursor, so the photos
    /// went further up than the keyboard needed whenever the system scrolled first.
    func placeOfCursorBesidePictures(insteadOf place: CGRect) -> CGRect {
        guard let position = selectedTextRange?.end,
              let cursor = (delegate as? NativeMarkdownEditor.Coordinator)?.pictureGridCaretFrame(for: position, in: self) else { return place }
        let isAroundCursor = abs(place.midY - cursor.midY) < 1 && place.height >= cursor.height
        let isAtPlaceInText = !place.intersects(cursor) && place.insetBy(dx: -2, dy: -2).intersects(super.caretRect(for: position))
        return isAroundCursor || isAtPlaceInText ? cursor.insetBy(dx: 0, dy: -KeyboardRoom.margin) : place
    }
}

/// The cursor above or below a line of photos, where no line is yet for it to stand on. The system draws a cursor wider than it
/// is high as a small lens.
final class LyingPictureCursor: UIView {
    private static let blinkSeconds = 1.0

    static func draws(_ frame: CGRect) -> Bool { frame.width > frame.height }

    /// Shows the cursor at `frame` in the color of the system's, blinking from now on as that does; hides it for a frame that stands.
    func show(at frame: CGRect?, in textView: UITextView) {
        guard let frame, Self.draws(frame) else { return hide() }
        isUserInteractionEnabled = false
        backgroundColor = textView.tintColor
        layer.cornerRadius = frame.height / 2
        self.frame = frame
        if superview !== textView { textView.addSubview(self) }
        hideSystemCursor()
        layer.removeAllAnimations()
        guard !AccessibilitySettings.prefersNonBlinkingTextInsertionIndicator else { return }
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0, 0, 1]
        blink.keyTimes = [0, 0.5, 0.65, 0.85, 1]
        blink.duration = Self.blinkSeconds
        blink.repeatCount = .infinity
        layer.add(blink, forKey: nil)
    }

    func hide() {
        setSystemCursorHidden(false)
        removeFromSuperview()
    }

    /// The system draws a stub even of a cursor without a width, which blinked beside this one out of step.
    func hideSystemCursor() {
        if superview != nil { setSystemCursorHidden(true) }
    }

    /// By a mask without a size, as the system sets its cursor's opacity again each time it places it.
    private func setSystemCursorHidden(_ isHidden: Bool) {
        for view in superview?.subviews ?? [] where view is any UITextCursorView && (view.mask != nil) != isHidden {
            view.mask = isHidden ? UIView() : nil
        }
    }
}
#endif
