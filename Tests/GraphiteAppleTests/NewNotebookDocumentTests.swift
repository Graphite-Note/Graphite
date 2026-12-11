/**
 * File: NewNotebookDocumentTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The PDF of a new notebook: its paper or a paper of the Templates folder, after a cover of a colour or a
 *              cover of the Templates folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import XCTest
import PDFKit
import GraphiteCore
@testable import GraphiteApple

final class NewNotebookDocumentTests: XCTestCase {
    private func options(pageCount: Int, cover: NotebookCover? = nil) -> NewNotebookOptions {
        var options = NewNotebookOptions(paperChoice: .squared, paperStyle: PaperSpecification(), pageSize: .named(.a5, .portrait), pageCount: pageCount)
        options.cover = cover
        return options
    }

    private func templatePage(width: Double, height: Double) throws -> Data {
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .dotted, width: width, height: height), pageCount: 1)
    }

    func testWithoutACoverTheNotebookIsThePapers() throws {
        let data = try NewNotebookDocument.data(for: options(pageCount: 3), titled: "Notes", paperTemplatePageData: nil)
        XCTAssertEqual(PDFDocument(data: data)?.pageCount, 3)
    }

    func testACoverIsAnExtraFirstPage() throws {
        let data = try NewNotebookDocument.data(for: options(pageCount: 3, cover: .color(.purple)), titled: "Quantum Notes", paperTemplatePageData: nil)
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(document.pageCount, 4)
        XCTAssertTrue(try XCTUnwrap(document.page(at: 0)?.string).contains("Quantum"))
        XCTAssertEqual(document.page(at: 0)?.bounds(for: .mediaBox).size, document.page(at: 1)?.bounds(for: .mediaBox).size)
    }

    func testACoverGoesBeforeATemplatesPages() throws {
        var chosen = options(pageCount: 2, cover: .color(.orange))
        chosen.choose(paperTemplate: try VaultPath("Templates/Paper/Template.pdf"))
        let data = try NewNotebookDocument.data(for: chosen, titled: "Planner", paperTemplatePageData: try templatePage(width: 300, height: 400))
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(document.pageCount, 3)
        XCTAssertEqual(document.page(at: 0)?.bounds(for: .mediaBox).size, CGSize(width: 300, height: 400), "The cover has the template's size, not the chosen size.")
    }

    func testATemplateThatIsNotThereIsRefused() throws {
        var chosen = options(pageCount: 1)
        chosen.choose(paperTemplate: try VaultPath("Templates/Paper/Gone.pdf"))
        XCTAssertThrowsError(try NewNotebookDocument.data(for: chosen, titled: "A", paperTemplatePageData: nil)) { error in
            XCTAssertEqual(error as? MyPaperTemplateError, .unreadableTemplate)
        }
    }

    func testACoverOfTheFolderThatIsNotThereIsRefused() throws {
        let chosen = options(pageCount: 1, cover: .template(try VaultPath("Templates/Covers/Gone.pdf")))
        XCTAssertThrowsError(try NewNotebookDocument.data(for: chosen, titled: "A", paperTemplatePageData: nil)) { error in
            XCTAssertEqual(error as? MyPaperTemplateError, .unreadableTemplate)
        }
    }

    func testNoCoverIsTheDefault() {
        XCTAssertNil(options(pageCount: 1).cover)
    }

    /// A cover of the Templates folder is the notebook's first page in the papers' size, drawn as designed: the notebook's
    /// name is not written on it.
    func testACoverOfTheFolderTakesThePapersSizeWithoutTheName() throws {
        let chosen = options(pageCount: 2, cover: .template(try VaultPath("Templates/Covers/Wide.pdf")))
        let data = try NewNotebookDocument.data(for: chosen, titled: "Quantum Notes", paperTemplatePageData: nil,
                                                coverTemplatePageData: try templatePage(width: 800, height: 300))
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(document.pageCount, 3)
        XCTAssertEqual(document.page(at: 0)?.bounds(for: .mediaBox).size, document.page(at: 1)?.bounds(for: .mediaBox).size)
        XCTAssertFalse((document.page(at: 0)?.string ?? "").contains("Quantum"))
    }

    /// A cover fills the page: a wide picture is scaled to the page's height and its sides cut, so no edge shows white.
    func testACoverFillsThePageEdgeToEdge() throws {
        let source = try halvesPage(width: 400, height: 100, rotation: 0, left: .red, right: .blue)
        let filled = try NotebookCoverPage.pageData(filling: CGSize(width: 100, height: 200), withPageOf: source)
        let picture = try drawnFirstPage(of: filled, width: 100, height: 200)
        for point in [CGPoint(x: 1, y: 1), CGPoint(x: 98, y: 1), CGPoint(x: 1, y: 198), CGPoint(x: 98, y: 198)] {
            XCTAssertNotEqual(color(in: picture, at: point), .white, "Corner \(point) is covered.")
        }
        XCTAssertEqual(color(in: picture, at: CGPoint(x: 20, y: 100)), .red)
        XCTAssertEqual(color(in: picture, at: CGPoint(x: 80, y: 100)), .blue)
    }

    /// A page turned a quarter clockwise is used as it is shown: its left half shows at the top.
    func testATurnedCoverIsUsedAsItIsShown() throws {
        let source = try halvesPage(width: 200, height: 100, rotation: 90, left: .red, right: .blue)
        let filled = try NotebookCoverPage.pageData(filling: CGSize(width: 100, height: 200), withPageOf: source)
        let picture = try drawnFirstPage(of: filled, width: 100, height: 200)
        XCTAssertEqual(color(in: picture, at: CGPoint(x: 50, y: 40)), .red, "Top half (image rows from the top).")
        XCTAssertEqual(color(in: picture, at: CGPoint(x: 50, y: 160)), .blue)
    }

    // MARK: Pictures

    private enum Shade: Equatable { case red, blue, white, other }

    private func halvesPage(width: Double, height: Double, rotation: Int, left: Shade, right: Shade) throws -> Data {
        var box = CGRect(x: 0, y: 0, width: width, height: height)
        let output = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: output))
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.setFillColor(cgColor(left))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(cgColor(right))
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        context.endPDFPage()
        context.closePDF()
        let document = try XCTUnwrap(PDFDocument(data: output as Data))
        document.page(at: 0)?.rotation = rotation
        return try XCTUnwrap(document.dataRepresentation())
    }

    private func cgColor(_ shade: Shade) -> CGColor {
        shade == .red ? CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1) : CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
    }

    /// The first page drawn into an image of `width` by `height` pixels, rows from the top.
    private func drawnFirstPage(of pdfData: Data, width: Int, height: Int) throws -> CGImage {
        let page = try XCTUnwrap(CGPDFDocument(try XCTUnwrap(CGDataProvider(data: pdfData as CFData)))?.page(at: 1))
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let box = page.getBoxRect(.mediaBox)
        context.scaleBy(x: Double(width) / box.width, y: Double(height) / box.height)
        context.drawPDFPage(page)
        return try XCTUnwrap(context.makeImage())
    }

    private func color(in image: CGImage, at point: CGPoint) -> Shade {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return .other }
        let offset = Int(point.y) * image.bytesPerRow + Int(point.x) * 4
        let (red, green, blue) = (bytes[offset], bytes[offset + 1], bytes[offset + 2])
        if red > 200 && green < 60 && blue < 60 { return .red }
        if blue > 200 && red < 60 && green < 60 { return .blue }
        if red > 240 && green > 240 && blue > 240 { return .white }
        return .other
    }
}
