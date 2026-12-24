/**
 * File: ImportedPageTape.swift
 * ----------------------------
 * Layer: Apple
 * Description: Puts a page's imported tape on its PDF page as Graphite's own tape, over the page's ink, pictures and text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import Foundation
import CoreGraphics
import PDFKit
import GraphiteCore
import NotebookImport

/// Writes each strip as `PDFShape.tapeStrip`, opaque: tape hides what is under it, so a see-through colour is not kept.
enum ImportedPageTape {
    static func place(_ tapes: [ImportedTape], onPageAt pageIndex: Int, of document: PDFDocument, pageSize: CGSize) throws {
        guard !tapes.isEmpty, let page = document.page(at: pageIndex) else { return }
        let coordinates = try PageCoordinates(cropBox: page.bounds(for: .cropBox), overlaySize: pageSize)
        for tape in tapes {
            let strip = PDFShape.tapeStrip(from: coordinates.pdfPoint(fromOverlay: tape.start), to: coordinates.pdfPoint(fromOverlay: tape.end),
                                           thickness: tape.thickness, color: ImportedPageText.textColor(tape.color))
            try PDFPageManager.apply(.addShape(page: pageIndex, shape: strip), to: document, drawsInkOutlines: true)
        }
    }
}
