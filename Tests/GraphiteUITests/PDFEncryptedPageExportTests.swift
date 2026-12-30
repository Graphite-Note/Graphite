/**
 * File: PDFEncryptedPageExportTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Pages exported from an encrypted PDF come without their files and sounds, and the person is told which once
 *              the pages are saved.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if os(macOS)
import CoreGraphics
import GraphiteCore
import GraphiteTestSupport
import PDFKit
import XCTest
@testable import GraphiteUI

@MainActor
final class PDFEncryptedPageExportTests: XCTestCase {
    private static let annotations = [
        "/Subtype /FileAttachment /Rect [400 300 420 320] /F 4 /FS << /Type /Filespec /F (notes.txt) /EF << /F \(AnnotatedPDF.object(0)) >> >>",
        "/Subtype /Sound /Rect [10 10 30 30] /F 4 /Sound \(AnnotatedPDF.object(1))"
    ]
    private static let objects = [AnnotatedPDF.stream("/Type /EmbeddedFile", "a file"), AnnotatedPDF.stream("/Type /Sound /R 8000", "samples")]

    private func openSession(isEncrypted: Bool) async throws -> PDFSession {
        let plain = AnnotatedPDF.file(annotations: Self.annotations, objects: Self.objects)
        let file = isEncrypted ? try XCTUnwrap(PDFDocument(data: plain)?.dataRepresentation(options: [PDFDocumentWriteOption.ownerPasswordOption: "owner"])) : plain
        return try await PDFSession.open(TemporaryVault.make(for: self).writeFile("Lecture.pdf", data: file))
    }

    /// The kinds of the first page's annotations with their file or sound.
    private func kindsWithContent(in file: Data) throws -> [String] {
        let document = try XCTUnwrap(CGPDFDocument(XCTUnwrap(CGDataProvider(data: file as CFData))))
        var annotations: CGPDFArrayRef?
        guard let page = document.page(at: 1)?.dictionary, CGPDFDictionaryGetArray(page, "Annots", &annotations), let annotations else { return [] }
        return (0..<CGPDFArrayGetCount(annotations)).compactMap { index in
            var annotation: CGPDFDictionaryRef?, specification: CGPDFDictionaryRef?, files: CGPDFDictionaryRef?, stream: CGPDFStreamRef?
            guard CGPDFArrayGetDictionary(annotations, index, &annotation), let annotation else { return nil }
            if CGPDFDictionaryGetStream(annotation, "Sound", &stream) { return "Sound" }
            guard CGPDFDictionaryGetDictionary(annotation, "FS", &specification), let specification,
                  CGPDFDictionaryGetDictionary(specification, "EF", &files), let files, CGPDFDictionaryGetStream(files, "F", &stream) else { return nil }
            return "FileAttachment"
        }
    }

    func testPagesExportedFromAnEncryptedPDFAreReportedToComeWithoutTheirFilesAndSounds() async throws {
        let session = try await openSession(isEncrypted: true)
        XCTAssertTrue(session.document.isEncrypted)
        let exported = try await session.export(pages: [0])
        XCTAssertEqual(try kindsWithContent(in: exported), [], "What is named as lost is lost.")
        let lostOfTheFirstPage = await session.contentLostByExport(pages: [0]), lostOfTheSecondPage = await session.contentLostByExport(pages: [1])
        XCTAssertEqual(lostOfTheFirstPage, ["files attached to pages", "sounds and films on pages"])
        XCTAssertEqual(lostOfTheSecondPage, [])

        let commands = PDFPageCommands(session: session)
        commands.export(pages: [0])
        try await waitUntil("the pages are ready to be saved", timeoutSeconds: 20) { commands.isExporting }
        XCTAssertNil(session.errorMessage, "Nothing is said before the pages are saved.")
        commands.finishExport(.success(session.location))
        XCTAssertNil(commands.exportDocument)
        XCTAssertEqual(session.errorMessage, "This PDF is protected by a password, so the exported PDF comes without its files attached to pages and "
            + "sounds and films on pages. The original keeps them.")
    }

    func testPagesExportedFromAPDFWithoutAPasswordKeepThemAndNothingIsReported() async throws {
        let session = try await openSession(isEncrypted: false)
        let exported = try await session.export(pages: [0])
        XCTAssertEqual(try kindsWithContent(in: exported), ["FileAttachment", "Sound"])
        let commands = PDFPageCommands(session: session)
        commands.export(pages: [0])
        try await waitUntil("the pages are ready to be saved", timeoutSeconds: 20) { commands.isExporting }
        commands.finishExport(.success(session.location))
        XCTAssertNil(session.errorMessage)
    }
}
#endif
