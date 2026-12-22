/**
 * File: PDFChangeTemplateTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Change Template: a page's size found among the named sizes, the pages made larger to hold their writing
 *              named, and every page of an open PDF changed with its ink kept as one undo step.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import XCTest
import PDFKit
import CoreText
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PDFChangeTemplateTests: XCTestCase {
    func testAPageSizeIsFoundAmongTheNamedSizes() {
        XCTAssertEqual(PDFChangeTemplateSheet.sizeChoice(matching: CGSize(width: 595.28, height: 841.89)), .named(.a4, .portrait))
        XCTAssertEqual(PDFChangeTemplateSheet.sizeChoice(matching: CGSize(width: 1190.55, height: 841.89)), .named(.a3, .landscape))
        XCTAssertEqual(PDFChangeTemplateSheet.sizeChoice(matching: CGSize(width: 612, height: 792)), .named(.letter, .portrait))
        XCTAssertEqual(PDFChangeTemplateSheet.sizeChoice(matching: CGSize(width: 500, height: 700)), .custom(widthPoints: 500, heightPoints: 700))
    }

    func testThePagesMadeLargerAreNamed() {
        XCTAssertEqual(PDFGrownPagesReport(pageNumbers: [3]).message, "Page 3 is larger than the size chosen, so that nothing written on it is cut.")
        XCTAssertEqual(PDFGrownPagesReport(pageNumbers: [3]).title, "A Page Was Made Larger")
        let report = PDFGrownPagesReport(pageNumbers: [2, 5, 9])
        XCTAssertEqual(report.title, "Pages Were Made Larger")
        XCTAssertTrue(report.message.hasPrefix("Pages 2, 5"), report.message)
        XCTAssertTrue(report.message.hasSuffix("are larger than the size chosen, so that nothing written on them is cut."))
    }

    /// One A4 page with a line of text at mid-height, which any page size the paper fills still shows.
    private func paperPDF(_ text: String) throws -> Data {
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: output)), mediaBox: &box, nil))
        context.beginPDFPage(nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 24, nil)]))
        context.textPosition = CGPoint(x: 72, y: 421)
        CTLineDraw(line, context)
        context.endPDFPage()
        context.closePDF()
        return output as Data
    }

    /// Change Template puts every page on other paper in another size keeping their ink, as one step that Undo and Redo
    /// take back and forth; a page smaller than its writing grows to hold it.
    func testChangeTemplateKeepsTheInkAndIsOneUndoStep() async throws {
        let location = try TemporaryVault.make(prefix: "ChangeTemplate", for: self).root.appendingPathComponent("Notebook.pdf")
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 2).write(to: location)
        let session = try await PDFSession.open(location)
        let a4Height = try XCTUnwrap(session.document.page(at: 0)).bounds(for: .cropBox).height
        let stroke = PortableInkStroke(name: "ink-1", segments: [[CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 140)]], width: 3,
                                       red: 0, green: 0, blue: 0, alpha: 1, outline: nil)
        try session.apply(.updateInk(PDFInkUpdate(pageIndex: 0, group: PDFInkGroups.defaultGroup, removal: .strokes([]), addedStrokes: [stroke],
                                                  editableRecord: nil)))
        func shownPage(_ pageIndex: Int) throws -> PDFPage { try XCTUnwrap(session.document.page(at: pageIndex)) }
        func inkPlace(on page: PDFPage) throws -> CGPoint {
            let ink = try XCTUnwrap(page.annotations.first { annotation in annotation.type == "Ink" }, "The ink stays on the page.")
            let box = page.bounds(for: .cropBox)
            return CGPoint(x: ink.bounds.minX - box.minX, y: box.maxY - ink.bounds.maxY)
        }
        let inkPlaceBefore = try inkPlace(on: try shownPage(0))
        let linedPaper = try paperPDF("Lined paper")
        let a5Landscape = NotebookPageSize.a5.pointSize(in: .landscape)

        let grownIndices = try await session.changePaper(ofPages: [0, 1], actionName: "Change Template") { pageData in
            try PDFPaperChange.pageData(changingPaperOf: pageData, to: a5Landscape) { _ in linedPaper }
        }

        XCTAssertEqual(session.document.pageCount, 2)
        XCTAssertEqual(grownIndices, [0], "The written page grows to hold its ink; the empty one takes the size asked.")
        XCTAssertEqual(try shownPage(1).bounds(for: .cropBox).size, a5Landscape)
        XCTAssertEqual(try shownPage(0).bounds(for: .cropBox).width, a5Landscape.width, accuracy: 0.5, "The ink fits A5's width.")
        XCTAssertGreaterThan(try shownPage(0).bounds(for: .cropBox).height, a5Landscape.height, "Grown down to the ink's foot.")
        XCTAssertTrue(try shownPage(0).string?.contains("Lined paper") == true)
        XCTAssertTrue(try shownPage(1).string?.contains("Lined paper") == true)
        let inkPlaceAfter = try inkPlace(on: try shownPage(0))
        XCTAssertEqual(inkPlaceAfter.x, inkPlaceBefore.x, accuracy: 0.5)
        XCTAssertEqual(inkPlaceAfter.y, inkPlaceBefore.y, accuracy: 0.5, "The ink is as far from the top as before.")
        XCTAssertEqual(session.undoManager.undoActionName, "Change Template")
        session.undoManager.undo()
        XCTAssertFalse(try shownPage(0).string?.contains("Lined paper") == true, "Undo puts the old paper back.")
        XCTAssertFalse(try shownPage(1).string?.contains("Lined paper") == true, "One step changes both pages back.")
        XCTAssertEqual(try shownPage(1).bounds(for: .cropBox).height, a4Height, accuracy: 0.5)
        XCTAssertEqual(try inkPlace(on: try shownPage(0)).y, inkPlaceBefore.y, accuracy: 0.5)
        session.undoManager.redo()
        XCTAssertTrue(try shownPage(0).string?.contains("Lined paper") == true)
        XCTAssertEqual(try shownPage(1).bounds(for: .cropBox).size, a5Landscape)
        XCTAssertEqual(session.document.pageCount, 2)
    }

    /// A PDF of one page changes too: the new page is in before the old one goes, and so back with Undo and Redo.
    func testAOnePagePDFChangesAndChangesBack() async throws {
        let location = try TemporaryVault.make(prefix: "ChangeTemplateOnePage", for: self).root.appendingPathComponent("Notebook.pdf")
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 1).write(to: location)
        let session = try await PDFSession.open(location)
        let a3Landscape = NotebookPageSize.a3.pointSize(in: .landscape)
        let dottedPaper = try paperPDF("Dotted paper")

        try await session.changePaper(ofPages: [0], actionName: "Change Template") { pageData in
            try PDFPaperChange.pageData(changingPaperOf: pageData, to: a3Landscape) { _ in dottedPaper }
        }

        XCTAssertEqual(session.document.pageCount, 1)
        XCTAssertEqual(session.document.page(at: 0)?.bounds(for: .cropBox).size, a3Landscape)
        session.undoManager.undo()
        XCTAssertEqual(session.document.pageCount, 1)
        XCTAssertFalse(session.document.page(at: 0)?.string?.contains("Dotted paper") == true)
        session.undoManager.redo()
        XCTAssertEqual(session.document.pageCount, 1)
        XCTAssertEqual(session.document.page(at: 0)?.bounds(for: .cropBox).size, a3Landscape)
    }

    /// A planner: a table of contents, a bookmark on page 2, a link on page 1 to page 2 and one on page 2 to page 3. Other
    /// paper under pages 1 and 2 keeps them all, here, after Undo and Redo, and in the saved file.
    func testChangeTemplateKeepsBookmarksAndLinks() async throws {
        let location = try TemporaryVault.make(prefix: "ChangeTemplateLinks", for: self).root.appendingPathComponent("Planner.pdf")
        try Self.plannerData().write(to: location)
        let session = try await PDFSession.open(location)
        try session.addBookmark(pageIndex: 1)
        let paper = try paperPDF("Dotted paper")

        func checkPlaces(in document: PDFDocument, _ moment: String) {
            func target(ofLinkOnPage pageIndex: Int) -> Int? {
                let link = document.page(at: pageIndex)?.annotations.first { annotation in annotation.type == "Link" }
                let page = (link?.destination ?? (link?.action as? PDFActionGoTo)?.destination)?.page
                return page.map(document.index(for:))
            }
            let entries = (0..<(document.outlineRoot?.numberOfChildren ?? 0)).compactMap { index in document.outlineRoot?.child(at: index) }
            XCTAssertEqual(entries.map { entry in entry.destination?.page.map(document.index(for:)) }, [1, 1], "The outline, \(moment)")
            XCTAssertEqual(target(ofLinkOnPage: 0), 1, "The link to page 2, \(moment)")
            XCTAssertEqual(target(ofLinkOnPage: 1), 2, "The link on page 2, \(moment)")
        }
        checkPlaces(in: session.document, "before")
        try await session.changePaper(ofPages: [0, 1], actionName: "Change Template") { pageData in
            try PDFPaperChange.pageData(changingPaperOf: pageData) { _ in paper }
        }
        XCTAssertTrue(session.document.page(at: 1)?.string?.contains("Dotted paper") == true)
        checkPlaces(in: session.document, "after the change")
        session.undoManager.undo()
        checkPlaces(in: session.document, "after Undo")
        session.undoManager.redo()
        checkPlaces(in: session.document, "after Redo")
        try await session.save()
        checkPlaces(in: try XCTUnwrap(PDFDocument(url: location)), "in the saved file")
    }

    /// Three pages with an outline entry for page 2, a link on page 1 to page 2 and one on page 2 to page 3, written by hand:
    /// PDFKit writes neither an outline nor a link to a page added to a document whose pages stay as they are.
    private static func plannerData() -> Data {
        let link = { (page: Int) in "<< /Type /Annot /Subtype /Link /Rect [60 60 140 80] /Border [0 0 0] /Dest [\(page) 0 R /XYZ 0 500 0] >>" }
        let page = { (annotations: String) in "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << >> /Annots [\(annotations)] >>" }
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R /Outlines 8 0 R >>", "<< /Type /Pages /Count 3 /Kids [3 0 R 4 0 R 5 0 R] >>",
            page("6 0 R"), page("7 0 R"), page(""), link(4), link(5),
            "<< /Type /Outlines /First 9 0 R /Last 9 0 R /Count 1 >>", "<< /Title (Week 1) /Parent 8 0 R /Dest [4 0 R /XYZ 0 800 0] >>",
        ]
        var file = "%PDF-1.7\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(file.utf8.count)
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let tableOffset = file.utf8.count
        let entries = offsets.map { offset in String(repeating: "0", count: 10 - String(offset).count) + "\(offset) 00000 n \n" }.joined()
        file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n\(entries)"
        file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(tableOffset)\n%%EOF\n"
        return Data(file.utf8)
    }
}
