/**
 * File: PDFLiveViewDrag.swift
 * ---------------------------
 * Layer: UI
 * Description: Dragging selected text or an area marked with the lasso out of a PDF: a note takes it as a live view, an
 *              embed of that part of the page, and other apps take the text or a picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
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
    /// The menu item for a part of a page: into the note beside the PDF, or, without one, to the pasteboard.
    @MainActor func menuElement(for place: PDFLinkPlace) -> UIAction {
        if let addToNote, let noteName {
            return UIAction(title: "Add Live View to “\(noteName)”", image: UIImage(systemName: "rectangle.badge.plus")) { _ in addToNote(place) }
        }
        return UIAction(title: "Copy Live View", image: UIImage(systemName: "rectangle.on.rectangle")) { _ in
            Task { Pasteboard.copy(await embed(place)) }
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

    init(place: PDFLinkPlace, actions: PDFLiveViewActions, sourceView: PDFView) {
        self.place = place
        self.actions = actions
        self.sourceView = sourceView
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
    /// The part lifted, from the touch that found it to the end of the drag.
    private var lifted: PDFDraggablePart?
    /// How far beside selected text a finger still holds it, in the view's points.
    private static let textReach: CGFloat = 8

    init(pdfView: PDFView, markedArea: @escaping (CGPoint) -> PDFDraggablePart?) {
        self.pdfView = pdfView
        self.markedArea = markedArea
        super.init()
        replacedInteractions = pdfView.interactions.compactMap { interaction in interaction as? UIDragInteraction }.filter(\.isEnabled)
        for replacedInteraction in replacedInteractions { replacedInteraction.isEnabled = false }
        let interaction = UIDragInteraction(delegate: self)
        interaction.isEnabled = true // Off by itself on an iPhone.
        pdfView.addInteraction(interaction)
        self.interaction = interaction
    }

    func stop() {
        if let interaction { pdfView?.removeInteraction(interaction) }
        interaction = nil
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
        let isOnText = selection.selectionsByLine().contains { line in
            line.pages.contains(page)
                && pdfView.convert(line.bounds(for: page), from: page).insetBy(dx: -Self.textReach, dy: -Self.textReach).contains(viewPoint)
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
        item.localObject = DraggedPDFPlace(place: part.place, actions: actions, sourceView: pdfView)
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
        return actions.menuElement(for: place)
    }
}
#endif
