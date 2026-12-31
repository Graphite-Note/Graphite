/**
 * File: PictureGridCaretTouch.swift
 * ---------------------------------
 * Layer: UI
 * Description: The cursor beside the photos of a line on the iPhone and the iPad: the ways of typing there, the tap that put it
 *              there, and how it is drawn (NativeMarkdownEditorPictureGridCaret.swift).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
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
    /// Set while Graphite changes the text, not the person.
    var isChangingTextItself: Bool { isPerformingEdit || isApplyingInsertion }

    func hasKeyboard(_ textView: UITextView) -> Bool { textView.isFirstResponder }

    func isChangingHistory(of textView: UITextView) -> Bool {
        textView.undoManager?.isUndoing == true || textView.undoManager?.isRedoing == true
    }

    func isUndoing(in textView: UITextView) -> Bool { textView.undoManager?.isUndoing == true }

    /// Runs `follow` once an Undo or a Redo has ended, as the system then selects the text it put back.
    func afterHistoryStep(_ follow: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { follow() }
    }

    /// Where a tap that has just moved the cursor touched the text view.
    func pointPressed(in textView: UITextView) -> CGPoint? {
        editingBeginning?.touchPoint ?? (textView as? MarkdownTextView)?.recentTouchPoint
    }

    func characterLocation(nearest point: CGPoint, in textView: UITextView) -> Int? {
        textView.closestPosition(to: point).map { position in textView.offset(from: textView.beginningOfDocument, to: position) }
    }

    /// Where a tap in the margin beside the photos the cursor stands at already moves it; nil when the tap is elsewhere, or where
    /// the cursor is. The system tells nothing of a tap that leaves the selection as it is, and all the margin right of a grid is
    /// the end of its line's hidden text: with the cursor below the photos, a tap beside one of them did nothing.
    func placeOfTapBesideHeldPictures(at point: CGPoint, in textView: UITextView) -> NoteWritingPlace? {
        guard let held = pictureGridCaret.held, let location = characterLocation(nearest: point, in: textView),
              let line = lineOfPictures(at: held.location, in: currentSource(of: textView)) else { return nil }
        guard location >= line.content.location, location <= NSMaxRange(line.content),
              let place = place(besideLineAt: line.content.location, nearest: point, in: textView),
              place != .gap(held.gap, location: held.location) else { return nil }
        return place
    }

    static func menuContext(ofBlockView view: UIView) -> RenderedBlockMenuContext? {
        RenderedBlockEditSourceMenu.installed(on: view)?.context
    }

    func followChangedSelection(in textView: UITextView) { textViewDidChangeSelection(textView) }

    /// The keyboard asks what is before the cursor (`text(in:)`) only when the cursor moved, and that answer has just changed.
    func tellKeyboardOfNewGap(in textView: UITextView) {
        textView.inputDelegate?.selectionWillChange(textView)
        textView.inputDelegate?.selectionDidChange(textView)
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

    /// The system draws a cursor that stands, in the frame `caretRect(for:)` gives it.
    func drawCursorBesidePictures(at frame: CGRect?, in textView: UITextView) {
        for interaction in textView.interactions { (interaction as? UITextSelectionDisplayInteraction)?.setNeedsSelectionUpdate() }
        pictureGridCaret.drawnCursor.show(at: frame, in: textView)
    }

    func drawPictureMark(_ mark: PictureMark, in textView: UITextView) {
        mark.isUserInteractionEnabled = false
        mark.backgroundColor = textView.tintColor.withAlphaComponent(0.25)
        mark.layer.borderColor = textView.tintColor.cgColor
        mark.layer.borderWidth = 3
        mark.layer.cornerRadius = PictureGridLayout.tileCornerRadius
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
    /// Graphite draws itself (`PictureGapCursor`).
    override func caretRect(for position: UITextPosition) -> CGRect {
        let location = offset(from: beginningOfDocument, to: position)
        guard let frame = (delegate as? NativeMarkdownEditor.Coordinator)?.pictureGridCaretFrame(at: location, in: self) else {
            return super.caretRect(for: position)
        }
        return PictureGapCursor.draws(frame) ? CGRect(x: frame.minX, y: frame.minY, width: 0, height: frame.height) : frame
    }

    /// The system adds its cursor only once the text view has the keyboard, which may be after the flat one is shown.
    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        if subview is any UITextCursorView { gridCaretCoordinator?.pictureGridCaret.drawnCursor.hideSystemCursor() }
    }

    /// Where the cursor beside photos is drawn, when the system scrolls to its place in the text, which is hidden at the top of
    /// the photos: below a photo higher than the room above the keyboard, that brought the cursor behind the keyboard again.
    ///
    /// The room around it is the one `showEditedPlace` keeps. The system asks for 40 points above and below a cursor, so the photos
    /// went further up than the keyboard needed whenever the system scrolled first.
    func placeOfCursorBesidePictures(insteadOf place: CGRect) -> CGRect {
        guard let position = selectedTextRange?.end,
              let cursor = (delegate as? NativeMarkdownEditor.Coordinator)?.pictureGridCaretFrame(at: selectedRange.location, in: self),
              selectedRange.length == 0 else { return place }
        let isAroundCursor = abs(place.midY - cursor.midY) < 1 && place.height >= cursor.height
        let isAtPlaceInText = !place.intersects(cursor) && place.insetBy(dx: -2, dy: -2).intersects(super.caretRect(for: position))
        return isAroundCursor || isAtPlaceInText ? cursor.insetBy(dx: 0, dy: -KeyboardRoom.margin) : place
    }
}

/// The view over the photo the next Backspace takes out.
typealias PictureMark = UIView

/// The cursor above or below a line of photos, where no line is yet for it to stand on. The system draws a cursor wider than it
/// is high as a small lens.
final class PictureGapCursor: UIView {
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
        layer.blinkAsTextCursor()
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
