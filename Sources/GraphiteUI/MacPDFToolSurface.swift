/**
 * File: MacPDFToolSurface.swift
 * -----------------------------
 * Layer: UI
 * Description: The transparent view over a Mac PDF view that takes the pointer's presses on pages while a page tool
 *              of the markup row (Draw, Eraser, Text Box) is chosen, and draws the stroke under way and the frame of
 *              the selected text box.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit

/// A press on an object or its handle, which moves or resizes it only once the pointer has gone far enough to be a drag:
/// a click a little off a handle's middle must not resize it by that little.
struct MacPDFPressMovement {
    private let start: CGPoint
    private(set) var isDrag = false
    private static let shortestDragPoints: CGFloat = 3

    init(start: CGPoint) {
        self.start = start
    }

    /// Takes the pointer's place in the view; returns whether the press is a drag by now.
    mutating func isDrag(at viewPoint: CGPoint) -> Bool {
        if hypot(viewPoint.x - start.x, viewPoint.y - start.y) >= Self.shortestDragPoints { isDrag = true }
        return isDrag
    }
}

/// The view over a Mac PDF view that the page tools draw and type through. It covers the
/// PDF view and answers a press only where the chosen tool takes it (on a page, away from a
/// text box being typed in), so scrolling, zooming and everything else reach PDFKit.
final class MacPDFToolSurface: NSView {
    private weak var tools: MacPDFPageTools?

    init(tools: MacPDFPageTools, frame: NSRect) {
        self.tools = tools
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        // A selected object reaching past the shown part of the page draws its frame and handles only over the page:
        // since macOS 14 a view draws outside its bounds by default, and a picture's handles were drawn over the markup
        // row above the PDF (seen in the running app, 2026-11-16).
        clipsToBounds = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        let center = NotificationCenter.default
        center.removeObserver(self)
        guard let pdfView = superview as? PDFView else { return }
        center.addObserver(self, selector: #selector(viewChangedPlace), name: .PDFViewScaleChanged, object: pdfView)
        guard let clipView = pdfView.documentView?.enclosingScrollView?.contentView else { return }
        clipView.postsBoundsChangedNotifications = true
        center.addObserver(self, selector: #selector(viewChangedPlace), name: NSView.boundsDidChangeNotification, object: clipView)
    }

    @objc private func viewChangedPlace() { tools?.viewChangedPlace() }

    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// `point` is in the PDF view's coordinates, the surface's superview, which it covers.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let tools, tools.takesPress(atViewPoint: point) else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) { tools?.mouseDown(event) }
    override func mouseDragged(with event: NSEvent) { tools?.mouseDragged(event) }
    override func mouseUp(with event: NSEvent) { tools?.mouseUp(event) }
    override func menu(for event: NSEvent) -> NSMenu? { tools?.menu(for: event) }

    // The surface takes presses, not scrolling or zooming: those go on to the PDF view's
    // own scroll view and magnification, as when no tool is chosen.
    override func scrollWheel(with event: NSEvent) {
        guard let scrollView = (superview as? PDFView)?.documentView?.enclosingScrollView else { return super.scrollWheel(with: event) }
        scrollView.scrollWheel(with: event)
    }

    override func magnify(with event: NSEvent) {
        if let pdfView = superview as? PDFView { pdfView.magnify(with: event) } else { super.magnify(with: event) }
    }

    /// The objects of the visible pages, which VoiceOver finds as the PDF view's own: the surface is no element itself.
    override func accessibilityChildren() -> [Any]? { tools?.accessibility?.currentElements() ?? [] }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { updateCursor(for: event) }
    override func mouseMoved(with event: NSEvent) { updateCursor(for: event) }

    private func updateCursor(for event: NSEvent) {
        guard let tools, let superview else { return }
        let point = superview.convert(event.locationInWindow, from: nil)
        guard let cursor = tools.cursor(atViewPoint: point) else { return }
        cursor.set()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let tools, let pdfView = superview as? PDFView else { return }
        tools.drawOverlay(in: self, of: pdfView)
    }
}
#endif
