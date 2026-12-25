/**
 * File: PDFFormFieldPages.swift
 * -----------------------------
 * Layer: UI
 * Description: The pages of a PDF file that hold form fields, read from the file's own page dictionaries off the main
 *              thread, so the shown document's annotations are read only on those pages to make the fields read-only;
 *              a file whose bytes name no widget is not read at all.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 25/12/2026
 */
import Foundation
import CoreGraphics
import PDFKit
import GraphiteApple

/// The pages of a PDF file with a form field (a `/Widget` annotation), by page number.
///
/// The shown document's form fields are made read-only (`PDFViewPageObserver`), which needs PDFKit's annotations of the
/// page, and PDFKit makes them all the first time a page's annotations are read: 20 to 54 ms on the main thread for a
/// page written with 520 strokes, as each stroke is an annotation, at every page a PDF showed for the first time. A
/// handwritten PDF coming into view in a note stopped the scrolling for that (2026-11-16, measured with PDFKit on macOS
/// 27). The file's own page dictionaries say which pages have fields, read once as the PDF opens, off the main thread.
enum PDFFormFieldPages {
    private static let subtypes: Set<String> = ["Widget"]

    /// The one-based numbers of the pages of the file at `fileLocation` with a form field; nil when the file cannot be
    /// read, or only with a password, so every page is looked at as before. Most PDFs have no field, which the file's bytes
    /// tell.
    static func pageNumbers(at fileLocation: URL) -> Set<Int>? {
        pageNumbersAndKindsLosingContent(at: fileLocation).fieldPageNumbers
    }

    /// The same, and which kinds of annotations lose the file, the sound or the film they have with a page change, found in
    /// one reading of the pages, for the question the person is asked before (`PDFStructureInspection`).
    static func pageNumbersAndKindsLosingContent(at fileLocation: URL) -> (fieldPageNumbers: Set<Int>?, kindsLosingContent: Set<String>) {
        let kindsWithContent = PDFStructureInspection.annotationKindsWithContent
        guard let fileBytes = try? Data(contentsOf: fileLocation, options: .alwaysMapped), // Unreadable: every page looked at, as before.
              let subtypesByPageNumber = PDFAnnotationPages.subtypesByPageNumber(
                  among: subtypes.union(kindsWithContent), inFileOf: fileBytes, makeDocument: { CGPDFDocument(fileLocation as CFURL) },
                  isCounted: { kind, annotation in !kindsWithContent.contains(kind) || PDFStructureInspection.losesContent(annotation) }
              ) else { return (nil, []) }
        let fieldPages = subtypesByPageNumber.filter { _, subtypesFound in !subtypesFound.isDisjoint(with: subtypes) }
        return (Set(fieldPages.keys), subtypesByPageNumber.values.reduce(into: []) { kinds, found in kinds.formUnion(found.intersection(kindsWithContent)) })
    }

    /// Whether a file's bytes may hold a widget annotation (`PDFAnnotationPages.mayHold`).
    static func mayHoldFormFields(_ fileBytes: Data) -> Bool {
        PDFAnnotationPages.mayHold(subtypes, fileBytes)
    }

    /// Whether `page` may hold a form field: a page of the file read as it opened only when `pageNumbers` names it, any
    /// other page (one put in from another PDF, or with no file read) whenever its own dictionary has one.
    static func mayHaveFormField(_ page: PDFPage, in document: PDFDocument, pageNumbers: Set<Int>?) -> Bool {
        guard let corePage = page.pageRef else { return true }
        if let pageNumbers, let documentReference = document.documentRef, corePage.document === documentReference {
            return pageNumbers.contains(corePage.pageNumber)
        }
        guard let dictionary = corePage.dictionary else { return true }
        return PDFAnnotationPages.holds(subtypes, inPage: dictionary)
    }
}
