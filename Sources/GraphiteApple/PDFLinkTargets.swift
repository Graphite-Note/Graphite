/**
 * File: PDFLinkTargets.swift
 * --------------------------
 * Layer: Apple
 * Description: Where the links on a PDF's pages lead, read before its pages go into another document, and the PDF's bytes
 *              without them, from which pages are copied without the pages their links lead to.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 01/01/2027
 */
import CoreGraphics
import Foundation
import PDFKit

/// Where the links on a PDF's pages lead, by the pages' indices in that PDF.
struct PDFLinkTargets: Sendable {
    /// Where one link leads.
    struct Target: Sendable {
        /// Nil for a link to a page its PDF does not hold, as one left by another program that took the page out.
        let pageIndex: Int?
        private let point: CGPoint
        private let zoom: CGFloat

        fileprivate init(_ destination: PDFDestination, pageIndex: Int?) {
            self.pageIndex = pageIndex
            point = destination.point
            zoom = destination.zoom
        }

        func destination(on page: PDFPage) -> PDFDestination {
            let destination = PDFDestination(page: page, at: point)
            destination.zoom = zoom
            return destination
        }
    }

    /// With each page put into another document, Core Graphics copies everything the page refers to: through its links the
    /// pages they lead to, with their links in turn. 400 pages that link to each other took 12 seconds and 1.8 GB. From
    /// this many pages with links on, the links are taken out of the bytes first.
    static let minimumPageCountToTakeLinksOut = 20

    /// For each page with links that lead to pages, all of its links in the page's order: nil for one that leads elsewhere,
    /// as to a web address.
    private(set) var targetsByPageIndex: [Int: [Target?]] = [:]

    init(in document: PDFDocument) {
        let pages = (0..<document.pageCount).map(document.page(at:))
        var pageIndices: [ObjectIdentifier: Int] = [:]
        for case (let pageIndex, let page?) in pages.enumerated() { pageIndices[ObjectIdentifier(page)] = pageIndex }
        for case (let pageIndex, let page?) in pages.enumerated() where PDFPageManager.holdsLinks(page) {
            let targets = PDFPageManager.links(on: page).map { link in
                link.linkDestination.map { destination in
                    Target(destination, pageIndex: destination.page.flatMap { targetPage in pageIndices[ObjectIdentifier(targetPage)] })
                }
            }
            if targets.contains(where: { target in target != nil }) { targetsByPageIndex[pageIndex] = targets }
        }
    }

    /// The PDF in `data`, which these targets were read from, with links that lead to no page; nil when few pages hold links,
    /// or when it cannot be written so, and its pages are to be copied as they are.
    func dataWithoutLinks(from data: Data) -> Data? {
        guard targetsByPageIndex.count >= Self.minimumPageCountToTakeLinksOut, let document = PDFDocument(data: data), !document.isLocked else { return nil }
        PDFPageManager.prepareForWriting(document)
        // Where PDFKit draws every page anew at a write, what it leaves out is noted first (attached files, Graphite's own entries).
        guard (try? PDFPageManager.replay([], on: document)) != nil else { return nil } // The pages are then copied with their links.
        for (pageIndex, targets) in targetsByPageIndex {
            guard let page = document.page(at: pageIndex) else { return nil }
            let links = PDFPageManager.links(on: page)
            guard links.count == targets.count else { return nil }
            for (link, target) in zip(links, targets) where target != nil { link.leadLink(to: nil) }
        }
        guard let freedData = PDFPageManager.writtenData(of: document), PDFDocument(data: freedData)?.pageCount == document.pageCount else { return nil }
        return freedData
    }

    /// Leads the links on `page`, a copy of the page at `pageIndex` of the PDF, to the pages `counterpart` gives for the
    /// PDF's pages. A link to a page it gives none for leads nowhere: PDFKit would write it as a link to the first page.
    func leadLinks(on page: PDFPage, copiedFromPageAt pageIndex: Int, counterpart: (Int) -> PDFPage?) {
        guard let targets = targetsByPageIndex[pageIndex] else { return }
        let links = PDFPageManager.links(on: page)
        // Both hold the page's links in the page's order; with another count they are not the same links.
        guard links.count == targets.count else { return }
        for case (let link, let target?) in zip(links, targets) {
            link.leadLink(to: target.pageIndex.flatMap(counterpart).map(target.destination(on:)))
        }
    }
}

extension PDFAnnotation {
    /// Where a link to a page leads, however it is written; its page is nil when its PDF does not hold it. Nil for a link
    /// that leads elsewhere, as to a web address.
    var linkDestination: PDFDestination? { destination ?? (action as? PDFActionGoTo)?.destination }

    /// Makes a link lead to a page, or nowhere.
    func leadLink(to newDestination: PDFDestination?) {
        guard let newDestination else {
            // Left with either, the link would be written as one to the first page.
            if action is PDFActionGoTo { action = nil }
            destination = nil
            return
        }
        if action is PDFActionGoTo { action = PDFActionGoTo(destination: newDestination) } else { destination = newDestination }
    }
}
