/**
 * File: PDFViewDocumentAnalysis.swift
 * -----------------------------------
 * Layer: UI
 * Description: Keeps PDFKit's own analysis of the pages shown, Vision's text and form recognition, out of the PDF
 *              views embedded in a note (HUNT-366), and out of PDFs that already have their text, unless Settings
 *              asks for it in every PDF.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import Foundation
import PDFKit

/// PDFKit analyses each page a view shows with Vision (`PDFPageAnalyzerV2`, recognised text and form fields), started
/// whenever the view's visible pages change. A note shows one view per embedded PDF: on the iPhone simulator, 2026-11-17,
/// dozens of these analyses waited on Vision's capacity and on the GPU while the main thread waited on a layer of theirs,
/// and the app froze for good (HUNT-366). An embed is a preview of its PDF; the PDF's own tab keeps the analysis.
enum PDFViewDocumentAnalysis {
    /// PDFView's switch for the analysis, on by default. It has no public name; a PDFKit without it is left as it is.
    static let switchKey = "documentAnalysisEnabled"

    /// Turns the analysis off before the view's document is set, so no page is analysed.
    @MainActor static func turnOff(in view: PDFView) { set(false, in: view) }

    /// Turns the analysis on or off. PDFKit analyses the pages shown when they change, so turned on in a view that
    /// already shows its document, the pages shown are analysed at once rather than at the next scroll; turned off, pages
    /// shown from then on are not analysed, and what was already found stays with the document.
    @MainActor static func set(_ isOn: Bool, in view: PDFView) {
        guard view.responds(to: NSSelectorFromString("setDocumentAnalysisEnabled:")), self.isOn(in: view) != isOn else { return }
        view.setValue(isOn, forKey: switchKey)
        if isOn, view.document != nil { NotificationCenter.default.post(name: .PDFViewVisiblePagesChanged, object: view) }
    }

    /// How many pages, spread over the document, `hasTextLayer` reads.
    static let sampledPageCount = 8

    /// Whether the document's pages have their text, as a PDF made by an app has, rather than being pictures of pages, as
    /// a scan without recognised text is. Reads up to `sampledPageCount` pages spread over the document (about 15 ms for
    /// eight lecture pages): most must have text. A scan with a few typed pages keeps its analysis, and slides with a few
    /// pictures as whole pages, as lecture slides often have, are not taken for a scan (1 of the 8 pages read from a
    /// generated 330-page lecture was a picture, and the whole lecture was analysed for it).
    static func hasTextLayer(_ document: PDFDocument) -> Bool {
        let pageCount = document.pageCount
        guard pageCount > 0, !document.isLocked else { return false }
        let sampleCount = min(pageCount, sampledPageCount)
        let sampledPageIndexes = Set((0..<sampleCount).map { position in
            sampleCount == 1 ? 0 : position * (pageCount - 1) / (sampleCount - 1)
        })
        let pagesWithoutText = sampledPageIndexes.count(where: { pageIndex in (document.page(at: pageIndex)?.numberOfCharacters ?? 0) == 0 })
        return pagesWithoutText * 2 < sampledPageIndexes.count
    }

    /// Whether a PDF's own tab analyses its pages: always when Settings asks for every PDF, otherwise only a
    /// PDF found to have no text of its own, whose text the analysis makes selectable. Off while that is not yet known.
    static func analysesPages(inEveryPDF analysesEveryPDF: Bool, documentHasTextLayer: Bool?) -> Bool {
        analysesEveryPDF || documentHasTextLayer == false
    }

    /// Whether the view analyses its pages; nil when PDFKit has no such switch. The Mac's PDFKit reads it as
    /// `documentAnalysisEnabled`, iOS's as `isDocumentAnalysisEnabled`; key-value coding finds either.
    static func isOn(in view: PDFView) -> Bool? {
        let getters = [switchKey, "isDocumentAnalysisEnabled"]
        guard getters.contains(where: { getter in view.responds(to: NSSelectorFromString(getter)) }) else { return nil }
        return view.value(forKey: switchKey) as? Bool
    }
}

/// Settings › General › Live Text in Every PDF: PDFKit's page analysis in every PDF, not only in scanned ones.
enum PDFPageAnalysisPreference {
    static let key = "GraphitePDFPageAnalysisInEveryPDF"
    static let title = "Live Text in Every PDF"
    static let footer = "Reads every PDF for text inside its pictures, and for fields to fill in forms that have none. Reading "
        + "takes memory and processor time for each page shown, so by default only scanned PDFs are read, to make their text selectable."
    /// Off unless turned on in Settings.
    static func isOn(in defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: key) }
}

/// The page analysis of one PDF view in a PDF's own tab. On the Mac the analysis keeps about 40 MB more memory once it
/// has run, and takes most of a processor while pages scroll by (2026-12-18, a 60-page lecture PDF scrolled over 30
/// pages: 61 MB of small allocations against 14 MB without it, 20 s of processor time against 0.8 s); on the iPad its
/// form detector, a CoreML model, holds about 123 MB at a PDF's opening (Docs/Memory-and-speed-iPad-todo.md section
/// 6). It finds text the pages of most PDFs already have. So it is off from the start, the document's pages are read
/// off the main thread for their text, and it is turned on for a PDF without text, or for every PDF when Settings asks.
@MainActor
final class PDFPageAnalysis {
    private weak var view: PDFView?
    private var analysesEveryPDF: Bool
    /// Whether the PDF has its text; nil until its pages have been read.
    private(set) var documentHasTextLayer: Bool?
    private var textLayerCheck: Task<Void, Never>?

    /// Sets the view's analysis before its document is set, and starts reading the document's pages.
    init(view: PDFView, document: PDFDocument, analysesEveryPDF: Bool) {
        self.view = view
        self.analysesEveryPDF = analysesEveryPDF
        PDFViewDocumentAnalysis.set(analysesEveryPDF, in: view)
        let documentAddress = document.documentURL
        textLayerCheck = Task { [weak self, weak document] in
            var hasTextLayer: Bool?
            if let documentAddress {
                // A document of its own, so the pages are read while the view draws from the shown one. One that opens only with
                // a password stays locked there: its pages say nothing, and the shown one, unlocked, is read below.
                hasTextLayer = await Task.detached(priority: .utility) { () -> Bool? in
                    guard let ownDocument = PDFDocument(url: documentAddress) else { return false }
                    return ownDocument.isLocked ? nil : PDFViewDocumentAnalysis.hasTextLayer(ownDocument)
                }.value
            }
            if hasTextLayer == nil {
                guard let document else { return }
                hasTextLayer = PDFViewDocumentAnalysis.hasTextLayer(document)
            }
            guard !Task.isCancelled else { return }
            self?.documentHasTextLayer = hasTextLayer
            self?.apply()
        }
    }

    /// The analysis of a PDF view about to show `document`: none for a PDF embedded in a note, whose view never analyses its
    /// pages (HUNT-366).
    static func make(for view: PDFView, showing document: PDFDocument, isEmbedded: Bool, analysesEveryPDF: Bool) -> PDFPageAnalysis? {
        guard !isEmbedded else {
            PDFViewDocumentAnalysis.turnOff(in: view)
            return nil
        }
        return PDFPageAnalysis(view: view, document: document, analysesEveryPDF: analysesEveryPDF)
    }

    /// Follows the setting as it changes, in PDFs already open.
    func update(analysesEveryPDF: Bool) {
        guard analysesEveryPDF != self.analysesEveryPDF else { return }
        self.analysesEveryPDF = analysesEveryPDF
        apply()
    }

    var analysesPages: Bool {
        PDFViewDocumentAnalysis.analysesPages(inEveryPDF: analysesEveryPDF, documentHasTextLayer: documentHasTextLayer)
    }

    /// Waits until the document's pages have been read; for tests.
    func waitForTextLayerCheck() async { await textLayerCheck?.value }

    func stop() { textLayerCheck?.cancel() }

    private func apply() {
        guard let view else { return }
        PDFViewDocumentAnalysis.set(analysesPages, in: view)
    }
}
