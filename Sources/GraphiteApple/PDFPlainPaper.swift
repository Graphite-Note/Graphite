/**
 * File: PDFPlainPaper.swift
 * -------------------------
 * Layer: Apple
 * Description: A page's own paper as a new empty page: what is under the ink and the markup, when that is paper only.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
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
    /// the page holds text, a picture or a drawing, as a slide, a scan or a page written on in another app does: a copy
    /// would repeat it rather than give paper.
    public static func pageData(withPaperOf page: PDFPage) throws -> Data? {
        guard let paper = page.copy() as? PDFPage else { throw PDFPlainPaperError.notCopied }
        for annotation in paper.annotations { paper.removeAnnotation(annotation) }
        let document = PDFDocument()
        document.insert(paper, at: 0)
        guard let data = document.dataRepresentation(), let written = PDFDocument(data: data)?.page(at: 0) else {
            throw PDFPlainPaperError.notCopied
        }
        let text = written.string ?? ""
        guard text.allSatisfy(\.isWhitespace), let writtenPage = written.pageRef, !holdsPicture(writtenPage),
              !PlainPaperDrawingSearch.holdsDrawing(writtenPage) else { return nil }
        return data
    }

    /// Whether a page is paper only, under whatever ink and markup it has, so `pageData(withPaperOf:)` gives its paper.
    /// A slide or a scan is told from paper by the page itself, without a copy of it being written.
    public static func isPaperOnly(_ page: PDFPage) -> Bool {
        if let pageContent = page.pageRef, holdsPicture(pageContent) || PlainPaperDrawingSearch.holdsDrawing(pageContent) { return false }
        if page.annotations.isEmpty, page.numberOfCharacters > 0 { return false }
        return ((try? pageData(withPaperOf: page)) ?? nil) != nil // A page that cannot be copied is no paper to repeat.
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

/// Looks through what a page draws for a drawing: another app's PDF can hold its handwriting as lines of the page
/// itself. Paper is made of straight lines, boxes and dots, each of a few pieces; a line drawn by hand has many.
private final class PlainPaperDrawingSearch {
    /// A box with round corners has 8 pieces and a dot 4.
    private static let maximumPaperPieceCount = 12
    /// How deep forms inside forms are read, and how many are read in all.
    private static let maximumFormDepth = 8
    private static let maximumFormCount = 200

    private let table: CGPDFOperatorTableRef
    private var pieceCount = 0
    private var formDepth = 0
    private var formCount = 0
    private var foundDrawing = false

    private init(table: CGPDFOperatorTableRef) {
        self.table = table
    }

    static func holdsDrawing(_ page: CGPDFPage) -> Bool {
        guard let table = CGPDFOperatorTableCreate() else { return false }
        let contentStream = CGPDFContentStreamCreateWithPage(page)
        defer {
            CGPDFContentStreamRelease(contentStream)
            CGPDFOperatorTableRelease(table)
        }
        let search = PlainPaperDrawingSearch(table: table)
        search.addCommands()
        search.scan(contentStream)
        return search.foundDrawing
    }

    private func scan(_ contentStream: CGPDFContentStreamRef) {
        let scanner = CGPDFScannerCreate(contentStream, table, Unmanaged.passUnretained(self).toOpaque())
        defer { CGPDFScannerRelease(scanner) }
        // A damaged end does not take back what was drawn before it.
        _ = withExtendedLifetime(self) { CGPDFScannerScan(scanner) }
    }

    private func addCommands() {
        for command in ["m", "re"] {
            CGPDFOperatorTableSetCallback(table, command) { _, information in PlainPaperDrawingSearch.at(information).pieceCount = 0 }
        }
        for command in ["l", "c", "v", "y"] {
            CGPDFOperatorTableSetCallback(table, command) { scanner, information in PlainPaperDrawingSearch.at(information).addPiece(readBy: scanner) }
        }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, information in PlainPaperDrawingSearch.at(information).readForm(namedIn: scanner) }
    }

    private static func at(_ information: UnsafeMutableRawPointer?) -> PlainPaperDrawingSearch {
        guard let information else { preconditionFailure("The scanner is made with a search.") }
        return Unmanaged<PlainPaperDrawingSearch>.fromOpaque(information).takeUnretainedValue()
    }

    private func addPiece(readBy scanner: CGPDFScannerRef) {
        pieceCount += 1
        guard pieceCount > Self.maximumPaperPieceCount else { return }
        foundDrawing = true
        CGPDFScannerStop(scanner)
    }

    private func readForm(namedIn scanner: CGPDFScannerRef) {
        let contentStream = CGPDFScannerGetContentStream(scanner)
        var name: UnsafePointer<CChar>?, form: CGPDFStreamRef?
        guard formDepth < Self.maximumFormDepth, formCount < Self.maximumFormCount, CGPDFScannerPopName(scanner, &name), let name,
              let resource = CGPDFContentStreamGetResource(contentStream, "XObject", name),
              CGPDFObjectGetValue(resource, .stream, &form), let form, let dictionary = CGPDFStreamGetDictionary(form) else { return }
        var resources: CGPDFDictionaryRef?
        // One without resources names none; its own dictionary then stands in for them.
        if !CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources) { resources = dictionary }
        let formStream = CGPDFContentStreamCreateWithStream(form, resources ?? dictionary, contentStream)
        defer { CGPDFContentStreamRelease(formStream) }
        formDepth += 1
        formCount += 1
        scan(formStream)
        formDepth -= 1
        if foundDrawing { CGPDFScannerStop(scanner) }
    }
}
