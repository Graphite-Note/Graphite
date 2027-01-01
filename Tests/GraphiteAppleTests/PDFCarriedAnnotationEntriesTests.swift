/**
 * File: PDFCarriedAnnotationEntriesTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: What other applications' annotations hold is still in the file after a page or outline change, which makes
 *              PDFKit write every page anew and leave much of it out: attached files, sounds and films, opacity, which comment a
 *              reply answers, links to other files, and keys of their own. So it is when an object under them is changed.
 *
 * Authors: Bahey Shalash
 * Version: 0.12
 * Date: 01/01/2027
 */

import XCTest
import PDFKit
import CoreGraphics
import GraphiteCore
@testable import GraphiteApple
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

final class PDFCarriedAnnotationEntriesTests: XCTestCase {
    private typealias Reading = PDFAnnotationDictionaryReading

    private static let attachedFile = "The attached file, with (parentheses) and \\ backslashes."
    private static let attachment = "/Subtype /FileAttachment /Rect [400 300 420 320] /Name /Paperclip /T (Ann) /Contents (a file) /F 4 "
        + "/FS << /Type /Filespec /F (notes.txt) /UF (notes.txt) /EF << /F \(AnnotatedPDF.object(0)) >> >>"
    private static let attachedStream = AnnotatedPDF.stream("/Type /EmbeddedFile /Subtype /text#2Fplain /Params << /Size 56 >>", attachedFile)
    private static let highlight = "/Subtype /Highlight /Rect [80 600 200 640] /QuadPoints [80 640 200 640 80 600 200 600] /C [1 1 0] /CA 0.5 "
        + "/T (Ann) /Contents (see) /NM (first comment) /Subj (Important) /F 4 /OwnKey << /List [1 2.5 (text) true null /Name] >>"
    private static let reply = "/Subtype /Text /Rect [80 600 100 620] /IRT \(AnnotatedPDF.annotation(0)) /RT /R /Contents (a reply) /T (Bob) "
        + "/NM (reply) /StateModel (Review) /State (Accepted) /F 28"

    private static let squareUnderMarks = "/Subtype /Square /Rect [69 589 221 651] /NM (under) /C [0 0 0] /BS << /W 2 >> /F 4"
    private static let shapeUnderMarks = PDFAnnotationReference(pageIndex: 0, name: "under", annotationType: "Square",
                                                                bounds: CGRect(x: 69, y: 589, width: 152, height: 62))
    private static let changedShape = PDFShape(name: "under", kind: .rectangle, start: CGPoint(x: 75, y: 590), end: CGPoint(x: 225, y: 650),
                                               borderColor: .black, lineWidth: 2)

    // MARK: Files, sounds and films

    func testAnAttachedFileIsTheSameAfterEveryPageAndOutlineChange() throws {
        let blankPage = try PDFTextBoxTestDocuments.blankPageData()
        let changes: [(edit: PDFEdit, pageNumbers: [Int])] = [
            (.move(from: 1, to: 0), [2]), (.delete(pages: [1]), [1]), (.duplicate(page: 0), [1, 2]), (.insert(data: blankPage, at: 0), [2]),
            (.bookmark(page: 0, label: "Beginning"), [1])
        ]
        for form in AnnotatedPDF.Form.allCases {
            let file = AnnotatedPDF.file(annotations: [Self.attachment], objects: [Self.attachedStream], form: form)
            for (change, pageNumbers) in changes {
                let once = try savedFile(from: file, edits: [change])
                for pageNumber in pageNumbers { XCTAssertEqual(try attachedFiles(in: once, pageNumber: pageNumber), ["notes.txt": Self.attachedFile]) }
                let twice = try savedFile(from: once, edits: [.insert(data: blankPage, at: 0)])
                XCTAssertEqual(try attachedFiles(in: twice, pageNumber: pageNumbers[0] + 1), ["notes.txt": Self.attachedFile],
                               "A second change, of \(form)")
            }
        }
    }

    func testAnAttachedFileComesAlongIntoAnotherPDFAndOntoOtherPaper() throws {
        let file = AnnotatedPDF.file(annotations: [Self.attachment], objects: [Self.attachedStream])
        let document = try openedPDF(file)
        PDFPageManager.prepareForWriting(document)
        try PDFPageManager.replay([], on: document)
        let exported = try PDFPageManager.export(pages: [0], from: document)
        XCTAssertEqual(try attachedFiles(in: exported, pageNumber: 1), ["notes.txt": Self.attachedFile])
        for edit in [PDFEdit.insert(data: exported, at: 1), .replacePages(data: [1: exported])] {
            let saved = try savedFile(from: AnnotatedPDF.file(annotations: []), edits: [edit])
            XCTAssertEqual(try attachedFiles(in: saved, pageNumber: 2), ["notes.txt": Self.attachedFile])
        }
    }

    /// From 20 pages with links on, the pages are copied from a PDF written without the links, which was gone again before
    /// its annotations were noted (HUNT-1199).
    func testAnAttachedFileComesAlongWithManyPagesThatHoldLinks() throws {
        let pageCount = PDFLinkTargets.minimumPageCountToTakeLinksOut + 1, firstPageNumber = 6
        let pageReferences = (0..<pageCount).map { pageIndex in "\(firstPageNumber + pageIndex) 0 R" }
        var objects = ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [\(pageReferences.joined(separator: " "))] /Count \(pageCount) >>",
                       Self.attachedStream, "<< /Type /Annot \(Self.attachment.replacingOccurrences(of: AnnotatedPDF.object(0), with: "3 0 R")) >>",
                       "<< /Type /Annot \(Self.highlight) /GraphiteAnnotationName (own name) >>"]
        for pageIndex in 0..<pageCount {
            let link = "<< /Type /Annot /Subtype /Link /Rect [10 10 90 30] /Border [0 0 0] /Dest [\(pageReferences[(pageIndex + 1) % pageCount]) /XYZ 0 700 0] >>"
            objects.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Annots [\(link)\(pageIndex == 0 ? " 4 0 R 5 0 R" : "")] >>")
        }
        let book = ApplePdfFixTests.handWrittenPDF(objects: objects)

        let saved = try savedFile(from: AnnotatedPDF.file(annotations: []), edits: [.insert(data: book, at: 1)])

        XCTAssertEqual(PDFDocument(data: saved)?.pageCount, pageCount + 2)
        XCTAssertEqual(try attachedFiles(in: saved, pageNumber: 2), ["notes.txt": Self.attachedFile])
        try Reading.withAnnotationDictionaries(in: saved, pageNumber: 2) { dictionaries in
            let comment = try XCTUnwrap(dictionaries.first { dictionary in Reading.name("Subtype", in: dictionary) == "Highlight" })
            XCTAssertEqual(Reading.number("CA", in: comment), 0.5)
            XCTAssertEqual(Reading.string("Subj", in: comment), "Important")
            XCTAssertEqual(Reading.string("GraphiteAnnotationName", in: comment), "own name")
        }
    }

    func testSoundsAndFilmsAreStillInTheFile() throws {
        let film = "<< /Type /Filespec /F (film.mp4) /EF << /F \(AnnotatedPDF.object(0)) >> >>"
        let annotations = [
            "/Subtype /Sound /Rect [10 10 30 30] /Sound \(AnnotatedPDF.object(1)) /F 4",
            "/Subtype /Movie /Rect [40 10 60 30] /Movie << /F (film.mov) /Aspect [100 80] >> /F 4",
            "/Subtype /Screen /Rect [70 10 90 30] /P 3 0 R /A << /S /Rendition /OP 0 /AN \(AnnotatedPDF.annotation(2)) "
                + "/R << /S /MR /C << /S /MCD /D \(film) >> >> >> /F 4",
            "/Subtype /RichMedia /Rect [100 10 120 30] /RichMediaContent << /Assets << /Names [(film.mp4) \(film)] >> >> /F 4"
        ]
        let sound = AnnotatedPDF.stream("/Type /Sound /R 8000 /B 8", "some samples")
        let saved = try savedFile(from: AnnotatedPDF.file(annotations: annotations, objects: [Self.attachedStream, sound]), edits: [.move(from: 1, to: 0)])

        try Reading.withAnnotationDictionaries(in: saved, pageNumber: 2) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in Reading.name("Subtype", in: dictionary) }, ["Sound", "Movie", "Screen", "RichMedia"])
            XCTAssertEqual(Self.streamContents(["Sound"], in: dictionaries[0]), "some samples")
            XCTAssertEqual(Self.dictionary(["Movie"], in: dictionaries[1]).flatMap { movie in Reading.string("F", in: movie) }, "film.mov")
            XCTAssertEqual(Self.streamContents(["A", "R", "C", "D", "EF", "F"], in: dictionaries[2]), Self.attachedFile)
            XCTAssertEqual(Self.dictionary(["A", "AN"], in: dictionaries[2]), dictionaries[2], "The film plays in its own annotation.")
            XCTAssertEqual(Self.dictionary(["P"], in: dictionaries[2]).flatMap { page in Reading.name("Type", in: page) }, "Page")
            XCTAssertNotNil(Self.dictionary(["RichMediaContent", "Assets"], in: dictionaries[3]))
        }
    }

    func testAFileIsNamedAsLostOnlyWhereItIs() throws {
        let file = AnnotatedPDF.file(annotations: [Self.attachment, Self.highlight, "/Subtype /FileAttachment /Rect [1 1 20 20]"],
                                     objects: [Self.attachedStream])
        try Reading.withAnnotationDictionaries(in: file) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in PDFStructureInspection.losesContent(dictionary) }, [false, false, false])
        }
        let packedOtherwise = AnnotatedPDF.stream("/Type /EmbeddedFile /Filter /Crypt", "a filter Core Graphics cannot take off")
        try Reading.withAnnotationDictionaries(in: AnnotatedPDF.file(annotations: [Self.attachment], objects: [packedOtherwise])) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in PDFStructureInspection.losesContent(dictionary) }, [true])
        }
    }

    // MARK: Comments and links

    func testOpacityAnswersAndOtherKeysAreKept() throws {
        for form in AnnotatedPDF.Form.allCases {
            let file = AnnotatedPDF.file(annotations: [Self.highlight, Self.reply], form: form)
            let saved = try savedFile(from: file, edits: [.duplicate(page: 0)])
            for pageNumber in [1, 2] {
                try Reading.withAnnotationDictionaries(in: saved, pageNumber: pageNumber) { dictionaries in
                    let comment = try XCTUnwrap(dictionaries.first { dictionary in Reading.name("Subtype", in: dictionary) == "Highlight" })
                    XCTAssertEqual(Reading.number("CA", in: comment), 0.5)
                    XCTAssertEqual(Reading.string("Subj", in: comment), "Important")
                    XCTAssertEqual(Self.dictionary(["OwnKey"], in: comment).map { own in Reading.hasKey("List", in: own) }, true)
                    let answer = try XCTUnwrap(dictionaries.first { dictionary in Reading.name("Subtype", in: dictionary) == "Text" })
                    XCTAssertEqual(Self.dictionary(["IRT"], in: answer), comment, "The answer is to the comment on its own page.")
                    XCTAssertEqual(Reading.name("RT", in: answer), "R")
                    XCTAssertEqual(Reading.string("State", in: answer), "Accepted")
                    XCTAssertFalse(Reading.hasKey(PDFCarriedAnnotationEntries.markKey, in: answer))
                }
            }
        }
    }

    func testAnAnswerToARemovedCommentAnswersNothing() throws {
        let file = AnnotatedPDF.file(annotations: [Self.highlight, Self.reply])
        let comment = try XCTUnwrap(PDFDocument(data: file)?.page(at: 0)?.annotations.first)
        let reference = try XCTUnwrap(PDFAnnotationReference(annotation: comment, pageIndex: 0))

        let saved = try savedFile(from: file, edits: [.removeAnnotation(reference), .move(from: 1, to: 0)])

        try Reading.withAnnotationDictionaries(in: saved, pageNumber: 2) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in Reading.name("Subtype", in: dictionary) }, ["Text"])
            XCTAssertFalse(Reading.hasKey("IRT", in: dictionaries[0]))
            XCTAssertFalse(Reading.hasKey("RT", in: dictionaries[0]))
            XCTAssertEqual(Reading.string("Contents", in: dictionaries[0]), "a reply")
        }
        XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("first comment"), "Nothing of the removed comment stays in the file.")
    }

    /// Without a page change PDFKit leaves an answer as it is, and wrote the deleted comment for it too (HUNT-2009).
    func testAnAnswerToARemovedCommentAnswersNothingWithoutAPageChange() throws {
        let otherAnswer = "/Subtype /Text /Rect [200 600 220 620] /IRT \(AnnotatedPDF.annotation(3)) /Contents (another reply) /NM (other reply) /F 28"
        let otherComment = "/Subtype /Square /Rect [300 300 400 400] /NM (other comment) /Contents (stays) /F 4"
        let removed = PDFAnnotationReference(pageIndex: 0, name: "first comment", annotationType: "Highlight", bounds: .zero)
        for form in AnnotatedPDF.Form.allCases {
            let file = AnnotatedPDF.file(annotations: [Self.highlight, Self.reply, otherAnswer, otherComment], form: form)
            let saved = try savedFile(from: file, edits: [.removeAnnotation(removed)])

            try Reading.withAnnotationDictionaries(in: saved) { dictionaries in
                XCTAssertEqual(dictionaries.map { dictionary in Reading.string("NM", in: dictionary) }, ["reply", "other reply", "other comment"], "\(form)")
                for key in ["IRT", "RT"] { XCTAssertFalse(Reading.hasKey(key, in: dictionaries[0]), "\(key) of \(form)") }
                XCTAssertEqual(Reading.string("Contents", in: dictionaries[0]), "a reply")
                XCTAssertEqual(Reading.string("T", in: dictionaries[0]), "Bob")
                XCTAssertEqual(Reading.string("State", in: dictionaries[0]), "Accepted")
                XCTAssertEqual(Self.dictionary(["IRT"], in: dictionaries[1]), dictionaries[2], "The other answer still names its comment.")
            }
            XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("first comment"), "Nothing of the removed comment stays in the file, \(form).")
            let shown = try XCTUnwrap(PDFDocument(data: saved)?.page(at: 0)).annotations.first { annotation in annotation.persistentName == "reply" }
            XCTAssertEqual(shown?.contents, "a reply")
        }
    }

    /// A changed object is a new annotation of the same name: its answers named the one it replaced.
    func testAnAnswerToAChangedCommentNamesTheCommentAsItIsNow() throws {
        let answer = "/Subtype /Text /Rect [200 600 220 620] /IRT \(AnnotatedPDF.annotation(0)) /RT /R /Contents (a reply) /NM (reply) /F 28"
        let file = AnnotatedPDF.file(annotations: [Self.squareUnderMarks, answer])
        let saved = try savedFile(from: file, edits: [.replaceShape(Self.shapeUnderMarks, with: Self.changedShape)])
        try Reading.withAnnotationDictionaries(in: saved) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in Reading.string("NM", in: dictionary) }, ["under", "reply"])
            XCTAssertEqual(Self.dictionary(["IRT"], in: dictionaries[1]), dictionaries[0])
            XCTAssertEqual(Reading.name("RT", in: dictionaries[1]), "R")
        }
    }

    func testLinksToOtherFilesStillOpenThem() throws {
        let annotations = [
            "/Subtype /Link /Rect [130 10 150 30] /A << /S /GoToR /F (other.pdf) /D [3 /Fit] >>",
            "/Subtype /Link /Rect [160 10 180 30] /A << /S /Launch /F (table.csv) >>",
            "/Subtype /Link /Rect [190 10 210 30] /A << /S /URI /URI (https://example.com/page) >>"
        ]
        let saved = try savedFile(from: AnnotatedPDF.file(annotations: annotations), edits: [.move(from: 1, to: 0)])

        try Reading.withAnnotationDictionaries(in: saved, pageNumber: 2) { dictionaries in
            let actions = try dictionaries.map { dictionary in try XCTUnwrap(Self.dictionary(["A"], in: dictionary)) }
            XCTAssertEqual(actions.map { action in Reading.name("S", in: action) }, ["GoToR", "Launch", "URI"])
            XCTAssertEqual(actions.map { action in Reading.string("F", in: action) }, ["other.pdf", "table.csv", nil])
            XCTAssertEqual(Reading.string("URI", in: actions[2]), "https://example.com/page")
        }
    }

    /// PDFKit writes an appearance for each annotation: an empty one hides it, and an opaque one the words under it.
    func testAnAnnotationWithoutAnAppearanceGetsNone() throws {
        let saved = try savedFile(from: AnnotatedPDF.file(annotations: [Self.highlight, Self.attachment], objects: [Self.attachedStream]),
                                  edits: [.move(from: 1, to: 0)])
        try Reading.withAnnotationDictionaries(in: saved, pageNumber: 2) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in Reading.hasKey("AP", in: dictionary) }, [false, false])
        }
    }

    /// PDFKit draws the marks of a file it wrote again from their colour, opaque, so the second page change hid the words.
    func testAHalfTransparentMarkLooksTheSameAfterEveryChange() throws {
        let appearance = AnnotatedPDF.stream("/Type /XObject /Subtype /Form /BBox [0 0 120 40] /Resources << /ExtGState << /Half << /ca 0.5 >> >> >>",
                                             "/Half gs 1 1 0 rg 0 0 120 40 re f")
        var file = AnnotatedPDF.file(annotations: [Self.squareUnderMarks, Self.highlight + " /AP << /N \(AnnotatedPDF.object(0)) >>"], objects: [appearance])
        let changes: [[PDFEdit]] = [[.move(from: 1, to: 0)], [.move(from: 1, to: 0)], [.replaceShape(Self.shapeUnderMarks, with: Self.changedShape)],
                                    [.duplicate(page: 0)]]
        for change in changes {
            file = try savedFile(from: file, edits: change)
            let document = try XCTUnwrap(PDFDocument(data: file))
            let annotations = (0..<document.pageCount).flatMap { index in document.page(at: index)?.annotations ?? [] }
            let marks = annotations.filter { annotation in annotation.type == "Highlight" }
            XCTAssertFalse(marks.isEmpty)
            for mark in marks { XCTAssertEqual(PDFShapeOpacity.ofTextMark(mark), 0.5, "After \(change)") }
            XCTAssertNil(file.range(of: Data(PDFCarriedAnnotationEntries.markKey.utf8)), "After \(change)")
        }
        let reference = PDFAnnotationReference(pageIndex: 0, name: "first comment", annotationType: "Highlight", bounds: .zero)
        file = try savedFile(from: file, edits: [.recolorMarkup(reference, color: .pink), .move(from: 2, to: 1)])
        let document = try XCTUnwrap(PDFDocument(data: file))
        let recolored = try XCTUnwrap(document.page(at: 0)?.annotations.last)
        XCTAssertEqual(PDFMarkup(annotation: recolored)?.color, .pink)
        XCTAssertEqual(PDFShapeOpacity.ofTextMark(recolored), 0.5)
        try Reading.withAnnotationDictionaries(in: file, pageNumber: 1) { dictionaries in
            XCTAssertNotEqual(Reading.normalAppearanceContent(of: dictionaries[1]), "/Half gs 1 1 0 rg 0 0 120 40 re f")
        }
    }

    func testTheCopyOfAMarkOnADuplicatedPageKnowsItsOpacityWithoutTheOriginal() throws {
        let document = try XCTUnwrap(PDFDocument(data: AnnotatedPDF.file(annotations: [Self.highlight])))
        try PDFPageManager.apply(.duplicate(page: 0), to: document)
        let copy = try XCTUnwrap(document.page(at: 1)?.annotations.first)
        try PDFPageManager.apply(.removeAnnotation(PDFAnnotationReference(annotation: copy, pageIndex: 0)), to: document)
        XCTAssertEqual(document.page(at: 0)?.annotations.count, 0)
        XCTAssertEqual(PDFShapeOpacity.ofTextMark(copy), 0.5)
        let markAddedBack = PDFMarkup(name: "first comment", kind: .highlight, color: .yellow, lineBounds: [copy.bounds])
        try PDFPageManager.apply(.addMarkup(page: 0, markup: markAddedBack), to: document)
        XCTAssertEqual(PDFShapeOpacity.ofTextMark(copy), 0.5, "The original was put back, as by Undo")
    }

    /// An object that is changed stays under the marks over it, which PDFKit gives an appearance as they are added back.
    func testAMarkOverAChangedShapeIsWrittenAsItWas() throws {
        let caret = "/Subtype /Caret /Rect [250 400 260 410] /P 3 0 R /C [0 0 1] /Contents (insert here) /F 4"
        let file = AnnotatedPDF.file(annotations: [Self.squareUnderMarks, Self.highlight, caret, Self.attachment], objects: [Self.attachedStream])
        for otherEdits in [[], [PDFEdit.move(from: 1, to: 0), .move(from: 1, to: 0)]] {
            let saved = try savedFile(from: file, edits: [.replaceShape(Self.shapeUnderMarks, with: Self.changedShape)] + otherEdits)
            try Reading.withAnnotationDictionaries(in: saved, pageNumber: 1) { dictionaries in
                XCTAssertEqual(dictionaries.map { dictionary in Reading.name("Subtype", in: dictionary) }, ["Square", "Highlight", "Caret", "FileAttachment"])
                XCTAssertEqual(dictionaries.dropFirst().map { dictionary in Reading.hasKey("AP", in: dictionary) }, [false, false, false])
                XCTAssertEqual(dictionaries.map { dictionary in Reading.hasKey(PDFCarriedAnnotationEntries.markKey, in: dictionary) },
                               [false, false, false, false])
                XCTAssertTrue(Reading.hasKey("P", in: dictionaries[2]))
                XCTAssertEqual(Reading.number("CA", in: dictionaries[1]), 0.5)
            }
            XCTAssertEqual(try attachedFiles(in: saved, pageNumber: 1), ["notes.txt": Self.attachedFile])
        }
    }

    // MARK: Cropped and encrypted files

    func testACroppedAndTurnedPageKeepsItsAnnotationsWhereTheyWere() throws {
        let redaction = "/Subtype /Redact /Rect [100 600 200 640] /QuadPoints [100 640 200 640 100 600 200 600] /CA 0.5 /F 4"
        let file = AnnotatedPDF.file(annotations: [redaction, Self.attachment], objects: [Self.attachedStream],
                                     page: "/MediaBox [30 50 642 842] /CropBox [40 60 600 800] /Rotate 90")
        let once = try savedFile(from: file, edits: [.move(from: 1, to: 0)])
        let twice = try savedFile(from: once, edits: [.duplicate(page: 1)])
        for (saved, pageNumber) in [(once, 2), (twice, 2), (twice, 3)] {
            try Reading.withAnnotationDictionaries(in: saved, pageNumber: pageNumber) { dictionaries in
                XCTAssertEqual(Reading.numbers("Rect", in: dictionaries[0]), [100, 600, 200, 640])
                XCTAssertEqual(Reading.numbers("QuadPoints", in: dictionaries[0]), [100, 640, 200, 640, 100, 600, 200, 600])
                XCTAssertEqual(Reading.numbers("Rect", in: dictionaries[1]), [400, 300, 420, 320])
            }
            XCTAssertEqual(try attachedFiles(in: saved, pageNumber: pageNumber), ["notes.txt": Self.attachedFile])
            XCTAssertEqual(try wordsOfPage(pageNumber, in: saved), AnnotatedPDF.words)
        }
    }

    /// The text and streams of an encrypted file have keys of their objects, so what is put back into one is what has none.
    /// Its words and its marks stay whole.
    func testAnEncryptedFileKeepsItsWordsMarksAndNumbers() throws {
        let redaction = "/Subtype /Redact /Rect [100 600 200 640] /QuadPoints [100 640 200 640 100 600 200 600] /CA 0.5 /OverlayText (secret) "
            + "/T (Somebody) /F 4"
        let plain = AnnotatedPDF.file(annotations: [Self.highlight, Self.reply, redaction, Self.attachment], objects: [Self.attachedStream])
        let encrypted = try XCTUnwrap(PDFDocument(data: plain)?.dataRepresentation(options: [PDFDocumentWriteOption.ownerPasswordOption: "owner"]))
        XCTAssertEqual(PDFDocument(data: encrypted)?.isEncrypted, true)

        let once = try savedFile(from: encrypted, edits: [.move(from: 1, to: 0)])
        let twice = try savedFile(from: once, edits: [.move(from: 1, to: 0)])

        for (saved, pageNumber) in [(once, 2), (twice, 1)] {
            let document = try XCTUnwrap(PDFDocument(data: saved))
            XCTAssertTrue(document.isEncrypted)
            XCTAssertFalse(document.isLocked)
            // PDFKit of iOS 26 applies the mark as it encrypts the test's file, before anything is saved: no mark and no words are left to keep.
            if PDFKeptFile.isNeeded { continue }
            XCTAssertEqual(try wordsOfPage(pageNumber, in: saved), AnnotatedPDF.words, "The words under the mark are not taken out.")
            try Reading.withAnnotationDictionaries(in: saved, pageNumber: pageNumber) { dictionaries in
                XCTAssertEqual(dictionaries.map { dictionary in Reading.name("Subtype", in: dictionary) }, ["Highlight", "Text", "Redact", "FileAttachment"])
                XCTAssertEqual(Reading.numbers("QuadPoints", in: dictionaries[2]), [100, 640, 200, 640, 100, 600, 200, 600])
                XCTAssertEqual(Reading.string("OverlayText", in: dictionaries[2]), "secret")
                XCTAssertEqual(Reading.string("T", in: dictionaries[2]), "Somebody")
                XCTAssertEqual(Reading.number("CA", in: dictionaries[0]), 0.5)
                XCTAssertEqual(Self.dictionary(["IRT"], in: dictionaries[1]), dictionaries[0])
                XCTAssertTrue(dictionaries.allSatisfy { dictionary in !Reading.hasKey(PDFCarriedAnnotationEntries.markKey, in: dictionary) })
            }
        }
    }

    /// A page exported from an encrypted PDF came without the formatting of its comments (HUNT-2007). Its files: `PDFEncryptedPageExportTests`.
    func testAPageExportedFromAnEncryptedPDFKeepsFormattedComments() async throws {
        let formattedText = "<body><p>a <b>bold</b> reply</p></body>"
        let plain = AnnotatedPDF.file(annotations: [Self.highlight, Self.reply + " /RC (\(formattedText))"])
        let encrypted = try XCTUnwrap(PDFDocument(data: plain)?.dataRepresentation(options: [PDFDocumentWriteOption.ownerPasswordOption: "owner"]))
        // PDFKit of iOS 26 draws the test's file anew as it encrypts it, without what is to be kept.
        if PDFKeptFile.isNeeded { return }
        let location = try TemporaryVault.make(for: self).writeFile("encrypted.pdf", data: encrypted)
        try Reading.withAnnotationDictionaries(in: encrypted) { dictionaries in
            XCTAssertEqual(Reading.string("RC", in: dictionaries[1]), formattedText, "The file the test starts from")
        }

        let exported = try await PDFFileService().export(baselineURL: location, edits: [], pages: [0])

        XCTAssertEqual(PDFDocument(data: exported)?.isEncrypted, true)
        XCTAssertEqual(try wordsOfPage(1, in: exported), AnnotatedPDF.words)
        try Reading.withAnnotationDictionaries(in: exported) { dictionaries in
            XCTAssertEqual(dictionaries.map { dictionary in Reading.name("Subtype", in: dictionary) }, ["Highlight", "Text"])
            XCTAssertEqual(Reading.string("RC", in: dictionaries[1]), formattedText)
            XCTAssertFalse(Reading.hasKey(PDFPageManager.textBoxRichTextKey.rawValue, in: dictionaries[1]))
            XCTAssertEqual(Reading.string("Contents", in: dictionaries[1]), "a reply")
        }
    }

    // MARK: Reading

    private func wordsOfPage(_ pageNumber: Int, in file: Data) throws -> String? {
        try XCTUnwrap(PDFDocument(data: file)?.page(at: pageNumber - 1)).string?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The files attached to a page: what each holds, by its name.
    private func attachedFiles(in file: Data, pageNumber: Int) throws -> [String: String] {
        var files: [String: String] = [:]
        try Reading.withAnnotationDictionaries(in: file, pageNumber: pageNumber) { dictionaries in
            for dictionary in dictionaries where Reading.name("Subtype", in: dictionary) == "FileAttachment" {
                let name = Self.dictionary(["FS"], in: dictionary).flatMap { specification in Reading.string("UF", in: specification) }
                files[name ?? "no name"] = Self.streamContents(["FS", "EF", "F"], in: dictionary)
            }
        }
        return files
    }

    private static func dictionary(_ path: [String], in dictionary: CGPDFDictionaryRef) -> CGPDFDictionaryRef? {
        path.reduce(dictionary) { current, key in
            var next: CGPDFDictionaryRef?
            guard let current, CGPDFDictionaryGetDictionary(current, key, &next) else { return nil }
            return next
        }
    }

    private static func streamContents(_ path: [String], in dictionary: CGPDFDictionaryRef) -> String? {
        var stream: CGPDFStreamRef?
        var format = CGPDFDataFormat.raw
        guard let holder = self.dictionary(path.dropLast(), in: dictionary), let key = path.last, CGPDFDictionaryGetStream(holder, key, &stream),
              let stream, let contents = CGPDFStreamCopyData(stream, &format) else { return nil }
        return String(decoding: contents as Data, as: UTF8.self)
    }

    /// The file as saving leaves it: the edits replayed, written and compacted.
    private func savedFile(from file: Data, edits: [PDFEdit]) throws -> Data {
        let location = try TemporaryVault.make(for: self).root.appendingPathComponent("annotated.pdf")
        let document = try openedPDF(file)
        PDFPageManager.prepareForWriting(document)
        let writesPagesAnew = try PDFPageManager.replay(edits, on: document)
        XCTAssertTrue(PDFFileService.write(document, to: location, writesPagesAnew: writesPagesAnew))
        return try Data(contentsOf: location)
    }
}
