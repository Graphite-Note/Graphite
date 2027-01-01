/**
 * File: PDFPageInsertion.swift
 * ----------------------------
 * Layer: Apple
 * Description: Puts copies of another PDF's pages into a document, with the links between them leading from copy to copy,
 *              and tells which pages hold links without reading a page's annotations. What takes long of it, reading the
 *              links and taking them out of the bytes, can be done ahead, off the main actor (`PDFPagesToInsert`).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 01/01/2027
 */
import CoreGraphics
import Foundation
import PDFKit
import GraphiteCore

/// The pages of a PDF to put into another document, with where the links between them lead once that has been read.
public struct PDFPagesToInsert: Sendable {
    /// A PDF of the pages; of prepared pages, one without its links when many pages hold some (`PDFLinkTargets`).
    public let data: Data
    /// Where the links of the pages lead; nil until they are prepared.
    let linkTargets: PDFLinkTargets?

    /// Pages whose links are read as they are inserted, for a page or two.
    public init(data: Data) {
        self.data = data
        linkTargets = nil
    }

    private init(data: Data, linkTargets: PDFLinkTargets) {
        self.data = data
        self.linkTargets = linkTargets
    }

    /// The pages in `newData`, which holds what these held, as read back from where it was kept.
    public func with(data newData: Data) -> PDFPagesToInsert {
        linkTargets.map { linkTargets in PDFPagesToInsert(data: newData, linkTargets: linkTargets) } ?? PDFPagesToInsert(data: newData)
    }

    /// The same pages with their links read, and taken out of the bytes when there are many. A PDF of many pages with links
    /// is written again for it, which takes up to a second for 400 pages: call it off the main actor.
    public func prepared() throws -> PDFPagesToInsert {
        if linkTargets != nil { return self }
        let linkTargets = PDFLinkTargets(in: try PDFPageManager.importedDocument(from: data, isForWrittenDocument: true))
        return PDFPagesToInsert(data: linkTargets.dataWithoutLinks(from: data) ?? data, linkTargets: linkTargets)
    }
}

extension PDFEdit {
    /// Inserts the pages of the PDF in `data`, whose links are read as they are inserted.
    public static func insert(data: Data, at insertionIndex: Int) -> PDFEdit {
        .insert(pages: PDFPagesToInsert(data: data), at: insertionIndex)
    }

    /// The index of the first page the edit adds to the document, or nil when it adds none.
    var firstNewPageIndex: Int? {
        if case .insert(_, let insertionIndex) = self { return insertionIndex }
        if case .duplicate(let pageIndex) = self { return pageIndex + 1 }
        return nil
    }
}

extension PDFPageManager {
    /// Puts copies of `pages` into `document`, from `insertionIndex` on. PDFKit looks up where a link
    /// of a copied page leads by the page's number, in the document it is now in: the table of contents of an inserted PDF
    /// led to the pages of the document around it. The links between the pages are given the copies they lead to instead.
    /// - Parameter isForWrittenDocument: See `importedDocument(from:isForWrittenDocument:)`.
    public static func insertPages(_ pages: PDFPagesToInsert, at insertionIndex: Int, into document: PDFDocument, isForWrittenDocument: Bool) throws {
        let preparedPages = try pages.prepared()
        // Opened for the copies alone: PDFKit's copy of a page whose annotations were read has a popup more for a note without one.
        let incoming = try importedDocument(from: preparedPages.data, isForWrittenDocument: isForWrittenDocument)
        let copies = try copiesOfPages(of: incoming)
        for (offset, copy) in copies.enumerated() { document.insert(copy, at: insertionIndex + offset) }
        // A copy reads its file only while the document it was copied from is there: without it nothing is remembered, and
        // attached files and all else PDFKit leaves out are lost.
        if isForWrittenDocument { withExtendedLifetime(incoming) { PDFAnnotationInFile.remember(on: copies) } }
        for (pageIndex, copy) in copies.enumerated() {
            preparedPages.linkTargets?.leadLinks(on: copy, copiedFromPageAt: pageIndex) { targetIndex in copies[targetIndex] }
        }
    }

    private static func copiesOfPages(of incoming: PDFDocument) throws -> [PDFPage] {
        try (0..<incoming.pageCount).map { pageIndex in
            guard let copy = incoming.page(at: pageIndex)?.copy() as? PDFPage else { throw GraphiteError.invalidFile("Cannot copy imported page.") }
            return copy
        }
    }

    static func links(on page: PDFPage) -> [PDFAnnotation] {
        page.annotations.filter { annotation in annotation.type == "Link" }
    }

    /// Makes `link` lead to the page `otherLink` leads to, or nowhere when that page is gone; a link that leads elsewhere, as
    /// to a web address, stays.
    static func point(_ link: PDFAnnotation, where otherLink: PDFAnnotation) {
        guard let destination = otherLink.linkDestination else { return }
        link.leadLink(to: destination.page.map { targetPage in ResolvedDestinations.destination(copying: destination, on: targetPage) })
    }

    /// Whether the page's file gave it links. It looks at the kinds of the annotations in the file and makes no annotation
    /// of PDFKit's, which takes far longer on pages full of ink.
    static func holdsLinks(_ page: PDFPage) -> Bool {
        var annotations: CGPDFArrayRef?
        guard let pageDictionary = page.pageRef?.dictionary, CGPDFDictionaryGetArray(pageDictionary, "Annots", &annotations),
              let annotations else { return false }
        return (0..<CGPDFArrayGetCount(annotations)).contains { annotationIndex in
            var annotation: CGPDFDictionaryRef?
            var kind: UnsafePointer<CChar>?
            guard CGPDFArrayGetDictionary(annotations, annotationIndex, &annotation), let annotation,
                  CGPDFDictionaryGetName(annotation, "Subtype", &kind), let kind else { return false }
            return strcmp(kind, "Link") == 0
        }
    }
}
