/**
 * File: PDFFormFieldPages.swift
 * -----------------------------
 * Layer: UI
 * Description: The pages of a PDF file that hold form fields, read from the file's own page dictionaries off the main
 *              thread, so the shown document's annotations are read only on those pages to make the fields read-only;
 *              a file whose bytes name no widget is not read at all.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */
import Foundation
import CoreGraphics
import PDFKit

/// The pages of a PDF file with a form field (a `/Widget` annotation), by page number.
///
/// The shown document's form fields are made read-only (`PDFViewPageObserver`), which needs PDFKit's annotations of the
/// page, and PDFKit makes them all the first time a page's annotations are read: 20 to 54 ms on the main thread for a
/// page written with 520 strokes, as each stroke is an annotation, at every page a PDF showed for the first time. A
/// handwritten PDF coming into view in a note stopped the scrolling for that (2026-11-16, measured with PDFKit on macOS
/// 27). The file's own page dictionaries say which pages have fields, read once as the PDF opens, off the main thread.
enum PDFFormFieldPages {
    /// The one-based numbers of the pages of the file at `fileLocation` with a form field; nil when the file cannot be
    /// read, or only with a password, so every page is looked at as before.
    ///
    /// Reading a page's `/Annots` makes Core Graphics read every annotation of the page, each stroke's points included,
    /// and keep them with the document: opening a 330-page lecture with 45,000 Graphite strokes held 238 MB in 5.25
    /// million allocations at once, most of the opening's peak (Docs/Memory-and-speed-iPad-todo.md, section 2). Most
    /// PDFs have no field, which the file's bytes tell without reading any page; the others are read a few pages at a
    /// time, each part from a document of its own that is let go before the next.
    static func pageNumbers(at fileLocation: URL) -> Set<Int>? {
        guard let fileBytes = try? Data(contentsOf: fileLocation, options: .alwaysMapped) else { return nil } // Unreadable: every page looked at, as before.
        guard mayHoldFormFields(fileBytes) else { return CGPDFDocument(fileLocation as CFURL) == nil ? nil : [] }
        return pageNumbersReadFromPages(at: fileLocation)
    }

    /// The pages read for each document made to look for fields, which bounds what one document holds.
    static let pagesReadPerDocument = 16

    /// Whether a file's bytes may hold a widget annotation: its subtype's name written out, or objects packed in object
    /// streams, which are compressed, so their names are not in the bytes. A name may be written with `#` escapes
    /// (`/Wid#67et`); no writer is known to escape plain letters, and such a file's fields stay editable as in any other app.
    static func mayHoldFormFields(_ fileBytes: Data) -> Bool {
        contains("/Widget", in: fileBytes) || contains("/ObjStm", in: fileBytes)
    }

    private static func contains(_ name: String, in fileBytes: Data) -> Bool {
        let nameBytes = Array(name.utf8)
        return fileBytes.withUnsafeBytes { fileBuffer in
            nameBytes.withUnsafeBytes { nameBuffer in
                guard let fileStart = fileBuffer.baseAddress, let nameStart = nameBuffer.baseAddress else { return false }
                return memmem(fileStart, fileBuffer.count, nameStart, nameBuffer.count) != nil
            }
        }
    }

    private static func pageNumbersReadFromPages(at fileLocation: URL) -> Set<Int>? {
        // A file that opens only with a password shows none of its pages here: read as having no fields, its fields took
        // typing that no save would write.
        guard let file = CGPDFDocument(fileLocation as CFURL), file.isUnlocked else { return nil }
        let pageCount = file.numberOfPages
        var pageNumbers = Set<Int>()
        var firstPageNumber = 1
        while firstPageNumber <= pageCount {
            let lastPageNumber = min(pageCount, firstPageNumber + pagesReadPerDocument - 1)
            // The pages and their dictionaries belong to the document and are freed with it, before the next part.
            guard let pdfDocument = CGPDFDocument(fileLocation as CFURL) else { return nil }
            withExtendedLifetime(pdfDocument) {
                for pageNumber in firstPageNumber...lastPageNumber {
                    if let page = pdfDocument.page(at: pageNumber), let dictionary = page.dictionary, hasFormField(inPage: dictionary) {
                        pageNumbers.insert(pageNumber)
                    }
                }
            }
            firstPageNumber = lastPageNumber + 1
        }
        return pageNumbers
    }

    /// Whether the page dictionary's `/Annots` holds an annotation of subtype `/Widget`.
    static func hasFormField(inPage dictionary: CGPDFDictionaryRef) -> Bool {
        var annotations: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, "Annots", &annotations), let annotations else { return false }
        for annotationIndex in 0..<CGPDFArrayGetCount(annotations) {
            var annotation: CGPDFDictionaryRef?
            guard CGPDFArrayGetDictionary(annotations, annotationIndex, &annotation), let annotation else { continue }
            var subtype: UnsafePointer<CChar>?
            if CGPDFDictionaryGetName(annotation, "Subtype", &subtype), let subtype, String(cString: subtype) == "Widget" { return true }
        }
        return false
    }

    /// Whether `page` may hold a form field: a page of the file read as it opened only when `pageNumbers` names it, any
    /// other page (one put in from another PDF, or with no file read) whenever its own dictionary has one.
    static func mayHaveFormField(_ page: PDFPage, in document: PDFDocument, pageNumbers: Set<Int>?) -> Bool {
        guard let corePage = page.pageRef else { return true }
        if let pageNumbers, let documentReference = document.documentRef, corePage.document === documentReference {
            return pageNumbers.contains(corePage.pageNumber)
        }
        guard let dictionary = corePage.dictionary else { return true }
        return hasFormField(inPage: dictionary)
    }
}
