/**
 * File: PDFKeptFileTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: Where PDFKit draws every page anew at each write (iOS 26), a saved PDF still has the pages, fonts, labels,
 *              attached files, form fields and annotations of the file it was read from, and only what was changed is new.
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

/// The path is taken by itself on iOS 26. Elsewhere the tests ask for it, so that its joining of two files is checked with
/// every system's PDFKit.
final class PDFKeptFileTests: XCTestCase {
    private typealias Reading = PDFAnnotationDictionaryReading

    private static let highlight = "/Subtype /Highlight /Rect [80 600 200 640] /QuadPoints [80 640 200 640 80 600 200 600] /C [1 1 0] /CA 0.5 "
        + "/T (Ann) /Contents (see) /NM (comment) /F 4 /OwnKey << /List [1 2.5 (text) true null /Name] >>"
    private static let reply = "/Subtype /Text /Rect [300 600 320 620] /IRT \(AnnotatedPDF.annotation(0)) /RT /R /Contents (a reply) /T (Bob) "
        + "/NM (reply) /F 28"
    private static let field = "/Subtype /Widget /FT /Tx /T (Student) /V (Ada) /Rect [50 500 250 520] /F 4"
    private static let link = "/Subtype /Link /Rect [50 700 150 720] /Border [0 0 0] /Dest [4 0 R /XYZ 0 792 0]"
    private static let square = "/Subtype /Square /Rect [300 300 400 400] /C [1 0 0] /NM (other-square) /OtherApplicationKey (kept) /F 4"
    private static let annotations = [highlight, reply, field, link, square]

    private static let attachedFile = "The attached file, with (parentheses) and 12 0 R in it."
    private static let attachedStream = AnnotatedPDF.stream("/Type /EmbeddedFile /Params << /Size 55 >>", attachedFile)
    private static let catalog = "/PageLabels << /Nums [0 << /S /r >> 1 << /S /D /St 7 >>] >> /ViewerPreferences << /DisplayDocTitle true >> "
        + "/AcroForm << /Fields [\(AnnotatedPDF.annotation(2))] >> /PageLayout /OneColumn "
        + "/Names << /EmbeddedFiles << /Names [(notes.txt) << /Type /Filespec /F (notes.txt) /EF << /F \(AnnotatedPDF.object(0)) >> >>] >> >>"

    private static func file(_ form: AnnotatedPDF.Form = .oneSection, annotations: [String] = annotations) -> Data {
        AnnotatedPDF.file(annotations: annotations, objects: [attachedStream], form: form, catalog: catalog)
    }

    private static let shape = PDFShape(name: "new shape", kind: .rectangle, start: CGPoint(x: 75, y: 200), end: CGPoint(x: 225, y: 260),
                                        borderColor: .black, lineWidth: 2)

    // MARK: Annotations

    func testAnEditKeepsTheRestOfTheFileAsItWas() throws {
        for form in AnnotatedPDF.Form.allCases {
            let file = Self.file(form)
            let saved = try savedFile(from: file, edits: [.addShape(page: 0, shape: Self.shape)])
            let before = try XCTUnwrap(PDFFileObjects(bytes: file)), after = try XCTUnwrap(PDFFileObjects(bytes: saved))
            // The catalog, the page's text, its font, every annotation and the attached file.
            for number in [1, 2, 4, 5, 6, 10, 11, 12, 13, 14, 60] {
                XCTAssertEqual(after.object(number)?.body, before.object(number)?.body, "Object \(number) of \(form)")
                XCTAssertNotNil(after.object(number), "Object \(number) of \(form)")
            }
            try Reading.withAnnotationDictionaries(in: saved) { dictionaries in
                XCTAssertEqual(dictionaries.map { dictionary in Reading.name("Subtype", in: dictionary) },
                               ["Highlight", "Text", "Widget", "Link", "Square", "Square"])
                XCTAssertEqual(dictionaries.last.flatMap { dictionary in Reading.string("NM", in: dictionary) }, "new shape")
            }
            let document = try XCTUnwrap(PDFDocument(data: saved))
            XCTAssertEqual(document.page(at: 0)?.label, "i")
            XCTAssertEqual(document.page(at: 1)?.label, "7")
            XCTAssertTrue(document.string?.contains(AnnotatedPDF.words) == true)
        }
    }

    func testAChangedAnnotationKeepsItsObjectSoAnswersStillNameIt() throws {
        let reference = PDFAnnotationReference(pageIndex: 0, name: "comment", annotationType: "Highlight", bounds: CGRect(x: 80, y: 600, width: 120, height: 40))
        let color = PDFMarkupColor(red: 0, green: 1, blue: 0)
        for form in AnnotatedPDF.Form.allCases {
            let file = Self.file(form)
            let saved = try savedFile(from: file, edits: [.recolorMarkup(reference, color: color)])
            let before = try XCTUnwrap(PDFFileObjects(bytes: file)), after = try XCTUnwrap(PDFFileObjects(bytes: saved))
            XCTAssertNotEqual(after.object(10)?.body, before.object(10)?.body)
            XCTAssertEqual(after.object(11)?.body, before.object(11)?.body)
            try Reading.withAnnotationDictionaries(in: saved) { dictionaries in
                XCTAssertEqual(dictionaries.count, 5)
                XCTAssertEqual(Reading.numbers("C", in: dictionaries[0])?.prefix(3).map { component in component.rounded() }, [0, 1, 0])
                XCTAssertEqual(Reading.string("NM", in: dictionaries[0]), "comment")
                XCTAssertEqual(Reading.string("Contents", in: dictionaries[0]), "see")
                XCTAssertTrue(Reading.hasKey("OwnKey", in: dictionaries[0]))
                var answered: CGPDFDictionaryRef?
                XCTAssertTrue(CGPDFDictionaryGetDictionary(dictionaries[1], "IRT", &answered))
                XCTAssertEqual(answered, dictionaries[0])
            }
        }
    }

    func testARemovedAnnotationIsGoneAndTheOthersStay() throws {
        let reference = PDFAnnotationReference(pageIndex: 0, name: "other-square", annotationType: "Square", bounds: CGRect(x: 300, y: 300, width: 100, height: 100))
        for form in AnnotatedPDF.Form.allCases {
            let saved = try savedFile(from: Self.file(form), edits: [.removeAnnotation(reference)])
            try Reading.withAnnotationDictionaries(in: saved) { dictionaries in
                XCTAssertEqual(dictionaries.map { dictionary in Reading.name("Subtype", in: dictionary) }, ["Highlight", "Text", "Widget", "Link"])
            }
            XCTAssertNil(saved.range(of: Data("other-square".utf8)))
        }
    }

    private static func ink(_ name: String, x: Int, entries: String = "") -> String {
        "/Subtype /Ink /Rect [\(x) 100 \(x + 50) 150] /InkList [[\(x) 100 \(x + 50) 150]] /C [0 0 1] /NM (\(name)) /OwnKey (\(name) kept) /F 4 \(entries)"
    }

    func testInkThatDidNotChangeIsTheFilesOwnAndStaysInItsPlace() throws {
        let annotations = [Self.ink("first", x: 60), Self.highlight, Self.ink("second", x: 160), Self.square, Self.ink("third", x: 260)]
        let removed = PDFAnnotationReference(pageIndex: 0, name: "second", annotationType: "Ink", bounds: CGRect(x: 160, y: 100, width: 50, height: 50))
        let recoloured = PDFAnnotationReference(pageIndex: 0, name: "comment", annotationType: "Highlight", bounds: CGRect(x: 80, y: 600, width: 120, height: 40))
        for form in AnnotatedPDF.Form.allCases {
            let file = Self.file(form, annotations: annotations)
            let saved = try savedFile(from: file, edits: [
                .removeAnnotation(removed), .recolorMarkup(recoloured, color: PDFMarkupColor(red: 0, green: 1, blue: 0)), .addShape(page: 0, shape: Self.shape)
            ])
            let before = try XCTUnwrap(PDFFileObjects(bytes: file)), after = try XCTUnwrap(PDFFileObjects(bytes: saved))
            for number in [10, 13, 14] { XCTAssertEqual(after.object(number)?.body, before.object(number)?.body, "Object \(number) of \(form)") }
            try Reading.withAnnotationDictionaries(in: saved) { dictionaries in
                XCTAssertEqual(dictionaries.map { dictionary in Reading.string("NM", in: dictionary) }, ["first", "comment", "other-square", "third", "new shape"])
                XCTAssertEqual(Reading.numbers("C", in: dictionaries[1])?.prefix(3).map { component in component.rounded() }, [0, 1, 0])
            }
            XCTAssertNil(saved.range(of: Data("second kept".utf8)))
        }
    }

    func testAChangedAnswerToInkStillNamesIt() throws {
        let answer = Self.highlight + " /IRT \(AnnotatedPDF.annotation(0)) /RT /R"
        let reference = PDFAnnotationReference(pageIndex: 0, name: "comment", annotationType: "Highlight", bounds: CGRect(x: 80, y: 600, width: 120, height: 40))
        let file = Self.file(annotations: [Self.ink("first", x: 60), answer])
        let saved = try savedFile(from: file, edits: [.recolorMarkup(reference, color: PDFMarkupColor(red: 0, green: 1, blue: 0))])
        try Reading.withAnnotationDictionaries(in: saved) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in Reading.string("NM", in: dictionary) }, ["first", "comment"])
            var answered: CGPDFDictionaryRef?
            XCTAssertTrue(CGPDFDictionaryGetDictionary(dictionaries[1], "IRT", &answered))
            XCTAssertEqual(answered, dictionaries[0])
        }
    }

    func testSavingAgainAndAgainKeepsAllOfItAndDoesNotGrowTheFile() throws {
        var saved = try savedFile(from: Self.file(), edits: [.addShape(page: 0, shape: Self.shape)])
        let sizeAfterFirst = saved.count
        for step in 1...4 {
            var moved = Self.shape
            moved = PDFShape(name: moved.name, kind: .rectangle, start: CGPoint(x: 75 + CGFloat(step) * 10, y: 200),
                             end: CGPoint(x: 225 + CGFloat(step) * 10, y: 260), borderColor: .black, lineWidth: 2)
            let shown = try XCTUnwrap(PDFDocument(data: saved)?.page(at: 0)?.annotations.last)
            saved = try savedFile(from: saved, edits: [.replaceShape(PDFAnnotationReference(annotation: shown, pageIndex: 0), with: moved)])
        }
        XCTAssertLessThan(saved.count, sizeAfterFirst + 1_024)
        let after = try XCTUnwrap(PDFFileObjects(bytes: saved)), before = try XCTUnwrap(PDFFileObjects(bytes: Self.file()))
        for number in [1, 5, 10, 60] { XCTAssertEqual(after.object(number)?.body, before.object(number)?.body, "Object \(number)") }
        try Reading.withAnnotationDictionaries(in: saved) { dictionaries in XCTAssertEqual(dictionaries.count, 6) }
    }

    func testATurnedPageIsTurnedInTheFile() throws {
        let saved = try savedFile(from: Self.file(), edits: [.rotate(page: 1, clockwise: true)])
        let document = try XCTUnwrap(PDFDocument(data: saved))
        XCTAssertEqual(document.page(at: 1)?.rotation, 90)
        XCTAssertEqual(document.page(at: 0)?.rotation, 0)
        XCTAssertEqual(document.page(at: 1)?.label, "7")
        let turnedBack = try savedFile(from: saved, edits: [.rotate(page: 1, clockwise: false)])
        XCTAssertEqual(PDFDocument(data: turnedBack)?.page(at: 1)?.rotation, 0)
    }

    func testOneEditedPageIsWrittenWithoutTheOthers() throws {
        let source = try TemporaryVault.make(for: self).root.appendingPathComponent("source.pdf")
        try Self.file().write(to: source)
        let document = try XCTUnwrap(PDFDocument(url: source))
        PDFPageManager.prepareForWriting(document)
        let keptFile = try XCTUnwrap(PDFKeptFile.remember(document, editedPageIndices: [1], isNeeded: true))
        try PDFPageManager.replay([.addShape(page: 1, shape: Self.shape)], on: document)
        keptFile.noteChanges(on: document, changesPages: false)
        let location = source.deletingLastPathComponent().appendingPathComponent("saved.pdf")
        XCTAssertTrue(try keptFile.writeEditedPages(of: document, to: location))
        XCTAssertEqual(document.pageCount, 2, "The document has its page again.")
        let saved = try XCTUnwrap(PDFDocument(url: location))
        XCTAssertEqual(saved.page(at: 0)?.annotations.filter { annotation in annotation.type != "Popup" }.count, 5)
        XCTAssertEqual(saved.page(at: 1)?.annotations.count, 1)
        XCTAssertEqual(saved.page(at: 1)?.label, "7")
    }

    func testAChangedCommentHasOnePopup() throws {
        let comment = Self.highlight + " /Popup \(AnnotatedPDF.annotation(1))"
        let popup = "/Subtype /Popup /Rect [400 600 500 700] /Parent \(AnnotatedPDF.annotation(0)) /Open false"
        let reference = PDFAnnotationReference(pageIndex: 0, name: "comment", annotationType: "Highlight", bounds: CGRect(x: 80, y: 600, width: 120, height: 40))
        let file = Self.file(annotations: [comment, popup, Self.square])
        let recoloured = try savedFile(from: file, edits: [.recolorMarkup(reference, color: PDFMarkupColor(red: 0, green: 1, blue: 0))])
        XCTAssertLessThanOrEqual(recoloured.ranges(of: Data("/Subtype /Popup".utf8)).count, 1)
        let removed = try savedFile(from: file, edits: [.removeAnnotation(reference)])
        XCTAssertEqual(removed.ranges(of: Data("/Subtype /Popup".utf8)).count, 0)
        XCTAssertNotNil(removed.range(of: Data("other-square".utf8)))
    }

    func testWhatIsDeletedIsNotLeftInTheFileByWhatNamesIt() throws {
        let comment = PDFAnnotationReference(pageIndex: 0, name: "comment", annotationType: "Highlight", bounds: CGRect(x: 80, y: 600, width: 120, height: 40))
        // An answer names the comment, and a link on the first page the second page.
        let withoutComment = try savedFile(from: Self.file(), edits: [.removeAnnotation(comment)])
        XCTAssertNil(withoutComment.range(of: Data("OwnKey".utf8)))
        let withoutText = try savedFile(from: Self.file(), edits: [.delete(pages: [0])])
        XCTAssertNil(withoutText.range(of: Data(AnnotatedPDF.words.utf8)))
        XCTAssertNil(withoutText.range(of: Data("OwnKey".utf8)))
    }

    // MARK: Pages

    func testACopiedPageHasTheTextAndFontOfTheFile() throws {
        let file = Self.file()
        let saved = try savedFile(from: file, edits: [.duplicate(page: 0), .duplicate(page: 1)])
        let objects = try XCTUnwrap(PDFFileObjects(bytes: saved)), document = try XCTUnwrap(PDFDocument(data: saved))
        XCTAssertEqual(document.pageCount, 4)
        for pageNumber in try XCTUnwrap(objects.pageNumbers()).prefix(3) {
            XCTAssertEqual(objects.dictionary(.reference(pageNumber))?.entries["Contents"], .reference(5))
        }
        for pageIndex in 0..<3 {
            XCTAssertEqual(document.page(at: pageIndex)?.annotations.filter { annotation in annotation.type != "Popup" }.count, 5)
        }
    }

    func testAPageChangeLeavesOtherApplicationsAnnotationsAsTheyWere() throws {
        for form in AnnotatedPDF.Form.allCases {
            let file = Self.file(form)
            let saved = try savedFile(from: file, edits: [.move(from: 1, to: 0)])
            let before = try XCTUnwrap(PDFFileObjects(bytes: file)), after = try XCTUnwrap(PDFFileObjects(bytes: saved))
            for number in [10, 11, 14] { XCTAssertEqual(after.object(number)?.body, before.object(number)?.body, "Object \(number) of \(form)") }
        }
    }

    func testPageChangesKeepTheTextFontsAndAnnotationsOfTheFile() throws {
        let blankPage = try PDFTextBoxTestDocuments.blankPageData()
        let changes: [(edit: PDFEdit, pageCount: Int, pageWithText: Int)] = [
            (.move(from: 1, to: 0), 2, 1), (.delete(pages: [1]), 1, 0), (.duplicate(page: 1), 3, 0), (.insert(data: blankPage, at: 0), 3, 1),
            (.bookmark(page: 0, label: "Beginning"), 2, 0)
        ]
        for form in AnnotatedPDF.Form.allCases {
            let file = Self.file(form)
            let before = try XCTUnwrap(PDFFileObjects(bytes: file))
            for change in changes {
                let saved = try savedFile(from: file, edits: [change.edit])
                let after = try XCTUnwrap(PDFFileObjects(bytes: saved)), document = try XCTUnwrap(PDFDocument(data: saved))
                XCTAssertEqual(document.pageCount, change.pageCount)
                XCTAssertEqual(document.page(at: change.pageWithText)?.string?.trimmingCharacters(in: .whitespacesAndNewlines), AnnotatedPDF.words)
                for number in [5, 6] { XCTAssertEqual(after.object(number)?.body, before.object(number)?.body, "Object \(number) of \(form)") }
                XCTAssertEqual(document.page(at: change.pageWithText)?.annotations.filter { annotation in annotation.type != "Popup" }.count, 5)
            }
        }
    }

    func testALinkFollowsItsPageAndABookmarkLeadsToItsPage() throws {
        let blankPage = try PDFTextBoxTestDocuments.blankPageData()
        let saved = try savedFile(from: Self.file(), edits: [.insert(data: blankPage, at: 1), .bookmark(page: 2, label: "Last page")])
        let document = try XCTUnwrap(PDFDocument(data: saved))
        let link = try XCTUnwrap(document.page(at: 0)?.annotations.first { annotation in annotation.type == "Link" })
        let destination = try XCTUnwrap(link.destination ?? (link.action as? PDFActionGoTo)?.destination)
        XCTAssertEqual(destination.page.map(document.index(for:)), 2)
        let bookmark = try XCTUnwrap(document.outlineRoot?.child(at: 0))
        XCTAssertEqual(bookmark.label, "Last page")
        XCTAssertEqual(bookmark.destination?.page.map(document.index(for:)), 2)
    }

    func testAnExportedPageHasItsText() throws {
        let document = try XCTUnwrap(PDFDocument(data: Self.file()))
        let exported = try PDFPageManager.export(pages: [0], from: document)
        XCTAssertEqual(PDFDocument(data: exported)?.pageCount, 1)
        XCTAssertTrue(PDFDocument(data: exported)?.string?.contains(AnnotatedPDF.words) == true)
    }

    // MARK: Saved often

    func testNumbersOfObjectsTakenOutAreUsedAgain() throws {
        let reference = PDFAnnotationReference(pageIndex: 0, name: Self.shape.name, annotationType: "Square", bounds: .zero)
        var file = Self.file(), byteCounts: [Int] = []
        for _ in 0..<4 {
            file = try savedFile(from: file, edits: [.addShape(page: 0, shape: Self.shape)])
            file = try savedFile(from: file, edits: [.removeAnnotation(reference)])
            byteCounts.append(file.count)
        }
        XCTAssertLessThan(try XCTUnwrap(byteCounts.last), try XCTUnwrap(byteCounts.first) + 20, "\(byteCounts)")
    }

    // MARK: Files that cannot be kept

    func testAFileWithoutAReadableTableIsStillSaved() throws {
        var file = Self.file()
        let table = try XCTUnwrap(file.range(of: Data("startxref\n".utf8)))
        file.replaceSubrange(table.upperBound..<file.endIndex, with: Data("7\n%%EOF\n".utf8))
        XCTAssertNil(PDFFileObjects(bytes: file))
        let saved = try savedFile(from: file, edits: [.addShape(page: 0, shape: Self.shape)])
        try Reading.withAnnotationDictionaries(in: saved) { dictionaries in
            XCTAssertTrue(dictionaries.contains { dictionary in Reading.string("GraphiteAnnotationName", in: dictionary) == "new shape" })
        }
    }

    func testTheObjectsOfEveryFormOfFileAreRead() throws {
        for form in AnnotatedPDF.Form.allCases {
            let objects = try XCTUnwrap(PDFFileObjects(bytes: Self.file(form)))
            XCTAssertEqual(objects.pageNumbers(), [3, 4], "\(form)")
            XCTAssertEqual(objects.dictionary(.reference(10))?.entries["Subtype"], .name("Highlight"), "\(form)")
            XCTAssertTrue(objects.object(60)?.body.range(of: Data(Self.attachedFile.utf8)) != nil, "\(form)")
            XCTAssertFalse(objects.isDamaged)
        }
    }

    func testAReferenceWithoutASpaceBeforeItsLetterIsRead() throws {
        // As LaTeX writes some references of tagged files.
        let objects = try XCTUnwrap(PDFFileObjects(bytes: AnnotatedPDF.file(annotations: ["/Subtype /Square /Rect [1 1 9 9] /OwnKey 60 0R"],
                                                                            objects: ["(kept)"])))
        XCTAssertEqual(objects.references(of: 10), [60])
        XCTAssertTrue(objects.isWhole)
    }

    func testReferencesAreFoundOnlyWhereTheyAreReferences() {
        let text = "<< /A 12 0 R /B [3 0 R 4 0 R] /C (5 0 R \\) 6 0 R) /D <7 0 8> /E 9 0 obj /F10 0 R /G 11 0 Rx % 13 0 R\n /H 14  0\nR >>"
        let places = PDFReferencePlace.places(in: Array(text.utf8))
        XCTAssertEqual(places.map(\.number), [12, 3, 4, 14])
        XCTAssertEqual(places.first.map { place in String(decoding: Array(text.utf8)[place.range], as: UTF8.self) }, "12 0 R")
    }

    // MARK: Saving

    private func savedFile(from file: Data, edits: [PDFEdit]) throws -> Data {
        let folder = try TemporaryVault.make(for: self).root
        let source = folder.appendingPathComponent("source.pdf"), location = folder.appendingPathComponent("saved.pdf")
        try file.write(to: source)
        let document = try XCTUnwrap(PDFDocument(url: source))
        PDFPageManager.prepareForWriting(document)
        PDFKeptFile.remember(document, editedPageIndices: [], isNeeded: true)
        let writesPagesAnew = try PDFPageManager.replay(edits, on: document)
        XCTAssertTrue(PDFFileService.write(document, to: location, writesPagesAnew: writesPagesAnew))
        return try Data(contentsOf: location)
    }
}
