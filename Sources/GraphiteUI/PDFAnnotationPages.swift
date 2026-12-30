/**
 * File: PDFAnnotationPages.swift
 * ------------------------------
 * Layer: UI
 * Description: Which pages of a PDF file hold annotations of some kinds, from the pages' own dictionaries.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

import CoreGraphics
import Foundation

/// The pages of a PDF file with an annotation of some subtypes (`/Widget`, `/Highlight`), by page number.
///
/// PDFKit makes all of a page's annotations the first time they are read, on the main thread and slowly for a page of
/// ink; the file's own page dictionaries tell which pages are worth asking. For use off the main thread.
///
/// Reading a page's `/Annots` makes Core Graphics read every annotation of the page, each stroke's points included, and
/// keep them with the document: opening a 330-page lecture with 45,000 Graphite strokes held 238 MB in 5.25 million
/// allocations at once, most of the opening's peak (Docs/Memory-and-speed-iPad-todo.md, section 2). A file whose bytes
/// name none of the subtypes is not read at all; the others are read a few pages at a time, each part from a document of
/// its own that is let go before the next.
enum PDFAnnotationPages {
    /// The pages read for each document made to look for annotations, which bounds what one document holds.
    static let pagesReadPerDocument = 16

    /// The one-based numbers of the pages with an annotation of one of `subtypes`; nil when the file cannot be read, or
    /// only with a password.
    /// - Parameter makeDocument: Opens the file again for each part.
    static func pageNumbers(withSubtypes subtypes: Set<String>, inFileOf fileBytes: Data, makeDocument: () -> CGPDFDocument?) -> Set<Int>? {
        subtypesByPageNumber(among: subtypes, inFileOf: fileBytes, makeDocument: makeDocument).map { subtypesByPageNumber in Set(subtypesByPageNumber.keys) }
    }

    /// Which of `subtypes` each page has, by its one-based number, without the pages that have none, for looking for several
    /// at once; nil as for `pageNumbers`.
    /// - Parameter isCounted: Whether an annotation of one of the kinds counts.
    static func subtypesByPageNumber(among subtypes: Set<String>, inFileOf fileBytes: Data, makeDocument: () -> CGPDFDocument?,
                                     isCounted: (String, CGPDFDictionaryRef) -> Bool = { _, _ in true }) -> [Int: Set<String>]? {
        guard mayHold(subtypes, fileBytes) else { return makeDocument() == nil ? nil : [:] }
        // A file that opens only with a password shows none of its pages here: read as having no fields, its fields took
        // typing that no save would write.
        guard let file = makeDocument(), file.isUnlocked else { return nil }
        let pageCount = file.numberOfPages
        var subtypesByPageNumber: [Int: Set<String>] = [:]
        var firstPageNumber = 1
        while firstPageNumber <= pageCount {
            let lastPageNumber = min(pageCount, firstPageNumber + pagesReadPerDocument - 1)
            // The pages and their dictionaries belong to the document and are freed with it, before the next part.
            guard let pdfDocument = makeDocument() else { return nil }
            withExtendedLifetime(pdfDocument) {
                for pageNumber in firstPageNumber...lastPageNumber {
                    guard let page = pdfDocument.page(at: pageNumber), let dictionary = page.dictionary else { continue }
                    let subtypesFound = Self.subtypes(among: subtypes, inPage: dictionary, isCounted: isCounted)
                    if !subtypesFound.isEmpty { subtypesByPageNumber[pageNumber] = subtypesFound }
                }
            }
            firstPageNumber = lastPageNumber + 1
        }
        return subtypesByPageNumber
    }

    /// Whether a file's bytes may hold such an annotation: a subtype's name written out, or objects packed in object
    /// streams, which are compressed, so their names are not in the bytes. A name may be written with `#` escapes
    /// (`/Wid#67et`); no writer is known to escape plain letters.
    ///
    /// Most files hold none of the names, so the bytes are read to the end: once, from slash to slash, for all names together.
    /// One reading for each name took 300 to 450 ms as a scan of 73 MB opened.
    static func mayHold(_ subtypes: Set<String>, _ fileBytes: Data) -> Bool {
        let names = subtypes.union(["ObjStm"]).map { name in Array(name.utf8) }
        var isFirstByteOfAName = [Bool](repeating: false, count: 256)
        for name in names { isFirstByteOfAName[Int(name[0])] = true }
        return fileBytes.withUnsafeBytes { fileBuffer in
            guard let fileStart = fileBuffer.baseAddress else { return false }
            var position = 0
            while position < fileBuffer.count, let slash = memchr(fileStart + position, Int32(UInt8(ascii: "/")), fileBuffer.count - position) {
                position = fileStart.distance(to: UnsafeRawPointer(slash)) + 1
                guard position < fileBuffer.count, isFirstByteOfAName[Int(fileBuffer[position])] else { continue }
                let byteCountLeft = fileBuffer.count - position
                for name in names where name.count <= byteCountLeft && memcmp(fileStart + position, name, name.count) == 0 { return true }
            }
            return false
        }
    }

    /// Whether the page dictionary's `/Annots` holds an annotation of one of `subtypes`.
    static func holds(_ subtypes: Set<String>, inPage dictionary: CGPDFDictionaryRef) -> Bool {
        !Self.subtypes(among: subtypes, inPage: dictionary, isCounted: { _, _ in true }).isEmpty
    }

    /// The kinds of `subtypes` that the page dictionary's `/Annots` holds; no annotation is read once each was found.
    private static func subtypes(among subtypes: Set<String>, inPage dictionary: CGPDFDictionaryRef,
                                 isCounted: (String, CGPDFDictionaryRef) -> Bool) -> Set<String> {
        var annotations: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, "Annots", &annotations), let annotations else { return [] }
        var subtypesFound: Set<String> = []
        for annotationIndex in 0..<CGPDFArrayGetCount(annotations) {
            var annotation: CGPDFDictionaryRef?
            guard CGPDFArrayGetDictionary(annotations, annotationIndex, &annotation), let annotation else { continue }
            var subtype: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(annotation, "Subtype", &subtype), let kind = subtype.map({ name in String(cString: name) }),
                  subtypes.contains(kind), !subtypesFound.contains(kind), isCounted(kind, annotation) else { continue }
            subtypesFound.insert(kind)
            if subtypesFound.count == subtypes.count { break }
        }
        return subtypesFound
    }
}
