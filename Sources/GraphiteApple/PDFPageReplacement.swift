/**
 * File: PDFPageReplacement.swift
 * ------------------------------
 * Layer: Apple
 * Description: Pages of a PDF put in the place of others, as when a page gets other paper, with the bookmarks and links
 *              that lead to them and the links on them; and the pages of a PDF read to go into another.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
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

    /// Copies of the pages of the PDF in `data`, ready to go into another document. Pages put back by undo carry
    /// Graphite's pictures and text boxes; a shown document draws them, and a written one draws the boxes' appearance.
    static func importedPages(from data: Data, isForWrittenDocument: Bool) throws -> [PDFPage] {
        guard let incoming = PDFDocument(data: data), !incoming.isLocked else { throw unreadablePages }
        if isForWrittenDocument { prepareForWriting(incoming) } else { prepareForDisplay(incoming) }
        return try (0..<incoming.pageCount).map { pageIndex in
            guard let importedPage = incoming.page(at: pageIndex)?.copy() as? PDFPage else { throw GraphiteError.invalidFile("Cannot copy imported page.") }
            return importedPage
        }
    }

    /// Puts the first page of each PDF of `pagesData` in the place of the document's page at its index: the same page on
    /// other paper, or back on its own. Outline entries and links to a page replaced point to its replacement. A page
    /// written as a PDF of its own has lost where its links to other pages lead, so they get back the destinations they
    /// had on the page replaced. Nothing is replaced when one of the pages cannot be read.
    static func replacePages(data pagesData: [Int: Data], in document: PDFDocument, isForWrittenDocument: Bool) throws {
        var pages: [(replaced: PDFPage, index: Int, replacement: PDFPage)] = []
        for (pageIndex, pageData) in pagesData.sorted(by: { first, second in first.key < second.key }) {
            let replacedPage = try existingPage(at: pageIndex, in: document)
            guard let replacement = try importedPages(from: pageData, isForWrittenDocument: isForWrittenDocument).first else { throw unreadablePages }
            pages.append((replacedPage, pageIndex, replacement))
        }
        let destinations = ResolvedDestinations(in: document, includesOutline: true, includesLinks: true)
        let replacedLinks = pages.map { page in links(on: page.replaced) }
        for page in pages {
            // The new page goes in before the old one goes, so a PDF of one page never has none.
            document.insert(page.replacement, at: page.index + 1)
            document.removePage(at: page.index)
        }
        let replacements = Dictionary(uniqueKeysWithValues: pages.map { page in (ObjectIdentifier(page.replaced), page.replacement) })
        destinations.restore(in: document, replacements: replacements)
        for (page, linksReplaced) in zip(pages, replacedLinks) {
            let newLinks = links(on: page.replacement)
            // Both hold the page's links in the page's order; with another count they are not the same links.
            guard newLinks.count == linksReplaced.count else { continue }
            for (link, linkReplaced) in zip(newLinks, linksReplaced) { point(link, where: linkReplaced) }
        }
    }

    /// Makes `link` lead to the page `linkReplaced` leads to; a link that leads elsewhere, as a web address, stays.
    private static func point(_ link: PDFAnnotation, where linkReplaced: PDFAnnotation) {
        guard let destination = linkReplaced.destination ?? (linkReplaced.action as? PDFActionGoTo)?.destination,
              let targetPage = destination.page else { return }
        let copiedDestination = ResolvedDestinations.destination(copying: destination, on: targetPage)
        if link.action is PDFActionGoTo || linkReplaced.action is PDFActionGoTo {
            link.action = PDFActionGoTo(destination: copiedDestination)
        } else {
            link.destination = copiedDestination
        }
    }

    private static func links(on page: PDFPage) -> [PDFAnnotation] {
        page.annotations.filter { annotation in annotation.type == "Link" }
    }
}
