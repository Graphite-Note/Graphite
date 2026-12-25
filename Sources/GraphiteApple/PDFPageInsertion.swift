/**
 * File: PDFPageInsertion.swift
 * ----------------------------
 * Layer: Apple
 * Description: Puts copies of another PDF's pages into a document, with the links between them leading from copy to copy,
 *              and tells which pages hold links without reading a page's annotations.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */
import CoreGraphics
import Foundation
import PDFKit
import GraphiteCore

extension PDFEdit {
    /// The index of the first page the edit adds to the document, or nil when it adds none.
    var firstNewPageIndex: Int? {
        if case .insert(_, let insertionIndex) = self { return insertionIndex }
        if case .duplicate(let pageIndex) = self { return pageIndex + 1 }
        return nil
    }
}

extension PDFPageManager {
    /// Puts copies of the pages of the PDF in `data` into `document`, from `insertionIndex` on. PDFKit looks up where a link
    /// of a copied page leads by the page's number, in the document it is now in: the table of contents of an inserted PDF
    /// led to the pages of the document around it. The links between the pages are given the copies they lead to instead.
    /// - Parameter isForWrittenDocument: See `importedDocument(from:isForWrittenDocument:)`.
    public static func insertPages(from data: Data, at insertionIndex: Int, into document: PDFDocument, isForWrittenDocument: Bool) throws {
        let incoming = try importedDocument(from: data, isForWrittenDocument: isForWrittenDocument)
        // Copied before the links are read: PDFKit's copy of a page whose annotations were read has a popup more for a note without one.
        var copies = try copiesOfPages(of: incoming)
        let linkTargets = PDFLinkTargets(in: incoming)
        if let dataWithoutLinks = linkTargets.dataWithoutLinks(from: data) {
            copies = try copiesOfPages(of: importedDocument(from: dataWithoutLinks, isForWrittenDocument: isForWrittenDocument))
        }
        for (offset, copy) in copies.enumerated() { document.insert(copy, at: insertionIndex + offset) }
        if isForWrittenDocument { PDFAnnotationInFile.remember(on: copies) }
        for (pageIndex, copy) in copies.enumerated() {
            linkTargets.leadLinks(on: copy, copiedFromPageAt: pageIndex) { targetIndex in copies[targetIndex] }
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
