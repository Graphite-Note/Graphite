/**
 * File: PDFKeptFileUnusualFilesTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Where PDFKit draws every page anew at each write (iOS 26), files other programs write in rare but valid ways, and
 *              damaged ones, are saved without losing what they hold, or are not kept object by object.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

import XCTest
import PDFKit
import CoreGraphics
import GraphiteCore
@testable import GraphiteApple
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

final class PDFKeptFileUnusualFilesTests: XCTestCase {
    private typealias Reading = PDFAnnotationDictionaryReading

    private static let shape = PDFShape(name: "new shape", kind: .rectangle, start: CGPoint(x: 75, y: 200), end: CGPoint(x: 225, y: 260),
                                        borderColor: .black, lineWidth: 2)
    private static let square = "<< /Type /Annot /Subtype /Square /Rect [300 300 400 400] /C [1 0 0] /NM (other-square) /OwnKey (kept) /F 4 >>"
    private static let squareReference = PDFAnnotationReference(pageIndex: 0, name: "other-square", annotationType: "Square",
                                                                bounds: CGRect(x: 300, y: 300, width: 100, height: 100))

    // MARK: Files as other programs write them

    func testNamesThatAreNotUTF8AreNotTakenForOne() throws {
        // Two pictures named in GBK, as Chinese programs name them.
        let file = Self.file([
            3: Self.page("/Resources << /XObject << /#CB#CE#CC#E5 5 0 R /#BA#DA#CC#E5 6 0 R >> >>"), 4: Self.page(""),
            5: Self.drawing("1 0 0 rg 0 0 9 9 re f"), 6: Self.drawing("0 0 1 rg 0 0 9 9 re f")
        ])
        let saved = try savedFile(from: file, edits: [.addShape(page: 0, shape: Self.shape)])
        try assertObjects([5, 6], areTheSameIn: saved, as: file)
    }

    func testObjectsATableHidesFromOldReadersStay() throws {
        // ISO 32000-1, section 7.5.8.4: the table calls the page's content free, and the stream beside it says where it is.
        let content = Self.drawing("1 0 0 rg 0 0 99 99 re f")
        let file = Self.file([3: Self.page("/Contents 5 0 R"), 4: Self.page(""), 5: content], hiddenNumber: 5)
        XCTAssertNotNil(try XCTUnwrap(PDFFileObjects(bytes: file)).object(5))
        let saved = try savedFile(from: file, edits: [.addShape(page: 0, shape: Self.shape)])
        try assertObjects([5], areTheSameIn: saved, as: file)
    }

    func testAnObjectIsFoundByItsNumberWhereItsPositionIsWrong() throws {
        let file = AnnotatedPDF.file(annotations: ["/Subtype /Square /Rect [300 300 400 400] /NM (other-square)"], form: .packedWithWrongPositions)
        let objects = try XCTUnwrap(PDFFileObjects(bytes: file))
        XCTAssertEqual(objects.pageNumbers(), [3, 4])
        XCTAssertEqual(objects.dictionary(.reference(10))?.entries["Subtype"], .name("Square"))
        XCTAssertTrue(objects.isWhole)
    }

    func testColoursThePagesInheritKeepTheirBytes() throws {
        // A palette is bytes, not text.
        let palette = Data("/Resources << /ColorSpace << /P [/Indexed /DeviceRGB 1 (".utf8) + Data([203, 144, 255, 0xE9, 1, 2]) + Data(")] >> >>".utf8)
        let file = Self.file([3: Self.page("/Contents 5 0 R"), 4: Self.page(""), 5: Self.drawing("/P cs 0 sc 0 0 99 99 re f")], pageTreeEntries: palette)
        let saved = try savedFile(from: file, edits: [.move(from: 1, to: 0)])
        XCTAssertEqual(saved.ranges(of: Data([203, 144, 255, 0xE9, 1, 2])).count, 2, "Each page has it now.")
    }

    func testAnAnnotationWrittenInThePagesListLeavesTheOthersTheirObjects() throws {
        let field = "<< /Type /Annot /Subtype /Widget /FT /Tx /T (Student) /V (Ada) /Rect [50 500 250 520] /F 4 >>"
        let file = Self.file([3: Self.page("/Annots [5 0 R null \(Self.square)]"), 4: Self.page(""), 5: Data(field.utf8)],
                             catalogEntries: "/AcroForm << /Fields [5 0 R] >>")
        let saved = try savedFile(from: file, edits: [.addShape(page: 0, shape: Self.shape)])
        try assertObjects([5], areTheSameIn: saved, as: file)
        try Reading.withAnnotationDictionaries(in: saved) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in Reading.name("Subtype", in: dictionary) }, ["Widget", "Square", "Square"])
            XCTAssertEqual(Reading.string("OwnKey", in: dictionaries[1]), "kept")
        }
    }

    func testAnAnnotationTwoPagesHaveStaysOnTheOther() throws {
        let file = Self.file([3: Self.page("/Annots [5 0 R]"), 4: Self.page("/Annots [5 0 R]"), 5: Data(Self.square.utf8)])
        let removed = try savedFile(from: file, edits: [.removeAnnotation(Self.squareReference)])
        try Reading.withAnnotationDictionaries(in: removed, pageNumber: 2) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in Reading.string("NM", in: dictionary) }, ["other-square"])
        }
        XCTAssertEqual(PDFDocument(data: removed)?.page(at: 0)?.annotations.count, 0)
        XCTAssertEqual(PDFDocument(data: removed)?.page(at: 1)?.annotations.count, 1)
    }

    func testANewAnnotationIsNotShownWhereAReferenceLeadsNowhere() throws {
        let file = Self.file([3: Self.page(""), 4: Self.page("/Annots [5 0 R]")])
        let saved = try savedFile(from: file, edits: [.addShape(page: 0, shape: Self.shape)])
        XCTAssertEqual(PDFDocument(data: saved)?.page(at: 0)?.annotations.count, 1)
        XCTAssertEqual(PDFDocument(data: saved)?.page(at: 1)?.annotations.count, 0)
    }

    func testANewAnnotationHasNoPopupOfTheObjectWhoseNumberItTakes() throws {
        // Object 5 is a comment that was deleted: nothing names it.
        let file = Self.file([3: Self.page(""), 4: Self.page(""),
                              5: Data("<< /Type /Annot /Subtype /Text /Rect [1 1 9 9] /Popup 6 0 R >>".utf8),
                              6: Data("<< /Type /Annot /Subtype /Popup /Rect [1 1 9 9] /Parent 5 0 R >>".utf8)])
        let saved = try savedFile(from: file, edits: [.addShape(page: 0, shape: Self.shape)])
        try Reading.withAnnotationDictionaries(in: saved) { dictionaries in
            XCTAssertEqual(dictionaries.count, 1)
            XCTAssertFalse(Reading.hasKey("Popup", in: dictionaries[0]))
        }
    }

    func testAnAttachedPDFIsNotCutWhereItsOwnStreamEnds() throws {
        let contents = "%PDF-1.4\n1 0 obj\n<< /Length 1 >>\nstream\nx\nendstream\nendobj\nthe rest of it"
        let attached = Data("<< /Type /EmbeddedFile /Length \(contents.utf8.count) >>\nstream\n\(contents)\nendstream".utf8)
        let file = Self.file([3: Self.page(""), 4: Self.page(""), 5: attached], catalogEntries: "/OwnFile 5 0 R", objectEnd: "endobj\n")
        let saved = try savedFile(from: file, edits: [.addShape(page: 0, shape: Self.shape)])
        XCTAssertNotNil(saved.range(of: Data("the rest of it".utf8)))
    }

    // MARK: Recordings

    func testAPageNamesTheRecordingItsInkWasWrittenDuring() throws {
        let file = Self.file([3: Self.page(""), 4: Self.page("")])
        let recording = InkRecording(address: "obsidian://open?vault=Notes&file=Lecture.m4a", start: 100, lengthSeconds: 60)
        let named = try savedFile(from: file, edits: [.addInkRecording(page: 1, recording: recording)])
        let namedPage = try XCTUnwrap(PDFDocument(data: named)?.page(at: 1))
        XCTAssertEqual(namedPage.annotations.compactMap(PDFPageManager.inkRecording(of:)), [recording])
        let newAddress = "obsidian://open?vault=Notes&file=Audio%2FLecture.m4a"
        let moved = try savedFile(from: named, edits: [.relinkInkRecordings(page: 1, from: recording.address, to: newAddress)])
        let movedPage = try XCTUnwrap(PDFDocument(data: moved)?.page(at: 1))
        XCTAssertEqual(movedPage.annotations.compactMap(PDFPageManager.inkRecording(of:)).map(\.address), [newAddress])
    }

    // MARK: A write that has to begin again

    func testTheEditsMadeAgainLeaveBookmarksWithTheirPages() throws {
        let file = Self.file([
            3: Self.page(""), 4: Self.page("/Annots [7 0 R]"), 5: Data("<< /Type /Outlines /First 6 0 R /Last 6 0 R /Count 1 >>".utf8),
            6: Data("<< /Title (Second) /Parent 5 0 R /Dest [4 0 R /XYZ 0 700 0] >>".utf8), 7: Data(Self.square.utf8)
        ], catalogEntries: "/Outlines 5 0 R")
        let source = try TemporaryVault.make(for: self).root.appendingPathComponent("source.pdf")
        try file.write(to: source)
        let document = try XCTUnwrap(PDFDocument(url: source))
        PDFPageManager.prepareForWriting(document)
        let keptFile = try XCTUnwrap(PDFKeptFile.remember(document, editedPageIndices: [], isNeeded: true))
        try PDFPageManager.replay([.addShape(page: 1, shape: Self.shape)], on: document)
        let missingFolder = source.deletingLastPathComponent().appendingPathComponent("missing/saved.pdf")
        XCTAssertThrowsError(try keptFile.writeEditedPages(of: document, to: missingFolder))
        XCTAssertTrue(keptFile.hasMovedPages)

        let documentReadAgain = try XCTUnwrap(try keptFile.documentWithEditsMadeAgain(from: source))
        XCTAssertEqual(documentReadAgain.page(at: 1)?.annotations.count, 2)
        let location = source.deletingLastPathComponent().appendingPathComponent("saved.pdf")
        XCTAssertTrue(PDFFileService.write(document, to: location))
        let saved = try XCTUnwrap(PDFDocument(url: location))
        XCTAssertEqual(saved.page(at: 1)?.annotations.count, 2)
        XCTAssertEqual(saved.outlineRoot?.child(at: 0)?.destination?.page.map(saved.index(for:)), 1)
    }

    // MARK: Damaged files

    func testDamagedFilesAreRefusedAndDoNotEndTheApp() throws {
        let pages = [3: Self.page("/Contents 5 0 R"), 4: Self.page("")]
        let lengthOfItself = Self.file(pages.merging([5: Data("<< /Length 5 0 R >>\nstream\nq Q\nendstream".utf8)]) { first, _ in first })
        XCTAssertNotEqual(PDFFileObjects(bytes: lengthOfItself)?.isWhole, true)
        let objectOfItself = Self.file([3: Self.page("/Annots 5 0 R"), 4: Self.page(""), 5: Data("5 0 R".utf8)])
        XCTAssertNil(try XCTUnwrap(PDFFileObjects(bytes: objectOfItself)).array(.reference(5)))

        let table = Data("%PDF-1.7\nxref\n5 9223372036854775807\n0000000000 65535 f \ntrailer\n<< /Root 1 0 R >>\nstartxref\n9\n%%EOF\n".utf8)
        XCTAssertNil(PDFFileObjects(bytes: table))
        for entries in ["/Size -5 /W [1 4 1]", "/Size 9 /W [1 8 8] /Index [9223372036854775807 2]", "/Size 2 /W [1 4 8] /Index [1 1]"] {
            let stream = Data("%PDF-1.7\n9 0 obj\n<< /Type /XRef /Root 1 0 R \(entries) /Length 13 >>\nstream\n".utf8) + Data([2, 0, 0, 0, 9])
                + Data(repeating: 255, count: 8) + Data("\nendstream\nendobj\nstartxref\n9\n%%EOF\n".utf8)
            XCTAssertNotEqual(PDFFileObjects(bytes: stream)?.isWhole, true, entries)
        }
    }

    func testAFileWithOneVeryHighNumberStaysSmall() throws {
        let file = Self.file([3: Self.page("/Contents 8388607 0 R"), 4: Self.page(""), 8_388_607: Self.drawing("q Q")])
        let saved = try savedFile(from: file, edits: [.addShape(page: 0, shape: Self.shape)])
        XCTAssertLessThan(saved.count, 10_000)
        try assertObjects([8_388_607], areTheSameIn: saved, as: file)
        XCTAssertEqual(PDFDocument(data: saved)?.page(at: 0)?.annotations.count, 1)
    }

    // MARK: Files

    private static func page(_ entries: String) -> Data { Data("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] \(entries) >>".utf8) }

    private static func drawing(_ operators: String) -> Data {
        Data(AnnotatedPDF.stream("/Type /XObject /Subtype /Form /BBox [0 0 99 99]", operators).utf8)
    }

    /// Pages 3 and 4, a catalog and a page tree, with a table of where each object is.
    /// - Parameter hiddenNumber: The object the table calls free, which a cross-reference stream beside it gives.
    private static func file(_ objects: [Int: Data], catalogEntries: String = "", pageTreeEntries: Data = Data(), hiddenNumber: Int? = nil,
                             objectEnd: String = "\nendobj\n") -> Data {
        var bodies = objects
        bodies[1] = Data("<< /Type /Catalog /Pages 2 0 R \(catalogEntries) >>".utf8)
        bodies[2] = Data("<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 ".utf8) + pageTreeEntries + Data(" >>".utf8)
        var file = Data("%PDF-1.7\n".utf8), table = "xref\n0 1\n0000000000 65535 f \n", hiddenOffset = 0
        for (number, body) in bodies.sorted(by: { first, second in first.key < second.key }) {
            let offset = String(file.count)
            file += Data("\(number) 0 obj\n".utf8) + body + Data(objectEnd.utf8)
            if number == hiddenNumber {
                hiddenOffset = Int(offset) ?? 0
                table += "\(number) 1\n0000000000 00000 f \n"
            } else {
                table += "\(number) 1\n" + String(repeating: "0", count: 10 - offset.count) + offset + " 00000 n \n"
            }
        }
        var hybridEntry = ""
        if let hiddenNumber {
            hybridEntry = " /XRefStm \(file.count)"
            let row = Data([1, UInt8(hiddenOffset >> 8), UInt8(hiddenOffset & 255), 0])
            file += Data("99 0 obj\n<< /Type /XRef /Size 100 /Index [\(hiddenNumber) 1] /W [1 2 1] /Root 1 0 R /Length 4 >>\nstream\n".utf8) + row
                + Data("\nendstream\nendobj\n".utf8)
        }
        let tableOffset = file.count
        let size = (bodies.keys.max() ?? 0) + 1
        return file + Data("\(table)trailer\n<< /Size \(size) /Root 1 0 R\(hybridEntry) >>\nstartxref\n\(tableOffset)\n%%EOF\n".utf8)
    }

    private func assertObjects(_ numbers: [Int], areTheSameIn saved: Data, as file: Data, line: UInt = #line) throws {
        let before = try XCTUnwrap(PDFFileObjects(bytes: file), line: line), after = try XCTUnwrap(PDFFileObjects(bytes: saved), line: line)
        for number in numbers {
            XCTAssertNotNil(after.object(number), "Object \(number)", line: line)
            XCTAssertEqual(after.object(number)?.body, before.object(number)?.body, "Object \(number)", line: line)
        }
    }

    private func savedFile(from file: Data, edits: [PDFEdit]) throws -> Data {
        let folder = try TemporaryVault.make(for: self).root
        let source = folder.appendingPathComponent("source.pdf"), location = folder.appendingPathComponent("saved.pdf")
        try file.write(to: source)
        let document = try XCTUnwrap(PDFDocument(url: source))
        PDFPageManager.prepareForWriting(document)
        XCTAssertNotNil(PDFKeptFile.remember(document, editedPageIndices: [], isNeeded: true), "The file is kept object by object.")
        let writesPagesAnew = try PDFPageManager.replay(edits, on: document)
        XCTAssertTrue(PDFFileService.write(document, to: location, writesPagesAnew: writesPagesAnew))
        return try Data(contentsOf: location)
    }
}
