/**
 * File: PDFPageReplacement.swift
 * ------------------------------
 * Layer: Apple
 * Description: Pages of a PDF put in the place of others, as when a page gets other paper, with the bookmarks and links
 *              that lead to them and the links on them; and the pages of a PDF read to go into another.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */
import Foundation
import PDFKit
import GraphiteCore

extension PDFEdit {
    /// Whether links must be read again after the edit, because they lead to the page put in a replaced one's place, or
    /// to a page an Undo put back.
    var givesLinksOtherPages: Bool {
        if case .replacePages = self { return true }
        if case .restoreDestinations = self { return true }
        return false
    }
}

extension PDFPageManager {
    static let unreadablePages = GraphiteError.invalidFile("Cannot import these PDF pages.")

    static func existingPage(at index: Int, in document: PDFDocument) throws -> PDFPage {
        guard index >= 0, index < document.pageCount, let page = document.page(at: index) else {
            throw GraphiteError.invalidFile("Page no longer exists.")
        }
        return page
    }

    /// The PDF in `data`, whose pages are to go into another document. Pages put back by undo carry Graphite's pictures and
    /// text boxes; a shown document draws them, and a written one draws the boxes' appearance.
    static func importedDocument(from data: Data, isForWrittenDocument: Bool) throws -> PDFDocument {
        guard let incoming = PDFDocument(data: data), !incoming.isLocked else { throw unreadablePages }
        if isForWrittenDocument { prepareForWriting(incoming) } else { prepareForDisplay(incoming) }
        return incoming
    }

    /// Puts the first page of each PDF of `pagesData` in the place of the document's page at its index: the same page on
    /// other paper, or back on its own. Outline entries and links to a page replaced point to its replacement. A page
    /// written as a PDF of its own has lost where its links to other pages lead, so they get back the destinations they
    /// had on the page replaced. Nothing is replaced when one of the pages cannot be read.
    static func replacePages(data pagesData: [Int: Data], in document: PDFDocument, isForWrittenDocument: Bool) throws {
        var pages: [(replaced: PDFPage, index: Int, replacement: PDFPage)] = []
        // A page copied out of its PDF names the file it is from only while the PDF is there.
        var incomingDocuments: [PDFDocument] = []
        for (pageIndex, pageData) in pagesData.sorted(by: { first, second in first.key < second.key }) {
            let replacedPage = try existingPage(at: pageIndex, in: document)
            let incoming = try importedDocument(from: pageData, isForWrittenDocument: isForWrittenDocument)
            guard let replacement = incoming.page(at: 0)?.copy() as? PDFPage else { throw unreadablePages }
            pages.append((replacedPage, pageIndex, replacement))
            incomingDocuments.append(incoming)
        }
        let destinations = ResolvedDestinations(in: document, includesOutline: true, includesLinks: true)
        let replacedLinks = pages.map { page in links(on: page.replaced) }
        for page in pages {
            // The new page goes in before the old one goes, so a PDF of one page never has none.
            document.insert(page.replacement, at: page.index + 1)
            document.removePage(at: page.index)
        }
        if isForWrittenDocument { withExtendedLifetime(incomingDocuments) { PDFAnnotationInFile.remember(on: pages.map(\.replacement)) } }
        let replacements = Dictionary(uniqueKeysWithValues: pages.map { page in (ObjectIdentifier(page.replaced), page.replacement) })
        destinations.restore(in: document, replacements: replacements)
        for (page, linksReplaced) in zip(pages, replacedLinks) {
            let newLinks = links(on: page.replacement)
            // Both hold the page's links in the page's order; with another count they are not the same links.
            guard newLinks.count == linksReplaced.count else { continue }
            for (link, linkReplaced) in zip(newLinks, linksReplaced) { point(link, where: linkReplaced) }
        }
    }
}
