/**
 * File: PDFWritingZoom.swift
 * --------------------------
 * Layer: UI
 * Description: A zoom saved for writing on PDFs, to come back to the same size every time, and the Zoom menu that saves
 *              and shows it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 26/12/2026
 */

import SwiftUI
import PDFKit

/// The zoom a person writes at, kept on each device: the scale of the page on the screen, so a line written is as large
/// on every PDF and in every width of the window.
struct PDFWritingZoom {
    static let scaleKey = "GraphitePDFWritingZoom"
    static let showsWhenWritingStartsKey = "GraphitePDFShowsWritingZoomWhenWritingStarts"

    /// Two zooms this near, as a fraction, show as the same percentage.
    private static let sameZoomTolerance: CGFloat = 0.004

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The saved scale, in points of the screen for a point of the page; nil before one is saved.
    var scale: CGFloat? { Self.validScale(defaults.double(forKey: Self.scaleKey)) }

    /// A stored number that is a zoom; `AppStorage` and an unset preference give 0 for none.
    static func validScale(_ storedScale: Double) -> CGFloat? {
        storedScale.isFinite && storedScale > 0 ? CGFloat(storedScale) : nil
    }

    func save(_ scale: CGFloat) {
        guard let validScale = Self.validScale(Double(scale)) else { return }
        defaults.set(Double(validScale), forKey: Self.scaleKey)
    }

    /// Whether pages shown at `shownScale` are at the saved zoom.
    func isShown(at shownScale: CGFloat) -> Bool {
        scale.map { scale in Self.isSameZoom(shownScale, scale) } ?? false
    }

    static func isSameZoom(_ scale: CGFloat, _ otherScale: CGFloat) -> Bool {
        otherScale > 0 && abs(scale / otherScale - 1) <= sameZoomTolerance
    }

    /// Whether the Write button also shows the saved zoom.
    var showsWhenWritingStarts: Bool { defaults.bool(forKey: Self.showsWhenWritingStartsKey) && scale != nil }

    /// "150%".
    static func title(of scale: CGFloat) -> String {
        Double(scale).formatted(.percent.precision(.fractionLength(0)))
    }
}

#if canImport(UIKit)
extension GraphitePDFDisplayView {
    /// Shows the zoom saved for writing, around the middle of the view; nothing before one is saved.
    func showWritingZoom(_ writingZoom: PDFWritingZoom = PDFWritingZoom()) {
        guard let scale = writingZoom.scale else { return }
        PDFViewZoom(scaleFactor: scale, fitsWidth: false).apply(to: self)
        zoomPercentage.show()
    }

    /// Fits the pages to the width.
    func fitWidth() {
        autoScales = true
        zoomPercentage.show()
    }
}

extension PDFSession {
    /// Writing was started with the Write button or a tool: the pages take the zoom saved for writing when that is
    /// wanted. A Pencil that starts writing by drawing keeps the page still under it.
    func showWritingZoomAsWritingStarts(_ writingZoom: PDFWritingZoom = PDFWritingZoom()) {
        guard writingZoom.showsWhenWritingStarts, !PencilActivity.isPencilTouching(at: PencilActivity.now) else { return }
        (pdfView as? GraphitePDFDisplayView)?.showWritingZoom(writingZoom)
    }
}

extension PDFSession {
    /// The zoom a new view of the PDF begins at: an iPad opens a PDF for writing, and nothing starts writing later.
    func zoomOfNewView(isEmbedded: Bool, writingZoom: PDFWritingZoom = PDFWritingZoom()) -> PDFViewZoom? {
        guard isWriting, !isEmbedded, !isProtected, writingZoom.showsWhenWritingStarts, let scale = writingZoom.scale else { return nil }
        return PDFViewZoom(scaleFactor: scale, fitsWidth: false)
    }
}

/// Zoom in the PDF's More menu: fitting the width, the zoom saved for writing, and a zoom fingers cannot change.
struct PDFZoomMenu: View {
    let session: PDFSession
    /// The side the menu belongs to, which knows how far its pages are zoomed.
    let viewer: PDFSessionViewer
    @AppStorage(PDFWritingZoom.scaleKey) private var storedScale = 0.0
    @AppStorage(PDFWritingZoom.showsWhenWritingStartsKey) private var showsWhenWritingStarts = false
    @AppStorage(PDFAnnotationPreferenceKey.locksZoom) private var locksZoom = false

    private var pdfView: GraphitePDFDisplayView? { viewer.view as? GraphitePDFDisplayView }

    var body: some View {
        Menu("Zoom", systemImage: "plus.magnifyingglass") {
            Button("Fit Width", systemImage: "arrow.left.and.right") { pdfView?.fitWidth() }
            if let scale = PDFWritingZoom.validScale(storedScale) {
                Button("Writing Zoom (\(PDFWritingZoom.title(of: scale)))", systemImage: "pencil.and.scribble") {
                    pdfView?.showWritingZoom()
                }
            }
            Toggle("Lock Zoom", systemImage: "lock", isOn: $locksZoom)
            Divider()
            Button(saveTitle, systemImage: "square.and.arrow.down") {
                guard let pdfView else { return }
                PDFWritingZoom().save(pdfView.scaleFactor)
            }
            if PDFWritingZoom.validScale(storedScale) != nil {
                Toggle("Zoom When Writing Starts", isOn: $showsWhenWritingStarts)
            }
        }
    }

    /// The zoom that would be saved, to see before it is.
    private var saveTitle: String {
        viewer.zoomTitle.map { zoomTitle in "Save This Zoom for Writing (\(zoomTitle))" } ?? "Save This Zoom for Writing"
    }
}
#endif
