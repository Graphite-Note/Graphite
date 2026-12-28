/**
 * File: PDFLiveViewDrag.swift
 * ---------------------------
 * Layer: UI
 * Description: Dragging selected text or an area marked with the lasso out of a PDF: a note takes it as a live view, an
 *              embed of that part of the page, and other apps take the text or a picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 27/12/2026
 */

import Foundation
import GraphiteCore

/// The workspace's part in live views of a PDF: embeds that show a part of a page as it is now, its ink included.
struct PDFLiveViewActions {
    /// The embed of a place, as the vault writes links: `![[Paper.pdf#page=3&rect=72,520,300,540]]`.
    let embed: @MainActor (PDFLinkPlace) async -> String
    /// Puts the embed in the note open on the other side; nil without one.
    let addToNote: ((PDFLinkPlace) -> Void)?
    let noteName: String?
}

#if canImport(UIKit)
import UIKit
import PDFKit
import UniformTypeIdentifiers
import GraphiteApple

extension PDFLiveViewActions {
    /// The menu item for a part of a page: into the note beside the PDF, or, without one, to the pasteboard, where the
    /// part is also a picture, for a page of a PDF or a drawing, which hold no live views.
    @MainActor func menuElement(for place: PDFLinkPlace, picture: @escaping @MainActor () -> UIImage?) -> UIAction {
        if let addToNote, let noteName {
            return UIAction(title: "Add Live View to “\(noteName)”", image: UIImage(systemName: "rectangle.badge.plus")) { _ in addToNote(place) }
        }
        return UIAction(title: "Copy Live View", image: UIImage(systemName: "rectangle.on.rectangle")) { _ in
            // Drawn now: the marked area can be gone once the embed is written.
            let pictureOfPlace = picture()
            Task { LassoPasteboard.copyLiveView(await embed(place), picture: pictureOfPlace) }
        }
    }
}

/// What a drag out of a PDF carries for Graphite's own notes (`UIDragItem.localObject`).
@MainActor
final class DraggedPDFPlace {
    let place: PDFLinkPlace
    let actions: PDFLiveViewActions
    /// The view it came from, which does not take its own area back as a picture.
    private(set) weak var sourceView: PDFView?
    /// The part as a picture, for a page of another PDF.
    let picture: @MainActor () -> UIImage?

    init(place: PDFLinkPlace, actions: PDFLiveViewActions, sourceView: PDFView, picture: @escaping @MainActor () -> UIImage? = { nil }) {
        self.place = place
        self.actions = actions
        self.sourceView = sourceView
        self.picture = picture
    }

    /// The places a drag carries, when it began in this app.
    static func places(in session: any UIDropSession) -> [DraggedPDFPlace] {
        session.items.compactMap { item in item.localObject as? DraggedPDFPlace }
    }
}

/// A part of a page under a finger that can be dragged out.
struct PDFDraggablePart {
    let place: PDFLinkPlace
    /// The part in the PDF view, lifted as the drag's picture.
    let frame: CGRect
    /// What other apps take: the text selected, or the area as a picture.
    let itemProvider: NSItemProvider
}

/// The drags of a PDF pane's view. A long press on what is selected lifts it; anywhere else the view's own gestures go on.
@MainActor
final class PDFLiveViewDrag: NSObject, UIDragInteractionDelegate {
    private weak var pdfView: PDFView?
    private(set) var interaction: UIDragInteraction?
    /// PDFKit's own drag of selected text, off while this one is on: with both, each lifted the text, neither was carried
    /// away and the lifted picture stayed on the page (2026-12-24).
    private var replacedInteractions: [UIDragInteraction] = []
    /// Nil where nothing is dragged out, as in a PDF embedded in a note.
    var actions: PDFLiveViewActions?
    /// The marked area at a point of the view, from the canvas that shows it.
    private let markedArea: (CGPoint) -> PDFDraggablePart?
    /// The picture of a place, its ink included, from the canvas of its page.
    private let pictureOfPlace: (PDFLinkPlace) -> UIImage?
    /// The part lifted, from the touch that found it to the end of the drag.
    private var lifted: PDFDraggablePart?
    /// How far beside selected text a finger still holds it, in the view's points.
    private static let textReach: CGFloat = 8
    /// How much of each end of the selected text is left to the handles that change the selection, and at most how much of its width.
    private static let handleReach: CGFloat = 20
    private static let handleShare: CGFloat = 1.0 / 3
    /// Keeps the handles of the selected text out of a touch on its middle: they reach over all of a short word and took the
    /// touch first, so a drag changed the selection instead of carrying the text (2026-12-24).
    let handleGuard = SelectionHandleGuard()

    init(pdfView: PDFView, markedArea: @escaping (CGPoint) -> PDFDraggablePart?, pictureOfPlace: @escaping (PDFLinkPlace) -> UIImage? = { _ in nil }) {
        self.pdfView = pdfView
        self.markedArea = markedArea
        self.pictureOfPlace = pictureOfPlace
        super.init()
        replacedInteractions = pdfView.interactions.compactMap { interaction in interaction as? UIDragInteraction }.filter(\.isEnabled)
        for replacedInteraction in replacedInteractions { replacedInteraction.isEnabled = false }
        let interaction = UIDragInteraction(delegate: self)
        interaction.isEnabled = true // Off by itself on an iPhone.
        pdfView.addInteraction(interaction)
        self.interaction = interaction
        handleGuard.delegate = self
        pdfView.addGestureRecognizer(handleGuard)
    }

    func stop() {
        if let interaction { pdfView?.removeInteraction(interaction) }
        interaction = nil
        pdfView?.removeGestureRecognizer(handleGuard)
        handleGuard.letHandlesGo()
        for replacedInteraction in replacedInteractions { replacedInteraction.isEnabled = true }
        replacedInteractions = []
    }

    /// What a long press at a point of the view would lift: the marked area there, or the selected text.
    func part(at viewPoint: CGPoint) -> PDFDraggablePart? {
        guard actions != nil else { return nil }
        return markedArea(viewPoint) ?? selectedText(at: viewPoint)
    }

    /// Whether the point is on selected text that can be dragged, so a long press there selects no other word.
    func isOnSelectedText(_ viewPoint: CGPoint) -> Bool {
        actions != nil && selectedText(at: viewPoint) != nil
    }

    private func selectedText(at viewPoint: CGPoint) -> PDFDraggablePart? {
        guard let pdfView, let document = pdfView.document, let selection = pdfView.currentSelection,
              let page = pdfView.page(for: viewPoint, nearest: false), selection.pages.contains(page) else { return nil }
        let lines = selection.selectionsByLine()
        let isOnText = lines.enumerated().contains { index, line in
            guard line.pages.contains(page) else { return false }
            let bounds = pdfView.convert(line.bounds(for: page), from: page)
            // The first and the last line end at a handle, on either side: text can run from the right.
            let hasHandle = index == 0 || index == lines.count - 1
            let horizontalInset = hasHandle ? min(Self.handleReach, bounds.width * Self.handleShare) : -Self.textReach
            return bounds.insetBy(dx: horizontalInset, dy: -Self.textReach).contains(viewPoint)
        }
        guard isOnText, let linkedText = PDFLinkedText(selection: selection, in: document), let place = linkedText.place,
              let firstPage = document.page(at: linkedText.pageIndex) else { return nil }
        return PDFDraggablePart(place: place, frame: pdfView.convert(linkedText.region, from: firstPage),
                                itemProvider: NSItemProvider(object: linkedText.text as NSString))
    }

    // MARK: UIDragInteractionDelegate

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
        guard let pdfView, let actions, let part = part(at: session.location(in: pdfView)) else { return [] }
        lifted = part
        let item = UIDragItem(itemProvider: part.itemProvider)
        item.localObject = DraggedPDFPlace(place: part.place, actions: actions, sourceView: pdfView,
                                           picture: { [pictureOfPlace] in pictureOfPlace(part.place) })
        return [item]
    }

    /// The part alone lifts, not the whole view.
    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: any UIDragSession) -> UITargetedDragPreview? {
        guard let pdfView, let lifted, pdfView.window != nil else { return nil }
        let frame = lifted.frame.intersection(pdfView.bounds)
        guard frame.width > 0, frame.height > 0,
              let picture = pdfView.resizableSnapshotView(from: frame, afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
        let parameters = UIDragPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: picture.bounds, cornerRadius: 6)
        return UITargetedDragPreview(view: picture, parameters: parameters,
                                     target: UIDragPreviewTarget(container: pdfView, center: CGPoint(x: frame.midX, y: frame.midY)))
    }

    func dragInteraction(_ interaction: UIDragInteraction, session: any UIDragSession, didEndWith operation: UIDropOperation) {
        lifted = nil
    }
}

extension PDFLiveViewDrag: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let pdfView, let pages = pdfView.documentView, isOnSelectedText(touch.location(in: pdfView)) else { return false }
        // Here and not as the touch begins: the handles take a touch as soon as they get it.
        handleGuard.holdHandles(of: pages)
        return true
    }
}

/// Recognizes nothing: it turns the gesture of the selection's handles off for as long as a touch lasts.
final class SelectionHandleGuard: UIGestureRecognizer {
    /// The name UIKit gives the gesture. Were it to change, a short word would be dragged by its handles again, and nothing else.
    static let handleGestureName = "UITextInteractionNameRangeAdjustment"
    private weak var heldGesture: UIGestureRecognizer?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    /// The handles' gesture of PDFKit's pages, made once text is selected.
    static func handleGesture(of pages: UIView) -> UIGestureRecognizer? {
        pages.gestureRecognizers?.first { gesture in gesture.name == handleGestureName && gesture.delegate is UITextInteraction }
    }

    func holdHandles(of pages: UIView) {
        guard heldGesture == nil, let gesture = Self.handleGesture(of: pages), gesture.isEnabled else { return }
        gesture.isEnabled = false
        heldGesture = gesture
    }

    func letHandlesGo() {
        heldGesture?.isEnabled = true
        heldGesture = nil
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if numberOfTouches <= touches.count { state = .failed }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if numberOfTouches <= touches.count { state = .failed }
    }

    override func reset() {
        super.reset()
        letHandlesGo()
    }
}

extension PDFPageCanvasView {
    /// The area the lasso marked on this page, when a point of the PDF view is in it.
    func markedArea(at viewPoint: CGPoint, in pdfView: PDFView) -> PDFDraggablePart? {
        guard hasInkSelection, inkSelection.isShowingLassoedArea, let region = inkSelection.captureRegion, let place = linkPlace(ofDrawing: region),
              let page, let pageRegion = place.region else { return nil }
        let frame = pdfView.convert(pageRegion, from: page)
        guard frame.contains(viewPoint) else { return nil }
        let provider = NSItemProvider()
        provider.suggestedName = lassoCaptureName
        // Drawn only for an app that takes it; Graphite's notes take the place.
        provider.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { [weak self] completion in
            Task { @MainActor in completion(self?.inkSelection.captureImage()?.pngData(), nil) }
            return nil
        }
        return PDFDraggablePart(place: place, frame: frame, itemProvider: provider)
    }

    /// A rectangle of the drawing's coordinates as a place of the PDF.
    private func linkPlace(ofDrawing region: CGRect) -> PDFLinkPlace? {
        guard let page, let document = page.document, let coordinates = pageCoordinates else { return nil }
        let pageIndex = document.index(for: page)
        guard pageIndex != NSNotFound else { return nil }
        return PDFLinkPlace(pageNumber: pageIndex + 1, region: pageRectangle(fromDrawing: region, coordinates: coordinates))
    }

    func lassoLiveViewElement(of region: CGRect) -> UIAction? {
        guard let actions = annotationCoordinator?.linkActions?.liveView, let place = linkPlace(ofDrawing: region) else { return nil }
        return actions.menuElement(for: place) { [weak self] in self?.picture(of: place) }
    }

    /// A part of this page as a picture, its ink included; nil for a place without a region.
    func picture(of place: PDFLinkPlace) -> UIImage? {
        guard let region = place.region, let coordinates = pageCoordinates else { return nil }
        let corner = coordinates.overlayPoint(fromPDF: CGPoint(x: region.minX, y: region.minY))
        let oppositeCorner = coordinates.overlayPoint(fromPDF: CGPoint(x: region.maxX, y: region.maxY))
        let drawingRegion = CGRect(x: min(corner.x, oppositeCorner.x), y: min(corner.y, oppositeCorner.y),
                                   width: abs(corner.x - oppositeCorner.x), height: abs(corner.y - oppositeCorner.y))
        return LassoAreaCapture.image(of: drawingRegion, drawing: drawing, content: self, screenPixelsPerPoint: LassoAreaCapture.preferredPixelsPerPoint)
    }
}
#endif
