/**
 * File: PDFAnnotationsSetAsideTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: What another application only marked for redaction is still in the file, mark and all, after a page is moved,
 *              added or deleted, which makes PDFKit write every page anew; and so are its wavy underlines and insertion marks.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import XCTest
import PDFKit
import CoreGraphics
import GraphiteCore
@testable import GraphiteApple
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

final class PDFAnnotationsSetAsideTests: XCTestCase {
    private static let words = "The quick brown fox"
    private static let markKeys = "/Rect [100 600 200 640] /QuadPoints [100 640 200 640 100 600 200 600] /IC [0 0 0] /OverlayText (secret) /Repeat true "
        + "/DA (/Helv 12 Tf 1 g) /Q 1 /T (Somebody) /Contents (to be taken out) /RD [2 2 2 2] /F 4"

    func testTheWordsAndTheShapeUnderAMarkOutliveAMovedPage() throws {
        for hasAppearance in [false, true] {
            let saved = try savedFile(from: Self.file(hasAppearance: hasAppearance), edits: [.addShape(page: 0, shape: shape), .move(from: 1, to: 0)])

            let page = try XCTUnwrap(PDFDocument(data: saved)?.page(at: 1))
            XCTAssertEqual(page.string?.trimmingCharacters(in: .whitespacesAndNewlines), Self.words, "With an appearance: \(hasAppearance)")
            XCTAssertEqual(page.annotations.compactMap(PDFShape.init(annotation:)).map(\.name), [shape.name], "The shape on the marked words is in the file.")
            try PDFAnnotationDictionaryReading.withAnnotationDictionaries(in: saved, pageNumber: 2) { dictionaries in
                let mark = try XCTUnwrap(dictionaries.first { dictionary in PDFAnnotationDictionaryReading.name("Subtype", in: dictionary) == "Redact" })
                XCTAssertEqual(PDFAnnotationDictionaryReading.numbers("QuadPoints", in: mark), [100, 640, 200, 640, 100, 600, 200, 600])
                XCTAssertEqual(PDFAnnotationDictionaryReading.numbers("IC", in: mark), [0, 0, 0])
                XCTAssertEqual(PDFAnnotationDictionaryReading.string("OverlayText", in: mark), "secret")
                XCTAssertEqual(PDFAnnotationDictionaryReading.string("DA", in: mark)?.trimmingCharacters(in: .whitespaces), "/Helv 12 Tf 1 g")
                XCTAssertEqual(PDFAnnotationDictionaryReading.integer("Q", in: mark), 1)
                XCTAssertTrue(PDFAnnotationDictionaryReading.hasKey("Repeat", in: mark))
                XCTAssertEqual(PDFAnnotationDictionaryReading.string("T", in: mark), "Somebody")
                XCTAssertEqual(PDFAnnotationDictionaryReading.string("Contents", in: mark), "to be taken out")
                XCTAssertEqual(PDFAnnotationDictionaryReading.hasKey("AP", in: mark), hasAppearance, "An empty appearance would hide the mark.")
            }
        }
    }

    func testAMarkIsStillOneAfterEveryKindOfPageChangeAndASecondSave() throws {
        let blankPage = try PDFTextBoxTestDocuments.blankPageData()
        let changes: [PDFEdit] = [.delete(pages: [1]), .duplicate(page: 1), .insert(data: blankPage, at: 2)]
        for change in changes {
            let once = try savedFile(from: Self.file(hasAppearance: false), edits: [change])
            let twice = try savedFile(from: once, edits: [.insert(data: blankPage, at: 1)])

            let page = try XCTUnwrap(PDFDocument(data: twice)?.page(at: 0))
            XCTAssertEqual(page.string?.trimmingCharacters(in: .whitespacesAndNewlines), Self.words)
            XCTAssertEqual(page.annotations.map(\.type), ["Redact"])
        }
    }

    func testAWavyUnderlineAndAnInsertionMarkKeepWhatReadersDrawThemFrom() throws {
        for (kind, key) in [("Squiggly", "QuadPoints"), ("Caret", "RD")] {
            for hasAppearance in [false, true] {
                let saved = try savedFile(from: Self.file(hasAppearance: hasAppearance, kind: kind), edits: [.move(from: 1, to: 0)])
                try PDFAnnotationDictionaryReading.withAnnotationDictionaries(in: saved, pageNumber: 2) { dictionaries in
                    let mark = try XCTUnwrap(dictionaries.first)
                    XCTAssertEqual(PDFAnnotationDictionaryReading.name("Subtype", in: mark), kind)
                    XCTAssertNotNil(PDFAnnotationDictionaryReading.numbers(key, in: mark), "\(kind) keeps its \(key).")
                    XCTAssertEqual(PDFAnnotationDictionaryReading.hasKey("AP", in: mark), hasAppearance, "An empty appearance would hide the \(kind).")
                }
            }
        }
    }

    func testAnExportedPageKeepsWhatIsUnderItsMark() throws {
        let document = try openedPDF(Self.file(hasAppearance: false))
        PDFPageManager.prepareForWriting(document)
        try PDFPageManager.replay([], on: document)
        let exported = try XCTUnwrap(PDFDocument(data: PDFPageManager.export(pages: [0], from: document))?.page(at: 0))

        XCTAssertEqual(exported.string?.trimmingCharacters(in: .whitespacesAndNewlines), Self.words)
        XCTAssertEqual(exported.annotations.map(\.type), ["Redact"])
    }

    // MARK: Files

    private let shape = PDFShape(name: "over the words", kind: .rectangle, start: CGPoint(x: 110, y: 605), end: CGPoint(x: 190, y: 635),
                                 borderColor: PDFTextColor(red: 1, green: 0, blue: 0), lineWidth: 2)

    /// The file as saving leaves it: the edits replayed, written and compacted.
    private func savedFile(from file: Data, edits: [PDFEdit]) throws -> Data {
        let vault = try TemporaryVault.make(for: self)
        let location = vault.root.appendingPathComponent("marked.pdf")
        let document = try openedPDF(file)
        PDFPageManager.prepareForWriting(document)
        let writesPagesAnew = try PDFPageManager.replay(edits, on: document)
        XCTAssertTrue(PDFFileService.write(document, to: location, writesPagesAnew: writesPagesAnew))
        return try Data(contentsOf: location)
    }

    /// A page of words, some of them marked, for redaction unless `kind` says otherwise, and a page without any.
    private static func file(hasAppearance: Bool, kind: String = "Redact") -> Data {
        let content = "BT /F1 24 Tf 80 610 Td (\(words)) Tj ET"
        let appearance = "0 0 100 40 re S"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 5 0 R /Resources << /Font << /F1 6 0 R >> >> /Annots [7 0 R] >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>",
            "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Type /Annot /Subtype /\(kind) \(markKeys)\(hasAppearance ? " /AP << /N 8 0 R >>" : "") >>",
            "<< /Type /XObject /Subtype /Form /BBox [0 0 100 40] /Length \(appearance.utf8.count) >>\nstream\n\(appearance)\nendstream"
        ]
        var file = "%PDF-1.7\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(file.utf8.count)
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let crossReferenceOffset = file.utf8.count
        file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { file += String(repeating: "0", count: 10 - String(offset).count) + "\(offset) 00000 n \n" }
        file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(crossReferenceOffset)\n%%EOF\n"
        return Data(file.utf8)
    }
}
