/**
 * File: PDFPageOriginRestorationTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Pages that begin elsewhere than at zero keep their beginning when pages or bookmarks change and the PDF
 *              is saved, with everything on them and every link to a place on them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
import XCTest
import PDFKit
import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif
@testable import GraphiteApple

/// Package tests only: `TemporaryVault` comes from `GraphiteTestSupport`, which the hosted iPad bundle does not build.
final class PDFPageOriginRestorationTests: XCTestCase {
    private let pageOrigins = [CGPoint(x: 100, y: 50), .zero, CGPoint(x: -40.5, y: -300)]
    private let pageSize = CGSize(width: 400, height: 500)

    func testPagesKeepTheirBeginningAndWhatIsOnThemWhenPagesAndBookmarksChange() async throws {
        let location = try TemporaryVault.make(prefix: "PDFPageOrigins", for: self).location(of: "Journal.pdf")
        let service = PDFFileService()
        var revision = try await service.create(documentData: try journal(), at: location)
        let original = try XCTUnwrap(PDFDocument(url: location))
        // The second save writes anew what the first one put back.
        for edit in [PDFEdit.bookmark(page: 0, label: "Page 1"), .insert(data: try PDFTemplateGenerator.pageData(paper: PaperSpecification(template: .blank), matching: pageSize), at: 3)] {
            revision = try await service.save(url: location, revision: revision, edits: [edit])
            let saved = try XCTUnwrap(PDFDocument(url: location))
            for pageIndex in pageOrigins.indices {
                let page = try XCTUnwrap(original.page(at: pageIndex)), savedPage = try XCTUnwrap(saved.page(at: pageIndex))
                for box in [PDFDisplayBox.mediaBox, .cropBox] { assertClose(savedPage.bounds(for: box), page.bounds(for: box), "Page \(pageIndex + 1)") }
                XCTAssertEqual(savedPage.rotation, page.rotation)
                XCTAssertEqual(savedPage.annotations.map(\.type), page.annotations.map(\.type))
                for (savedAnnotation, annotation) in zip(savedPage.annotations, page.annotations) {
                    assertClose(savedAnnotation.bounds, annotation.bounds, "\(annotation.type ?? "") on page \(pageIndex + 1)")
                }
                XCTAssertEqual(try inkStart(onPage: pageIndex, of: saved), try inkStart(onPage: pageIndex, of: original), "The stroke's points")
                let destination = try XCTUnwrap(savedPage.annotations.first { annotation in annotation.type == "Link" }?.linkDestination)
                XCTAssertEqual(destination.page.map(saved.index(for:)), (pageIndex + 1) % pageOrigins.count)
                XCTAssertEqual(destination.point.x, pageOrigins[(pageIndex + 1) % pageOrigins.count].x + 33, accuracy: 0.01)
                XCTAssertLessThan(try differingPixelCount(savedPage, page), 40, "Page \(pageIndex + 1) looks as it did.")
            }
            let bookmark = try XCTUnwrap(saved.outlineRoot?.child(at: 0)?.destination)
            XCTAssertEqual(bookmark.point, CGPoint(x: 110, y: 540), "The top left corner of what shows of the first page")
        }
    }

    /// `[[Journal.pdf#page=1&rect=…]]` in a note names a rectangle of the page as the file counts it.
    func testALinkToARectangleShowsTheSameWordsAfterAPageIsAdded() async throws {
        let location = try TemporaryVault.make(prefix: "PDFPageOrigins", for: self).location(of: "Journal.pdf")
        let created = try await PDFFileService().create(documentData: try journal(), at: location)
        let rectangle = CGRect(x: 100 + 55, y: 50 + 390, width: 200, height: 40)
        _ = try await PDFFileService().save(url: location, revision: created, edits: [.duplicate(page: 1)])
        XCTAssertEqual(try XCTUnwrap(PDFDocument(url: location)?.page(at: 0)).selection(for: rectangle)?.string?.trimmingCharacters(in: .whitespacesAndNewlines), "Page one")
    }

    /// What a later save adds is put on the file just written, at places read from the pages still shown.
    func testWhatIsAddedAndUndoneAfterASaveMatchesThePagesShown() async throws {
        let location = try TemporaryVault.make(prefix: "PDFPageOrigins", for: self).location(of: "Journal.pdf")
        let service = PDFFileService()
        var revision = try await service.create(documentData: try journal(), at: location)
        let shown = try XCTUnwrap(PDFDocument(data: try journal()))
        let copies = try await service.copyForUndo(baselineURL: location, edits: [], pageRuns: [[2]])
        XCTAssertEqual(PDFDocument(data: copies.pageRuns[0])?.page(at: 0)?.bounds(for: .mediaBox).origin, pageOrigins[2], "The page Undo puts back")
        let mark = PDFMarkup(name: "mark", kind: .highlight, color: .yellow, lineBounds: [CGRect(x: 150, y: 250, width: 80, height: 14)])
        let markup = PDFAnnotationReference(pageIndex: 0, name: nil, annotationType: "Highlight", bounds: CGRect(x: 160, y: 440, width: 60, height: 20))
        for edits in [[PDFEdit.delete(pages: [2])], [.addMarkup(page: 0, markup: mark)], [.insert(data: copies.pageRuns[0], at: 2), .restoreDestinations(copies.destinations)],
                      // Another app's highlight without a name is found by its rectangle.
                      [.removeAnnotation(markup)]] {
            for edit in edits { try PDFPageManager.apply(edit, to: shown) }
            revision = try await service.save(url: location, revision: revision, edits: edits)
        }
        let saved = try XCTUnwrap(PDFDocument(url: location))
        XCTAssertEqual(saved.pageCount, shown.pageCount)
        for pageIndex in 0..<shown.pageCount {
            let page = try XCTUnwrap(shown.page(at: pageIndex)), savedPage = try XCTUnwrap(saved.page(at: pageIndex))
            assertClose(savedPage.bounds(for: .mediaBox), page.bounds(for: .mediaBox), "Page \(pageIndex + 1)")
            XCTAssertEqual(savedPage.annotations.map(\.type), page.annotations.map(\.type))
            for (savedAnnotation, annotation) in zip(savedPage.annotations, page.annotations) { assertClose(savedAnnotation.bounds, annotation.bounds, annotation.type ?? "") }
        }
    }

    func testAPDFWhosePagesBeginAtZeroIsWrittenAsBefore() throws {
        let document = try XCTUnwrap(PDFDocument(data: PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .dotted), pageCount: 2)))
        try PDFPageManager.replay([.duplicate(page: 0), .bookmark(page: 0, label: "/Page 1")], on: document)
        let written = try XCTUnwrap(document.dataRepresentation())
        let origins = PDFPageOrigins(of: document)
        XCTAssertTrue(origins.isEmpty)
        XCTAssertEqual(PDFObjectCompaction.compacted(written, pageOrigins: origins)?.data, PDFObjectCompaction.compacted(written)?.data)
    }

    /// Core Graphics lists numbers it never used beside many embedded fonts, at the file's first byte. Such a file was
    /// left as PDFKit wrote it: a bookmark's title that starts with a slash was gone, and pages could not be moved back.
    func testABookmarkStartingWithASlashKeepsItsTitleInAPDFWithEmbeddedFonts() async throws {
        let location = try TemporaryVault.make(prefix: "PDFPageOrigins", for: self).location(of: "Typed.pdf")
        let output = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: output)), mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 50, y: 300)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "Made up 漢字", attributes: [.font: CTFontCreateUIFontForLanguage(.system, 14, nil) as Any])), context)
        context.endPDFPage()
        context.closePDF()
        let created = try await PDFFileService().create(documentData: output as Data, at: location)
        _ = try await PDFFileService().save(url: location, revision: created, edits: [.bookmark(page: 0, label: "/usr/bin")])
        XCTAssertEqual(PDFDocument(url: location)?.outlineRoot?.child(at: 0)?.label, "/usr/bin")
    }

    // MARK: Reading

    private func assertClose(_ rectangle: CGRect, _ expected: CGRect, _ message: String, line: UInt = #line) {
        let difference = [rectangle.minX - expected.minX, rectangle.minY - expected.minY, rectangle.maxX - expected.maxX, rectangle.maxY - expected.maxY].map(abs).max() ?? 0
        // PDFKit rounds an annotation's rectangle out by up to a point and a half.
        XCTAssertLessThanOrEqual(difference, 1.5, "\(message): \(rectangle), not \(expected)", line: line)
    }

    /// The first point of the page's ink as the file has it, which PDFKit does not move with the page.
    private func inkStart(onPage pageIndex: Int, of document: PDFDocument) throws -> CGPoint {
        let dictionary = try XCTUnwrap(document.page(at: pageIndex)?.pageRef?.dictionary)
        var annotations: CGPDFArrayRef?
        XCTAssertTrue(CGPDFDictionaryGetArray(dictionary, "Annots", &annotations))
        let listed = try XCTUnwrap(annotations)
        for annotationIndex in 0..<CGPDFArrayGetCount(listed) {
            var annotation: CGPDFDictionaryRef?, strokes: CGPDFArrayRef?, stroke: CGPDFArrayRef?
            var x: CGPDFReal = 0, y: CGPDFReal = 0
            guard CGPDFArrayGetDictionary(listed, annotationIndex, &annotation), let annotation, CGPDFDictionaryGetArray(annotation, "InkList", &strokes), let strokes,
                  CGPDFArrayGetArray(strokes, 0, &stroke), let stroke, CGPDFArrayGetNumber(stroke, 0, &x), CGPDFArrayGetNumber(stroke, 1, &y) else { continue }
            return CGPoint(x: x, y: y)
        }
        throw GraphiteError.invalidFile("No ink on page \(pageIndex + 1).")
    }

    private func differingPixelCount(_ page: PDFPage, _ otherPage: PDFPage) throws -> Int {
        let pictures = try [page, otherPage].map { page -> [UInt8] in
            let side = 500
            var values = [UInt8](repeating: 255, count: side * side)
            let context = try XCTUnwrap(CGContext(data: &values, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            page.displaysAnnotations = false
            page.draw(with: .cropBox, to: context)
            page.displaysAnnotations = true
            return values
        }
        return zip(pictures[0], pictures[1]).filter { first, second in abs(Int(first) - Int(second)) > 60 }.count
    }

    // MARK: Making

    /// Three pages with other beginnings: words, a tiling pattern, a link to the next page, and another app's highlight
    /// and ink.
    private func journal() throws -> Data {
        let words = ["one", "two", "three"]
        var objects = ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R 9 0 R 15 0 R] /Count 3 >>"]
        for (pageIndex, origin) in pageOrigins.enumerated() {
            let firstNumber = 3 + pageIndex * 6, nextPageNumber = 3 + ((pageIndex + 1) % 3) * 6, nextOrigin = pageOrigins[(pageIndex + 1) % 3]
            func place(_ x: CGFloat, _ y: CGFloat) -> String { "\(origin.x + x) \(origin.y + y)" }
            func stream(_ entries: String, _ drawing: String) -> String { "<< \(entries) /Length \(drawing.utf8.count) >>\nstream\n\(drawing)\nendstream" }
            objects += [
                "<< /Type /Page /Parent 2 0 R /MediaBox [\(place(0, 0)) \(place(400, 500))] /CropBox [\(place(10, 20)) \(place(390, 490))] /Rotate \(pageIndex * 90) "
                    + "/Resources << /Font << /F1 << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >> /Pattern << /P1 \(firstNumber + 2) 0 R >> >> "
                    + "/Contents \(firstNumber + 1) 0 R /Annots [\(firstNumber + 3) 0 R \(firstNumber + 4) 0 R \(firstNumber + 5) 0 R] >>",
                stream("", "/Pattern cs /P1 scn \(place(50, 50)) 90 90 re f 0 g BT /F1 24 Tf \(place(60, 400)) Td (Page \(words[pageIndex])) Tj ET"),
                stream("/Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 10 10] /XStep 10 /YStep 10 /Resources << >> /Matrix [1 0 0 1 \(place(3, 4))]", "0 g 0 0 5 5 re f"),
                "<< /Type /Annot /Subtype /Link /Rect [\(place(100, 100)) \(place(150, 120))] /Border [0 0 0] /Dest [\(nextPageNumber) 0 R /XYZ \(nextOrigin.x + 33) \(nextOrigin.y + 222) 0] >>",
                "<< /Type /Annot /Subtype /Highlight /Rect [\(place(60, 390)) \(place(120, 410))] /QuadPoints [\(place(60, 410)) \(place(120, 410)) \(place(60, 390)) \(place(120, 390))] /C [1 1 0] >>",
                "<< /Type /Annot /Subtype /Ink /Rect [\(place(200, 200)) \(place(250, 250))] /InkList [[\(place(202, 202)) \(place(248, 248))]] /C [0 0 1] >>",
            ]
        }
        var file = "%PDF-1.7\n", offsets: [Int] = []
        for (objectIndex, object) in objects.enumerated() {
            offsets.append(file.utf8.count)
            file += "\(objectIndex + 1) 0 obj\n\(object)\nendobj\n"
        }
        let tableOffset = file.utf8.count
        file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n" + offsets.map { offset in String(format: "%010d 00000 n \n", offset) }.joined()
        file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(tableOffset)\n%%EOF\n"
        return Data(file.utf8)
    }
}
