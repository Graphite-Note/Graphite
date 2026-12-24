/**
 * File: MacPDFMarkupInteraction.swift
 * -----------------------------------
 * Layer: UI
 * Description: The Mac PDF view's pointer and keyboard handling of text markup: marking a selection with the
 *              highlighter, selecting, recolouring and removing a mark, a click on tape, which uncovers what it hides or covers it again, and
 *              the markup items of the right-click menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit
import GraphiteApple

/// The Mac PDF view's handling of text markup. The view (`GraphiteMacPDFView`) hands it
/// each mouse and key event first; an event it does not take goes on to PDFKit.
///
/// - A click on a mark selects it: its text shows selected, the markup row shows its colour,
///   recolours it and removes it, Delete removes it, and the mouse let go does not mark the
///   text again.
/// - A click on a strip of tape uncovers what it hides, and the next click covers it again, also on a PDF that takes no
///   marks: it changes nothing in the PDF (`PDFSessionTape.swift`). Text under an uncovered strip can be selected.
/// - With the highlighter chosen, letting go of the mouse after selecting text marks it.
/// - A right-click on a mark offers its colours, a link to it and Remove; on selected text,
///   the markup styles and the links to the text and its page, before PDFKit's own items. A
///   PDF that takes no marks offers the links alone.
@MainActor
final class MacPDFMarkupInteraction: NSObject {
    private weak var session: PDFSession?
    private weak var view: PDFView?
    /// The pane's markup row, told when the text selection comes and goes for the menu bar.
    weak var toolbar: PDFMarkupToolbar? {
        didSet {
            reportTextSelection()
            toolbar?.selectedMarkChanged(selectedMark)
            toolbar?.selectedMarkChangeRequested = { [weak self] change in self?.changeSelectedMark(change) }
            pageTools?.toolbar = toolbar
        }
    }
    var input = PDFAnnotationInput(isEnabled: false, drawsWithFinger: false, showsToolPicker: false) {
        didSet { followPageTool() }
    }
    /// Draw, Eraser and Text Box, made when one of them is first chosen.
    private(set) var pageTools: MacPDFPageTools?
    /// Where the device keeps the look of the next text box, as the iPad's text tool keeps
    /// it, and the saved text-mark colours (`PDFTextMarkColors`); a test gives its own.
    var pageToolPreferences: UserDefaults = .standard

    private var savedTextMarkColors: PDFTextMarkColors {
        PDFTextMarkColors(decoding: pageToolPreferences.data(forKey: PDFAnnotationPreferenceKey.textMarkColors))
    }
    /// The wall clock, read for the date PencilKit keeps with each stroke, as the iPad's canvas dates its strokes.
    var currentDate: () -> Date = Date.init
    var linkActions: PDFLinkActions?
    /// The vault's stickers, for Save as Sticker… of the Images tool.
    var stickers: StickerCollection? { didSet { pageTools?.stickers = stickers } }
    /// The device's signatures, the newest of which Return places with the Sign tool.
    var savedSignatures: PDFSignatureStore? { didSet { pageTools?.savedSignatures = savedSignatures } }
    /// The mark a click selected, until the next click or the end of the text selection.
    private(set) var selectedMark: PDFSelectedMark? {
        didSet { if selectedMark != oldValue { toolbar?.selectedMarkChanged(selectedMark) } }
    }
    /// The text selected with the mark, which tells it from text selected since.
    private var selectedMarkText: PDFSelection?
    private var mouseDownChoseMark = false
    /// The uncovered strip of tape the mouse went down on, covered again as it lifts unless it selected text.
    private var pressedUncoveredTape: (annotation: PDFAnnotation, page: PDFPage)?
    /// The popover a note opens in when its icon is clicked with Text Selection or Highlight, made at the first such click.
    private var noteEditor: MacPDFNoteEditor?

    init(session: PDFSession, view: PDFView) {
        self.session = session
        self.view = view
        super.init()
        // PDFKit posts the change on the main thread, where the view's selection changes.
        NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: view)
    }

    /// Ends the observation of the view's selection, and what the page tools observe; called
    /// when the view is taken down.
    func stopObservingSelection() {
        NotificationCenter.default.removeObserver(self, name: .PDFViewSelectionChanged, object: nil)
        pageTools?.stop()
        noteEditor?.close()
    }

    /// Gives the page tools the row's tool, making them when a page tool is first chosen: a
    /// PDF only ever read or highlighted makes none.
    private func followPageTool() {
        let tool = input.isEnabled ? input.markupTool : .textSelection
        if pageTools == nil {
            guard tool.takesPagePresses, let session, let view else { return }
            pageTools = MacPDFPageTools(session: session, view: view, preferences: pageToolPreferences, currentDate: currentDate)
            pageTools?.toolbar = toolbar
            pageTools?.stickers = stickers
            pageTools?.savedSignatures = savedSignatures
            pageTools?.toolRequested = { [weak self] tool in
                self?.toolbar?.choose(tool)
                self?.input.markupTool = tool
            }
        }
        pageTools?.use(tool)
    }

    @objc private func selectionChanged() {
        // Text selected since, as Find Next selects a match, lets go of the mark: Delete and the row's colours acted on it.
        if selectedMark != nil, !Self.isSameText(view?.currentSelection, selectedMarkText) { selectedMark = nil }
        reportTextSelection()
    }

    /// Whether two selections are of the same place in the document; a selection taken away is of none.
    private static func isSameText(_ selection: PDFSelection?, _ other: PDFSelection?) -> Bool {
        guard let selection, let other, selection.pages == other.pages else { return false }
        return selection.pages.allSatisfy { page in
            let bounds = selection.bounds(for: page), otherBounds = other.bounds(for: page)
            return abs(bounds.minX - otherBounds.minX) < 0.5 && abs(bounds.maxX - otherBounds.maxX) < 0.5
                && abs(bounds.minY - otherBounds.minY) < 0.5 && abs(bounds.maxY - otherBounds.maxY) < 0.5
        }
    }

    private var selectionHasText: Bool { !(view?.currentSelection?.string ?? "").isEmpty }

    private func reportTextSelection() {
        toolbar?.textSelectionChanged(hasText: selectionHasText)
    }

    // MARK: Events

    /// Takes a plain click on a mark, which selects the mark.
    func handleMouseDown(_ event: NSEvent) -> Bool {
        mouseDownChoseMark = false
        selectedMark = nil
        pressedUncoveredTape = nil
        // Tape covers what is under it, marks and links included: the click is the tape's alone.
        let pressedTape = event.heldModifierKeys.isEmpty && event.clickCount == 1 ? tape(at: event) : nil
        if let pressedTape, !pressedTape.annotation.isUncoveredTape {
            session?.toggleTape(pressedTape.annotation, on: pressedTape.page)
            // Text selected before stays unmarked by the highlighter as the button lifts.
            mouseDownChoseMark = true
            return true
        }
        // A note's icon opens the note, as Preview does whatever tool is chosen; PDFKit would only select the page there.
        if event.heldModifierKeys.isEmpty, let pressed = note(at: event) {
            openNote(pressed.annotation, on: pressed.page)
            return true
        }
        guard event.heldModifierKeys.isEmpty, event.clickCount == 1,
              let view, let mark = mark(at: event) else {
            pressedUncoveredTape = pressedTape
            return false
        }
        mouseDownChoseMark = true
        selectedMarkText = PDFLinkedText.selection(of: mark.annotation, on: mark.page)
        view.currentSelection = selectedMarkText
        selectedMark = mark
        return true
    }

    /// After PDFKit has finished the selection: marks it if the highlighter is chosen.
    func mouseUpFinished() {
        if let pressedUncoveredTape, !selectionHasText { session?.toggleTape(pressedUncoveredTape.annotation, on: pressedUncoveredTape.page) }
        pressedUncoveredTape = nil
        guard input.isEnabled, let view, let session,
              let style = input.markupTool.styleToApplyOnMouseUp(style: input.markupStyle, selectionHasText: selectionHasText,
                                                                clickChoseExistingMark: mouseDownChoseMark) else { return }
        PDFSelectionMarking.markSelection(of: view, in: session, as: style)
    }

    /// Takes Delete and Forward Delete while a mark is selected, which remove it.
    func handleKeyDown(_ event: NSEvent) -> Bool {
        if pageTools?.handleKeyDown(event) == true { return true }
        guard selectedMark != nil, let key = event.charactersIgnoringModifiers?.unicodeScalars.first,
              Self.deletionKeys.contains(Int(key.value)) else { return false }
        changeSelectedMark(.remove)
        return true
    }

    /// Recolours the selected mark, which stays selected, or removes it; a mark no longer on
    /// its page (its making undone, or removed on another device) is let go of instead.
    func changeSelectedMark(_ change: PDFSelectedMarkChange) {
        guard let formerMark = selectedMark, let session else { return }
        selectedMark = session.annotationNow(formerMark.annotation, on: formerMark.page).map { markNow in
            PDFSelectedMark(annotation: markNow.annotation, page: markNow.page)
        }
        guard let selectedMark, selectedMark.appearance != nil else {
            self.selectedMark = nil
            return
        }
        switch change {
        case .recolor(let color):
            PDFSelectionMarking.recolor(selectedMark.annotation, on: selectedMark.page, to: color, in: session)
        case .remove:
            self.selectedMark = nil
            view?.clearSelection()
            PDFSelectionMarking.remove(selectedMark.annotation, on: selectedMark.page, in: session)
        }
    }

    private static let deletionKeys: Set<Int> = [NSBackspaceCharacter, NSDeleteCharacter, NSDeleteFunctionKey]

    /// The right-click menu: a mark's menu, or PDFKit's menu with the markup items first when text is selected.
    func menu(for event: NSEvent, defaultMenu: NSMenu?) -> NSMenu? {
        let menu = markupMenu(for: event, defaultMenu: defaultMenu)
        guard let pressed = tape(at: event) else { return menu }
        let isUncovered = pressed.annotation.isUncoveredTape
        let item = MacPDFMarkupMenuItem(title: isUncovered ? "Cover Tape" : "Uncover Tape",
                                        image: NSImage(systemSymbolName: isUncovered ? "eye.slash" : "eye", accessibilityDescription: nil)) { [weak session] in
            session?.toggleTape(pressed.annotation, on: pressed.page)
        }
        let tapeMenu = menu ?? NSMenu()
        if !tapeMenu.items.isEmpty { tapeMenu.insertItem(.separator(), at: 0) }
        tapeMenu.insertItem(item, at: 0)
        return tapeMenu
    }

    /// The strip of tape under the event, covering or uncovered.
    private func tape(at event: NSEvent) -> (annotation: PDFAnnotation, page: PDFPage)? {
        guard let view, let session else { return nil }
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        guard let page = view.page(for: viewPoint, nearest: false) else { return nil }
        return session.tapeAnnotation(at: view.convert(viewPoint, to: page), on: page).map { annotation in (annotation, page) }
    }

    private func markupMenu(for event: NSEvent, defaultMenu: NSMenu?) -> NSMenu? {
        if let pressed = note(at: event), let session, let view {
            let editor = noteEditor ?? MacPDFNoteEditor(session: session, view: view)
            noteEditor = editor
            return MacPDFNoteMenu.menu(for: pressed.annotation, on: pressed.page, session: session, editor: editor) {}
        }
        if let mark = mark(at: event) { return markMenu(for: mark) }
        guard let view, let session, let selection = view.currentSelection,
              let selectedText = PDFLinkedText(selection: selection, in: session.document) else { return defaultMenu }
        let linkItems = linkActions.map { linkActions in Self.linkItems(linkActions, for: selection, with: selectedText, in: session.document) } ?? []
        let groups = [input.isEnabled ? markingItems : [], linkItems].filter { group in !group.isEmpty }
        let menu = defaultMenu ?? NSMenu()
        let items = groups.flatMap { group in group + [NSMenuItem.separator()] }
        for (index, item) in items.enumerated() { menu.insertItem(item, at: index) }
        return menu
    }

    /// Highlight in each saved colour, Underline and Strikethrough, for the selected text.
    private var markingItems: [NSMenuItem] {
        PDFMarkupStyle.choices(highlightColors: savedTextMarkColors.colors).map { style in
            MacPDFMarkupMenuItem(title: style.kind == .highlight ? "Highlight \(style.title)" : style.title, image: Self.image(for: style)) {
                [weak view, weak session] in
                guard let view, let session else { return }
                PDFSelectionMarking.markSelection(of: view, in: session, as: style)
            }
        }
    }

    // MARK: Notes

    /// The note whose icon is under the event, on a PDF that takes marks.
    private func note(at event: NSEvent) -> (annotation: PDFAnnotation, page: PDFPage)? {
        guard input.isEnabled, let view, let session else { return nil }
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        guard let page = view.page(for: viewPoint, nearest: false) else { return nil }
        let pagePoint = view.convert(viewPoint, to: page)
        return session.noteAnnotation(at: pagePoint, on: page, tolerance: 0).map { annotation in (annotation, page) }
    }

    /// Opens a note to read and edit in a popover beside its icon.
    func openNote(_ annotation: PDFAnnotation, on page: PDFPage) {
        guard let session, let view else { return }
        let editor = noteEditor ?? MacPDFNoteEditor(session: session, view: view)
        noteEditor = editor
        editor.open(annotation, on: page)
    }

    /// The note open in the popover, for a test to type in.
    var openNoteEditor: MacPDFNoteEditor? { noteEditor?.isOpen == true ? noteEditor : pageTools?.notes?.editor }

    // MARK: Marks

    private func mark(at event: NSEvent) -> PDFSelectedMark? {
        guard input.isEnabled, let view else { return nil }
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        guard let page = view.page(for: viewPoint, nearest: false) else { return nil }
        return page.markupAnnotation(at: view.convert(viewPoint, to: page)).map { annotation in PDFSelectedMark(annotation: annotation, page: page) }
    }

    private func markMenu(for mark: PDFSelectedMark) -> NSMenu? {
        guard let kind = PDFMarkupKind(annotationType: mark.annotation.type), let session else { return nil }
        let menu = NSMenu()
        let currentColor = PDFMarkup(annotation: mark.annotation)?.color
        for color in savedTextMarkColors.offered(for: kind, including: currentColor) {
            let item = MacPDFMarkupMenuItem(title: color.title, image: Self.swatch(color.platformColor)) { [weak session] in
                guard let session else { return }
                PDFSelectionMarking.recolor(mark.annotation, on: mark.page, to: color, in: session)
            }
            item.state = color == currentColor ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(MacPDFMarkupMenuItem(title: "Other Color…", image: NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)) {
            [weak self, weak session] in
            MacMarkupColorPanel.shared.open(with: (currentColor ?? .yellow).platformColor) { chosen in
                guard let self, let session else { return }
                let color = PDFMarkupColor(platformColor: chosen)
                PDFTextMarkColors.save(color, in: self.pageToolPreferences)
                PDFSelectionMarking.recolor(mark.annotation, on: mark.page, to: color, in: session)
            }
        })
        menu.addItem(.separator())
        if let linkActions, let linkItem = Self.linkItem(linkActions, for: mark.annotation, on: mark.page, in: session.document) { menu.addItem(linkItem) }
        menu.addItem(MacPDFMarkupMenuItem(title: "Remove \(kind.title)", image: NSImage(systemSymbolName: "trash", accessibilityDescription: nil)) {
            [weak self, weak session] in
            guard let session else { return }
            // A mark removed while it is selected leaves nothing selected.
            if self?.selectedMark == mark {
                self?.selectedMark = nil
                self?.view?.clearSelection()
            }
            PDFSelectionMarking.remove(mark.annotation, on: mark.page, in: session)
        })
        return menu
    }

    private static func linkItems(_ linkActions: PDFLinkActions, for selection: PDFSelection, with selectedText: PDFLinkedText,
                                  in document: PDFDocument) -> [NSMenuItem] {
        let linkImage = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
        var items: [NSMenuItem] = [
            MacPDFMarkupMenuItem(title: "Copy Link to Selection", image: linkImage) { linkActions.copyTextLink(selectedText) },
            MacPDFMarkupMenuItem(title: "Copy Link to Page", image: linkImage) { linkActions.copyLink(selectedText.pageIndex) },
            MacPDFMarkupMenuItem(title: "Copy as Quote", image: NSImage(systemSymbolName: "text.quote", accessibilityDescription: nil)) {
                linkActions.copyQuote(selectedText)
            },
        ]
        if let page = document.page(at: selectedText.pageIndex), let mark = PDFLinkActions.mark(around: selection, on: page),
           let markItem = linkItem(linkActions, for: mark, on: page, in: document) {
            items.insert(markItem, at: 0)
        }
        if let quoteInNote = linkActions.quoteInNote, let noteName = linkActions.noteName {
            let image = NSImage(systemSymbolName: "text.badge.plus", accessibilityDescription: nil)
            items.append(MacPDFMarkupMenuItem(title: "Quote in “\(noteName)”", image: image) {
                quoteInNote(selectedText)
            })
        }
        return items
    }

    /// "Copy Link to Highlight", for a highlight, underline or strikethrough.
    private static func linkItem(_ linkActions: PDFLinkActions, for mark: PDFAnnotation, on page: PDFPage, in document: PDFDocument) -> NSMenuItem? {
        guard let kind = PDFMarkupKind(annotationType: mark.type), let markedText = PDFLinkedText(mark: mark, on: page, in: document) else { return nil }
        return MacPDFMarkupMenuItem(title: PDFLinkActions.copyLinkTitle(for: kind), image: NSImage(systemSymbolName: "link", accessibilityDescription: nil)) {
            linkActions.copyTextLink(markedText)
        }
    }

    // MARK: Images

    /// The swatch of a highlight colour, or the symbol of an underline or strikethrough.
    static func image(for style: PDFMarkupStyle) -> NSImage? {
        switch style.kind {
        case .highlight: swatch(style.color.platformColor)
        case .underline, .strikeOut: NSImage(systemSymbolName: style.symbolName, accessibilityDescription: style.title)
        }
    }

    private static let swatchSide: CGFloat = 12
    private static let swatchCornerRadius: CGFloat = 3
    /// A faint edge, so a light swatch shows on a light menu.
    private static let swatchEdgeOpacity: CGFloat = 0.25

    static func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: swatchSide, height: swatchSide), flipped: false) { rectangle in
            color.setFill()
            NSBezierPath(roundedRect: rectangle, xRadius: swatchCornerRadius, yRadius: swatchCornerRadius).fill()
            NSColor.black.withAlphaComponent(swatchEdgeOpacity).setStroke()
            NSBezierPath(roundedRect: rectangle.insetBy(dx: 0.25, dy: 0.25), xRadius: swatchCornerRadius, yRadius: swatchCornerRadius).stroke()
            return true
        }
    }
}

/// A menu item that runs a closure.
private final class MacPDFMarkupMenuItem: NSMenuItem {
    private let perform: () -> Void

    init(title: String, image: NSImage?, perform: @escaping () -> Void) {
        self.perform = perform
        super.init(title: title, action: #selector(MacPDFMarkupMenuItem.performAction), keyEquivalent: "")
        target = self
        self.image = image
    }

    required init(coder: NSCoder) {
        perform = {}
        super.init(coder: coder)
    }

    @objc private func performAction() { perform() }
}
#endif
