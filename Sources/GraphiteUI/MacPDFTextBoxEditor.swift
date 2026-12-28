/**
 * File: MacPDFTextBoxEditor.swift
 * -------------------------------
 * Layer: UI
 * Description: Typing in one text box over a Mac PDF view: a text view at the box's place, magnified with the page, whose
 *              text the document takes as the box when typing ends.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 28/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit
import GraphiteCore
import GraphiteApple

/// Types in one text box over a Mac PDF view, as `PDFTextBoxEditor` does on the iPad. The
/// text view sits in the view's scrolling document, so it scrolls with the page and PDFKit's
/// scroll view magnifies it with the page; every size is the box's times what that leaves of
/// the zoom (`textScale(in:)`), and the box grows downward as lines are added. The box's
/// own annotation is hidden meanwhile, so its text is not shown twice. Typing keeps its own
/// undo history; the PDF's history takes the box as one step when typing ends.
@MainActor
final class MacPDFTextBoxEditor: NSObject, NSTextViewDelegate {
    private let session: PDFSession
    private weak var pdfView: PDFView?
    let step: PDFTextBoxEditStep
    /// The box as typed so far.
    private(set) var box: PDFTextBox
    let textView: NSTextView = MacPDFTextBoxTextView(frame: .zero)
    private let typingUndoManager = UndoManager()
    /// The page typed on, to tell when another device's version of it took its place.
    private weak var typedPage: PDFPage?
    /// The annotation hidden while its box is typed in; nil for a new box.
    private var hiddenAnnotation: PDFAnnotation?
    /// What the text view's sizes are times the box's (`textScale(in:)`).
    private var scale: CGFloat = 1
    /// The looks new text takes where the box has none yet.
    private var typingLooks: PDFTextAttributes
    /// Told when the box changes size or looks, and when Escape ends typing.
    private weak var owner: MacPDFTextBoxTool?

    init(session: PDFSession, pdfView: PDFView, box: PDFTextBox, step: PDFTextBoxEditStep, typingLooks: PDFTextAttributes, owner: MacPDFTextBoxTool) {
        self.session = session
        self.pdfView = pdfView
        self.box = box
        self.step = step
        typedPage = step.page.page
        self.typingLooks = box.runs.last?.attributes ?? typingLooks
        self.owner = owner
        super.init()
        textView.delegate = self
        textView.isRichText = true
        showFill()
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = false
        textView.allowsUndo = true
        // The page is white paper in every appearance.
        textView.appearance = NSAppearance(named: .aqua)
        textView.insertionPointColor = .black
        textView.wantsLayer = true
        textView.layer?.borderColor = NSColor.controlAccentColor.cgColor
        textView.setAccessibilityLabel("Text box")
        // The text view tells its delegate of typing only: Undo and Redo change its text without `textDidChange`.
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(typingHistoryDidStep), name: name, object: typingUndoManager)
        }
    }

    // MARK: Showing

    /// Shows the text view over the box, with the caret at a point of the PDF view, or at the end of the text.
    func begin(caretAt viewPoint: CGPoint?) {
        guard let pdfView, let documentView = pdfView.documentView else { return }
        documentView.addSubview(textView)
        scale = Self.textScale(in: pdfView)
        showText()
        place()
        hideBoxAnnotation()
        pdfView.window?.makeFirstResponder(textView)
        if let viewPoint {
            let characterIndex = textView.characterIndexForInsertion(at: textView.convert(viewPoint, from: pdfView))
            textView.setSelectedRange(NSRange(location: min(characterIndex, textView.string.utf16.count), length: 0))
        } else {
            textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
        }
        session.registerPendingInkRecordWriter(for: self) { [weak self] in self?.commit(typingContinues: true) }
    }

    /// The part of the zoom the text has to take on itself. PDFKit's scroll view magnifies its document, and the text view in
    /// it: with the whole zoom in its font as well, text typed at 200% was four times its size on the page (HUNT-2101).
    private static func textScale(in pdfView: PDFView) -> CGFloat {
        let zoom = max(pdfView.scaleFactor, 0.01)
        guard let documentView = pdfView.documentView else { return zoom }
        let documentPointsPerViewPoint = abs(documentView.convert(NSSize(width: 1, height: 1), from: pdfView).width)
        return max(zoom * documentPointsPerViewPoint, 0.01)
    }

    private func showFill() {
        textView.drawsBackground = box.style.fillColor != nil
        textView.backgroundColor = box.style.fillColor.map { fill in NSColor(cgColor: PDFTextBoxLayout.cgColor(fill)) ?? .clear } ?? .clear
    }

    private func showText() {
        let selection = textView.selectedRange()
        textView.textStorage?.setAttributedString(PDFTextBoxTextConversion.attributedText(of: box.runs, style: box.style, scale: scale))
        textView.typingAttributes = PDFTextBoxTextConversion.textAttributes(of: typingLooks, style: box.style, scale: scale)
        let padding = CGFloat(box.style.padding) * scale
        textView.textContainerInset = NSSize(width: padding, height: padding)
        if NSMaxRange(selection) <= textView.string.utf16.count { textView.setSelectedRange(selection) }
    }

    /// Places the text view over the box as the PDF view shows it now; its text is set again when its scale changed.
    func place() {
        guard let pdfView, let documentView = pdfView.documentView, let page = step.page.page, page.document === session.document else { return }
        let currentScale = Self.textScale(in: pdfView)
        if abs(currentScale - scale) > 0.001 {
            scale = currentScale
            showText()
        }
        // As thin on the screen at every zoom.
        textView.layer?.borderWidth = scale / max(pdfView.scaleFactor, 0.01)
        let geometry = MacPDFTextBoxGeometry(box: box, page: page, pdfView: pdfView)
        textView.frame = documentView.convert(geometry.unrotatedFrame, from: pdfView)
        textView.textContainer?.containerSize = NSSize(width: textView.frame.width - 2 * textView.textContainerInset.width,
                                                       height: .greatestFiniteMagnitude)
        textView.frameCenterRotation = geometry.counterclockwiseDegrees
    }

    /// Goes on typing on the page that took the typed page's place, when another device wrote on it (`PDFSession.takePagesChanged`):
    /// what was typed from then on had nowhere to go, and was lost. False when the box or its page is gone.
    func followReplacedPage() -> Bool {
        guard let page = step.page.page, page.document === session.document else { return false }
        if page !== typedPage {
            typedPage = page
            guard let followed = session.textBoxOnReplacedPage(box, in: step) else { return false }
            if followed != box {
                if followed.plainText != box.plainText { typingUndoManager.removeAllActions() } // Its steps are of the former text.
                box = followed
                showFill()
                showText()
                place()
            }
            hideBoxAnnotation()
        }
        // With the PDF on both sides of a split its pages are shown again, in a new document view.
        if let documentView = pdfView?.documentView, textView.superview !== documentView {
            documentView.addSubview(textView)
            place()
            pdfView?.window?.makeFirstResponder(textView)
        }
        return true
    }

    /// Whether a point of the PDF view is on the text view, whose own clicks place the caret.
    func contains(viewPoint: CGPoint) -> Bool {
        guard let pdfView, textView.superview != nil else { return false }
        return textView.bounds.contains(textView.convert(viewPoint, from: pdfView))
    }

    // MARK: Typing

    func textDidChange(_ notification: Notification) {
        takeInText()
    }

    @objc private func typingHistoryDidStep() {
        takeInText()
    }

    /// Gives the box the text and looks the text view holds.
    private func takeInText() {
        guard let textStorage = textView.textStorage else { return }
        box.runs = PDFTextBoxTextConversion.runs(of: textStorage, scale: scale, typingDefaults: typingLooks)
        if PDFTextBoxTextConversion.holdsText(of: textStorage, setAtAnotherScaleThan: scale) { showText() }
        let fittedHeight = PDFTextBoxLayout(box: box).fittedHeight
        if abs(fittedHeight - box.height) > 0.01 {
            box.height = fittedHeight
            place()
        }
        owner?.editedBoxDidChange()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        owner?.editedBoxDidChange()
    }

    func undoManager(for view: NSTextView) -> UndoManager? { typingUndoManager }

    /// Escape ends typing and leaves the box selected, as Preview does.
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        owner?.endEditingLeavingBoxSelected()
        return true
    }

    /// The looks the row's text controls show: of the text at the caret or the start of the selection, or the typing looks.
    var currentLooks: PDFTextAttributes {
        guard let textStorage = textView.textStorage, textStorage.length > 0 else { return typingLooks }
        let location = textView.selectedRange().location
        let index = min(max(location == 0 ? 0 : location - 1, 0), textStorage.length - 1)
        return PDFTextBoxTextConversion.runs(of: textStorage.attributedSubstring(from: NSRange(location: index, length: 1)),
                                             scale: scale, typingDefaults: typingLooks).first?.attributes ?? typingLooks
    }

    /// Changes the looks of the selected text, or, with none selected, of the text typed next;
    /// a change of the box (alignment, fill, border) changes the whole box.
    func apply(_ change: PDFTextBoxFormatChange) {
        let selection = textView.selectedRange()
        let changedStyle = change.applied(to: box.style, textColor: currentLooks.color)
        if changedStyle != box.style {
            box.style = changedStyle
            showFill()
            showText()
        } else if selection.length > 0, let textStorage = textView.textStorage {
            let selected = textStorage.attributedSubstring(from: selection)
            let changedRuns = PDFTextBoxTextConversion.runs(of: selected, scale: scale, typingDefaults: typingLooks).map { run in
                PDFTextRun(text: run.text, attributes: change.applied(to: run.attributes))
            }
            textStorage.replaceCharacters(in: selection, with: PDFTextBoxTextConversion.attributedText(of: changedRuns, style: box.style, scale: scale))
            textView.setSelectedRange(selection)
        }
        typingLooks = change.applied(to: currentLooks)
        textView.typingAttributes = PDFTextBoxTextConversion.textAttributes(of: typingLooks, style: box.style, scale: scale)
        takeInText()
    }

    // MARK: Ending

    /// Gives the document the box as typed, as the one step of this typing.
    /// - Parameter typingContinues: For a save while typing pauses (`PDFSession.commitTextBox`).
    func commit(typingContinues: Bool = false) {
        do { try session.commitTextBox(box, in: step, typingContinues: typingContinues) }
        catch { session.reportFailedChange(error) }
        // The commit put a new annotation in the box's place, which shows under the text view.
        if typingContinues { hideBoxAnnotation() }
    }

    /// Commits the box, unless it is gone from its page, and takes the text view away.
    func end(keepingText: Bool = true) {
        if keepingText { commit() }
        session.unregisterPendingInkRecordWriter(for: self)
        showBoxAnnotation()
        textView.delegate = nil
        if pdfView?.window?.firstResponder === textView { pdfView?.window?.makeFirstResponder(pdfView) }
        textView.removeFromSuperview()
    }

    /// Hides the annotation that draws the box on the page: the box as the document has it, which may have no name yet
    /// (`PDFTextBoxSelection`). One its application hid stays as it is.
    private func hideBoxAnnotation() {
        let annotation = step.page.page.flatMap { page in step.after?.reference(onPageAt: 0).annotation(among: page.annotations) }
        guard annotation !== hiddenAnnotation else { return }
        showBoxAnnotation()
        guard let annotation, annotation.shouldDisplay else { return }
        annotation.setHiddenWhileTypedIn(true)
        hiddenAnnotation = annotation
    }

    private func showBoxAnnotation() {
        hiddenAnnotation?.setHiddenWhileTypedIn(false)
        hiddenAnnotation = nil
    }
}

/// Where a text box is in a Mac PDF view: the rectangle it covers before it is turned,
/// about its middle, and its turn on screen, which is the box's own on a page shown turned
/// by quarter turns, as `PDFTextBoxSelectionFrame.geometry` finds it on the iPad.
struct MacPDFTextBoxGeometry {
    let unrotatedFrame: CGRect
    /// Clockwise on screen, in radians.
    let clockwiseRotation: CGFloat

    @MainActor
    init(box: PDFTextBox, page: PDFPage, pdfView: PDFView) {
        let scale = pdfView.scaleFactor
        let middle = pdfView.convert(box.middle, from: page)
        let size = CGSize(width: CGFloat(box.width) * scale, height: CGFloat(box.height) * scale)
        let quarterTurns = ((page.rotation / 90) % 4 + 4) % 4
        unrotatedFrame = CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
        clockwiseRotation = CGFloat(box.rotationRadians) + CGFloat(quarterTurns) * .pi / 2
    }

    /// The turn as AppKit's views take it, counterclockwise in degrees, nearest whole turn as 0.
    var counterclockwiseDegrees: CGFloat {
        let degrees = -clockwiseRotation * 180 / .pi
        let remainder = degrees.truncatingRemainder(dividingBy: 360)
        return abs(remainder) < 0.01 || abs(abs(remainder) - 360) < 0.01 ? 0 : remainder
    }

    /// The middles of the box's sides along its text, turned with it, in the PDF view's coordinates.
    var handleCenters: (leading: CGPoint, trailing: CGPoint) {
        let middle = CGPoint(x: unrotatedFrame.midX, y: unrotatedFrame.midY)
        // The view's coordinates rise upward, so a clockwise turn on screen is a negative angle in them.
        let angle = -clockwiseRotation
        let halfWidth = unrotatedFrame.width / 2
        let along = CGVector(dx: cos(angle) * halfWidth, dy: sin(angle) * halfWidth)
        return (CGPoint(x: middle.x - along.dx, y: middle.y - along.dy), CGPoint(x: middle.x + along.dx, y: middle.y + along.dy))
    }
}

/// Starts the text exactly at the box's padding. AppKit takes the padding down to whole points, and in the page's points,
/// magnified with the page, the text jumped by up to one when typing ended.
private final class MacPDFTextBoxTextView: NSTextView {
    override var textContainerOrigin: NSPoint { NSPoint(x: textContainerInset.width, y: textContainerInset.height) }
}
#endif
