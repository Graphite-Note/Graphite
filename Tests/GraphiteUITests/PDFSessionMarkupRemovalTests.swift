/**
 * File: PDFSessionMarkupRemovalTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Removing several text marks at once through the PDF session, as the iPad's eraser does with the marks
 *              one stroke passed over: one step across pages, undone and redone whole, no step for none; and a mark of
 *              another application, which comes back as that application wrote it, or, once its removal was saved,
 *              as opaque as it was and with its comment, its dates and its subject.
 *
 * Authors: Bahey Shalash
 * Version: 0.41
 * Date: 30/12/2026
 */

import XCTest
import CoreText
import PDFKit
import GraphiteApple
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

@MainActor
final class PDFSessionMarkupRemovalTests: XCTestCase {
    private static let pageTexts = ["The gain sets the bandwidth of the stage.", "A second page with its own line of text."]
    private static let pageSize = CGSize(width: 400, height: 600)

    private func openSession() async throws -> PDFSession {
        let location = try TemporaryVault.make(prefix: "PDFSessionMarkupRemoval", for: self).location(of: "Lecture.pdf")
        var mediaBox = CGRect(origin: .zero, size: Self.pageSize)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
        for pageText in Self.pageTexts {
            context.beginPDFPage(nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: pageText, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
            context.textPosition = CGPoint(x: 40, y: 500)
            CTLineDraw(line, context)
            context.endPDFPage()
        }
        context.closePDF()
        let session = try await PDFSession.open(location)
        session.undoManager.groupsByEvent = false
        return session
    }

    private func mark(_ kind: PDFMarkupKind, _ text: String, onPage pageIndex: Int, in session: PDFSession) throws {
        let page = try XCTUnwrap(session.document.page(at: pageIndex))
        let selection = try XCTUnwrap(page.selection(for: (Self.pageTexts[pageIndex] as NSString).range(of: text)))
        session.undoManager.beginUndoGrouping()
        defer { session.undoManager.endUndoGrouping() }
        try session.addMarkup(kind, color: kind == .highlight ? .yellow : .red, for: selection)
    }

    private func marks(onPage pageIndex: Int, in session: PDFSession) -> [PDFAnnotation] {
        session.document.page(at: pageIndex)?.annotations.filter { annotation in PDFMarkup(annotation: annotation) != nil } ?? []
    }

    private func removeAsOneStep(_ marks: [(annotation: PDFAnnotation, page: PDFPage)], in session: PDFSession) throws {
        session.undoManager.beginUndoGrouping()
        defer { session.undoManager.endUndoGrouping() }
        try session.removeMarkups(marks)
    }

    func testThreeMarksOnTwoPagesAreRemovedAsOneStepThatOneUndoPutsBack() async throws {
        let session = try await openSession()
        try mark(.highlight, "gain", onPage: 0, in: session)
        try mark(.underline, "bandwidth", onPage: 0, in: session)
        try mark(.highlight, "second page", onPage: 1, in: session)
        let firstPage = try XCTUnwrap(session.document.page(at: 0))
        let secondPage = try XCTUnwrap(session.document.page(at: 1))
        let marksBefore = (marks(onPage: 0, in: session) + marks(onPage: 1, in: session)).compactMap(PDFMarkup.init(annotation:))
        XCTAssertEqual(marksBefore.count, 3)

        try removeAsOneStep(marks(onPage: 0, in: session).map { ($0, firstPage) } + marks(onPage: 1, in: session).map { ($0, secondPage) }, in: session)

        XCTAssertTrue(marks(onPage: 0, in: session).isEmpty)
        XCTAssertTrue(marks(onPage: 1, in: session).isEmpty)
        XCTAssertEqual(session.undoAvailability.undoActionName, "Remove Marks")
        session.undoAvailability.undo()
        let marksAfterUndo = (marks(onPage: 0, in: session) + marks(onPage: 1, in: session)).compactMap(PDFMarkup.init(annotation:))
        XCTAssertEqual(Set(marksAfterUndo.map(\.kind.title)), Set(marksBefore.map(\.kind.title)))
        XCTAssertEqual(marks(onPage: 0, in: session).count, 2, "One undo puts both marks of the first page back.")
        XCTAssertEqual(marks(onPage: 1, in: session).count, 1, "And the second page's.")
        XCTAssertEqual(marksAfterUndo.map(\.lineBounds), marksBefore.map(\.lineBounds), "Each where it was.")
        session.undoAvailability.redo()
        XCTAssertTrue(marks(onPage: 0, in: session).isEmpty && marks(onPage: 1, in: session).isEmpty, "Redo removes all three again.")
    }

    func testOneMarkRemovedIsNamedForItsKind() async throws {
        let session = try await openSession()
        try mark(.underline, "bandwidth", onPage: 0, in: session)
        let page = try XCTUnwrap(session.document.page(at: 0))

        try removeAsOneStep(marks(onPage: 0, in: session).map { ($0, page) }, in: session)

        XCTAssertEqual(session.undoAvailability.undoActionName, "Remove \(PDFMarkupKind.underline.title)")
    }

    /// One page with a highlight as Acrobat writes one, half see-through, which PDFKit neither tells nor writes.
    /// - Parameter name: The entry that names the mark, which Preview leaves out.
    private func openSessionWithAMarkOfAnotherApplication(name: String = "/NM (theirs)") async throws -> (session: PDFSession, location: URL) {
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] /Annots [4 0 R] >>",
            "<< /Type /Annot /Subtype /Highlight /Rect [60 495 150 515] /QuadPoints [60 515 150 515 60 495 150 495] /C [1 0.8 0] /CA 0.5 \(name) /Subj (Seminar) /T (Anna) /Contents (Why?) /M (D:20240102030405Z) /CreationDate (D:20230102030405Z) >>",
        ]
        var text = "%PDF-1.7\n", offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(text.utf8.count)
            text += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let tableOffset = text.utf8.count
        text += "xref\n0 5\n0000000000 65535 f \n" + offsets.map { offset in String(format: "%010d 00000 n \n", offset) }.joined()
        text += "trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n\(tableOffset)\n%%EOF\n"
        let location = try TemporaryVault.make(prefix: "PDFSessionMarkupRemoval", for: self).location(of: "Marked.pdf")
        try Data(text.utf8).write(to: location)
        let session = try await PDFSession.open(location)
        session.undoManager.groupsByEvent = false
        return (session, location)
    }

    /// The opacity written for each annotation of the first page, nil for one without.
    private func writtenOpacities(at location: URL) throws -> [Double?] {
        let document = try XCTUnwrap(CGPDFDocument(location as CFURL))
        var annotations: CGPDFArrayRef?
        let page = try XCTUnwrap(document.page(at: 1)?.dictionary)
        guard CGPDFDictionaryGetArray(page, "Annots", &annotations), let annotations else { return [] }
        return (0..<CGPDFArrayGetCount(annotations)).map { index in
            var annotation: CGPDFDictionaryRef?, opacity: CGPDFReal = 0
            guard CGPDFArrayGetDictionary(annotations, index, &annotation), let annotation, CGPDFDictionaryGetNumber(annotation, "CA", &opacity) else { return nil }
            return Double(opacity)
        }
    }

    func testARemovalUndoneLeavesAnotherApplicationsMarkAsItWasWritten() async throws {
        let (session, location) = try await openSessionWithAMarkOfAnotherApplication()
        let page = try XCTUnwrap(session.document.page(at: 0))

        try removeAsOneStep(marks(onPage: 0, in: session).map { ($0, page) }, in: session)
        session.undoAvailability.undo()
        try await session.save()

        XCTAssertEqual(marks(onPage: 0, in: session).count, 1)
        XCTAssertEqual(try writtenOpacities(at: location), [0.5])

        session.undoAvailability.redo()
        try await session.save()
        XCTAssertEqual(marks(onPage: 0, in: session).count, 0)
        XCTAssertEqual(try writtenOpacities(at: location), [])
    }

    /// The first page's mark as the saved file holds it, opened anew.
    private func markInFile(at location: URL) throws -> PDFMarkup {
        let document = try XCTUnwrap(PDFDocument(url: location))
        let written = try XCTUnwrap(document.page(at: 0)).annotations.compactMap(PDFMarkup.withOpacity(of:))
        XCTAssertEqual(written.count, 1, "One mark, not two of it.")
        return try XCTUnwrap(written.first)
    }

    func testAnotherApplicationsMarkBackAfterItsRemovalWasSavedKeepsItsOpacityAndComment() async throws {
        let (session, location) = try await openSessionWithAMarkOfAnotherApplication()
        let page = try XCTUnwrap(session.document.page(at: 0))

        try removeAsOneStep(marks(onPage: 0, in: session).map { ($0, page) }, in: session)
        try await session.save()
        XCTAssertEqual(try writtenOpacities(at: location), [])
        session.undoAvailability.undo()
        try await session.save()

        let details = try XCTUnwrap(markInFile(at: location).originalDetails)
        XCTAssertEqual(details.alpha, 0.5, accuracy: 0.001)
        XCTAssertEqual(details.note, "Why?")
        XCTAssertEqual(details.author, "Anna")

        session.undoAvailability.redo()
        try await session.save()
        XCTAssertEqual(try writtenOpacities(at: location), [], "The mark made again is found and removed again.")
    }

    /// Such a mark came back with the time of the save as its date, and without a subject.
    func testAnotherApplicationsMarkMadeAgainKeepsItsDatesAndSubject() async throws {
        for (name, isSavedBetween) in [("/NM (theirs)", true), ("", true), ("", false)] {
            let (session, location) = try await openSessionWithAMarkOfAnotherApplication(name: name)
            let page = try XCTUnwrap(session.document.page(at: 0))

            try removeAsOneStep(marks(onPage: 0, in: session).map { ($0, page) }, in: session)
            if isSavedBetween { try await session.save() }
            session.undoAvailability.undo()
            try await session.save()

            let details = try XCTUnwrap(markInFile(at: location).originalDetails)
            XCTAssertEqual(details.subject, "Seminar", name)
            XCTAssertEqual(details.modificationDate, Date(timeIntervalSince1970: 1_704_164_645), name)
            XCTAssertEqual(details.writtenCreationDate, "D:20230102030405Z", name)
        }
    }

    func testAnotherApplicationsMarkStaysAsOpaqueInAnotherColor() async throws {
        let (session, location) = try await openSessionWithAMarkOfAnotherApplication()
        let page = try XCTUnwrap(session.document.page(at: 0))

        session.undoManager.beginUndoGrouping()
        try session.recolorMarkup(try XCTUnwrap(marks(onPage: 0, in: session).first), on: page, to: .blue)
        session.undoManager.endUndoGrouping()
        try await session.save()
        let recolored = try markInFile(at: location)
        XCTAssertTrue(recolored.hasColor(.blue))
        XCTAssertEqual(try XCTUnwrap(recolored.originalDetails).alpha, 0.5, accuracy: 0.001)

        session.undoAvailability.undo()
        try await session.save()
        let restored = try XCTUnwrap(markInFile(at: location).originalDetails)
        XCTAssertEqual(restored.green, 0.8, accuracy: 0.001)
        XCTAssertEqual(restored.alpha, 0.5, accuracy: 0.001)
    }

    /// Undoing Underline, or the removal of a mark, put the mark on top of the tape that covered it (HUNT-2008).
    func testAMarkPutBackByUndoIsUnderTheTapeThatCoveredIt() async throws {
        for savesBeforeUndo in [false, true] {
            let session = try await openSession()
            let page = try XCTUnwrap(session.document.page(at: 0))
            let order = { page.annotations.filter { annotation in annotation.type != "Popup" }.map { annotation in annotation.persistentName ?? "" } }
            try mark(.underline, "gain", onPage: 0, in: session)
            try mark(.underline, "bandwidth", onPage: 0, in: session)
            var tape = PDFShape(name: "tape", kind: .rectangle, start: CGPoint(x: 35, y: 490), end: CGPoint(x: 300, y: 525), borderColor: .black, lineWidth: 1)
            tape.isTape = true
            session.undoManager.beginUndoGrouping()
            try session.addShape(tape, on: page)
            session.undoManager.endUndoGrouping()
            try await session.save()
            let formerOrder = order()
            XCTAssertEqual(formerOrder.count, 3)
            XCTAssertEqual(formerOrder.last, "tape")

            // The two underlines and the words between them become one mark.
            try mark(.underline, "gain sets the bandwidth", onPage: 0, in: session)
            XCTAssertEqual(order().count, 2)
            if savesBeforeUndo { try await session.save() }
            session.undoAvailability.undo()
            XCTAssertEqual(order(), formerOrder, "Underline undone, saved before: \(savesBeforeUndo)")

            try removeAsOneStep(marks(onPage: 0, in: session).map { ($0, page) }, in: session)
            if savesBeforeUndo { try await session.save() }
            session.undoAvailability.undo()
            XCTAssertEqual(order(), formerOrder, "The removal undone, saved before: \(savesBeforeUndo)")
            session.undoAvailability.redo()
            XCTAssertEqual(order(), ["tape"])
            session.undoAvailability.undo()

            try await session.save()
            let saved = try XCTUnwrap(PDFDocument(url: session.location)?.page(at: 0))
            XCTAssertEqual(saved.annotations.compactMap(\.persistentName), formerOrder, "The saved file, saved before: \(savesBeforeUndo)")
        }
    }

    func testNoMarksOrMarksAlreadyGoneMakeNoStep() async throws {
        let session = try await openSession()
        try mark(.highlight, "gain", onPage: 0, in: session)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let gone = try XCTUnwrap(marks(onPage: 0, in: session).first)
        try removeAsOneStep([(gone, page)], in: session)
        let actionAfterRemoval = session.undoAvailability.undoActionName

        // Outside an undo group, which would itself count as a step: with grouping by event off, registering a step
        // here would raise, so none is made.
        try session.removeMarkups([])
        try session.removeMarkups([(gone, page)])

        XCTAssertEqual(session.undoAvailability.undoActionName, actionAfterRemoval, "No new step for none, nor for a mark already removed.")
        session.undoAvailability.undo()
        XCTAssertEqual(marks(onPage: 0, in: session).count, 1, "The one undo left is the first removal's.")
    }
}
