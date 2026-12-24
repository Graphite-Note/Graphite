/**
 * File: MacPDFNoteTool.swift
 * --------------------------
 * Layer: UI
 * Description: Notes on the Mac: the markup row's Note tool places one where the page is clicked and opens it to type;
 *              a click on a note's icon opens it to read and edit, a drag moves it, its right-click menu recolours it
 *              (any colour through the colour panel) or deletes it; a popover beside the icon holds the text.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore
import PDFKit
import GraphiteApple

/// The Note tool of the Mac's markup row in one PDF view. Each note placed, edited, moved, recoloured or deleted is one
/// step of the PDF's history (`PDFSessionNotes.swift`).
@MainActor
final class MacPDFNoteTool: NSObject {
    private weak var session: PDFSession?
    private weak var pdfView: PDFView?
    private weak var surface: NSView?
    let editor: MacPDFNoteEditor
    /// The selected note, kept as its annotation: another application's note may have no name.
    private var selection: (annotation: PDFAnnotation, page: PDFPage)?
    private var drag: (annotation: PDFAnnotation, page: PDFPage, note: PDFNote, start: CGPoint)?
    /// Where a drag puts the note's icon, drawn over the page until the mouse is let go.
    private var noteUnderWay: (page: PDFPage, note: PDFNote)?
    /// Where the press that may place a new note came down, when it was on the page but on no note.
    private var placement: (page: PDFPage, pagePoint: CGPoint)?

    /// How near a note's icon a click must be to take it, in points of the screen; and how far a drag must go to move it.
    private static let reachPoints: CGFloat = 3
    private static let shortestMovePoints: CGFloat = 3

    init(session: PDFSession, view: PDFView, surface: NSView) {
        self.session = session
        self.pdfView = view
        self.surface = surface
        editor = MacPDFNoteEditor(session: session, view: view)
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(historyDidStep), name: .NSUndoManagerDidUndoChange, object: session.undoManager)
        center.addObserver(self, selector: #selector(historyDidStep), name: .NSUndoManagerDidRedoChange, object: session.undoManager)
    }

    func stop() {
        NotificationCenter.default.removeObserver(self)
        editor.close()
    }

    var hasSelection: Bool { selection != nil }

    /// Another tool was chosen: the note being read closes, and nothing stays selected.
    func toolWasPutDown() {
        editor.close()
        drag = nil
        noteUnderWay = nil
        placement = nil
        selection = nil
    }

    // MARK: Pointer

    func cursor(atViewPoint viewPoint: CGPoint) -> NSCursor {
        pressedNote(at: viewPoint) != nil ? .openHand : .arrow
    }

    func mouseDown(at viewPoint: CGPoint) {
        editor.close()
        placement = nil
        guard let pdfView, let page = pdfView.page(for: viewPoint, nearest: false) else { return }
        if let pressed = pressedNote(at: viewPoint), let note = PDFNote(annotation: pressed.annotation) {
            selection = (pressed.annotation, pressed.page)
            drag = (pressed.annotation, pressed.page, note, pressed.pagePoint)
        } else {
            selection = nil
            placement = (page, pdfView.convert(viewPoint, to: page))
        }
        surface?.needsDisplay = true
    }

    func mouseDragged(to viewPoint: CGPoint) {
        guard let pdfView, let drag else { return }
        let page = pageNow(for: drag.page)
        let pagePoint = pdfView.convert(viewPoint, to: page)
        let delta = CGVector(dx: pagePoint.x - drag.start.x, dy: pagePoint.y - drag.start.y)
        noteUnderWay = (page, drag.note.moved(by: delta, within: page.bounds(for: pdfView.displayBox)))
        surface?.needsDisplay = true
    }

    func mouseUp(at viewPoint: CGPoint) {
        mouseDragged(to: viewPoint)
        defer {
            drag = nil
            noteUnderWay = nil
            placement = nil
            surface?.needsDisplay = true
        }
        if let drag {
            let moved = noteUnderWay?.note
            let distance = moved.map { moved in hypot(moved.iconBounds.minX - drag.note.iconBounds.minX, moved.iconBounds.minY - drag.note.iconBounds.minY) } ?? 0
            if let moved, distance * (pdfView?.scaleFactor ?? 1) >= Self.shortestMovePoints {
                perform { try session?.changeNote(drag.annotation, on: drag.page, to: moved, actionName: "Move Note") }
                selectNote(named: moved.name, on: drag.page)
            } else {
                editor.open(drag.annotation, on: drag.page)
            }
        } else if let placement {
            openNewNote(at: placement.pagePoint, on: placement.page)
        }
    }

    /// Opens a new note whose icon's top left corner is at a point of a page; it is placed, and selected, once it has text.
    private func openNewNote(at pagePoint: CGPoint, on page: PDFPage) {
        guard let pdfView else { return }
        let note = PDFNote.placed(at: pagePoint, on: page.bounds(for: pdfView.displayBox), contents: "")
        editor.openNew(note, on: page) { [weak self] placed in
            guard let self else { return }
            selectNote(named: placed.name, on: page)
            surface?.needsDisplay = true
        }
    }

    private func selectNote(named name: String, on page: PDFPage) {
        let page = pageNow(for: page)
        selection = session?.noteAnnotation(named: name, on: page).map { annotation in (annotation, page) }
    }

    // MARK: Keys and menu

    /// Delete removes the selected note; Escape leaves it. Tab, Return and the arrow keys are every object tool's alike
    /// (`MacPDFObjectKeyboard`).
    func handleKeyDown(_ event: NSEvent) -> Bool {
        guard let selected = selectedNote(), let key = event.charactersIgnoringModifiers?.unicodeScalars.first else { return false }
        switch Int(key.value) {
        case NSBackspaceCharacter, NSDeleteCharacter, NSDeleteFunctionKey: delete(selected.annotation, on: selected.page)
        case Self.escapeCharacter: selection = nil
        default: return false
        }
        surface?.needsDisplay = true
        return true
    }

    private static let escapeCharacter = 0x1B

    func menu(atViewPoint viewPoint: CGPoint) -> NSMenu? {
        guard let pressed = pressedNote(at: viewPoint) else { return nil }
        selection = (pressed.annotation, pressed.page)
        surface?.needsDisplay = true
        return MacPDFNoteMenu.menu(for: pressed.annotation, on: pressed.page, session: session, editor: editor) { [weak self] in
            self?.selection = nil
            self?.surface?.needsDisplay = true
        }
    }

    // MARK: Notes

    private func delete(_ annotation: PDFAnnotation, on page: PDFPage) {
        selection = nil
        editor.close()
        perform { try session?.changeNote(annotation, on: page, to: nil, actionName: "Delete Note") }
    }

    private func perform(_ change: () throws -> Void) {
        do { try change() } catch { session?.reportFailedChange(error) }
    }

    private func pressedNote(at viewPoint: CGPoint) -> (annotation: PDFAnnotation, page: PDFPage, pagePoint: CGPoint)? {
        guard let session, let pdfView, let page = pdfView.page(for: viewPoint, nearest: false) else { return nil }
        let pagePoint = pdfView.convert(viewPoint, to: page)
        let tolerance = Self.reachPoints / max(pdfView.scaleFactor, 0.01)
        guard let annotation = session.noteAnnotation(at: pagePoint, on: page, tolerance: tolerance) else { return nil }
        return (annotation, page, pagePoint)
    }

    /// The page a press began on as the document has it now: another device's version of it may have its place.
    private func pageNow(for page: PDFPage) -> PDFPage { session?.pageNow(for: page) ?? page }

    /// The selected note as its page has it now: an edit, a colour or an undo puts a new annotation in the note's place, and
    /// Delete and Return went on asking for the former one.
    private func selectedNote() -> (annotation: PDFAnnotation, page: PDFPage)? {
        guard let selection, let session, let (annotation, page) = session.annotationNow(selection.annotation, on: selection.page) else { return nil }
        if page.annotations.contains(where: { kept in kept === annotation }) { return (annotation, page) }
        let reference = PDFAnnotationReference(annotation: annotation, pageIndex: session.document.index(for: page))
        return page.annotations.first(where: reference.matches).map { annotationNow in (annotationNow, page) }
    }

    @objc private func historyDidStep() {
        if selection != nil, selectedNote() == nil { selection = nil }
        surface?.needsDisplay = true
    }

    // MARK: Drawing over the page

    /// A frame round the selected note's icon, or round where a drag puts it.
    func drawOverlay(in surface: NSView, of pdfView: PDFView) {
        let shown: (bounds: CGRect, page: PDFPage)? = if let noteUnderWay {
            (noteUnderWay.note.iconBounds, noteUnderWay.page)
        } else if let selected = selectedNote() {
            (selected.annotation.bounds, selected.page)
        } else {
            nil
        }
        guard let shown else { return }
        let frame = surface.convert(pdfView.convert(shown.bounds, from: shown.page), from: pdfView).insetBy(dx: -2, dy: -2)
        let path = NSBezierPath(roundedRect: frame, xRadius: 3, yRadius: 3)
        path.lineWidth = 1.5
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }
}

extension MacPDFNoteTool: MacPDFTextObjectTool {
    var isTyping: Bool { editor.isOpen }

    var chosenObject: MacPDFPageObject? {
        selectedNote().map { annotation, page in MacPDFPageObject(kind: .note, annotation: annotation, page: page) }
    }

    func choose(_ object: MacPDFPageObject) {
        editor.close()
        selection = object.annotation.map { annotation in (annotation, object.page) }
    }

    func letGoOfChosenObject() { selection = nil }

    func openChosenObject() {
        if let selected = selectedNote() { editor.open(selected.annotation, on: selected.page) }
    }

    func moveChosenObject(by delta: CGVector, joining run: PDFHistoryStepRun) {
        guard let pdfView, let selected = selectedNote(), let note = PDFNote(annotation: selected.annotation) else { return }
        let moved = note.moved(by: delta, within: selected.page.bounds(for: pdfView.displayBox))
        guard PDFObjectArrow.isMove(from: note.iconBounds.origin, to: moved.iconBounds.origin) else { return }
        perform {
            try session?.changeNote(selected.annotation, on: selected.page, to: moved, actionName: "Move Note", joining: run)
            selectNote(named: moved.name, on: selected.page)
        }
    }

    func deleteChosenObject() {
        if let selected = selectedNote() { delete(selected.annotation, on: selected.page) }
    }

    /// The new note opens to type in, as after a click. A note left without text is not placed.
    func placeObjectInMiddleOfPage() {
        guard let middle = pdfView?.visiblePageCenter(), let page = session?.document.page(at: middle.pageIndex) else { return }
        selection = nil
        openNewNote(at: CGPoint(x: middle.center.x - PDFNote.iconSize.width / 2, y: middle.center.y + PDFNote.iconSize.height / 2), on: page)
    }
}

/// The right-click menu of a note, for the Note tool and for a note clicked with Text Selection: Open Note, a colour of
/// each of `PDFNote.colors` with the note's ticked (the note's own, ticked, when it is none of them), Other Color… for any
/// colour, and Delete Note.
@MainActor
enum MacPDFNoteMenu {
    static func menu(for annotation: PDFAnnotation, on page: PDFPage, session: PDFSession?, editor: MacPDFNoteEditor,
                     deleted: @escaping () -> Void) -> NSMenu? {
        guard let note = PDFNote(annotation: annotation) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(MacPDFPageToolMenuItem(title: "Open Note") { [weak editor] in editor?.open(annotation, on: page) })
        menu.addItem(.separator())
        let recolor: @MainActor (PDFTextColor) -> Void = { [weak session] color in
            if let session { self.recolor(annotation, named: note.name, on: page, to: color, in: session) }
        }
        for (name, color) in PDFNote.colors {
            let item = MacPDFPageToolMenuItem(title: name) { recolor(color) }
            item.state = note.color == color ? .on : .off
            item.image = swatch(color)
            menu.addItem(item)
        }
        if !PDFNote.colors.contains(where: { offered in offered.color == note.color }) {
            let item = MacPDFPageToolMenuItem(title: note.color.hex) {}
            item.state = .on
            item.image = swatch(note.color)
            item.isEnabled = false
            menu.addItem(item)
        }
        // Any colour through the colour panel, as Other Color… recolours a text mark; each colour chosen is one change.
        let otherColor = MacPDFPageToolMenuItem(title: "Other Color…") {
            MacMarkupColorPanel.shared.open(with: note.color.panelColor) { chosen in recolor(PDFTextColor(panelColor: chosen)) }
        }
        otherColor.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)
        menu.addItem(otherColor)
        menu.addItem(.separator())
        menu.addItem(MacPDFPageToolMenuItem(title: "Delete Note") { [weak session, weak editor] in
            editor?.close()
            if let session, let (annotation, page) = session.annotationNow(annotation, on: page) {
                do { try session.changeNote(annotation, on: page, to: nil, actionName: "Delete Note") } catch { session.reportFailedChange(error) }
            }
            deleted()
        })
        return menu
    }

    /// Gives the note a colour as it is now: the colour panel stays open while its text is edited or it is moved, and the
    /// note as it was when the menu opened would come back with the colour. Another device may have written on its page
    /// meanwhile, whose version of the page then holds the note.
    static func recolor(_ annotation: PDFAnnotation, named name: String, on page: PDFPage, to color: PDFTextColor, in session: PDFSession) {
        let namedAnnotation = session.noteAnnotation(named: name, on: page) ?? annotation
        guard let (currentAnnotation, page) = session.annotationNow(namedAnnotation, on: page),
              var recolored = PDFNote(annotation: currentAnnotation) else { return }
        recolored.color = color
        do { try session.changeNote(currentAnnotation, on: page, to: recolored, actionName: "Recolor Note") } catch { session.reportFailedChange(error) }
    }

    private static func swatch(_ color: PDFTextColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            NSColor(srgbRed: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: 1).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
    }
}

/// The popover beside a note's icon that shows its text to read and edit. Closing it keeps the text: a new note is
/// placed only when it has some, and an edited one becomes one step, "Edit Note".
@MainActor
final class MacPDFNoteEditor: NSObject, NSPopoverDelegate, NSTextViewDelegate {
    private weak var session: PDFSession?
    private weak var pdfView: PDFView?
    private var popover: NSPopover?
    /// The note being read: the annotation for one on the page, or the note to place with what is typed.
    private var editing: (annotation: PDFAnnotation?, note: PDFNote, page: PDFPage, placed: ((PDFNote) -> Void)?)?
    /// Which page of how many the note was opened on, to find the page again once another copy of it has its place.
    private var openedPage: (index: Int, pageCount: Int)?
    /// The text view the note's text is typed in, while it is open.
    private(set) var textView: NSTextView?
    /// The typing's own history while the note is open, as a text box keeps its own: the PDF's history gets one step,
    /// "Edit Note" or "Add Note", when the note closes.
    private var typingUndoManager = UndoManager()

    static let textSize = NSSize(width: 240, height: 140)

    init(session: PDFSession, view: PDFView) {
        self.session = session
        self.pdfView = view
    }

    var isOpen: Bool { popover?.isShown == true }

    /// Opens a note on the page to read and edit.
    func open(_ annotation: PDFAnnotation, on page: PDFPage) {
        guard let note = PDFNote(annotation: annotation) else { return }
        show(note, annotation: annotation, on: page, placed: nil)
    }

    /// Opens a new note to type in; it is placed when it closes with text, and `placed` is told.
    func openNew(_ note: PDFNote, on page: PDFPage, placed: @escaping (PDFNote) -> Void) {
        show(note, annotation: nil, on: page, placed: placed)
    }

    /// Closes the note being read, keeping what was typed, at once: the popover finishes closing a moment later.
    func close() {
        let closing = popover
        commit()
        closing?.performClose(nil)
    }

    private func show(_ note: PDFNote, annotation: PDFAnnotation?, on page: PDFPage, placed: ((PDFNote) -> Void)?) {
        close()
        guard let pdfView, pdfView.window != nil else { return }
        let textView = NSTextView(frame: NSRect(origin: .zero, size: Self.textSize))
        textView.string = note.contents
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.isRichText = false
        textView.allowsUndo = true
        typingUndoManager = UndoManager()
        textView.delegate = self
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.setAccessibilityLabel("Note")
        let scrollView = NSScrollView(frame: textView.frame)
        scrollView.hasVerticalScroller = true
        scrollView.documentView = textView
        let controller = NSViewController()
        controller.view = scrollView
        let popover = NSPopover()
        popover.contentViewController = controller
        popover.contentSize = Self.textSize
        popover.behavior = .transient
        popover.delegate = self
        editing = (annotation, note, page, placed)
        openedPage = page.document.map { document in (document.index(for: page), document.pageCount) }
        self.textView = textView
        self.popover = popover
        let anchor = pdfView.convert(note.iconBounds, from: page)
        popover.show(relativeTo: anchor, of: pdfView, preferredEdge: .maxX)
        popover.contentViewController?.view.window?.makeFirstResponder(textView)
        // Save and Quit keep what is typed so far, as they do for a text box, with the note left open.
        session?.registerPendingInkRecordWriter(for: self) { [weak self] in self?.keepTypedText() }
        session?.registerPageObjectsChangeObserver(for: self) { [weak self] in self?.followReplacedPage() }
    }

    func undoManager(for view: NSTextView) -> UndoManager? { typingUndoManager }

    /// Escape closes the note and keeps its text, as it ends typing in a text box: the arrow keys then move the note.
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        close()
        return true
    }

    /// A click elsewhere closes the popover: what was typed is kept, before the popover fades out, as the click may be on
    /// Undo, which would otherwise take back the note before its last words reached it. One `close` already kept is not
    /// kept again.
    func popoverWillClose(_ notification: Notification) {
        guard let closed = notification.object as? NSPopover, closed === popover else { return }
        commit()
    }

    /// Keeps the text typed and lets go of the note.
    private func commit() {
        guard editing != nil else { return }
        keepTypedText()
        session?.unregisterPendingInkRecordWriter(for: self)
        session?.unregisterPageObjectsChangeObserver(for: self)
        editing = nil
        popover = nil
        textView = nil
    }

    /// Points the open note at the page now in its page's place, when another device wrote on the page and its version was
    /// taken (`PDFSession.takePagesChanged`): what was typed from then on had nowhere to go, and was lost without a word.
    /// The note shows the text, place and colour the other device gave it, which typing that went on would have written
    /// over. A note the other device deleted is placed again with what is typed. A deleted page takes its note with it.
    private func followReplacedPage() {
        guard let session, let editing, let openedPage, session.document.index(for: editing.page) == NSNotFound,
              session.document.pageCount == openedPage.pageCount, let page = session.document.page(at: openedPage.index) else { return }
        self.editing?.page = page
        guard let formerAnnotation = editing.annotation else { return }
        // Another application's note may have no name, and is found by its place.
        let reference = PDFAnnotationReference(annotation: formerAnnotation, pageIndex: openedPage.index)
        let annotation = page.annotations.first(where: reference.matches)
        self.editing?.annotation = annotation
        guard let annotation, let note = PDFNote(annotation: annotation) else { return }
        self.editing?.note = note
        // What was typed was kept before the page was taken; text the page refused stays to be tried again.
        guard let textView, textView.string == editing.note.contents, note.contents != editing.note.contents else { return }
        let caretLocation = min(textView.selectedRange().location, note.contents.utf16.count)
        textView.string = note.contents
        textView.setSelectedRange(NSRange(location: caretLocation, length: 0))
        typingUndoManager.removeAllActions() // Its steps are of the former text.
    }

    /// Keeps the text typed so far: a new note with text is placed, an edited note is changed; nothing else is a step.
    /// Text the page does not take, as when the change fails, stays unkept: the next save, or closing the note, tries again.
    private func keepTypedText() {
        followReplacedPage()
        guard let editing, let session, let typed = textView?.string, typed != editing.note.contents else { return }
        var changed = editing.note
        changed.contents = typed
        do {
            if let annotation = editing.annotation {
                guard session.document.index(for: editing.page) != NSNotFound else { return }
                self.editing?.note = changed
                try session.changeNote(annotation, on: editing.page, to: changed, actionName: "Edit Note")
            } else {
                guard !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                self.editing?.note = changed
                try session.addNote(changed, on: editing.page)
                editing.placed?(changed)
                self.editing?.placed = nil
            }
            // The note on the page is now this one, which typing that goes on changes.
            if let kept = session.noteAnnotation(named: changed.name, on: editing.page) { self.editing?.annotation = kept }
        } catch {
            self.editing?.note = editing.note
            session.reportFailedChange(error)
        }
    }
}
#endif
