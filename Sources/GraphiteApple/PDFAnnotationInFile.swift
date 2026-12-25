/**
 * File: PDFAnnotationInFile.swift
 * -------------------------------
 * Layer: Apple
 * Description: Which annotation of the file an annotation of a document that will be written was read from, remembered before
 *              any edit, so what PDFKit leaves out as it writes the pages anew can be taken from there.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import CoreGraphics
import Foundation
import PDFKit

/// The dictionary an annotation was read from, in the file it was read from.
final class PDFAnnotationInFile {
    let dictionary: CGPDFDictionaryRef
    /// Keeps the dictionary, which belongs to the file.
    private let file: CGPDFDocument
    /// The entries PDFKit adds that the annotation does not have in the file, and whether it names its page there. Read before
    /// any edit: PDFKit changes both in `dictionary` itself when the annotation is taken off its page and added back.
    let keysAddedByPDFKit: [String], namesItsPage: Bool
    /// The appearance of a highlight, underline or strikethrough, which `dictionary` loses in the same way, and the mark's
    /// colour; nil for all others.
    let appearanceOfMark: (stream: CGPDFStreamRef, color: PDFMarkupColor)?
    /// Whether it was taken off its page and added back since, for which PDFKit draws one without an appearance.
    fileprivate(set) var isAddedBack = false

    /// Names what is kept with an annotation and with a document (`PDFDocument.carriedAnnotationEntries`): the address of
    /// this class, which stays the same and which nothing else uses.
    static var associationKey: UnsafeRawPointer { UnsafeRawPointer(Unmanaged.passUnretained(self as AnyObject).toOpaque()) }

    init(of annotation: PDFAnnotation, dictionary: CGPDFDictionaryRef, file: CGPDFDocument) {
        self.dictionary = dictionary
        self.file = file
        keysAddedByPDFKit = PDFCarriedAnnotationEntries.keysPDFKitAdds(to: dictionary)
        namesItsPage = PDFCarriedAnnotationEntries.hasEntry("P", in: dictionary)
        var appearances: CGPDFDictionaryRef?, appearance: CGPDFStreamRef?
        if PDFMarkupKind(annotationType: annotation.type) != nil, CGPDFDictionaryGetDictionary(dictionary, "AP", &appearances), let appearances,
           CGPDFDictionaryGetStream(appearances, "N", &appearance), let appearance {
            appearanceOfMark = (appearance, PDFMarkupDetails(annotation: annotation).color)
        } else {
            appearanceOfMark = nil
        }
    }

    /// For the duplicate of the annotation on another page.
    private init(duplicating source: PDFAnnotationInFile) {
        dictionary = source.dictionary
        file = source.file
        keysAddedByPDFKit = source.keysAddedByPDFKit
        namesItsPage = source.namesItsPage
        appearanceOfMark = source.appearanceOfMark
    }

    /// Notes for each annotation on the pages which one of the file it is. Call it on pages that will be written, as soon as
    /// they are in the document and before any edit: an annotation made since then has nothing in the file, though it may
    /// have the name of the one it replaces. One that is noted already keeps what was noted first.
    static func remember(on pages: [PDFPage]) {
        for page in pages {
            guard let filePage = page.pageRef, let file = filePage.document, let pageDictionary = filePage.dictionary else { continue }
            let dictionaries = annotationDictionaries(of: pageDictionary)
            guard !dictionaries.isEmpty else { continue }
            // Both are in the page's order. PDFKit has a popup more for a note without one in a copy of a page.
            var position = 0
            for annotation in page.annotations {
                let match = (position..<dictionaries.count).first { index in isAnnotation(annotation, readFrom: dictionaries[index]) }
                guard let match else { continue }
                position = match + 1
                guard annotation.inFile == nil, PDFCarriedAnnotationEntries.mayLoseEntries(dictionaries[match]) else { continue }
                annotation.inFile = PDFAnnotationInFile(of: annotation, dictionary: dictionaries[match], file: file)
            }
        }
    }

    /// Gives the copy of an annotation, on the duplicate of its page, the same annotation of the file.
    static func carry(from source: PDFAnnotation, to duplicate: PDFAnnotation) {
        duplicate.inFile = source.inFile.map(PDFAnnotationInFile.init(duplicating:))
    }

    static func annotationDictionaries(of pageDictionary: CGPDFDictionaryRef) -> [CGPDFDictionaryRef] {
        var annotations: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(pageDictionary, "Annots", &annotations), let annotations else { return [] }
        return (0..<CGPDFArrayGetCount(annotations)).compactMap { index in
            var dictionary: CGPDFDictionaryRef?
            return CGPDFArrayGetDictionary(annotations, index, &dictionary) ? dictionary : nil
        }
    }

    private static func isAnnotation(_ annotation: PDFAnnotation, readFrom dictionary: CGPDFDictionaryRef) -> Bool {
        guard PDFAnnotationFileEntries.name("Subtype", in: dictionary) == annotation.type,
              let rectangle = PDFAnnotationFileEntries.rectangle(in: dictionary) else { return false }
        let bounds = annotation.bounds
        // PDFKit gives every note the size of its own icon, at the upper left corner of the one the file has.
        if PDFNote.isNote(annotation) { return abs(rectangle.minX - bounds.minX) < 0.5 && abs(rectangle.maxY - bounds.maxY) < 0.5 }
        return PDFAnnotationFileEntries.hasRectangle(bounds, dictionary)
    }
}

extension PDFAnnotation {
    /// The annotation of the file this one was read from; nil for one made since, and when nothing of it can be lost.
    fileprivate(set) var inFile: PDFAnnotationInFile? {
        get { objc_getAssociatedObject(self, PDFAnnotationInFile.associationKey) as? PDFAnnotationInFile }
        set { objc_setAssociatedObject(self, PDFAnnotationInFile.associationKey, newValue, .OBJC_ASSOCIATION_RETAIN) }
    }

}

extension PDFPage {
    /// Adds an annotation just taken off the page to it again, on top of the others.
    func addBack(_ annotation: PDFAnnotation) {
        addAnnotation(annotation)
        annotation.inFile?.isAddedBack = true
    }
}

public extension PDFPageManager {
    /// See `PDFAnnotationInFile.remember`: for a document read from a file whose pages will be written anew.
    static func rememberAnnotationsOfFile(in document: PDFDocument) {
        PDFAnnotationInFile.remember(on: (0..<document.pageCount).compactMap(document.page(at:)))
    }
}
