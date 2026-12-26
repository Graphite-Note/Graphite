/**
 * File: PDFZoomPercentage.swift
 * -----------------------------
 * Layer: UI
 * Description: How far the pages of a PDF are zoomed, in percent, shown over them while a pinch or a command changes it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// "142%", at the top of the pages, during a pinch and for a moment after it: the number to line pages up by before the
/// zoom is saved for writing (issue #403). A window that changes width zooms the pages too, and shows nothing.
@MainActor
final class PDFZoomPercentage: NSObject {
    /// How long the percentage stays once the zoom has stopped changing.
    static let lingering = Duration.milliseconds(900)
    /// How much a pinch has changed the zoom, as a fraction, before it shows.
    private static let smallestChangeShown: CGFloat = 0.02

    private weak var pdfView: GraphitePDFDisplayView?
    private let hint = PDFCapsuleHint()
    private var hiding: Task<Void, Never>?
    /// The pages' zoom as the pinch began.
    private var scaleAtBeginning: CGFloat = 1
    var clock: any ApplicationClock = LiveApplicationClock()

    init(pdfView: GraphitePDFDisplayView) {
        self.pdfView = pdfView
        hint.symbolView.image = UIImage(systemName: "plus.magnifyingglass")
        // The digits keep their places while the number runs.
        hint.label.font = UIFontMetrics(forTextStyle: .callout).scaledFont(for: .monospacedDigitSystemFont(ofSize: 16, weight: .medium))
    }

    /// The text shown now; nil while nothing is.
    var shownTitle: String? { hint.superview == nil ? nil : hint.title }

    /// Shows the percentage while fingers pinch the pages. PDFKit does not tell of each step of a pinch
    /// (`PDFViewScaleChanged`), so the pinch itself is followed.
    func follow(_ pinchRecognizer: UIPinchGestureRecognizer?) {
        pinchRecognizer?.addTarget(self, action: #selector(pagesWerePinched(_:)))
    }

    @objc private func pagesWerePinched(_ recognizer: UIPinchGestureRecognizer) {
        guard let scale = pdfView?.scaleFactor else { return }
        switch recognizer.state {
        case .began: scaleAtBeginning = scale
        case .changed, .ended:
            // Two fingers that scroll are taken for a pinch too, and hardly change the zoom.
            guard shownTitle != nil || abs(scale / scaleAtBeginning - 1) > Self.smallestChangeShown else { return }
            show()
        default: break
        }
    }

    /// Shows the zoom as it is now, and hides it after a moment.
    func show() {
        guard let pdfView, pdfView.bounds.width > 0 else { return }
        hiding?.cancel()
        let title = PDFWritingZoom.title(of: pdfView.scaleFactor)
        let isNew = hint.superview !== pdfView
        if isNew { pdfView.addSubview(hint) }
        if isNew || hint.title != title {
            hint.label.text = title
            let size = hint.fittingSize
            hint.place(at: CGPoint(x: pdfView.bounds.midX, y: pdfView.bounds.minY + pdfView.safeAreaInsets.top + 12 + size.height / 2), size: size)
        }
        hint.alpha = 1
        hiding = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.lingering) } catch { return } // The zoom changed again.
            self?.hint.removeFromSuperview()
        }
    }
}
#endif
