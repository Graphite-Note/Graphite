/**
 * File: PDFTextMarkList.swift
 * ---------------------------
 * Layer: UI
 * Description: The highlights, underlines and strikethroughs of a PDF in page order, read a page at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import CoreGraphics
import Foundation
import GraphiteApple
import Observation
import PDFKit

/// One highlight, underline or strikethrough in the list of a PDF's marks.
struct PDFTextMarkEntry: Identifiable, Equatable {
    /// The page, and the mark's place among the page's marks: the page's object stays while pages move.
    struct Identity: Hashable {
        let page: ObjectIdentifier
        let position: Int
    }

    let id: Identity
    let kind: PDFMarkupKind
    /// The marked text and its rectangle, as a link to the mark names it.
    let markedText: PDFLinkedText
    let color: PDFMarkupColor
    /// What was written about the mark, in this or another application.
    let comment: String?

    /// Whether a link's rectangle is this mark's: a link holds it rounded outward to whole points.
    func isNamed(by region: CGRect, onPage pageIndex: Int) -> Bool {
        guard pageIndex == markedText.pageIndex else { return false }
        let own = markedText.region.integral
        return [own.minX - region.minX, own.minY - region.minY, own.maxX - region.maxX, own.maxY - region.maxY].allSatisfy { difference in
            abs(difference) <= Self.linkTolerance
        }
    }

    /// Room for a rectangle written by another application, or before a file was saved again.
    private static let linkTolerance: CGFloat = 2
}

/// The changes to a PDF's highlights, underlines and strikethroughs since it was read, for the list of them.
@MainActor @Observable
final class PDFTextMarkChanges {
    /// Changes when a mark is added, recoloured or removed.
    private(set) var version = 0
    /// The changed pages by their numbers in the file as it was read.
    @ObservationIgnored private(set) var filePageNumbers: Set<Int> = []

    func record(_ edit: PDFEdit, on page: PDFPage) {
        guard edit.changesTextMarks else { return }
        if let filePageNumber = page.pageRef?.pageNumber { filePageNumbers.insert(filePageNumber) }
        version += 1
    }
}

/// Reads a PDF's text marks for the list beside its pages, and again only the pages whose marks changed.
///
/// PDFKit makes every annotation of a page the first time one is asked for, strokes included, so only pages that can have
/// a mark are asked: those the file says have one (`PDFAnnotationPages`), those marked since, and pages from another PDF.
@MainActor @Observable
final class PDFTextMarkList {
    private(set) var entries: [PDFTextMarkEntry] = []
    /// Whether the PDF was read to its end once: until then the list does not say there are none.
    private(set) var isRead = false
    @ObservationIgnored private var readPages: [ObjectIdentifier: ReadPage] = [:]
    @ObservationIgnored private var markedPagesOfFile = MarkedPagesOfFile.unread
    private static let subtypes = Set(PDFMarkupKind.allCases.map(\.annotationTypeName))
    /// How long the main thread is kept before the screen gets its turn.
    private static let longestStretch = Duration.milliseconds(4)

    private enum MarkedPagesOfFile {
        case unread
        /// As for an encrypted PDF: every page is asked.
        case unknown
        case known(Set<Int>)
    }

    private struct ReadPage {
        weak var page: PDFPage?
        let editCount: Int
        let marks: [PDFTextMarkEntry]
    }

    /// Reads the marks as they are now. Cancelled, it leaves the list as it was.
    func update(from session: PDFSession) async {
        if case .unread = markedPagesOfFile { markedPagesOfFile = await Self.readMarkedPages(of: session) }
        var found: [PDFTextMarkEntry] = []
        var stillThere: [ObjectIdentifier: ReadPage] = [:]
        let clock = ContinuousClock()
        var stretchStart = clock.now
        for pageIndex in 0..<session.document.pageCount {
            // A page can be deleted while the screen has its turn; its change starts another update.
            guard !Task.isCancelled else { return }
            // Pages without marks count too: a long book has thousands, each looked at.
            if clock.now - stretchStart > Self.longestStretch {
                await Task.yield()
                stretchStart = clock.now
            }
            guard let page = session.document.page(at: pageIndex), mayHoldMarks(page, of: session) else { continue }
            let read = marks(on: page, editCount: session.editCount(of: page), in: session.document)
            stillThere[ObjectIdentifier(page)] = read
            found += read.marks
        }
        guard !Task.isCancelled else { return }
        readPages = stillThere
        if entries != found { entries = found }
        isRead = true
    }

    /// The annotation of a listed mark, while its page still has it where it was read.
    static func annotation(of entry: PDFTextMarkEntry, in document: PDFDocument) -> (annotation: PDFAnnotation, page: PDFPage)? {
        guard let page = document.page(at: entry.markedText.pageIndex), ObjectIdentifier(page) == entry.id.page else { return nil }
        let marks = page.annotations.filter { annotation in PDFMarkupKind(annotationType: annotation.type) != nil }
        guard marks.indices.contains(entry.id.position) else { return nil }
        let annotation = marks[entry.id.position]
        return annotation.bounds == entry.markedText.region ? (annotation, page) : nil
    }

    // MARK: Reading

    private static func readMarkedPages(of session: PDFSession) async -> MarkedPagesOfFile {
        guard let fileData = session.originalFileData else { return .unknown }
        let subtypes = subtypes
        let pageNumbers = await Task.detached(priority: .userInitiated) {
            PDFAnnotationPages.pageNumbers(withSubtypes: subtypes, inFileOf: fileData) {
                CGDataProvider(data: fileData as CFData).flatMap { provider in CGPDFDocument(provider) }
            }
        }.value
        return pageNumbers.map(MarkedPagesOfFile.known) ?? .unknown
    }

    private func mayHoldMarks(_ page: PDFPage, of session: PDFSession) -> Bool {
        guard case .known(let filePageNumbers) = markedPagesOfFile, let corePage = page.pageRef, let documentReference = session.document.documentRef,
              corePage.document === documentReference else { return true }
        return filePageNumbers.contains(corePage.pageNumber) || session.pageEdits.textMarks.filePageNumbers.contains(corePage.pageNumber)
    }

    private func marks(on page: PDFPage, editCount: Int, in document: PDFDocument) -> ReadPage {
        let pageIndex = document.index(for: page)
        if let known = readPages[ObjectIdentifier(page)], known.page === page, known.editCount == editCount,
           known.marks.first.map({ mark in mark.markedText.pageIndex == pageIndex }) ?? true { return known }
        let annotations = page.annotations.filter { annotation in PDFMarkupKind(annotationType: annotation.type) != nil }
        let marks = annotations.enumerated().compactMap { position, annotation -> PDFTextMarkEntry? in
            guard let kind = PDFMarkupKind(annotationType: annotation.type), let markedText = PDFLinkedText(mark: annotation, on: page, in: document),
                  let markup = PDFMarkup(annotation: annotation) else { return nil }
            let comment = markup.originalDetails?.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return PDFTextMarkEntry(id: .init(page: ObjectIdentifier(page), position: position), kind: kind, markedText: markedText,
                                    color: markup.color, comment: comment.isEmpty ? nil : comment)
        }
        return ReadPage(page: page, editCount: editCount, marks: Self.inReadingOrder(marks))
    }

    /// Down the page, and from the left on one line; the file has them in the order they were made.
    private static func inReadingOrder(_ marks: [PDFTextMarkEntry]) -> [PDFTextMarkEntry] {
        marks.sorted { first, second in
            let firstRegion = first.markedText.region, secondRegion = second.markedText.region
            return firstRegion.maxY == secondRegion.maxY ? firstRegion.minX < secondRegion.minX : firstRegion.maxY > secondRegion.maxY
        }
    }
}
