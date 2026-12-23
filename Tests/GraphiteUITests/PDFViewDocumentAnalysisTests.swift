/**
 * File: PDFViewDocumentAnalysisTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: The switch that keeps PDFKit's page analysis out of embedded PDF views (HUNT-366), and out of PDFs
 *              that have their text unless Settings asks for it in every PDF.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import XCTest
import PDFKit
import CoreText
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PDFViewDocumentAnalysisTests: XCTestCase {
    private var folder: TemporaryVault!

    override func setUp() async throws {
        folder = try TemporaryVault.make(prefix: "PDFViewDocumentAnalysis", for: self)
    }

    /// PDFKit analyses the pages of a new view; turned off, it does not. This PDFKit has the switch, so the test fails if a
    /// later PDFKit renames it and embedded views would analyse their pages again.
    func testTheAnalysisIsOnInANewViewAndOffOnceTurnedOff() {
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: view), true)
        PDFViewDocumentAnalysis.turnOff(in: view)
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: view), false)
    }

    func testAPDFOfTypedPagesHasItsTextAndAScanHasNone() throws {
        let typed = try XCTUnwrap(PDFDocument(url: try makePDF(named: "typed", pages: Array(repeating: .typed, count: 20))))
        let scanned = try XCTUnwrap(PDFDocument(url: try makePDF(named: "scanned", pages: Array(repeating: .picture, count: 20))))
        XCTAssertTrue(PDFViewDocumentAnalysis.hasTextLayer(typed))
        XCTAssertFalse(PDFViewDocumentAnalysis.hasTextLayer(scanned))
    }

    /// A scan with a typed cover is still a scan: its pictures of pages keep the analysis that makes their text selectable.
    func testAScanWithATypedCoverHasNoTextLayer() throws {
        let pages: [GeneratedPage] = [.typed] + Array(repeating: .picture, count: 11)
        let document = try XCTUnwrap(PDFDocument(url: try makePDF(named: "mixed", pages: pages)))
        XCTAssertFalse(PDFViewDocumentAnalysis.hasTextLayer(document))
    }

    /// Slides with a picture as a whole page still have their text: one sampled page in eight without text is not a scan.
    func testTypedSlidesWithAPictureAsAWholePageHaveTheirText() throws {
        let slides: [GeneratedPage] = (0..<8).map { pageIndex in pageIndex == 3 ? .picture : .typed }
        let document = try XCTUnwrap(PDFDocument(url: try makePDF(named: "slides", pages: slides)))
        XCTAssertTrue(PDFViewDocumentAnalysis.hasTextLayer(document))
        let halfPictures: [GeneratedPage] = (0..<8).map { pageIndex in pageIndex.isMultiple(of: 2) ? .picture : .typed }
        let halfScanned = try XCTUnwrap(PDFDocument(url: try makePDF(named: "half", pages: halfPictures)))
        XCTAssertFalse(PDFViewDocumentAnalysis.hasTextLayer(halfScanned), "half the pages without text is a scan")
    }

    func testTheRuleOfAPDFTab() {
        XCTAssertFalse(PDFViewDocumentAnalysis.analysesPages(inEveryPDF: false, documentHasTextLayer: nil), "off until the pages are read")
        XCTAssertFalse(PDFViewDocumentAnalysis.analysesPages(inEveryPDF: false, documentHasTextLayer: true))
        XCTAssertTrue(PDFViewDocumentAnalysis.analysesPages(inEveryPDF: false, documentHasTextLayer: false))
        XCTAssertTrue(PDFViewDocumentAnalysis.analysesPages(inEveryPDF: true, documentHasTextLayer: true))
        XCTAssertTrue(PDFViewDocumentAnalysis.analysesPages(inEveryPDF: true, documentHasTextLayer: nil))
    }

    func testAPDFTabOfATypedPDFDoesNotAnalyseItsPages() async throws {
        let (view, analysis) = try await openTab(of: makePDF(named: "typed", pages: Array(repeating: .typed, count: 4)), analysesEveryPDF: false)
        XCTAssertEqual(analysis.documentHasTextLayer, true)
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: view), false)
    }

    func testAPDFTabOfAScanAnalysesItsPages() async throws {
        let (view, analysis) = try await openTab(of: makePDF(named: "scanned", pages: Array(repeating: .picture, count: 4)), analysesEveryPDF: false)
        XCTAssertEqual(analysis.documentHasTextLayer, false)
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: view), true)
    }

    func testTheSettingAnalysesEveryPDFAndReachesAnOpenTab() async throws {
        let typedPDF = try makePDF(named: "typed", pages: Array(repeating: .typed, count: 4))
        let (alwaysView, _) = try await openTab(of: typedPDF, analysesEveryPDF: true)
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: alwaysView), true, "Settings asks for every PDF")

        let (view, analysis) = try await openTab(of: typedPDF, analysesEveryPDF: false)
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: view), false)
        analysis.update(analysesEveryPDF: true)
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: view), true, "turned on in Settings while the PDF is open")
        analysis.update(analysesEveryPDF: false)
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: view), false, "and off again")
    }

    /// A PDF that opens only with a password was read for its text from a copy still locked, taken for a scan and analysed.
    func testATypedPDFUnlockedWithItsPasswordIsNotTakenForAScan() async throws {
        let typed = try XCTUnwrap(PDFDocument(url: try makePDF(named: "typed", pages: Array(repeating: .typed, count: 4))))
        let address = folder.location(of: "protected.pdf")
        XCTAssertTrue(typed.write(to: address, withOptions: [.userPasswordOption: "reader", .ownerPasswordOption: "owner"]))
        let document = try XCTUnwrap(PDFDocument(url: address))
        XCTAssertTrue(document.isLocked)
        XCTAssertTrue(document.unlock(withPassword: "reader"))
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        let analysis = PDFPageAnalysis(view: view, document: document, analysesEveryPDF: false)
        view.document = document
        await analysis.waitForTextLayerCheck()
        XCTAssertEqual(analysis.documentHasTextLayer, true)
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: view), false)
    }

    /// The analysis is set before the document is shown, so a typed PDF's first pages are never analysed while its
    /// pages are being read.
    func testTheAnalysisIsOffBeforeTheDocumentIsShown() throws {
        let document = try XCTUnwrap(PDFDocument(url: try makePDF(named: "scanned", pages: [.picture])))
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        let analysis = PDFPageAnalysis(view: view, document: document, analysesEveryPDF: false)
        XCTAssertNil(analysis.documentHasTextLayer)
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: view), false)
        analysis.stop()
    }

    private func openTab(of address: URL, analysesEveryPDF: Bool) async throws -> (PDFView, PDFPageAnalysis) {
        let document = try XCTUnwrap(PDFDocument(url: address))
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        let analysis = PDFPageAnalysis(view: view, document: document, analysesEveryPDF: analysesEveryPDF)
        view.document = document
        await analysis.waitForTextLayerCheck()
        return (view, analysis)
    }

    // MARK: Generated PDFs

    private enum GeneratedPage { case typed, picture }

    /// A PDF whose pages are typed text, or a grey picture of a page as a scanner without text recognition makes.
    private func makePDF(named name: String, pages: [GeneratedPage]) throws -> URL {
        let address = folder.location(of: "\(name).pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(address as CFURL, mediaBox: &mediaBox, nil))
        let picture = try makePagePicture()
        for page in pages {
            context.beginPDFPage(nil)
            switch page {
            case .typed:
                let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Lecture notes on charge sharing", attributes: [.font: font]))
                context.textPosition = CGPoint(x: 72, y: 700)
                CTLineDraw(line, context)
            case .picture:
                context.draw(picture, in: mediaBox)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return address
    }

    private func makePagePicture() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 64, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 80))
        context.setFillColor(gray: 0.2, alpha: 1)
        for row in 0..<10 { context.fill(CGRect(x: 8, y: 8 + row * 7, width: 48, height: 2)) }
        return try XCTUnwrap(context.makeImage())
    }
}
