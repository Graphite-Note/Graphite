/**
 * File: PDFAnnotationCoordinatorPaste.swift
 * -----------------------------------------
 * Layer: UI
 * Description: Offers to paste what was copied in Graphite where a finger taps a page, and draws a part of a page for
 *              the pasteboard or a drag.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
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

    /// Offers to paste once the tap turns out not to be the first of two, which zoom (`PDFDoubleTapZoom`). Only the menu
    /// waits: the page's drawing waits for the tap's recognizer, so a stroke right after a tap would be lost if that waited.
    func offerPasteUnlessTappedAgain(at viewPoint: CGPoint) {
        guard !followsWaitingPasteOffer else { return }
        let timer = Timer(timeInterval: PasteOffers.secondTapWait, target: self, selector: #selector(noSecondTapCame(_:)),
                          userInfo: NSValue(cgPoint: viewPoint), repeats: false)
        waitingPasteOffer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func noSecondTapCame(_ timer: Timer) {
        waitingPasteOffer = nil
        guard let viewPoint = (timer.userInfo as? NSValue)?.cgPointValue, offersPaste(at: viewPoint) else { return }
        offerPaste(at: viewPoint)
    }

    /// Takes back an offer whose menu has not opened yet, and tells whether there was one.
    @discardableResult
    func withdrawWaitingPasteOffer() -> Bool {
        guard let waitingPasteOffer else { return false }
        waitingPasteOffer.invalidate()
        self.waitingPasteOffer = nil
        return true
    }

    private func offerPaste(at viewPoint: CGPoint) {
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
