/**
 * File: PDFPageRunExportTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Several runs of pages are exported from one writing of the document, each as an export of its own writes it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */
import PDFKit
import XCTest
@testable import GraphiteApple

final class PDFPageRunExportTests: XCTestCase {
    /// Counts how often the whole document is written.
    private final class CountingDocument: PDFDocument {
        var writeCount = 0
        override func dataRepresentation() -> Data? {
            writeCount += 1
            return super.dataRepresentation()
        }
    }

    private func makeDocument() throws -> CountingDocument {
        let document = try XCTUnwrap(CountingDocument(data: Self.linkedPDF(pageCount: 6)))
        PDFPageManager.prepareForWriting(document)
        return document
    }

    /// Each page says its number and links to the page after the next.
    private static func linkedPDF(pageCount: Int) throws -> Data {
        let document = PDFDocument()
        for pageIndex in 0..<pageCount {
            let page = PDFPage()
            page.setBounds(CGRect(x: 0, y: 0, width: 300, height: 400), for: .mediaBox)
            document.insert(page, at: pageIndex)
        }
        for pageIndex in 0..<pageCount {
            let page = try XCTUnwrap(document.page(at: pageIndex))
            let note = PDFAnnotation(bounds: CGRect(x: 20, y: 300, width: 100, height: 40), forType: .square, withProperties: nil)
            note.contents = "Page \(pageIndex)"
            page.addAnnotation(note)
            let link = PDFAnnotation(bounds: CGRect(x: 20, y: 20, width: 100, height: 40), forType: .link, withProperties: nil)
            link.destination = PDFDestination(page: try XCTUnwrap(document.page(at: (pageIndex + 2) % pageCount)), at: CGPoint(x: 0, y: 400))
            page.addAnnotation(link)
        }
        return try XCTUnwrap(document.dataRepresentation())
    }

    /// What a reader finds on each page: its note, and the page its link opens.
    private func contents(of data: Data) throws -> [String] {
        let document = try XCTUnwrap(PDFDocument(data: data))
        return try (0..<document.pageCount).map { pageIndex in
            let page = try XCTUnwrap(document.page(at: pageIndex))
            let notes = page.annotations.compactMap(\.contents).filter { text in !text.isEmpty }
            let linkedPages = page.annotations.filter { annotation in annotation.type == "Link" }
                .map { link in link.destination?.page.map { linkedPage in String(document.index(for: linkedPage)) } ?? "nowhere" }
            return "\(notes) opens \(linkedPages)"
        }
    }

    func testThreeRunsOfPagesAreExportedFromOneWritingOfTheDocument() throws {
        let document = try makeDocument()
        let exportedRuns = try PDFPageManager.export(pageRuns: [[0], [2, 3], [5]], from: document)
        XCTAssertEqual(document.writeCount, 1, "The whole document was written again for each run.")
        XCTAssertEqual(try exportedRuns.map(contents), [
            [#"["Page 0"] opens ["nowhere"]"#],
            [#"["Page 2"] opens ["nowhere"]"#, #"["Page 3"] opens ["nowhere"]"#],
            [#"["Page 5"] opens ["nowhere"]"#]
        ])
    }

    func testEachRunHoldsWhatAnExportOfItsOwnHolds() throws {
        let pageRuns = [[0, 2, 4], [1], [3, 5]]
        let exportedRuns = try PDFPageManager.export(pageRuns: pageRuns, from: makeDocument())
        for (pageRun, exportedRun) in zip(pageRuns, exportedRuns) {
            XCTAssertEqual(try contents(of: exportedRun), try contents(of: PDFPageManager.export(pages: pageRun, from: makeDocument())))
        }
        XCTAssertEqual(try contents(of: exportedRuns[0])[0], #"["Page 0"] opens ["1"]"#, "A link to a page of the same run still opens it.")
    }

    func testARunOfAPageTheDocumentDoesNotHaveIsRefusedBeforeAnythingIsWritten() throws {
        let document = try makeDocument()
        XCTAssertThrowsError(try PDFPageManager.export(pageRuns: [[0], [6]], from: document))
        XCTAssertThrowsError(try PDFPageManager.export(pageRuns: [[0], []], from: document))
        XCTAssertEqual(document.writeCount, 0)
        XCTAssertEqual(try PDFPageManager.export(pageRuns: [], from: document), [])
    }
}
