/**
 * File: EmbeddedPDFKeyFocus.swift
 * -------------------------------
 * Layer: UI
 * Description: Leaves the keyboard to the note a PDF is embedded in, on the iPad and the iPhone, until the PDF is tapped.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

#if canImport(UIKit)
import PDFKit
import UIKit

/// PDFKit's pages ask for first responder as they are made, and UIKit grants it once they are on screen. In a note that took the
/// keyboard from the text being typed when a PDF further down came on screen, and the note worked for the keyboard as it opened
/// and as it was left (Docs/Bug-hunt-todo.md, HUNT-1193). Here the request is taken back. A tap on the PDF while nothing has the
/// keyboard gives it the keys, for its zoom and its pages (`PDFKeyAction`).
@MainActor
final class EmbeddedPDFKeyFocus: NSObject, UIGestureRecognizerDelegate {
    private weak var pdfView: PDFView?

    /// - Parameter pdfView: The view of an embedded PDF that has just got its document and is not on screen yet.
    init(pdfView: PDFView) {
        self.pdfView = pdfView
        super.init()
        pdfView.documentView?.resignFirstResponder()
        let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(takeKeys))
        tapRecognizer.cancelsTouchesInView = false
        tapRecognizer.delegate = self
        pdfView.addGestureRecognizer(tapRecognizer)
    }

    @objc private func takeKeys() {
        guard let pdfView, let window = pdfView.window, FileUndoKeyResponder.firstResponder(in: window) == nil else { return }
        pdfView.documentView?.becomeFirstResponder()
    }

    /// The tap still does all else it does on a page: opens a link, zooms, ends a selection.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
}
#endif
