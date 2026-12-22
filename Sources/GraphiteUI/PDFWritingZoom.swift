/**
 * File: PDFWritingZoom.swift
 * --------------------------
 * Layer: UI
 * Description: A zoom saved for writing on PDFs, to come back to the same size every time, and the Zoom menu that saves
 *              and shows it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import PDFKit

/// The zoom a person writes at, kept on each device: the scale of the page on the screen, so a line written is as large
/// on every PDF and in every width of the window.
struct PDFWritingZoom {
    static let scaleKey = "GraphitePDFWritingZoom"
    static let showsWhenWritingStartsKey = "GraphitePDFShowsWritingZoomWhenWritingStarts"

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

/// Zoom in the PDF's More menu: fitting the width, and the zoom saved for writing.
struct PDFZoomMenu: View {
    let session: PDFSession
    @AppStorage(PDFWritingZoom.scaleKey) private var storedScale = 0.0
    @AppStorage(PDFWritingZoom.showsWhenWritingStartsKey) private var showsWhenWritingStarts = false

    var body: some View {
        Menu("Zoom", systemImage: "plus.magnifyingglass") {
            Button("Fit Width", systemImage: "arrow.left.and.right") { session.pdfView?.autoScales = true }
            if let scale = PDFWritingZoom.validScale(storedScale) {
                Button("Writing Zoom (\(PDFWritingZoom.title(of: scale)))", systemImage: "pencil.and.scribble") {
                    (session.pdfView as? GraphitePDFDisplayView)?.showWritingZoom()
                }
            }
            Divider()
            Button("Save This Zoom for Writing", systemImage: "square.and.arrow.down") {
                guard let pdfView = session.pdfView else { return }
                PDFWritingZoom().save(pdfView.scaleFactor)
            }
            if PDFWritingZoom.validScale(storedScale) != nil {
                Toggle("Zoom When Writing Starts", isOn: $showsWhenWritingStarts)
            }
        }
    }
}
#endif
