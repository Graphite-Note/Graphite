/**
 * File: PDFPlainPaper.swift
 * -------------------------
 * Layer: Apple
 * Description: A page's own paper as a new empty page: what is under the ink and the markup, when that is paper only.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import PDFKit

public enum PDFPlainPaperError: LocalizedError, Equatable {
    /// PDFKit could not copy the page or write the copy.
    case notCopied

    public var errorDescription: String? { "The last page's paper could not be copied." }
}

/// Another page like the last one: the paper of a page without anything written, marked or placed on it.
public enum PDFPlainPaper {
    /// How deep forms inside forms are looked through for a picture; a page made by other apps can nest them.
    private static let maximumFormDepth = 8
    /// How far up the page tree resources are looked for.
    private static let maximumPageTreeDepth = 32

    /// A PDF of one page with the paper of `page` and none of its annotations, in its size and turned as it is. Nil when
    /// the page holds text or a picture, as a slide or a scan does: a copy would repeat it rather than give paper.
    public static func pageData(withPaperOf page: PDFPage) throws -> Data? {
        guard let paper = page.copy() as? PDFPage else { throw PDFPlainPaperError.notCopied }
        for annotation in paper.annotations { paper.removeAnnotation(annotation) }
        let document = PDFDocument()
        document.insert(paper, at: 0)
        guard let data = document.dataRepresentation(), let written = PDFDocument(data: data)?.page(at: 0) else {
            throw PDFPlainPaperError.notCopied
        }
        let text = written.string ?? ""
        guard text.allSatisfy(\.isWhitespace), let writtenPage = written.pageRef, !holdsPicture(writtenPage) else { return nil }
        return data
    }

    private static func holdsPicture(_ page: CGPDFPage) -> Bool {
        // Resources can be those of the page's parent in the page tree.
        var node = page.dictionary
        for _ in 0..<maximumPageTreeDepth {
            guard let currentNode = node else { return false }
            var resources: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(currentNode, "Resources", &resources), let resources {
                return holdsPicture(resources: resources, formDepth: 0)
            }
            var parent: CGPDFDictionaryRef?
            node = CGPDFDictionaryGetDictionary(currentNode, "Parent", &parent) ? parent : nil
        }
        return false
    }

    private static func holdsPicture(resources: CGPDFDictionaryRef, formDepth: Int) -> Bool {
        var externalObjects: CGPDFDictionaryRef?
        guard formDepth < maximumFormDepth, CGPDFDictionaryGetDictionary(resources, "XObject", &externalObjects),
              let externalObjects else { return false }
        var foundPicture = false
        CGPDFDictionaryApplyBlock(externalObjects, { _, object, _ in
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream, let dictionary = CGPDFStreamGetDictionary(stream) else { return true }
            var subtype: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let subtype else { return true }
            var formResources: CGPDFDictionaryRef?
            if String(cString: subtype) == "Image" {
                foundPicture = true
            } else if CGPDFDictionaryGetDictionary(dictionary, "Resources", &formResources), let formResources {
                foundPicture = holdsPicture(resources: formResources, formDepth: formDepth + 1)
            }
            return !foundPicture
        }, nil)
        return foundPicture
    }
}
