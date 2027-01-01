/**
 * File: PDFKeptFile.swift
 * -----------------------
 * Layer: Apple
 * Description: What a PDF's pages and annotations were in the file it was read from, noted before it is changed, so that a
 *              system whose PDFKit draws every page anew writes only what changed (iOS 26).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import Foundation
import PDFKit
#if canImport(UIKit)
import UIKit

private typealias PlatformColor = UIColor
#else
import AppKit

private typealias PlatformColor = NSColor
#endif

/// The file a document to be written was read from, and which of its pages and annotations are still as they are there.
final class PDFKeptFile {
    /// Whether this system's PDFKit draws every page into a new file at each write (`PDFKeptFileWriter`). From iOS 27 and on
    /// the Mac it writes the file's own objects.
    static var isNeeded: Bool {
        #if os(iOS)
        if #available(iOS 27, *) { return false }
        return true
        #else
        return false
        #endif
    }

    private struct ReadAnnotation {
        let position: Int
        let values: NSDictionary
    }

    private struct ReadPage {
        var annotations: [ObjectIdentifier: ReadAnnotation] = [:]
        var positionsUnknownToPDFKit: [Int] = []
        /// Keeps what the identifiers name.
        var keptAnnotations: [PDFAnnotation] = []
    }

    private let objects: PDFFileObjects
    private let originalPages: [PDFPage]
    private let indicesByPage: [ObjectIdentifier: Int]
    /// The copies made of the file's pages, and which page each is of.
    private var copies: [(page: PDFPage, originalIndex: Int)] = []
    private var readPages: [Int: ReadPage] = [:]
    private var unchangedAnnotations: Set<ObjectIdentifier> = []
    /// The annotations of pages some were taken off for the write, by page, and those taken off.
    private var annotationsBeforeWrite: [Int: [PDFAnnotation]] = [:]
    private var annotationsSetAside: Set<ObjectIdentifier> = []
    /// Whether a page or the outline was changed.
    private(set) var changesPages = false
    /// The edits made on the document since it was read, to make them again on a new one.
    private var edits: [PDFEdit] = []
    /// Whether the pages were taken out of the document and put back without a file being written: its bookmarks and links
    /// may then lead elsewhere, and it is not to be written.
    private(set) var hasMovedPages = false
    private var writesEditedPagesAlone = true

    private init(objects: PDFFileObjects, document: PDFDocument) {
        self.objects = objects
        originalPages = (0..<document.pageCount).compactMap(document.page(at:))
        indicesByPage = Dictionary(originalPages.enumerated().map { index, page in (ObjectIdentifier(page), index) }, uniquingKeysWith: { first, _ in first })
    }

    /// Notes the document's pages, before any edit, and the annotations of those about to be edited. Nil where PDFKit keeps
    /// the file itself, and for a file that cannot be read object by object.
    /// - Parameter knownObjects: The file's objects (`objects(of:)`), for a document that was not opened from a location.
    @discardableResult
    static func remember(_ document: PDFDocument, editedPageIndices: some Sequence<Int>, objects knownObjects: PDFFileObjects? = nil,
                         isNeeded: Bool = isNeeded) -> PDFKeptFile? {
        let keptFile: PDFKeptFile
        if let known = document.keptFile {
            keptFile = known
        } else {
            guard isNeeded, !document.isEncrypted else { return nil }
            let readData = knownObjects != nil ? nil : document.documentURL.flatMap { location in
                try? Data(contentsOf: location, options: .alwaysMapped) // Unread, the file is not kept and PDFKit's own is used.
            }
            guard let objects = knownObjects ?? readData.flatMap(PDFFileObjects.init(bytes:)), objects.isWhole,
                  objects.pageNumbers()?.count == document.pageCount else { return nil }
            keptFile = PDFKeptFile(objects: objects, document: document)
            document.keptFile = keptFile
        }
        for pageIndex in Set(editedPageIndices) { keptFile.rememberAnnotations(of: document.page(at: pageIndex)) }
        return keptFile
    }

    /// The objects of a file, for several documents read from it one after another; nil where PDFKit keeps the file itself.
    static func objects(of fileData: Data) -> PDFFileObjects? { isNeeded ? PDFFileObjects(bytes: fileData) : nil }

    private func rememberAnnotations(of page: PDFPage?) {
        guard let page, let pageIndex = indicesByPage[ObjectIdentifier(page)], readPages[pageIndex] == nil else { return }
        var readPage = ReadPage()
        var elements: CGPDFArrayRef?
        var dictionaries: [CGPDFDictionaryRef?] = []
        if let pageDictionary = page.pageRef?.dictionary, CGPDFDictionaryGetArray(pageDictionary, "Annots", &elements), let elements {
            dictionaries = (0..<CGPDFArrayGetCount(elements)).map { index in
                var dictionary: CGPDFDictionaryRef?
                return CGPDFArrayGetDictionary(elements, index, &dictionary) ? dictionary : nil
            }
        }
        // Both are in the page's order.
        var position = 0
        var kindsNotFound: Set<String> = [], foundPositions: Set<Int> = []
        for annotation in page.annotations {
            let match = (position..<dictionaries.count).first { index in
                dictionaries[index].map { dictionary in PDFAnnotationInFile.isAnnotation(annotation, readFrom: dictionary) } == true
            }
            guard let match else {
                kindsNotFound.insert(annotation.type ?? "")
                continue
            }
            position = match + 1
            foundPositions.insert(match)
            readPage.annotations[ObjectIdentifier(annotation)] = ReadAnnotation(position: match, values: Self.values(of: annotation))
            readPage.keptAnnotations.append(annotation)
        }
        // One that may be an annotation PDFKit tells of, but at another place, would be there twice.
        readPage.positionsUnknownToPDFKit = dictionaries.indices.filter { index in
            guard !foundPositions.contains(index), let dictionary = dictionaries[index] else { return false }
            return !kindsNotFound.contains(PDFAnnotationFileEntries.name("Subtype", in: dictionary) ?? "")
        }
        readPages[pageIndex] = readPage
    }

    func noteEdits(_ edits: [PDFEdit]) { self.edits += edits }

    /// The document read again with the same edits, to be written whole; nil when it cannot be read any more.
    func documentWithEditsMadeAgain(from location: URL) throws -> PDFDocument? {
        guard let document = PDFDocument(url: location) else { return nil }
        PDFPageManager.prepareForWriting(document)
        // A test asks for a kept file on systems that need none.
        guard let keptFile = Self.remember(document, editedPageIndices: [], isNeeded: true) else { return nil }
        keptFile.writesEditedPagesAlone = false
        try PDFPageManager.replay(edits, on: document)
        return document
    }

    /// Notes that `copy` is made of `page`, so its text and fonts are taken from the file too.
    func noteCopy(_ copy: PDFPage, of page: PDFPage) {
        guard let originalIndex = indicesByPage[ObjectIdentifier(page)] ?? originalIndexOfCopy(page) else { return }
        copies.append((copy, originalIndex))
    }

    private func originalIndexOfCopy(_ page: PDFPage) -> Int? { copies.first { copy in copy.page === page }?.originalIndex }

    /// Notes what the edits left as it was. Call it once they are made, before anything is set again for the write.
    func noteChanges(on document: PDFDocument, changesPages: Bool) {
        if changesPages { self.changesPages = true }
        unchangedAnnotations = []
        for (pageIndex, readPage) in readPages {
            for annotation in originalPages[pageIndex].annotations {
                // After a page change PDFKit's links lead to pages, not to names the file no longer has, and a form's fields
                // are without the form.
                if self.changesPages, annotation.type == "Link" || annotation.type == "Widget" { continue }
                guard let read = readPage.annotations[ObjectIdentifier(annotation)], read.values == Self.values(of: annotation) else { continue }
                unchangedAnnotations.insert(ObjectIdentifier(annotation))
            }
        }
    }

    /// What an edit of Graphite's can change of an annotation. Actions and places have no equality: a link is known by where
    /// it leads.
    private static func values(of annotation: PDFAnnotation) -> NSDictionary {
        let values = NSMutableDictionary()
        for (key, value) in annotation.annotationKeyValues {
            switch value {
            case is String, is NSNumber, is NSValue, is Date, is PlatformColor, is NSArray: values[key] = value
            default: continue
            }
        }
        let bounds = annotation.bounds
        values["bounds"] = [bounds.minX, bounds.minY, bounds.width, bounds.height]
        values["lineWidth"] = annotation.border?.lineWidth
        if annotation.type == "Link" {
            values["address"] = annotation.url
            if let destination = annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination {
                values["place"] = [destination.point.x, destination.point.y]
                // A page equals itself alone.
                values["page"] = destination.page
            }
        }
        return values
    }

    /// Writes the file read with what changed from `written`, the document as PDFKit wrote it.
    func write<Sink: CompactionSink>(_ document: PDFDocument, written: Data, into sink: inout Sink) throws -> Bool {
        var pages: [PDFKeptFileWriter.Page] = []
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { return false }
            let originalIndex = indicesByPage[ObjectIdentifier(page)]
            guard changesPages || originalIndex != nil else { return false }
            let copiedIndex = originalIndex == nil ? originalIndexOfCopy(page) : nil
            let readPage = originalIndex.flatMap { index in readPages[index] }
            guard changesPages || readPage != nil else {
                pages.append(.init(originalIndex: originalIndex, isCopy: false, annotations: nil))
                continue
            }
            let listed = originalIndex.flatMap { index in annotationsBeforeWrite[index] } ?? page.annotations
            let annotations = listed.map { annotation in
                let identifier = ObjectIdentifier(annotation)
                return PDFKeptFileWriter.Annotation(originalPosition: readPage?.annotations[identifier]?.position,
                                                    isUnchanged: unchangedAnnotations.contains(identifier),
                                                    isSetAside: annotationsSetAside.contains(identifier))
            }
            pages.append(.init(originalIndex: originalIndex ?? copiedIndex, isCopy: copiedIndex != nil,
                               annotations: .init(listed: annotations, positionsUnknownToPDFKit: readPage?.positionsUnknownToPDFKit ?? [])))
        }
        return try PDFKeptFileWriter.write(original: objects, written: written, pages: pages, changesPages: changesPages, into: &sink)
    }

    /// Writes the file read with the changes of the edited pages, having PDFKit write those pages alone: it draws each page it
    /// writes, which takes seconds for a document of hundreds (7 s for 741 pages on an iPhone simulator with iOS 26.5, and
    /// 0.04 s for one of them).
    /// - Returns: False when the whole document has to be written: this one, or with `hasMovedPages` one read again.
    func writeEditedPages(of document: PDFDocument, to destination: URL) throws -> Bool {
        let indices = readPages.keys.sorted()
        guard writesEditedPagesAlone, document.documentURL != nil, !changesPages, !indices.isEmpty, indices.count < document.pageCount,
              indices.allSatisfy(keepsLinksToPages(ofPageAt:)) else { return false }
        let carriedEntries = document.carriedAnnotationEntries
        let editedPages = PDFDocument()
        hasMovedPages = true
        for pageIndex in indices { setUnchangedInkAside(ofPageAt: pageIndex) }
        for (position, pageIndex) in indices.enumerated() {
            document.removePage(at: pageIndex - position)
            editedPages.insert(originalPages[pageIndex], at: position)
        }
        defer {
            for pageIndex in indices {
                editedPages.removePage(at: 0)
                document.insert(originalPages[pageIndex], at: pageIndex)
            }
        }
        guard let writtenData = editedPages.dataRepresentation() else { return false }
        let pageOrigins = PDFPageOrigins(of: editedPages)
        let compacted = PDFObjectCompaction.compacted(writtenData, pageOrigins: pageOrigins, carriedEntries: carriedEntries)?.data
        // Without it the annotations of a page that does not begin at zero are not where they were.
        guard let written = compacted ?? (pageOrigins.isEmpty ? writtenData : nil) else { return false }
        let isWritten = try writeFile(at: destination) { sink in try write(editedPages, written: written, into: &sink) } && isWhole(at: destination)
        hasMovedPages = !isWritten
        return isWritten
    }

    /// Takes the ink that did not change off a page, as it is taken from the file read: PDFKit would draw every stroke anew,
    /// which took 16 of the 18 seconds of a save after one stroke on a page of 6,000 (iOS 26.5, debug build).
    private func setUnchangedInkAside(ofPageAt pageIndex: Int) {
        let page = originalPages[pageIndex], annotations = page.annotations
        guard let readPage = readPages[pageIndex], let pageNumber = objects.pageNumbers()?[pageIndex],
              let elements = objects.array(objects.dictionary(.reference(pageNumber))?.entries["Annots"]) else { return }
        let unchangedInk = annotations.filter { annotation in
            annotation.type == "Ink" && unchangedAnnotations.contains(ObjectIdentifier(annotation))
        }
        let identifiers = Set(unchangedInk.map(ObjectIdentifier.init))
        // An answer names the annotation it is about, which PDFKit then has to write too.
        let hasAnswers = annotations.contains { annotation in
            guard !identifiers.contains(ObjectIdentifier(annotation)), let position = readPage.annotations[ObjectIdentifier(annotation)]?.position,
                  elements.indices.contains(position) else { return false }
            return objects.dictionary(elements[position])?.entries["IRT"] != nil
        }
        guard !hasAnswers else { return }
        annotationsBeforeWrite[pageIndex] = annotations
        annotationsSetAside.formUnion(identifiers)
        for annotation in unchangedInk { page.removeAnnotation(annotation) }
    }

    /// Whether no link of an edited page to a page of the document is PDFKit's to write: it leads nowhere without that page.
    private func keepsLinksToPages(ofPageAt pageIndex: Int) -> Bool {
        let links = originalPages[pageIndex].annotations.filter { annotation in
            annotation.type == "Link" && (annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination) != nil
        }
        guard !links.isEmpty else { return true }
        guard links.allSatisfy({ link in unchangedAnnotations.contains(ObjectIdentifier(link)) }), let pageNumbers = objects.pageNumbers(),
              let elements = objects.array(objects.dictionary(.reference(pageNumbers[pageIndex]))?.entries["Annots"]) else { return false }
        return elements.allSatisfy { element in if case .reference = element { true } else { false } }
    }

    private func isWhole(at location: URL) -> Bool { PDFDocument(url: location)?.pageCount == originalPages.count }

    private func writeFile(at location: URL, _ write: (inout FileSink) throws -> Bool) throws -> Bool {
        try Data().write(to: location)
        let handle = try FileHandle(forWritingTo: location)
        var sink = FileSink(handle: handle)
        let isWritten = try write(&sink)
        try sink.flush()
        try handle.close()
        return isWritten
    }

    /// The file read with what changed, from `written`; nil when it cannot be made or does not pass `isComplete`.
    func data(of document: PDFDocument, written: Data, isComplete: (PDFDocument) -> Bool) -> Data? {
        var sink = DataSink()
        let isWritten = try? write(document, written: written, into: &sink) // A data sink cannot fail.
        guard isWritten == true, let keptDocument = PDFDocument(data: sink.data), isComplete(keptDocument) else { return nil }
        return sink.data
    }

    /// Puts the file read with what changed in place of the one PDFKit wrote at `destination`, once it passes `isComplete`.
    func replaceFile(writtenAt destination: URL, of document: PDFDocument, isComplete: (URL) -> Bool) throws {
        let written = try Data(contentsOf: destination, options: .alwaysMapped)
        let location = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)-kept.pdf")
        defer { try? FileManager.default.removeItem(at: location) } // Gone already once it has taken the other's place.
        guard try writeFile(at: location, { sink in try write(document, written: written, into: &sink) }), isComplete(location) else { return }
        _ = try FileManager.default.replaceItemAt(destination, withItemAt: location)
    }
}

extension PDFDocument {
    /// The file this document was read from, while a write is to keep it.
    fileprivate(set) var keptFile: PDFKeptFile? {
        get { objc_getAssociatedObject(self, PDFKeptFile.associationKey) as? PDFKeptFile }
        set { objc_setAssociatedObject(self, PDFKeptFile.associationKey, newValue, .OBJC_ASSOCIATION_RETAIN) }
    }
}

private extension PDFKeptFile {
    /// The address of this class, which stays the same and which nothing else uses.
    static var associationKey: UnsafeRawPointer { UnsafeRawPointer(Unmanaged.passUnretained(self as AnyObject).toOpaque()) }
}
