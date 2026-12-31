/**
 * File: PictureGridCaretMac.swift
 * -------------------------------
 * Layer: UI
 * Description: The cursor beside the photos of a line on the Mac: the click that puts it there, the keys pressed there, the
 *              note's own changes around it, and how it is drawn (NativeMarkdownEditorPictureGridCaret.swift).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    var isLivePreview: Bool { styling.rendersBlocks }

    /// Set while Graphite changes the text, not the person.
    var isChangingTextItself: Bool { isApplyingOwnEdit || isMakingCommandEdit || isTakingInSteps }

    func hasKeyboard(_ textView: NSTextView) -> Bool { textView.window?.firstResponder === textView }

    func isChangingHistory(of textView: NSTextView) -> Bool {
        noteUndoManager.isUndoing || noteUndoManager.isRedoing || pictureGridCaret.historyStepTakenIn != nil
    }

    func isUndoing(in textView: NSTextView) -> Bool {
        if case .undo = pictureGridCaret.historyStepTakenIn { return true }
        return noteUndoManager.isUndoing
    }

    /// Runs `follow` once all of an Undo or a Redo is done and its text taken in (`takeInHistoryStepBesidePictures`).
    func afterHistoryStep(_ follow: @escaping () -> Void) { pictureGridCaret.afterHistoryStep = follow }

    /// Takes in the text of an Undo or a Redo that is done, the cursor going back to the gap it was in. AppKit tells of no change
    /// they make (`textDidChange`), so all that follows one for the photos follows here.
    func takeInHistoryStepBesidePictures(_ change: NoteStepsMadeElsewhere.Change, in textView: NSTextView, _ takeInText: () -> Void) {
        pictureGridCaret.historyStepTakenIn = change
        holdGapOfRowPutBack(in: textView)
        followHistoryChangeOfRow(in: textView)
        takeInText()
        keepPictureGapIfStillThere(isHistoryChange: true, in: textView)
        pictureGridCaret.historyStepTakenIn = nil
        let follow = pictureGridCaret.afterHistoryStep
        pictureGridCaret.afterHistoryStep = nil
        follow?()
        standBesidePicturesIfReached(in: textView)
    }

    func pointPressed(in textView: NSTextView) -> CGPoint? { pictureGridCaret.clickPoint }

    func characterLocation(nearest point: CGPoint, in textView: NSTextView) -> Int? { textView.characterIndexForInsertion(at: point) }

    static func menuContext(ofBlockView view: NSView) -> RenderedBlockMenuContext? {
        (view as? RenderedBlockHostingView)?.blockMenu?.context
    }

    /// The Mac's keyboard asks what is before the cursor with each key, when the line it is typed on is there already.
    func tellKeyboardOfNewGap(in textView: NSTextView) {}

    /// Shows the markup at the cursor while the note has the keyboard, but not that of photos the cursor stands beside.
    func revealMarkupWhileEditing() {
        styling.revealsMarkupAtSelection = isEditing && pictureGridCaret.held == nil && !pictureGridCaret.isMakingRoom
        session.isCursorBesidePictures = pictureGridCaret.held != nil
    }

    /// Scrolls to the cursor when it is out of sight. A click is where the person looks, and moves nothing.
    func keepSelectionVisible(in textView: NSTextView) {
        guard pictureGridCaret.clickPoint == nil else { return }
        textView.scrollRangeToVisible(textView.selectedRange())
    }

    // MARK: The note's own changes

    /// Makes a change of Graphite's own, after which the cursor stands beside the photos it stood beside, or those it has been
    /// brought to. The line of photos the change itself made shows its Markdown, as one being typed does.
    func keepingCursorBesidePictures(in textView: NSTextView, _ change: () -> Void) {
        guard !isChangingTextItself, !isChangingHistory(of: textView) else { return change() }
        let heldBefore = pictureGridCaret.held, blocksBefore = textState.blockEntries
        let showedSource = pictureGridCaret.sourceLine != nil
        change()
        guard isLivePreview, isEditing, !textState.cachesDescribeOldText, !textView.hasMarkedText() else { return }
        let source = currentSource(of: textView), selection = textView.selectedRange()
        guard selection.length == 0, let line = lineOfPictures(at: selection.location, in: source) else {
            leavePictureGap()
            pictureGridCaret.sourceLine = nil
            styling.restyleRevealedMarkup(in: textView)
            return
        }
        let lineText = source.substring(with: line.content)
        let wasDrawnBefore = !showedSource && blocksBefore.contains { entry in
            entry.block.kind.showsPicturesOfALine && entry.block.sourceLines.trimmingCharacters(in: .newlines) == lineText
        }
        guard heldBefore != nil || wasDrawnBefore else { return pictureGridCaret.sourceLine = line.content.location }
        var gap = PictureGap(nearest: selection.location, among: line.gapLocations)
        if let heldGap = heldBefore?.gap, heldGap.index == gap.index { gap = heldGap }
        standBetweenPictures(in: gap, at: line.gapLocations[gap.index], of: textView, keepsCursorInSight: false)
    }

    /// Makes the edit that opens a line beside a picture. The cursor is in the photos' line until it is on the new one: their
    /// Markdown showed meanwhile, in another height.
    func makeRoom(_ edit: MarkdownTextEdit, in textView: NSTextView) {
        let scrollPlace = textView.visibleRect.origin
        pictureGridCaret.isMakingRoom = true
        revealMarkupWhileEditing()
        perform(edit, in: textView)
        pictureGridCaret.isMakingRoom = false
        revealMarkupWhileEditing()
        styling.restyleRevealedMarkup(in: textView)
        placeBlockViews(in: textView)
        textView.scroll(scrollPlace)
        textView.scrollRangeToVisible(textView.selectedRange())
    }

    // MARK: Keys

    /// The answer to AppKit about a change at the gap the cursor stands in; nil for a change elsewhere, or without one. A deletion
    /// of any kind is the gap's Backspace. What AppKit writes without `insertText`, as a Return, gets its line here.
    func answerToChangeBetweenPictures(replacing range: NSRange, with replacement: String?, in textView: NSTextView) -> Bool? {
        guard let held = pictureGridCaret.held, let replacement, range.location <= held.location, NSMaxRange(range) >= held.location else { return nil }
        if replacement.isEmpty {
            // An assistive app writes nothing over nothing when it takes back a letter that could not be selected.
            guard range.length > 0 else { return false }
            deleteBackwardBetweenPictures(in: textView)
        } else {
            typeBetweenPictures(replacement, in: textView)
        }
        return false
    }

    /// Writes `text` on a line of its own at the gap. Return only makes the room, and a space would start the line with one.
    func typeBetweenPictures(_ text: String, in textView: NSTextView) {
        makeRoomBetweenPictures(in: textView)
        guard !text.allSatisfy(\.isWhitespace) else { return }
        textView.insertText(text, replacementRange: textView.selectedRange())
    }

    /// Forward delete in a gap: the first marks the photo after it, the second takes that photo out. After the last photo, on the
    /// line below, there is none to take.
    fileprivate func deleteForwardBetweenPictures(in textView: NSTextView) {
        guard let held = pictureGridCaret.held else { return }
        if held.isPictureMarked { return deleteBackwardBetweenPictures(in: textView) }
        guard let locations = PictureGap.locations(onLineAt: held.location, in: currentSource(of: textView)),
              locations.indices.contains(held.gap.index + 1) else { return }
        let nextGap = PictureGap(index: held.gap.index + 1, pictureCount: locations.count - 1)
        standBetweenPictures(in: nextGap, at: locations[nextGap.index], of: textView)
        deleteBackwardBetweenPictures(in: textView)
    }

    /// Runs a command that writes at the cursor on a line of its own; false when the cursor stands in no gap.
    func runBetweenPictures(_ command: EditorCommand, in textView: NSTextView) -> Bool {
        guard pictureGridCaret.held != nil, command.writesAtCursor else { return false }
        makeRoomBetweenPictures(in: textView)
        // Shift-Return makes the same room as Return.
        if case .lineBreakInItem = command { return true }
        return runKeyCommand(command, in: textView)
    }

    // MARK: Drawing

    func drawCursorBesidePictures(at frame: CGRect?, in textView: NSTextView) {
        pictureGridCaret.drawnCursor.show(at: frame, in: textView)
    }

    func drawPictureMark(_ mark: PictureMark, in textView: NSTextView) { mark.needsDisplay = true }
}

extension MarkdownMacTextView {
    /// The editor while the cursor stands beside photos and it is the person who writes.
    private var gridCaretCoordinator: NativeMarkdownEditor.Coordinator? {
        guard let coordinator = delegate as? NativeMarkdownEditor.Coordinator, coordinator.pictureGridCaret.held != nil,
              !coordinator.isChangingTextItself else { return nil }
        return coordinator
    }

    /// Makes the room before a paste or a composition, which then goes where the note's cursor is.
    func makeRoomBetweenPictures() {
        gridCaretCoordinator?.makeRoomBetweenPictures(in: self)
    }

    /// Writes what is typed beside photos on a line of its own; false when the cursor stands in no gap.
    func typeBetweenPictures(_ typed: Any) -> Bool {
        guard let coordinator = gridCaretCoordinator, let text = (typed as? NSAttributedString)?.string ?? typed as? String, !text.isEmpty else { return false }
        coordinator.typeBetweenPictures(text, in: self)
        return true
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        guard let coordinator = gridCaretCoordinator else {
            return super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        }
        coordinator.makeRoomBetweenPictures(in: self)
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// Dictation and assistive apps take a letter back by selecting it and writing nothing over it. Beside photos that letter is one
    /// of their hidden line, which is selected as a whole: all of them went. The cursor stays where it is instead.
    override func setAccessibilitySelectedTextRange(_ range: NSRange) {
        if let coordinator = gridCaretCoordinator, let held = coordinator.pictureGridCaret.held, range.length > 0,
           let line = coordinator.lineOfPictures(at: held.location, in: coordinator.currentSource(of: self)), range.length < line.content.length,
           range.location >= line.content.location, NSMaxRange(range) <= NSMaxRange(line.content) { return }
        super.setAccessibilitySelectedTextRange(range)
    }

    func deleteForwardBetweenPictures() -> Bool {
        guard let coordinator = gridCaretCoordinator else { return false }
        coordinator.deleteForwardBetweenPictures(in: self)
        return true
    }

    /// Where a click in the page around photos puts the cursor: beside, above or below the one nearest to the pointer. Nil for a
    /// click elsewhere, one that selects, or one in photos whose Markdown shows. The text there is their hidden line: AppKit
    /// selected a part of it, as the press and the release landed on different letters.
    func placeBesidePictures(clickedBy event: NSEvent) -> NoteWritingPlace? {
        guard event.clickCount == 1, event.modifierFlags.isDisjoint(with: [.shift, .command, .option, .control]), !hasMarkedText(),
              let coordinator = delegate as? NativeMarkdownEditor.Coordinator, coordinator.isLivePreview,
              !coordinator.textState.cachesDescribeOldText else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        guard let line = coordinator.lineOfPictures(at: characterIndexForInsertion(at: point), in: coordinator.currentSource(of: self)),
              coordinator.pictureGridCaret.sourceLine != line.content.location else { return nil }
        return coordinator.place(besideLineAt: line.content.location, nearest: point, in: self)
    }

    /// Stands at `place` as soon as the button is pressed. A press that moves away starts a selection, as in any text.
    func placeCursor(at place: NoteWritingPlace, clickedBy event: NSEvent) {
        whileClicking(at: convert(event.locationInWindow, from: nil)) {
            window?.makeFirstResponder(self)
            (delegate as? NativeMarkdownEditor.Coordinator)?.stand(at: place, of: self)
        }
        if outcomeOfPress(event) == .dragged { placeCursorByClick(with: event) }
    }

    /// AppKit's own click.
    func placeCursorByClick(with event: NSEvent) {
        whileClicking(at: convert(event.locationInWindow, from: nil)) { super.mouseDown(with: event) }
    }

    /// Moves the cursor for a click at `point`, in this view.
    func whileClicking(at point: CGPoint, _ moveCursor: () -> Void) {
        let caret = (delegate as? NativeMarkdownEditor.Coordinator)?.pictureGridCaret
        caret?.clickPoint = point
        moveCursor()
        caret?.clickPoint = nil
    }

    /// Scrolls to the cursor beside photos where it is drawn: its place in the text is hidden at the top of the photos. False
    /// when `range` is not that cursor.
    func scrollToCursorBesidePictures(at range: NSRange) -> Bool {
        guard range.length == 0, let coordinator = delegate as? NativeMarkdownEditor.Coordinator,
              let cursor = coordinator.pictureGridCaretFrame(at: range.location, in: self) else { return false }
        let place = cursor.insetBy(dx: 0, dy: -PictureGapCursor.roomInSight)
        // Beside a photo higher than the window it is in sight as soon as a part of it is.
        if place.height <= visibleRect.height || !visibleRect.intersects(cursor) { scrollToVisible(place) }
        return true
    }
}

/// The cursor beside photos: as high as the photo it stands beside, or flat above or below them, where there is no line yet for it
/// to stand on. The system's own, which has the height of the hidden text, is not drawn meanwhile.
final class PictureGapCursor: NSView {
    /// How much of the note is kept in sight above and below it.
    static let roomInSight: CGFloat = 12

    private weak var noteTextView: NSTextView?
    private var systemCursorColor: NSColor?

    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        layer?.backgroundColor = (systemCursorColor ?? .textInsertionPointColor).cgColor
        layer?.cornerRadius = min(bounds.width, bounds.height) / 2
    }

    /// Shows the cursor at `frame`, blinking from now on; hides it without one.
    func show(at frame: CGRect?, in textView: NSTextView) {
        guard let frame else { return hide() }
        wantsLayer = true
        self.frame = frame
        noteTextView = textView
        if systemCursorColor == nil {
            systemCursorColor = textView.insertionPointColor
            textView.insertionPointColor = .clear
        }
        if superview !== textView { textView.addSubview(self) }
        needsDisplay = true
        followKeyboard()
        layer?.blinkAsTextCursor()
    }

    func hide() {
        if let systemCursorColor { noteTextView?.insertionPointColor = systemCursorColor }
        systemCursorColor = nil
        removeFromSuperview()
    }

    /// Like the system's, it shows only in the window that has the keyboard, while the note does.
    @objc func followKeyboard() {
        isHidden = !(window?.isKeyWindow == true && window?.firstResponder === noteTextView)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.removeObserver(self, name: name, object: nil)
            if let newWindow { center.addObserver(self, selector: #selector(followKeyboard), name: name, object: newWindow) }
        }
    }
}

/// The tint and border over the photo the next Backspace takes out.
final class PictureMark: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.25).cgColor
        layer?.borderColor = NSColor.controlAccentColor.cgColor
        layer?.borderWidth = 3
        layer?.cornerRadius = PictureGridLayout.tileCornerRadius
    }
}
#endif
