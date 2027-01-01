/**
 * File: PDFDoubleTapZoom.swift
 * ----------------------------
 * Layer: UI
 * Description: A finger's double tap on the pages of a PDF goes to the zoom saved for writing, and back to fitting the
 *              width.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 01/01/2027
 */

#if canImport(UIKit)
import UIKit
import PDFKit

/// What a double tap on the pages does. PDFKit has one of its own, which zooms in by about two thirds and back out.
enum PDFDoubleTapAction: Equatable {
    /// Goes between the zoom saved for writing and fitting the width.
    case goBetweenZooms
    /// Nothing: the taps are dots, or the zoom is locked.
    case keepZoom
    /// What PDFKit does: its zoom, or selecting a word.
    case leaveToPDFKit

    /// - Parameters:
    ///   - drawsDots: Whether the taps are ink: the Pencil's while writing, and a finger's that draws.
    ///   - isTaken: Whether what is tapped answers taps itself, as a picture, a mark or, while reading, a word. Asked only when
    ///     the taps are not ink, as it reads the page's objects.
    static func of(drawsDots: Bool, isTaken: @autoclosure () -> Bool, locksZoom: Bool, hasWritingZoom: Bool) -> PDFDoubleTapAction {
        if drawsDots { return .keepZoom }
        if isTaken() { return locksZoom ? .keepZoom : .leaveToPDFKit }
        if hasWritingZoom { return .goBetweenZooms }
        return locksZoom ? .keepZoom : .leaveToPDFKit
    }
}

/// Takes the double taps on the pages that are not PDFKit's: goes between the two zooms a person comes back to, around the
/// point tapped, and keeps two quick dots of the Pencil from zooming the page they were written on.
@MainActor
final class PDFDoubleTapZoom: NSObject, UIGestureRecognizerDelegate {
    let recognizer = UITapGestureRecognizer()
    private weak var pdfView: GraphitePDFDisplayView?
    private let action: (UITouch, CGPoint) -> PDFDoubleTapAction
    /// What the double tap under way does, as its first touch said.
    private var actionUnderWay = PDFDoubleTapAction.leaveToPDFKit
    /// PDFKit's double taps, which wait until this one has failed. Held weakly: one made later at a freed one's address waits too.
    private let waitingRecognizers = NSHashTable<UIGestureRecognizer>.weakObjects()

    /// - Parameter action: What a double tap beginning with a touch at a point of the view does.
    init(pdfView: GraphitePDFDisplayView, action: @escaping (UITouch, CGPoint) -> PDFDoubleTapAction) {
        self.pdfView = pdfView
        self.action = action
        super.init()
        recognizer.numberOfTapsRequired = 2
        recognizer.allowedTouchTypes = [UITouch.TouchType.direct, .pencil].map { touchType in NSNumber(value: touchType.rawValue) }
        // The dots of a double tap are drawn: the touches go on to the canvas as they come.
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        recognizer.addTarget(self, action: #selector(handleDoubleTap(_:)))
        pdfView.addGestureRecognizer(recognizer)
    }

    /// Makes PDFKit's own double taps among `recognizers` wait for this one, each once.
    func comeBefore(_ recognizers: [UIGestureRecognizer]) {
        for case let doubleTap as UITapGestureRecognizer in recognizers
        where doubleTap !== recognizer && doubleTap.numberOfTapsRequired > 1 && !waitingRecognizers.contains(doubleTap) {
            doubleTap.require(toFail: recognizer)
            waitingRecognizers.add(doubleTap)
        }
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, actionUnderWay == .goBetweenZooms, let pdfView else { return }
        pdfView.goBetweenWritingZoomAndFitWidth(around: recognizer.location(in: pdfView))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let pdfView, !FloatingSelectionToolbar.contains(touch.view) else { return false }
        actionUnderWay = action(touch, touch.location(in: pdfView))
        return actionUnderWay != .leaveToPDFKit
    }

    /// Taps never hold back scrolling or drawing, nor the taps of the pages.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}

extension GraphitePDFDisplayView {
    /// Shows the zoom saved for writing, or fits the width when that zoom is the one shown, and keeps the point tapped
    /// under the finger as far as the pages reach.
    func goBetweenWritingZoomAndFitWidth(around viewPoint: CGPoint, writingZoom: PDFWritingZoom = PDFWritingZoom()) {
        guard let scale = writingZoom.scale, let page = page(for: viewPoint, nearest: true) else { return }
        let pagePoint = convert(viewPoint, to: page)
        // The limits keep a saved zoom that this PDF cannot take at the nearest it can.
        let shownWritingScale = min(max(scale, minScaleFactor), maxScaleFactor)
        PDFViewZoom(scaleFactor: scale, fitsWidth: PDFWritingZoom.isSameZoom(scaleFactor, shownWritingScale)).apply(to: self)
        layoutIfNeeded()
        if let scrollView = pagesScrollView {
            let movedPoint = convert(pagePoint, from: page)
            let offset = CGPoint(x: scrollView.contentOffset.x + movedPoint.x - viewPoint.x, y: scrollView.contentOffset.y + movedPoint.y - viewPoint.y)
            scrollView.setContentOffset(scrollView.reachableOffset(offset), animated: false)
        }
        zoomPercentage.show()
    }
}
#endif
