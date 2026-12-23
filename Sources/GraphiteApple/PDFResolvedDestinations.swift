/**
 * File: PDFResolvedDestinations.swift
 * -----------------------------------
 * Layer: Apple
 * Description: Outline entries and links kept on their pages while pages are removed, moved or replaced, and pages of
 *              another version of the file put in the place of a document's pages.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */
import Foundation
import PDFKit

/// Outline entries and links with the page each one points to, resolved before pages are
/// removed.
///
/// PDFKit resolves outline and link destinations lazily. One whose page is removed before
/// anything read it loses its page, and PDFKit then writes it as a destination to the
/// first page: a moved page's bookmark or table-of-contents entry would open page 1.
/// Resolving them first keeps them on their page wherever it moves. An outline entry
/// whose page is removed is removed with it (an entry with children keeps them and loses
/// only its destination), and a link to a removed page loses its destination, as do an entry and a link of a page the file
/// never held.
struct ResolvedDestinations {
    private struct OutlineTarget {
        let item: PDFOutline
        /// Nil for an entry of a page the file does not hold, which PDFKit writes as one of the first page.
        let page: PDFPage?
        let destination: PDFDestination
    }

    private struct LinkTarget {
        let annotation: PDFAnnotation
        /// Nil for a link to a page the file does not hold, which PDFKit writes as one to the first page.
        let page: PDFPage?
        let destination: PDFDestination
    }

    /// In outline order, each parent before its children.
    private var outlineTargets: [OutlineTarget] = []
    private var linkTargets: [LinkTarget] = []

    init(in document: PDFDocument, includesOutline: Bool, includesLinks: Bool) {
        if includesOutline, let root = document.outlineRoot {
            var pendingItems: [PDFOutline] = (0..<root.numberOfChildren).reversed().compactMap { childIndex in root.child(at: childIndex) }
            while let item = pendingItems.popLast() {
                if let destination = item.destination {
                    outlineTargets.append(OutlineTarget(item: item, page: destination.page, destination: destination))
                }
                pendingItems.append(contentsOf: (0..<item.numberOfChildren).reversed().compactMap { childIndex in item.child(at: childIndex) })
            }
        }
        if includesLinks { readLinks(on: (0..<document.pageCount).compactMap(document.page(at:))) }
    }

    /// Reads where the links of the pages lead too.
    mutating func readLinks(on pages: [PDFPage]) {
        for page in pages {
            for annotation in PDFPageManager.links(on: page) {
                guard let destination = annotation.linkDestination else { continue }
                linkTargets.append(LinkTarget(annotation: annotation, page: destination.page, destination: destination))
            }
        }
    }

    /// Points every entry and link at its page again. `replacements` gives the page that took the place of a page removed
    /// (`PDFPageManager.replacePages`), which its entries and links then point to.
    func restore(in document: PDFDocument, replacements: [ObjectIdentifier: PDFPage] = [:]) {
        // Children first, so a parent whose children were all removed is seen without them.
        for target in outlineTargets.reversed() {
            let page = target.page.map { page in replacements[ObjectIdentifier(page)] ?? page }
            if let page, Self.contains(page, in: document) {
                if target.item.destination?.page !== page { target.item.destination = Self.destination(copying: target.destination, on: page) }
            } else if page != nil, target.item.numberOfChildren == 0 {
                target.item.removeFromParent()
            } else {
                target.item.action = nil
                target.item.destination = nil
            }
        }
        for target in linkTargets {
            let page = target.page.map { page in replacements[ObjectIdentifier(page)] ?? page }
            guard let page, Self.contains(page, in: document) else {
                target.annotation.leadLink(to: nil)
                continue
            }
            if target.annotation.linkDestination?.page !== page { target.annotation.leadLink(to: Self.destination(copying: target.destination, on: page)) }
        }
    }

    static func contains(_ page: PDFPage, in document: PDFDocument) -> Bool {
        page.document === document && document.index(for: page) != NSNotFound
    }

    static func destination(copying destination: PDFDestination, on page: PDFPage) -> PDFDestination {
        let copiedDestination = PDFDestination(page: page, at: destination.point)
        copiedDestination.zoom = destination.zoom
        return copiedDestination
    }
}

public extension PDFPageManager {
    /// Puts each page of `replacements` in the place of the document's page at its index: the pages another version of
    /// the file holds where only their annotations changed (`PDFFileComparison`), so the document's other pages, and the
    /// views and ink drawn for them, stay as they are. Outline entries and links that pointed to a page replaced point to
    /// its replacement, and links on a replacement, which point into its own document, point to the page at the same
    /// index here.
    static func replacePages(_ replacements: [Int: PDFPage], in document: PDFDocument) {
        let replacedIndices = replacements.keys.filter { pageIndex in pageIndex >= 0 && pageIndex < document.pageCount }.sorted()
        guard !replacedIndices.isEmpty else { return }
        let destinations = ResolvedDestinations(in: document, includesOutline: true, includesLinks: true)
        let incomingLinks = replacedIndices.flatMap { pageIndex in replacements[pageIndex].map(IncomingLink.links(on:)) ?? [] }
        var pagesByReplacedPage: [ObjectIdentifier: PDFPage] = [:]
        for pageIndex in replacedIndices {
            guard let replacedPage = document.page(at: pageIndex), let replacement = replacements[pageIndex] else { continue }
            pagesByReplacedPage[ObjectIdentifier(replacedPage)] = replacement
            document.removePage(at: pageIndex)
            document.insert(replacement, at: pageIndex)
        }
        destinations.restore(in: document, replacements: pagesByReplacedPage)
        for link in incomingLinks { link.pointAtPage(in: document) }
    }
}

/// A link on a page that comes from another document, and the index of the page it points to there.
private struct IncomingLink {
    let annotation: PDFAnnotation
    let destination: PDFDestination
    let pageIndex: Int

    static func links(on page: PDFPage) -> [IncomingLink] {
        guard let sourceDocument = page.document else { return [] }
        return page.annotations.compactMap { annotation in
            guard annotation.type == "Link", let destination = annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination,
                  let destinationPage = destination.page else { return nil }
            let pageIndex = sourceDocument.index(for: destinationPage)
            return pageIndex == NSNotFound ? nil : IncomingLink(annotation: annotation, destination: destination, pageIndex: pageIndex)
        }
    }

    /// Points the link at the page with its index in `document`, or takes its destination away when there is none.
    func pointAtPage(in document: PDFDocument) {
        let page = pageIndex < document.pageCount ? document.page(at: pageIndex) : nil
        let destination = page.map { page in ResolvedDestinations.destination(copying: self.destination, on: page) }
        if annotation.action is PDFActionGoTo {
            annotation.action = destination.map(PDFActionGoTo.init(destination:))
        } else {
            annotation.destination = destination
        }
    }
}
