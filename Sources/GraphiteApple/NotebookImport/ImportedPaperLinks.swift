/**
 * File: ImportedPaperLinks.swift
 * ------------------------------
 * Layer: Apple
 * Description: The links on the pages an imported notebook takes from its PDFs, led to the pages of the notebook.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
import Foundation
import PDFKit
import NotebookImport

/// The links between the pages of a notebook's PDFs. PDFKit looks up where a link of a copied page leads by the page's
/// number, in the document it is now in: with a page of notes added before it, a lecture's table of contents led one page
/// too early. Each link is given the notebook's page with the paper it led to, and none when the notebook lacks that page.
struct ImportedPaperLinks {
    private struct SourcePage: Hashable {
        let file: ImportedSourceFile
        let number: Int
    }

    private var pageIndexBySourcePage: [SourcePage: Int] = [:]
    private var pagesWithLinks: [(page: PDFPage, source: SourcePage, targets: PDFLinkTargets)] = []

    /// Notes that the notebook's page at `pageIndex` is `page`, on the paper of a page of `file`.
    /// - Parameter targets: Where the links of the file's pages lead, when `page` is a copy with its links.
    mutating func add(_ page: PDFPage, at pageIndex: Int, onPage pageNumber: Int, of file: ImportedSourceFile, targets: PDFLinkTargets?) {
        // A paper used more than once is found at its first page.
        let sourcePage = SourcePage(file: file, number: pageNumber)
        if pageIndexBySourcePage[sourcePage] == nil { pageIndexBySourcePage[sourcePage] = pageIndex }
        if let targets, targets.targetsByPageIndex[pageNumber - 1] != nil { pagesWithLinks.append((page, sourcePage, targets)) }
    }

    /// Leads the links to the notebook's pages, once every page is in `document`.
    func leadToPages(of document: PDFDocument) {
        for (page, source, targets) in pagesWithLinks {
            targets.leadLinks(on: page, copiedFromPageAt: source.number - 1) { targetIndex in
                pageIndexBySourcePage[SourcePage(file: source.file, number: targetIndex + 1)].flatMap(document.page(at:))
            }
        }
    }
}
