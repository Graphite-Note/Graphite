/**
 * File: PDFTypedAnnotationText.swift
 * ----------------------------------
 * Layer: Core
 * Description: The text people typed on a PDF, its text boxes and notes, read for Search with Core Graphics without
 *              loading the pages' content.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import Foundation
import CoreGraphics

/// The text people typed on a PDF, for Search: the `/Contents` of every text box (`/FreeText`)
/// and every note (`/Text`, the sticky notes of Graphite, Preview and Acrobat), read with
/// Core Graphics, which loads only the page and annotation dictionaries asked for, not the
/// pages' content. The pages' own printed text and the comments on marks are not read.
public enum PDFTypedAnnotationText {
    /// Bounds the work for one PDF: pages looked at, annotations per page, and text kept.
    public static let maximumPageCount = 10_000
    public static let maximumAnnotationsPerPage = 2_000
    /// The annotations of a page looked at for links. More than for text: the link to a recording comes after the ink
    /// written during it, an annotation for each stroke (`PDFEdit.addInkRecording`), and looking for a key reads no text.
    static let maximumLinkAnnotationsPerPage = 20_000
    public static let maximumUTF16Count = 1_048_576

    /// The text of the document's text boxes and notes, one per line, in page order and in each
    /// page's annotation order; empty when it has none. Stops at the limits; what was read
    /// until then is kept.
    public static func searchableText(of document: CGPDFDocument) -> String {
        var text = ""
        var textUTF16Count = 0
        let pageCount = min(document.numberOfPages, maximumPageCount)
        guard pageCount > 0 else { return "" }
        pageLoop: for pageNumber in 1...pageCount {
            guard let page = document.page(at: pageNumber), let pageDictionary = page.dictionary else { continue }
            for contents in typedContents(onPage: pageDictionary) {
                let addedCount = contents.utf16.count + 1
                guard textUTF16Count + addedCount <= maximumUTF16Count else { break pageLoop }
                text += contents + "\n"
                textUTF16Count += addedCount
            }
        }
        return text
    }

    /// What the index reads of a PDF: its typed text, then a line with a link (`[[Note#Heading]]`) for each
    /// note's section a picture or a text box on its pages links to (`SectionLink`), and for each recording its ink was
    /// written during (`InkRecording`), so the index has those links: backlinks show the PDF, and moving the file finds it. Bounded.
    public static func indexedText(of document: CGPDFDocument) -> String {
        searchableText(of: document) + sectionLinks(of: document).map { link in link.writtenLink + "\n" }.joined()
    }

    /// The link of each note's section a picture or a text box on the document's pages links to, and of each recording a
    /// page's ink was written during, in page order.
    public static func sectionLinks(of document: CGPDFDocument) -> [SectionLink] {
        let pageCount = min(document.numberOfPages, maximumPageCount)
        guard pageCount > 0 else { return [] }
        var links: [SectionLink] = []
        for pageNumber in 1...pageCount {
            guard let page = document.page(at: pageNumber), let pageDictionary = page.dictionary else { continue }
            var annotations: CGPDFArrayRef?
            guard CGPDFDictionaryGetArray(pageDictionary, "Annots", &annotations), let annotations else { continue }
            for annotationIndex in 0..<min(CGPDFArrayGetCount(annotations), maximumLinkAnnotationsPerPage) {
                var annotation: CGPDFDictionaryRef?
                guard CGPDFArrayGetDictionary(annotations, annotationIndex, &annotation), let annotation,
                      let address = noteAddress(of: annotation), let url = URL(string: address),
                      let link = SectionLink(openingURL: url) else { continue }
                links.append(link)
            }
        }
        return links
    }

    /// The recordings the ink of the document's pages was written during, each once, in page order. Read without the pages'
    /// content or their strokes, from the file.
    public static func inkRecordings(of document: CGPDFDocument) -> [InkRecording] {
        let pageCount = min(document.numberOfPages, maximumPageCount)
        guard pageCount > 0 else { return [] }
        var recordings: [InkRecording] = []
        for pageNumber in 1...pageCount {
            guard let page = document.page(at: pageNumber), let pageDictionary = page.dictionary else { continue }
            for recording in inkRecordings(onPage: pageDictionary) where !recordings.contains(recording) { recordings.append(recording) }
        }
        return recordings
    }

    /// The pages, by index, that name `recording` as one their ink was written during.
    public static func pageIndices(of document: CGPDFDocument, linkedTo recording: InkRecording) -> Set<Int> {
        let pageCount = min(document.numberOfPages, maximumPageCount)
        return Set((0..<pageCount).filter { pageIndex in
            document.page(at: pageIndex + 1)?.dictionary.map(inkRecordings(onPage:))?.contains { linked in linked.address == recording.address } ?? false
        })
    }

    private static func inkRecordings(onPage pageDictionary: CGPDFDictionaryRef) -> [InkRecording] {
        var annotations: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(pageDictionary, "Annots", &annotations), let annotations else { return [] }
        return (0..<min(CGPDFArrayGetCount(annotations), maximumLinkAnnotationsPerPage)).compactMap { annotationIndex in
            var annotation: CGPDFDictionaryRef?
            guard CGPDFArrayGetDictionary(annotations, annotationIndex, &annotation), let annotation,
                  let span = text(of: annotation, key: inkRecordingKey), let address = linkedAddress(of: annotation) else { return nil }
            return InkRecording(address: address, spanText: span)
        }
    }

    /// The address a section's picture keeps, or the one a link of a text box's text or of an ink's recording goes to; nil
    /// for any other annotation.
    private static func noteAddress(of annotation: CGPDFDictionaryRef) -> String? {
        if let address = text(of: annotation, key: sectionLinkKey) { return address }
        guard text(of: annotation, key: textBoxLinkOwnerKey) != nil || text(of: annotation, key: inkRecordingKey) != nil else { return nil }
        return linkedAddress(of: annotation)
    }

    private static func linkedAddress(of annotation: CGPDFDictionaryRef) -> String? {
        var action: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(annotation, "A", &action), let action else { return nil }
        return text(of: action, key: "URI")
    }

    private static func text(of dictionary: CGPDFDictionaryRef, key: String) -> String? {
        var text: CGPDFStringRef?
        guard CGPDFDictionaryGetString(dictionary, key, &text), let text else { return nil }
        return CGPDFStringCopyTextString(text) as String?
    }

    /// On the hidden `/Link` to a recording a page's ink was written during: the stretch of the clock it took
    /// (`InkRecording.spanText`, `PDFPageManager.inkRecordingKey`).
    public static let inkRecordingKey = "GraphiteInkRecordingV1"

    /// On the `/Link` over linked text of a text box: the box's name (`PDFPageManager.textBoxLinkOwnerKey`).
    public static let textBoxLinkOwnerKey = "GraphiteTextBoxLinkOwner"

    /// The key a section's picture keeps its address under (`PDFPageManager.sectionLinkKey`).
    static let sectionLinkKey = "GraphiteSectionLink"

    /// The subtypes whose `/Contents` is text a person typed on the page.
    private static let typedSubtypes: Set<String> = [PDFTextBox.annotationTypeName, PDFNoteAnnotation.typeName]

    private static func typedContents(onPage pageDictionary: CGPDFDictionaryRef) -> [String] {
        var annotations: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(pageDictionary, "Annots", &annotations), let annotations else { return [] }
        let annotationCount = min(CGPDFArrayGetCount(annotations), maximumAnnotationsPerPage)
        return (0..<annotationCount).compactMap { annotationIndex -> String? in
            var annotation: CGPDFDictionaryRef?
            var subtype: UnsafePointer<CChar>?
            var contents: CGPDFStringRef?
            guard CGPDFArrayGetDictionary(annotations, annotationIndex, &annotation), let annotation,
                  CGPDFDictionaryGetName(annotation, "Subtype", &subtype), let subtype, typedSubtypes.contains(String(cString: subtype)),
                  CGPDFDictionaryGetString(annotation, "Contents", &contents), let contents,
                  let text = CGPDFStringCopyTextString(contents) as String? else { return nil }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed.replacingOccurrences(of: "\r", with: "\n")
        }
    }
}

/// The PDF's note, a `/Text` annotation: an icon on the page whose `/Contents` opens in a `/Popup`.
public enum PDFNoteAnnotation {
    /// The subtype without its slash, as PDFKit and Core Graphics read it.
    public static let typeName = "Text"
}
