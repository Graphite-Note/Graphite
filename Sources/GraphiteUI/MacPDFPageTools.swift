/**
 * File: MacPDFPageTools.swift
 * ---------------------------
 * Layer: UI
 * Description: The Mac markup row's page tools in one PDF view: Draw, Eraser, Text Box, Note, Shapes, Sign and Images, which take
 *              the pointer from PDFKit through a surface over the view while one of them is chosen.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore
import PDFKit
import GraphiteApple

/// The page tools of the Mac's markup row in one PDF view. Nothing of them exists until a
/// page tool is first chosen: then a surface (`MacPDFToolSurface`) goes over the view while
/// that tool stays chosen, and hands each press to the tool's handler.
@MainActor
final class MacPDFPageTools {
    private weak var session: PDFSession?
    private weak var view: PDFView?
    private(set) var tool = PDFMarkupTool.textSelection
    private var surface: MacPDFToolSurface?
    private var pointerInk: MacPDFPointerInkTool?
    private var textBoxes: MacPDFTextBoxTool?
    private(set) var notes: MacPDFNoteTool?
    private(set) var shapes: MacPDFShapeTool?
    private(set) var signatures: MacPDFSignatureTool?
    private(set) var pictures: MacPDFPictureTool?
    /// The vault's stickers, for Save as Sticker… in a picture's menu.
    var stickers: StickerCollection? { didSet { pictures?.stickers = stickers } }
    /// The device's signatures, the newest of which Return places with the Sign tool.
    var savedSignatures: PDFSignatureStore? { didSet { signatures?.savedSignatures = savedSignatures } }
    /// Set by the PDF view's markup handling: puts another tool in hand, as the row does, for an object of another kind that
    /// the keyboard or VoiceOver chooses.
    var toolRequested: ((PDFMarkupTool) -> Void)?
    /// The keys every object tool answers alike, and the objects for VoiceOver; made with the surface.
    private(set) var objectKeyboard: MacPDFObjectKeyboard?
    private(set) var accessibility: MacPDFObjectAccessibility?
    /// The pane's markup row: the colour and width the next stroke takes, the next shape's
    /// look, and the signature chosen in its Sign menu.
    weak var toolbar: PDFMarkupToolbar? {
        didSet {
            shapes?.toolbar = toolbar
            signatures?.toolbar = toolbar
            pictures?.toolbar = toolbar
            toolbar?.signaturePlacementRequested = { [weak self] in self?.placeChosenSignature() }
            toolbar?.shapeStyleChosen = { [weak self] style in self?.shapes?.applyStyle(style) }
            toolbar?.pictureFileChosen = { [weak self] location in self?.pictures?.addPicture(fromFileAt: location) }
            toolbar?.arrangeSelectedObject = { [weak self] arrangement in self?.arrangeSelection(arrangement) }
            toolbar?.arrangeInkOfSelectedPage = { [weak self] arrangement in self?.arrangeInkOfSelectedPage(arrangement) }
            updateArrangeableSelection()
        }
    }

    /// Where the Text Box tool keeps the look of the last box formatted (`PDFTextBoxDefaults`).
    private let preferences: UserDefaults
    /// The date a stroke is given when it is drawn.
    private let currentDate: () -> Date

    init(session: PDFSession, view: PDFView, preferences: UserDefaults, currentDate: @escaping () -> Date) {
        self.session = session
        self.view = view
        self.preferences = preferences
        self.currentDate = currentDate
        // A change of the page's objects, as Undo makes, may move or remove the selected one.
        session.registerPageObjectsChangeObserver(for: self) { [weak self] in
            self?.signatures?.pagesDidChange()
            self?.updateArrangeableSelection()
            self?.accessibility?.objectsMayHaveChanged()
        }
    }

    /// Follows the row's tool: a page tool puts the surface over the view, any other takes it away.
    func use(_ newTool: PDFMarkupTool) {
        guard newTool != tool else { return }
        if tool == .textBox { textBoxes?.toolWasPutDown() }
        if tool == .note { notes?.toolWasPutDown() }
        if tool == .shapes { shapes?.toolWasPutDown() }
        if tool == .sign { signatures?.toolWasPutDown() }
        if tool == .pictures { pictures?.toolWasPutDown() }
        pointerInk?.cancelStroke()
        objectKeyboard?.endMoves()
        tool = newTool
        defer { updateArrangeableSelection() }
        guard let view, let session else { return }
        if newTool.takesPagePresses {
            let surface = surface ?? makeSurface(over: view, session: session)
            if surface.superview !== view {
                surface.frame = view.bounds
                view.addSubview(surface)
            }
            makeHandler(of: newTool, over: view, surface: surface, session: session)
            surface.needsDisplay = true
            view.window?.invalidateCursorRects(for: surface)
            if newTool == .sign { placeChosenSignature() }
        } else {
            surface?.removeFromSuperview()
        }
    }

    /// The surface, with what the keyboard and VoiceOver find the pages' objects through.
    private func makeSurface(over view: PDFView, session: PDFSession) -> MacPDFToolSurface {
        let surface = MacPDFToolSurface(tools: self, frame: view.bounds)
        self.surface = surface
        let reader = MacPDFPageObjectReader(session: session)
        reader.knownSignatureDates = { [weak self] in self?.signatures?.knownDates ?? [] }
        objectKeyboard = MacPDFObjectKeyboard(tools: self, session: session, view: view, reader: reader)
        accessibility = MacPDFObjectAccessibility(tools: self, view: view, surface: surface, reader: reader)
        return surface
    }

    /// Makes what handles a tool's events when the tool is first chosen.
    private func makeHandler(of newTool: PDFMarkupTool, over view: PDFView, surface: MacPDFToolSurface, session: PDFSession) {
        switch newTool {
        case .draw, .eraseInk:
            if pointerInk == nil { pointerInk = MacPDFPointerInkTool(session: session, view: view, surface: surface) }
        case .textBox:
            if textBoxes == nil { textBoxes = MacPDFTextBoxTool(session: session, view: view, surface: surface, preferences: preferences) }
        case .note:
            if notes == nil { notes = MacPDFNoteTool(session: session, view: view, surface: surface) }
        case .shapes:
            guard shapes == nil else { return }
            shapes = MacPDFShapeTool(session: session, view: view, surface: surface)
            shapes?.toolbar = toolbar
        case .sign:
            guard signatures == nil else { return }
            signatures = MacPDFSignatureTool(session: session, view: view, surface: surface, currentDate: currentDate)
            signatures?.savedSignatures = savedSignatures
            signatures?.toolbar = toolbar
        case .pictures:
            guard pictures == nil else { return }
            pictures = MacPDFPictureTool(session: session, view: view, surface: surface)
            pictures?.stickers = stickers
            pictures?.toolbar = toolbar
        case .textSelection, .highlight: return
        }
    }

    /// Ends what the tools observe; called when the PDF view is taken down.
    func stop() {
        session?.unregisterPageObjectsChangeObserver(for: self)
        toolbar?.selectedObjectChanged(arrangements: [], inkArrangements: [])
        textBoxes?.stop()
        notes?.stop()
        shapes?.stop()
        signatures?.stop()
        pictures?.stop()
        pointerInk?.cancelStroke()
        surface?.removeFromSuperview()
    }

    /// The view scrolled or zoomed: a selected object's frame and handles, drawn over the page, follow it. A text box
    /// follows on its own (`MacPDFTextBoxTool`), and with nothing selected there is nothing to draw again.
    func viewChangedPlace() {
        let showsSelection = switch tool {
        case .note: notes?.hasSelection ?? false
        case .shapes: shapes?.hasSelection ?? false
        case .sign: signatures?.selectedFrame != nil
        case .pictures: pictures?.shownFrame != nil
        case .textSelection, .highlight, .draw, .eraseInk, .textBox: false
        }
        if showsSelection { surface?.needsDisplay = true }
    }

    // MARK: Events from the surface

    /// Whether a press at a point of the PDF view is the chosen tool's: on a page, and not
    /// in the text box being typed in, whose own view takes it.
    func takesPress(atViewPoint viewPoint: CGPoint) -> Bool {
        guard tool.takesPagePresses, let view, view.page(for: viewPoint, nearest: false) != nil else { return false }
        if tool == .textBox, textBoxes?.editorContains(viewPoint: viewPoint) == true { return false }
        return true
    }

    func cursor(atViewPoint viewPoint: CGPoint) -> NSCursor? {
        guard takesPress(atViewPoint: viewPoint) else { return nil }
        switch tool {
        case .draw, .eraseInk: return .crosshair
        case .textBox: return textBoxes?.cursor(atViewPoint: viewPoint) ?? .iBeam
        case .note: return notes?.cursor(atViewPoint: viewPoint)
        case .shapes: return shapes?.cursor(atViewPoint: viewPoint)
        case .sign: return signatures?.cursor(atViewPoint: viewPoint)
        case .pictures: return pictures?.cursor(atViewPoint: viewPoint)
        case .textSelection, .highlight: return nil
        }
    }

    func mouseDown(_ event: NSEvent) {
        guard let view else { return }
        defer { selectionDidChange() }
        objectKeyboard?.endMoves()
        // The surface takes the press before the PDF view, whose own press focuses its side of a split.
        (view as? GraphiteMacPDFView)?.focusSide?()
        // Delete, Escape and ⌘D reach the tools through the PDF view's keyboard handling.
        if view.window?.firstResponder !== view { view.window?.makeFirstResponder(view) }
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        switch tool {
        case .draw: pointerInk?.beginStroke(at: viewPoint, timeSeconds: event.timestamp, style: toolbar?.inkStyle ?? .default)
        case .eraseInk: pointerInk?.beginErasing(at: viewPoint)
        case .textBox: textBoxes?.mouseDown(at: viewPoint, clickCount: event.clickCount)
        case .note: notes?.mouseDown(at: viewPoint)
        case .shapes: shapes?.mouseDown(at: viewPoint)
        case .sign: signatures?.mouseDown(at: viewPoint)
        case .pictures: pictures?.mouseDown(at: viewPoint)
        case .textSelection, .highlight: break
        }
    }

    func mouseDragged(_ event: NSEvent) {
        guard let view else { return }
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        switch tool {
        case .draw: pointerInk?.continueStroke(to: viewPoint, timeSeconds: event.timestamp)
        case .eraseInk: pointerInk?.continueErasing(at: viewPoint)
        case .textBox: textBoxes?.mouseDragged(to: viewPoint)
        case .note: notes?.mouseDragged(to: viewPoint)
        case .shapes: shapes?.mouseDragged(to: viewPoint)
        case .sign: signatures?.mouseDragged(to: viewPoint)
        case .pictures: pictures?.mouseDragged(to: viewPoint)
        case .textSelection, .highlight: break
        }
    }

    func mouseUp(_ event: NSEvent) {
        guard let view else { return }
        defer { updateArrangeableSelection() }
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        switch tool {
        case .draw: pointerInk?.endStroke(at: viewPoint, timeSeconds: event.timestamp, creationDate: currentDate())
        case .eraseInk: pointerInk?.endErasing()
        case .textBox: textBoxes?.mouseUp(at: viewPoint)
        case .note: notes?.mouseUp(at: viewPoint)
        case .shapes: shapes?.mouseUp(at: viewPoint)
        case .sign: signatures?.mouseUp(at: viewPoint)
        case .pictures: pictures?.mouseUp(at: viewPoint)
        case .textSelection, .highlight: break
        }
    }

    /// Takes the keys of the chosen tool: Tab, Return and the arrow keys for every tool that chooses objects
    /// (`MacPDFObjectKeyboard`), Delete and Escape for the chosen object, and ⌘D for a text box.
    func handleKeyDown(_ event: NSEvent) -> Bool {
        if objectKeyboard?.handleKeyDown(event) == true { return true }
        let isTaken = switch tool {
        case .textBox: textBoxes?.handleKeyDown(event) ?? false
        case .note: notes?.handleKeyDown(event) ?? false
        case .shapes: shapes?.handleKeyDown(event) ?? false
        case .sign: signatures?.handleKeyDown(event) ?? false
        case .pictures: pictures?.handleKeyDown(event) ?? false
        case .textSelection, .highlight, .draw, .eraseInk: false
        }
        if isTaken { selectionDidChange() }
        return isTaken
    }

    func menu(for event: NSEvent) -> NSMenu? {
        guard let view else { return nil }
        takeKeyboard()
        objectKeyboard?.endMoves()
        defer { selectionDidChange() }
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        switch tool {
        case .textBox: return textBoxes?.menu(atViewPoint: viewPoint)
        case .note: return notes?.menu(atViewPoint: viewPoint)
        case .shapes: return shapes?.menu(atViewPoint: viewPoint)
        case .sign: return signatures?.menu(atViewPoint: viewPoint)
        case .pictures: return pictures?.menu(atViewPoint: viewPoint)
        case .textSelection, .highlight, .draw, .eraseInk: return nil
        }
    }

    // MARK: Objects

    /// The chosen tool, when it chooses objects on the page.
    var objectTool: (any MacPDFObjectTool)? {
        switch tool {
        case .textBox: textBoxes
        case .note: notes
        case .shapes: shapes
        case .sign: signatures
        case .pictures: pictures
        case .textSelection, .highlight, .draw, .eraseInk: nil
        }
    }

    /// The chosen tool, when text is typed in its objects.
    var textObjectTool: (any MacPDFTextObjectTool)? {
        switch tool {
        case .textBox: textBoxes
        case .note: notes
        case .textSelection, .highlight, .draw, .eraseInk, .shapes, .sign, .pictures: nil
        }
    }

    /// Puts a tool in hand and shows it in the row.
    func takeUp(_ newTool: PDFMarkupTool) {
        if newTool != tool { toolRequested?(newTool) }
    }

    func takeKeyboard() { (view as? GraphiteMacPDFView)?.takeKeyboard() }

    /// Another object is chosen, or the chosen one was moved, opened or deleted, not with the pointer.
    func selectionDidChange() {
        surface?.needsDisplay = true
        updateArrangeableSelection()
        accessibility?.objectsMayHaveChanged()
    }

    // MARK: Arrange

    /// Brings the selected picture, text box or shape forward or sends it back, for Tools › Arrange.
    func arrangeSelection(_ arrangement: PDFArrangement) {
        switch tool {
        case .textBox:
            do { try session?.arrangeSelectedTextBox(arrangement) } catch { session?.reportFailedChange(error) }
        case .shapes: shapes?.arrangeSelectedShape(arrangement)
        case .pictures: pictures?.arrangeSelection(arrangement)
        case .textSelection, .highlight, .draw, .eraseInk, .note, .sign: break
        }
        surface?.needsDisplay = true
        updateArrangeableSelection()
    }

    /// Ink to Front or Ink to Back for the page of the selected text box or shape, for Tools › Arrange.
    func arrangeInkOfSelectedPage(_ arrangement: PDFArrangement) {
        guard let page = selectedObjectPage else { return }
        do { try session?.arrangeInk(on: page, arrangement) } catch { session?.reportFailedChange(error) }
        surface?.needsDisplay = true
        updateArrangeableSelection()
    }

    /// The page of the selected text box or shape.
    private var selectedObjectPage: PDFPage? {
        switch tool {
        case .textBox: session?.textBoxActivity.selection?.page.page
        case .shapes: shapes?.selectedShapePage
        case .pictures: session?.selectedPicture?.page.page
        case .textSelection, .highlight, .draw, .eraseInk, .note, .sign: nil
        }
    }

    /// Tells the row what Tools › Arrange can do to the selection and to its page's ink.
    private func updateArrangeableSelection() {
        let arrangements: Set<PDFArrangement> = switch tool {
        case .textBox: session?.possibleArrangementsOfSelectedTextBox ?? []
        case .shapes: shapes?.possibleArrangementsOfSelectedShape ?? []
        case .pictures: pictures?.possibleArrangementsOfSelection ?? []
        case .textSelection, .highlight, .draw, .eraseInk, .note, .sign: []
        }
        let inkArrangements = selectedObjectPage.flatMap { page in session?.possibleInkArrangements(on: page) } ?? []
        toolbar?.selectedObjectChanged(arrangements: arrangements, inkArrangements: inkArrangements)
    }

    /// Places the signature chosen in the row's Sign menu, once the Sign tool is in use.
    private func placeChosenSignature() {
        guard tool == .sign, let signatures, let signature = toolbar?.takeSignatureToPlace() else { return }
        signatures.place(signature)
        surface?.needsDisplay = true
    }

    func drawOverlay(in surface: NSView, of pdfView: PDFView) {
        switch tool {
        case .draw: pointerInk?.drawStrokeUnderWay(in: surface, of: pdfView)
        case .textBox: textBoxes?.drawSelectionFrame(in: surface, of: pdfView)
        case .note: notes?.drawOverlay(in: surface, of: pdfView)
        case .shapes: shapes?.drawOverlay(in: surface, of: pdfView)
        case .sign: signatures?.drawSelectionFrame(in: surface, of: pdfView)
        case .pictures: pictures?.drawSelectionFrame(in: surface, of: pdfView)
        case .eraseInk, .textSelection, .highlight: break
        }
    }
}
#endif
