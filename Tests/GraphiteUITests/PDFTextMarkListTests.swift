/**
 * File: PDFTextMarkListTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The list of a PDF's highlights: read from the file, followed while marks and pages change, and matched
 *              with the notes that link to each.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
import PDFKit
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PDFTextMarkListTests: XCTestCase {
    private var vault: TemporaryVault!
    private var lecture: VaultPath!
    private let list = PDFTextMarkList()

    override func setUp() async throws {
        lecture = try VaultPath("Lecture 1.pdf")
        vault = try TemporaryVault.make(prefix: "PDFTextMarkList", files: ["Notes.md": "# Notes\n"], for: self)
        try vault.writeFile(lecture.rawValue, data: try XCTUnwrap(HighlightedLecturePDF.data()))
    }

    private func openLecture() async throws -> PDFSession {
        try await PDFSession.open(vault.location(of: lecture.rawValue))
    }

    private func selection(of text: String, onPage pageIndex: Int, in session: PDFSession) throws -> PDFSelection {
        let page = try XCTUnwrap(session.document.page(at: pageIndex))
        return try XCTUnwrap(page.selection(for: ((page.string ?? "") as NSString).range(of: text)))
    }

    /// What `change` does, taken back by one undo: a test makes every change in one turn of the run loop, which would be one step.
    private func asOneStep(of session: PDFSession, _ change: () throws -> Void) rethrows {
        session.undoManager.beginUndoGrouping()
        defer { session.undoManager.endUndoGrouping() }
        try change()
    }

    private func texts() -> [String] { list.entries.map { mark in "\(mark.markedText.pageIndex + 1) \(mark.kind.title): \(mark.shownText)" } }

    // MARK: Reading

    func testTheListHoldsTheFilesHighlightWithItsWordsAndPage() async throws {
        let session = try await openLecture()
        XCTAssertFalse(list.isRead, "Nothing is said before the PDF is read.")
        await list.update(from: session)
        XCTAssertTrue(list.isRead)
        XCTAssertEqual(texts(), ["2 Highlight: the bandwidth falls"])
        XCTAssertFalse(session.hasUnsavedChanges)
    }

    func testMarksMadeRecolouredRemovedAndUndoneShowInPageOrder() async throws {
        let session = try await openLecture()
        session.undoManager.groupsByEvent = false
        await list.update(from: session)
        let version = session.pageEdits.textMarks.version
        try asOneStep(of: session) {
            try session.addMarkup(.underline, color: .blue, for: selection(of: "Far below", onPage: 0, in: session))
            try session.addMarkup(.highlight, color: .green, for: selection(of: "As the gain grows", onPage: 0, in: session))
        }
        XCTAssertGreaterThan(session.pageEdits.textMarks.version, version, "The list is asked to read again.")
        await list.update(from: session)
        XCTAssertEqual(texts(), ["1 Highlight: As the gain grows", "1 Underline: Far below", "2 Highlight: the bandwidth falls"], "Down each page, page after page.")
        XCTAssertEqual(list.entries.first?.color, .green)

        let first = try XCTUnwrap(list.entries.first)
        let found = try XCTUnwrap(PDFTextMarkList.annotation(of: first, in: session.document))
        try asOneStep(of: session) { try session.removeMarkup(found.annotation, on: found.page) }
        await list.update(from: session)
        XCTAssertEqual(texts(), ["1 Underline: Far below", "2 Highlight: the bandwidth falls"])
        XCTAssertNil(PDFTextMarkList.annotation(of: first, in: session.document), "A mark taken away is not mistaken for the next one.")

        session.undoManager.undo()
        await list.update(from: session)
        XCTAssertEqual(texts(), ["1 Highlight: As the gain grows", "1 Underline: Far below", "2 Highlight: the bandwidth falls"])
    }

    func testAMarkKeepsItsPageWhenPagesMove() async throws {
        let session = try await openLecture()
        await list.update(from: session)
        try session.apply(.move(from: 1, to: 0))
        await list.update(from: session)
        XCTAssertEqual(texts(), ["1 Highlight: the bandwidth falls"])
        try session.apply(.delete(pages: [0]))
        await list.update(from: session)
        XCTAssertEqual(texts(), [])
    }

    func testOnlyThePagesWithAMarkAreNamedByTheFile() throws {
        let data = try Data(contentsOf: vault.location(of: lecture.rawValue))
        func pages(with subtypes: Set<String>) -> Set<Int>? {
            PDFAnnotationPages.pageNumbers(withSubtypes: subtypes, inFileOf: data) { CGDataProvider(data: data as CFData).flatMap { provider in CGPDFDocument(provider) } }
        }
        XCTAssertEqual(pages(with: ["Highlight", "Underline"]), [2])
        XCTAssertEqual(pages(with: ["StrikeOut"]), [])
    }

    /// A PDF that opens only with a password tells nothing of its pages before it is unlocked, so each is looked at.
    func testTheMarksOfAPDFWithAPasswordAreListed() async throws {
        let location = vault.location(of: "Protected.pdf")
        let document = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(HighlightedLecturePDF.data())))
        XCTAssertTrue(document.write(to: location, withOptions: [.userPasswordOption: "reader", .ownerPasswordOption: "owner"]))
        await list.update(from: try await PDFSession.open(location, password: "reader"))
        XCTAssertEqual(texts(), ["2 Highlight: the bandwidth falls"])
    }

    // MARK: The notes that link to a mark

    func testLinksAndEmbedsInNotesAreMatchedWithTheirMark() async throws {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault.root)
        let session = try await openLecture()
        await list.update(from: session)
        let mark = try XCTUnwrap(list.entries.first)
        let notes = try VaultPath("Notes.md")
        let link = await workspace.pdfTextLink(to: lecture, mark.markedText, showsText: true, for: notes)
        try vault.writeFile("Notes.md", data: Data("# Notes\nSee \(link) and [[Lecture 1.pdf#page=2]].\n".utf8))
        try vault.writeFile("Cards.md", data: Data("!\(link)\n\n[[Lecture 1.pdf#page=1&rect=10,10,60,40]]\n".utf8))
        await workspace.refreshIndexAndRecordChange(for: [notes, try VaultPath("Cards.md")])

        let links = await workspace.linksToPlaces(in: lecture)
        XCTAssertEqual(links.filter { link in mark.isNamed(by: link.region, onPage: link.pageIndex) }.map(\.note.rawValue).sorted(), ["Cards.md", "Notes.md"])
        XCTAssertEqual(links.count, 3, "A link to a page alone names no place on it: \(links)")
        XCTAssertEqual(links.first { link in link.note == notes }?.noteName, "Notes")
    }
}
