/**
 * File: PDFFormFieldPagesTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The pages of a PDF file with form fields are found from the file's own page dictionaries, and a page of
 *              another PDF is looked at by its own dictionary, so handwritten pages are not read to find fields; a file
 *              whose bytes name no widget is not read page by page, and a long one is read a part at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */
import XCTest
import PDFKit
@testable import GraphiteUI

#if os(macOS)
import GraphiteTestSupport

@MainActor
final class PDFFormFieldPagesTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUp() async throws {
        temporaryDirectory = try TemporaryVault.make(prefix: "PDFFormFieldPages", for: self).root
    }

    func testOnlyThePagesWithAFormFieldAreFoundAndInkIsNotAField() throws {
        let location = try writeWorksheet(named: "Worksheet.pdf", fieldPageIndices: [1], inkPageIndices: [0, 2])
        XCTAssertEqual(PDFFormFieldPages.pageNumbers(at: location), [2])
    }

    func testAFileWithoutFieldsHasNoPagesWithFieldsAndAnUnreadableFileIsUnknown() throws {
        let location = try writeWorksheet(named: "Handwritten.pdf", fieldPageIndices: [], inkPageIndices: [0, 1, 2])
        XCTAssertEqual(PDFFormFieldPages.pageNumbers(at: location), [])
        let unreadable = temporaryDirectory.appendingPathComponent("Unreadable.pdf")
        try Data("not a PDF".utf8).write(to: unreadable)
        XCTAssertNil(PDFFormFieldPages.pageNumbers(at: unreadable))
    }

    func testAPageOfTheFileIsLookedAtByItsNumberAndAPageFromAnotherPDFByItsOwnDictionary() throws {
        let location = try writeWorksheet(named: "Worksheet.pdf", fieldPageIndices: [1], inkPageIndices: [0])
        let document = try XCTUnwrap(PDFDocument(url: location))
        let pageNumbers = PDFFormFieldPages.pageNumbers(at: location)
        XCTAssertFalse(PDFFormFieldPages.mayHaveFormField(try XCTUnwrap(document.page(at: 0)), in: document, pageNumbers: pageNumbers))
        XCTAssertTrue(PDFFormFieldPages.mayHaveFormField(try XCTUnwrap(document.page(at: 1)), in: document, pageNumbers: pageNumbers))
        XCTAssertFalse(PDFFormFieldPages.mayHaveFormField(try XCTUnwrap(document.page(at: 0)), in: document, pageNumbers: nil),
                       "With the file's pages unknown, each page is looked at by its own dictionary.")
        XCTAssertTrue(PDFFormFieldPages.mayHaveFormField(try XCTUnwrap(document.page(at: 1)), in: document, pageNumbers: nil))

        let otherLocation = try writeWorksheet(named: "Other.pdf", fieldPageIndices: [0], inkPageIndices: [1])
        let other = try XCTUnwrap(PDFDocument(url: otherLocation))
        document.insert(try XCTUnwrap(other.page(at: 0)), at: 0)
        document.insert(try XCTUnwrap(other.page(at: 1)), at: 1)
        XCTAssertTrue(PDFFormFieldPages.mayHaveFormField(try XCTUnwrap(document.page(at: 0)), in: document, pageNumbers: pageNumbers),
                      "A page put in from another PDF with a field.")
        XCTAssertFalse(PDFFormFieldPages.mayHaveFormField(try XCTUnwrap(document.page(at: 1)), in: document, pageNumbers: pageNumbers),
                       "A page put in from another PDF with ink only.")
    }

    /// Opening a densely written PDF read every stroke of every page to look for fields: 238 MB at once for a lecture
    /// of 45,000 strokes. A file whose bytes name no widget, nor pack objects into compressed object streams, is not read.
    func testAFileWhoseBytesNameNoWidgetIsNotReadPageByPage() throws {
        let handwritten = try writeWorksheet(named: "Handwritten.pdf", fieldPageIndices: [], inkPageIndices: [0, 1, 2])
        XCTAssertFalse(PDFFormFieldPages.mayHoldFormFields(try Data(contentsOf: handwritten)))
        let worksheet = try writeWorksheet(named: "Worksheet.pdf", fieldPageIndices: [1], inkPageIndices: [0])
        XCTAssertTrue(PDFFormFieldPages.mayHoldFormFields(try Data(contentsOf: worksheet)))
        XCTAssertTrue(PDFFormFieldPages.mayHoldFormFields(Data("%PDF-1.7\n5 0 obj << /Type /ObjStm /N 3 >>".utf8)),
                      "Objects packed in an object stream are compressed, so their names are not in the bytes: the pages are read.")
    }

    /// The bytes are read once for all names: each is found wherever it stands, also after slashes, other names and at the end.
    func testANameIsFoundAnywhereInTheBytesAndOnlyWhenItIsWhole() {
        let kinds: Set<String> = ["Widget", "Sound", "Screen"]
        for name in ["/Widget", "/Sound", "/Screen", "/ObjStm"] {
            for text in ["\(name)", "\(name) >>", "/Subtype/Ink \(name)", "//\(name)", "/S/Sc/Wid\(name)", "/Subtype \(name)"] {
                XCTAssertTrue(PDFAnnotationPages.mayHold(kinds, Data(text.utf8)), text)
            }
            for text in [String(name.dropLast()), String(name.dropFirst()), "/ \(name.dropFirst())", "/\(name.dropFirst().lowercased())"] {
                XCTAssertFalse(PDFAnnotationPages.mayHold(kinds, Data(text.utf8)), text)
            }
        }
        for text in ["", "/", "//", "Widget", "/Subtype /Ink /Movie"] { XCTAssertFalse(PDFAnnotationPages.mayHold(kinds, Data(text.utf8)), text) }
        let partOfAFile = Data("/Widget /Ink".utf8)[8...] // Its first byte has not the index 0.
        XCTAssertFalse(PDFAnnotationPages.mayHold(kinds, partOfAFile))
        XCTAssertTrue(PDFAnnotationPages.mayHold(["Ink"], partOfAFile))
    }

    func testFieldsAreFoundOnEveryPartOfALongFileReadAPartAtATime() throws {
        let partSize = PDFAnnotationPages.pagesReadPerDocument
        let fieldPageIndices: Set<Int> = [0, partSize - 1, partSize, 2 * partSize + 3]
        let location = try writeWorksheet(named: "Long worksheet.pdf", pageCount: 3 * partSize + 5, fieldPageIndices: fieldPageIndices,
                                          inkPageIndices: [1, partSize + 1])
        XCTAssertEqual(PDFFormFieldPages.pageNumbers(at: location), Set(fieldPageIndices.map { pageIndex in pageIndex + 1 }))
    }

    /// A PDF that opens only with a password shows none of its pages before it is unlocked: taken as having no fields, its
    /// fields took typing that nothing saved.
    func testTheFieldsOfAPDFWithAPasswordAreFoundOnceItIsUnlocked() throws {
        let worksheet = try XCTUnwrap(PDFDocument(url: try writeWorksheet(named: "Worksheet.pdf", fieldPageIndices: [1], inkPageIndices: [])))
        let location = temporaryDirectory.appendingPathComponent("Protected.pdf")
        XCTAssertTrue(worksheet.write(to: location, withOptions: [.userPasswordOption: "reader", .ownerPasswordOption: "owner"]))
        let pageNumbers = PDFFormFieldPages.pageNumbers(at: location)
        XCTAssertNil(pageNumbers)
        let document = try XCTUnwrap(PDFDocument(url: location))
        XCTAssertTrue(document.unlock(withPassword: "reader"))
        XCTAssertTrue(PDFFormFieldPages.mayHaveFormField(try XCTUnwrap(document.page(at: 1)), in: document, pageNumbers: pageNumbers))
        XCTAssertFalse(PDFFormFieldPages.mayHaveFormField(try XCTUnwrap(document.page(at: 0)), in: document, pageNumbers: pageNumbers))
    }

    /// PDFKit names no visible page yet as it says that a jump changed them, and does not say it again: a field there kept
    /// taking text, which a save drops.
    func testTheFieldsOfAPageReachedByAJumpAreReadOnly() async throws {
        let location = try writeWorksheet(named: "Worksheet.pdf", pageCount: 9, fieldPageIndices: [7], inkPageIndices: [])
        let session = try await PDFSession.open(location)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 700, height: 900))
        view.displayMode = .singlePageContinuous
        view.autoScales = true
        window.contentView = view
        view.document = session.document
        view.layoutSubtreeIfNeeded()
        let observer = PDFViewPageObserver(session: session, view: view)
        defer { observer.stop() }
        try await waitUntil("the first page is on screen") { !view.visiblePages.isEmpty }
        let page = try XCTUnwrap(session.document.page(at: 7))
        let field = try XCTUnwrap(page.annotations.first { annotation in annotation.type == "Widget" })
        XCTAssertFalse(field.isReadOnly)

        view.go(to: page)

        try await waitUntil("the field takes no text") { field.isReadOnly }
        XCTAssertEqual(view.pageIndicesInView?.contains(7), true)
        XCTAssertEqual(view.pageIndicesInView?.contains(0), false)
    }

    /// A file attached to a place on a page, a sound and a film go into the file a page change writes, unless they are packed
    /// in a way that cannot be read. The question before the change names only what is lost.
    func testTheQuestionBeforeAPageChangeNamesOnlyFilesAndSoundsThatAreLost() async throws {
        let annotations = [
            "/Subtype /FileAttachment /Rect [400 300 420 320] /FS << /Type /Filespec /F (notes.txt) /EF << /F \(AnnotatedPDF.object(0)) >> >>",
            "/Subtype /Sound /Rect [10 10 30 30] /Sound \(AnnotatedPDF.object(1))"
        ]
        let file = AnnotatedPDF.stream("/Type /EmbeddedFile", "a file"), sound = AnnotatedPDF.stream("/Type /Sound /R 8000", "samples")
        let unreadableFile = AnnotatedPDF.stream("/Type /EmbeddedFile /Filter /Crypt", "a file")
        let unreadableSound = AnnotatedPDF.stream("/Filter /Crypt", "samples")
        let cases: [(objects: [String], lost: [String])] = [
            ([file, sound], []), ([unreadableFile, sound], ["files attached to pages"]),
            ([unreadableFile, unreadableSound], ["files attached to pages", "sounds and films on pages"])
        ]
        for (index, (objects, lost)) in cases.enumerated() {
            let location = temporaryDirectory.appendingPathComponent("With a file \(index).pdf")
            try AnnotatedPDF.file(annotations: annotations, objects: objects).write(to: location)
            let session = try await PDFSession.open(location)
            XCTAssertEqual(session.structureEntriesLostByPageChanges, lost)
            XCTAssertEqual(session.formFieldPageNumbers, [], "The page with the file has no field.")
        }
    }

    /// `pageCount` pages, a text field on each of `fieldPageIndices` and forty ink strokes on each of `inkPageIndices`.
    private func writeWorksheet(named name: String, pageCount: Int = 3, fieldPageIndices: Set<Int>, inkPageIndices: Set<Int>) throws -> URL {
        let document = PDFDocument()
        for pageIndex in 0..<pageCount {
            let page = PDFPage()
            if fieldPageIndices.contains(pageIndex) {
                let field = PDFAnnotation(bounds: CGRect(x: 72, y: 600, width: 200, height: 24), forType: .widget, withProperties: nil)
                field.widgetFieldType = .text
                field.fieldName = "Field \(pageIndex)"
                page.addAnnotation(field)
            }
            if inkPageIndices.contains(pageIndex) {
                for strokeIndex in 0..<40 {
                    let ink = PDFAnnotation(bounds: CGRect(x: 40 + strokeIndex * 10, y: 300, width: 8, height: 20), forType: .ink, withProperties: nil)
                    let path = NSBezierPath()
                    path.move(to: CGPoint(x: 1, y: 1))
                    path.line(to: CGPoint(x: 6, y: 18))
                    ink.add(path)
                    page.addAnnotation(ink)
                }
            }
            document.insert(page, at: pageIndex)
        }
        let location = temporaryDirectory.appendingPathComponent(name)
        XCTAssertTrue(document.write(to: location))
        return location
    }
}
#endif
