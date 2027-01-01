/**
 * File: PDFLinksOfNewAndMovedPagesTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: Where the links on a PDF's pages lead after pages of another PDF are inserted, pages are deleted and put
 *              back, a page is duplicated or moved, in the shown document and in the saved file, and on an imported notebook's pages.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */
import CoreGraphics
import PDFKit
import XCTest
import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif
#if canImport(NotebookImport)
import NotebookImport
#endif
@testable import GraphiteApple

@MainActor
final class PDFLinksOfNewAndMovedPagesTests: XCTestCase {
    /// Pages told apart by their heights, `firstHeight`, `firstHeight + 1` and so on. A link is a page's index and the index it
    /// leads to; every second one leads there through an action, as many programs write it.
    private static func pdf(pageCount: Int, firstHeight: Int, links: [(from: Int, to: Int)]) -> Data {
        let firstLinkNumber = 3 + pageCount
        var objects = ["<< /Type /Catalog /Pages 2 0 R >>",
                       "<< /Type /Pages /Kids [\((0..<pageCount).map { pageIndex in "\(3 + pageIndex) 0 R" }.joined(separator: " "))] /Count \(pageCount) >>"]
        for pageIndex in 0..<pageCount {
            let pageLinks = links.indices.filter { linkIndex in links[linkIndex].from == pageIndex }
            objects.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 \(firstHeight + pageIndex)] /Annots ["
                           + pageLinks.map { linkIndex in "\(firstLinkNumber + linkIndex) 0 R" }.joined(separator: " ") + "] >>")
        }
        for (linkIndex, link) in links.enumerated() {
            // A link to no page of the file names nothing, as those another program leaves when it takes pages out.
            let destination = "[\(link.to < pageCount ? "\(3 + link.to) 0 R" : "null") /XYZ 0 300 0]"
            objects.append("<< /Type /Annot /Subtype /Link /Rect [10 \(10 + 30 * linkIndex) 100 \(30 + 30 * linkIndex)] /Border [0 0 0] "
                           + (linkIndex.isMultiple(of: 2) ? "/Dest \(destination)" : "/A << /S /GoTo /D \(destination) >>") + " >>")
        }
        return ApplePdfFixTests.handWrittenPDF(objects: objects)
    }

    /// Each link as "height of its page>height of the page it leads to", 0 when it leads nowhere.
    private func links(of document: PDFDocument) -> [String] {
        func height(_ page: PDFPage) -> Int { Int(page.bounds(for: .mediaBox).height) }
        return (0..<document.pageCount).compactMap(document.page(at:)).flatMap { page in
            PDFPageManager.links(on: page).map { link in
                let target = (link.destination ?? (link.action as? PDFActionGoTo)?.destination)?.page
                return "\(height(page))>\(target.map(height) ?? 0)"
            }
        }
    }

    /// The links after `edits`, in the shown document and in the file saved with them.
    private func check(_ edits: [PDFEdit], on original: Data, lead expected: [String], _ situation: String, line: UInt = #line) throws {
        let shown = try XCTUnwrap(PDFDocument(data: original))
        PDFPageManager.prepareForDisplay(shown)
        for edit in edits { try PDFPageManager.apply(edit, to: shown) }
        XCTAssertEqual(links(of: shown), expected, "\(situation), shown", line: line)
        let written = try openedPDF(original)
        PDFPageManager.prepareForWriting(written)
        try PDFPageManager.replay(edits, on: written)
        let saved = try XCTUnwrap(PDFPageManager.writtenData(of: written).flatMap(PDFDocument.init(data:)))
        XCTAssertEqual(links(of: saved), expected, "\(situation), saved", line: line)
    }

    private let lecture = PDFLinksOfNewAndMovedPagesTests.pdf(pageCount: 5, firstHeight: 401, links: [(0, 2), (0, 3), (3, 0)])
    private let handout = PDFLinksOfNewAndMovedPagesTests.pdf(pageCount: 3, firstHeight: 501, links: [(0, 2), (0, 1), (1, 1), (2, 0)])
    private let lectureLinks = ["401>403", "401>404", "404>401"]
    private let handoutLinks = ["501>503", "501>502", "502>502", "503>501"]

    func testTheLinksOfAnInsertedPDFLeadToItsOwnPages() throws {
        try check([.insert(data: handout, at: 5)], on: lecture, lead: lectureLinks + handoutLinks, "after the last page")
        try check([.insert(data: handout, at: 0)], on: lecture, lead: handoutLinks + lectureLinks, "before the first page")
        try check([.insert(data: handout, at: 1)], on: lecture, lead: ["401>403", "401>404"] + handoutLinks + ["404>401"], "in the middle")
    }

    func testTheLinksOfAnInsertedPDFFollowPagesMovedOrDeletedAfterIt() throws {
        // The handout is pages 6 to 8: its last page goes to the front, then its first page goes.
        try check([.insert(data: handout, at: 5), .move(from: 7, to: 0)], on: lecture,
                  lead: ["503>501"] + lectureLinks + ["501>503", "501>502", "502>502"], "a page moved")
        try check([.insert(data: handout, at: 5), .delete(pages: [5])], on: lecture, lead: lectureLinks + ["502>502", "503>0"], "a page deleted")
    }

    func testLinksBetweenPagesDeletedTogetherAreRightAgainAfterUndo() throws {
        let original = Self.pdf(pageCount: 5, firstHeight: 401, links: [(1, 1), (1, 2), (2, 1), (2, 4), (3, 2)])
        let document = try XCTUnwrap(PDFDocument(data: original))
        let copy = try PDFPageManager.export(pages: [1, 2, 3], from: document)
        let destinations = PDFRemovedPageDestinations(deletingPagesAt: [1, 2, 3], from: try XCTUnwrap(PDFDocument(data: original)))
        try check([.delete(pages: [1, 2, 3]), .insert(data: copy, at: 1), .restoreDestinations(destinations)], on: original,
                  lead: ["402>402", "402>403", "403>402", "403>405", "404>403"], "put back")
    }

    func testLinksToAPageMovedStillLeadToIt() throws {
        // Nobody looked at the page with the links before the move, as when it was never scrolled to.
        try check([.move(from: 0, to: 4)], on: lecture, lead: ["404>401", "401>403", "401>404"], "the first page moved to the end")
        try check([.duplicate(page: 3), .move(from: 0, to: 5)], on: lecture, lead: ["404>401", "404>401", "401>403", "401>404"],
                  "a page duplicated before the page its link opens moved")
    }

    func testTheLinksOfADuplicatedPageLeadWhereItsOwnDo() throws {
        try check([.duplicate(page: 0), .duplicate(page: 1)], on: lecture, lead: ["401>403", "401>404", "401>403", "401>404", "401>403", "401>404", "404>401"],
                  "a copy of a copy")
        try check([.duplicate(page: 3), .duplicate(page: 4), .delete(pages: [3])], on: lecture, lead: ["401>403", "401>0", "404>401", "404>401"],
                  "the page copied deleted")
        try check([.delete(pages: [2]), .duplicate(page: 0)], on: lecture, lead: ["401>0", "401>404", "401>0", "401>404", "404>401"],
                  "a copy of a page whose link opened a deleted page")
        try check([.insert(data: handout, at: 0), .duplicate(page: 0)], on: lecture, lead: ["501>503", "501>502"] + handoutLinks + lectureLinks,
                  "a page of an inserted PDF")
    }

    func testALinkToAPageTheFileLacksLeadsNowhere() throws {
        // As when another program took a chapter's pages out of a book: PDFKit wrote such a link as one to the first page.
        let chapter = Self.pdf(pageCount: 3, firstHeight: 501, links: [(1, 9), (1, 2), (2, 9)])
        let chapterLinks = ["502>0", "502>503", "503>0"]
        try check([.rotate(page: 0, clockwise: true), .rotate(page: 0, clockwise: false)], on: chapter, lead: chapterLinks, "nothing moved")
        try check([.move(from: 0, to: 2)], on: chapter, lead: chapterLinks, "a page moved")
        try check([.bookmark(page: 0, label: "Start")], on: chapter, lead: chapterLinks, "a bookmark added")
        try check([.insert(data: chapter, at: 5)], on: lecture, lead: lectureLinks + chapterLinks, "inserted into another PDF")
        try check([.duplicate(page: 2), .delete(pages: [2])], on: chapter, lead: ["502>0", "502>0", "503>0"], "a page duplicated and deleted")
    }

    func testAnOutlineEntryOfAPageTheFileLacksOpensNothing() throws {
        // The table of contents of a whole book, in a file with one chapter of it: PDFKit wrote the other chapters as the first page.
        let chapter = ApplePdfFixTests.handWrittenPDF(objects: [
            "<< /Type /Catalog /Pages 2 0 R /Outlines 5 0 R >>", "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 501] >>", "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 502] >>",
            "<< /Type /Outlines /First 6 0 R /Last 7 0 R /Count 2 >>",
            "<< /Title (Held) /Parent 5 0 R /Dest [4 0 R /XYZ 0 300 0] /Next 7 0 R >>", "<< /Title (Lacking) /Parent 5 0 R /Dest [null /XYZ 0 300 0] /Prev 6 0 R >>",
        ])
        for edit in [PDFEdit.move(from: 0, to: 1), .insert(data: handout, at: 0), .duplicate(page: 0), .bookmark(page: 0, label: "Start"), .delete(pages: [0])] {
            let written = try XCTUnwrap(PDFDocument(data: chapter))
            PDFPageManager.prepareForWriting(written)
            try PDFPageManager.replay([edit], on: written)
            let saved = try XCTUnwrap(PDFPageManager.writtenData(of: written).flatMap(PDFDocument.init(data:)))
            let entries = (0..<2).compactMap { entryIndex in saved.outlineRoot?.child(at: entryIndex) }
            XCTAssertEqual(entries.map(\.label), ["Held", "Lacking"], "\(edit)")
            XCTAssertEqual(entries.map { entry in entry.destination?.page?.bounds(for: .mediaBox).height }, [502, nil], "\(edit)")
        }
    }

    func testAPDFWithLinksOnManyPagesIsInsertedWithoutCopyingWhatTheyLeadTo() throws {
        let pageCount = PDFLinkTargets.minimumPageCountToTakeLinksOut + 4
        let pageLinks = (0..<pageCount).flatMap { pageIndex in [(from: pageIndex, to: (pageIndex + 5) % pageCount), (from: pageIndex, to: (pageIndex * 7) % pageCount)] }
        let book = Self.pdf(pageCount: pageCount, firstHeight: 601, links: pageLinks)
        let bookLinks = pageLinks.map { link in "\(601 + link.from)>\(601 + link.to)" }
        let targets = PDFLinkTargets(in: try XCTUnwrap(PDFDocument(data: book)))
        let bytesWithoutLinks = try XCTUnwrap(targets.dataWithoutLinks(from: book), "Each page would bring all the pages it links to along.")
        XCTAssertEqual(links(of: try XCTUnwrap(PDFDocument(data: bytesWithoutLinks))), pageLinks.map { link in "\(601 + link.from)>0" })
        try check([.insert(data: book, at: 5)], on: lecture, lead: lectureLinks + bookLinks, "inserted")
        try check([.insert(data: book, at: 0), .move(from: 0, to: pageCount + 4)], on: lecture, lead: bookLinks.dropFirst(2) + lectureLinks + bookLinks.prefix(2),
                  "inserted, and its first page moved to the end")
        // Made ready ahead, as an import and Undo have them; put back from where they are kept, their links are not read again.
        let preparedPages = try PDFPagesToInsert(data: book).prepared()
        XCTAssertEqual(links(of: try XCTUnwrap(PDFDocument(data: preparedPages.data))), pageLinks.map { link in "\(601 + link.from)>0" })
        try check([.insert(pages: preparedPages, at: 5)], on: lecture, lead: lectureLinks + bookLinks, "prepared")
        let keptPages = preparedPages.with(data: Data()).with(data: preparedPages.data)
        try check([.insert(pages: keptPages, at: 5)], on: lecture, lead: lectureLinks + bookLinks, "prepared, kept and read back")
        XCTAssertEqual(try keptPages.prepared().data, preparedPages.data, "Nothing is written again.")
        try check([.insert(pages: PDFPagesToInsert(data: handout).prepared(), at: 5)], on: lecture, lead: lectureLinks + handoutLinks, "few links, prepared")
        XCTAssertThrowsError(try PDFPagesToInsert(data: Data("not a PDF".utf8)).prepared())
    }

    private struct PaperFile: ImportSourceFiles {
        let contents: Data
        func contents(of file: ImportedSourceFile) throws -> Data { contents }
    }

    /// The links of a notebook imported on the pages of `paper`, by their numbers from 1; nil is a page without paper of its own.
    private func linksOfNotebook(on paper: Data, firstHeight: Int, pageNumbers: [Int?]) throws -> [String] {
        let file = ImportedSourceFile(path: try XCTUnwrap(NotebookArchivePath(validating: "lecture.pdf")))
        let plans = pageNumbers.enumerated().map { pageIndex, pageNumber in
            ImportedPagePlan(sourcePageNumber: pageIndex + 1, sizeInPoints: CGSize(width: 300, height: pageNumber.map { firstHeight + $0 - 1 } ?? 300),
                             background: pageNumber.map { .pdfPage(file, pageNumber: $0) } ?? .plainColor(NotebookImportColor(red: 1, green: 1, blue: 1, alpha: 1)),
                             strokes: [], isBookmarked: false, report: [])
        }
        let destination = try TemporaryVault.make(prefix: "PDFLinksOfImportedPages", for: self).location(of: "Imported.pdf")
        _ = try NotebookImportWriter(fileWriter: AtomicFileWriter()).write(sourcePageCount: plans.count, outcomeForPage: { pageIndex in .planned(plans[pageIndex]) },
                                                                           outline: [], sourceFiles: PaperFile(contents: paper),
                                                                           strokeCreationDate: Date(timeIntervalSince1970: 0), to: destination)
        return links(of: try XCTUnwrap(PDFDocument(url: destination)))
    }

    func testTheLinksOfAnImportedNotebooksPDFLeadToTheNotebooksPages() throws {
        // A page of notes before the lecture, and the lecture without its third page, which the first link opens.
        XCTAssertEqual(try linksOfNotebook(on: lecture, firstHeight: 401, pageNumbers: [nil, 1, 2, 4]), ["401>0", "401>404", "404>401"])
        XCTAssertEqual(try linksOfNotebook(on: lecture, firstHeight: 401, pageNumbers: [4, 1, nil, 4, 1]),
                       ["404>401", "401>0", "401>404", "404>401", "401>0", "401>404"], "Pages used twice, and out of order")
        let chapter = Self.pdf(pageCount: 3, firstHeight: 501, links: [(1, 9), (1, 2), (2, 9)])
        XCTAssertEqual(try linksOfNotebook(on: chapter, firstHeight: 501, pageNumbers: [nil, 1, 2, 3]), ["502>0", "502>503", "503>0"], "Links to pages the PDF lacks")
    }

    func testTheLinksOfAnImportedPDFWithLinksOnManyPagesLeadToTheNotebooksPages() throws {
        let pageCount = PDFLinkTargets.minimumPageCountToTakeLinksOut + 4
        let pageLinks = (0..<pageCount).map { pageIndex in (from: pageIndex, to: (pageIndex + 5) % pageCount) }
        let book = Self.pdf(pageCount: pageCount, firstHeight: 601, links: pageLinks)
        // The notebook lacks the book's last page.
        XCTAssertEqual(try linksOfNotebook(on: book, firstHeight: 601, pageNumbers: [nil] + (1..<pageCount).map(Optional.init)),
                       pageLinks.dropLast().map { link in "\(601 + link.from)>\(link.to == pageCount - 1 ? 0 : 601 + link.to)" })
    }

    func testOnlyPagesWithLinksInTheFileHoldLinks() throws {
        let document = try XCTUnwrap(PDFDocument(data: lecture))
        XCTAssertEqual((0..<document.pageCount).filter { pageIndex in document.page(at: pageIndex).map(PDFPageManager.holdsLinks) ?? false }, [0, 3])
    }
}
