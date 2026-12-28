/**
 * File: PDFAnnotationCoordinatorPaste.swift
 * -----------------------------------------
 * Layer: UI
 * Description: Offers to paste what was copied in Graphite where a finger taps a page, and draws a part of a page for
 *              the pasteboard or a drag.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */
#if os(iOS)
import UIKit
import PDFKit
import GraphiteCore

extension PDFAnnotationCoordinator {
    static let pasteMenuIdentifier = "GraphitePaste" as NSString

    /// Whether a finger's tap here offers to paste: something copied in Graphite waits to be pasted, nothing is selected
    /// that the tap would let go of, and the tap draws nothing.
    func offersPaste(at viewPoint: CGPoint) -> Bool {
        guard input.isEnabled, !input.drawsWithFinger, !placesTextBoxes, let pdfView, pdfView.currentSelection == nil,
              session.selectedPicture == nil, session.textBoxActivity == .idle,
              pasteOffers.canOffer(changeCount: LassoPasteboard.pasteboard.changeCount), LassoPasteboard.holdsCopyMadeHere else { return false }
        return shownCanvas(at: viewPoint, in: pdfView) != nil
    }

    func offerPaste(at viewPoint: CGPoint) {
        pasteOffers.wasOffered(changeCount: LassoPasteboard.pasteboard.changeCount)
        editMenuInteraction?.presentEditMenu(with: UIEditMenuConfiguration(identifier: Self.pasteMenuIdentifier, sourcePoint: viewPoint))
    }

    func pasteMenu(at viewPoint: CGPoint) -> UIMenu {
        UIMenu(children: [UIAction(title: "Paste", image: UIImage(systemName: "doc.on.clipboard")) { [weak self] _ in
            guard let self, let pdfView, let canvas = shownCanvas(at: viewPoint, in: pdfView) else { return }
            beginInteraction?()
            pasteOffers.wasPasted(changeCount: LassoPasteboard.pasteboard.changeCount)
            canvas.inkSelection.paste(at: canvas.convert(viewPoint, from: pdfView))
        }])
    }

    /// A part of a page as a picture, from the canvas that shows the page.
    func picture(of place: PDFLinkPlace) -> UIImage? {
        guard let page = session.document.page(at: place.pageNumber - 1) else { return nil }
        return canvasesByPage[ObjectIdentifier(page)]?.picture(of: place)
    }
}
#endif
