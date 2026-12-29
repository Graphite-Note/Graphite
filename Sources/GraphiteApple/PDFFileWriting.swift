/**
 * File: PDFFileWriting.swift
 * --------------------------
 * Layer: Apple
 * Description: Writes a PDF document to a file, once and compacted, and checks that the file opens with every page.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import Foundation
import PDFKit

extension PDFFileService {
    /// Writes the document, then rewrites the file without the objects nothing refers to
    /// any more (see `PDFObjectCompaction`), and returns whether the file opens with every
    /// page, each beginning where it did (`PDFPageOrigins`). A compacted file that does not is
    /// not used; the file PDFKit wrote stays.
    ///
    /// Up to `largestFileHeldInMemory` the file PDFKit writes is kept in memory and only the compacted one goes to the
    /// disk: written first and then compacted beside itself, every autosave wrote the PDF twice (HUNT-2028).
    /// - Parameter writesPagesAnew: Whether pages or outline entries changed (`PDFPageManager.replay`); only then can a
    ///   page begin elsewhere in the file, and only then is each page of the document looked at.
    static func write(_ document: PDFDocument, to destination: URL, writesPagesAnew: Bool = true,
                      largestFileHeldInMemory: Int = largestFileHeldInMemory) -> Bool {
        let isWrittenByPage = try? document.keptFile?.writeEditedPages(of: document, to: destination) // Else it is written whole.
        if isWrittenByPage == true { return true }
        if let keptFile = document.keptFile, keptFile.hasMovedPages {
            // Without it nothing is saved, and the caller says so.
            guard let location = document.documentURL,
                  let documentReadAgain = try? keptFile.documentWithEditsMadeAgain(from: location) else { return false } // Said by the caller.
            return write(documentReadAgain, to: destination, largestFileHeldInMemory: largestFileHeldInMemory)
        }
        let pageOrigins = writesPagesAnew ? PDFPageOrigins(of: document) : nil
        guard writeWhole(document, to: destination, pageOrigins: pageOrigins, largestFileHeldInMemory: largestFileHeldInMemory) else { return false }
        // Where PDFKit draws every page anew. PDFKit's file, whole and in place, stays when this fails.
        try? document.keptFile?.replaceFile(writtenAt: destination, of: document, isComplete: { location in // PDFKit's file stays.
            isComplete(location, of: document, pageOrigins: pageOrigins)
        })
        return true
    }

    /// Whether the file opens with every page of the document, each beginning where it did, and with the entries carried
    /// for its annotations when they are asked for.
    private static func isComplete(_ location: URL, of document: PDFDocument, pageOrigins: PDFPageOrigins?,
                                   carriedEntries: PDFCarriedAnnotationEntries? = nil) -> Bool {
        guard let written = PDFDocument(url: location), written.pageCount == document.pageCount else { return false }
        if carriedEntries?.areKept(in: written) == false { return false }
        return pageOrigins?.areKept(in: written) ?? true
    }

    /// The whole document as PDFKit writes it, compacted.
    private static func writeWhole(_ document: PDFDocument, to destination: URL, pageOrigins: PDFPageOrigins?,
                                   largestFileHeldInMemory: Int) -> Bool {
        let carriedEntries = document.carriedAnnotationEntries
        if let written = bytesHeldInMemory(of: document, upTo: largestFileHeldInMemory) {
            let report = try? PDFObjectCompaction.compact( // When it fails, PDFKit's file is written instead.
                written, writingTo: destination, pageOrigins: pageOrigins, carriedEntries: carriedEntries)
            if report != nil, isComplete(destination, of: document, pageOrigins: pageOrigins, carriedEntries: carriedEntries) { return true }
            let isWritten = (try? written.write(to: destination, options: .atomic)) != nil // The caller throws when it is false.
            return isWritten && isComplete(destination, of: document, pageOrigins: pageOrigins)
        }
        guard document.write(to: destination) else { return false }
        let compactedLocation = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)-compacted.pdf")
        defer { try? FileManager.default.removeItem(at: compactedLocation) }
        if (try? PDFObjectCompaction.compact(fileAt: destination, writingTo: compactedLocation, pageOrigins: pageOrigins,
                                             carriedEntries: carriedEntries)) != nil,
           isComplete(compactedLocation, of: document, pageOrigins: pageOrigins, carriedEntries: carriedEntries),
           (try? FileManager.default.replaceItemAt(destination, withItemAt: compactedLocation)) != nil {
            return true
        }
        return isComplete(destination, of: document, pageOrigins: pageOrigins)
    }

    /// The largest file a save keeps in memory instead of writing it twice. A larger one goes through the disk, so saving a
    /// book of scans takes no more memory than it did.
    static let largestFileHeldInMemory = 32 * 1_048_576

    /// The document as PDFKit writes it, when the file it was read from is small enough to be held in memory. Nil also for
    /// a document read from no file, whose size is not known, and for an encrypted one, which only PDFKit's own file keeps so.
    private static func bytesHeldInMemory(of document: PDFDocument, upTo largestByteCount: Int) -> Data? {
        let fileValues = try? document.documentURL?.resourceValues(forKeys: [.fileSizeKey]) // Unread, it is taken for a large file.
        guard !document.isEncrypted, let byteCount = fileValues?.fileSize, byteCount <= largestByteCount else { return nil }
        return document.dataRepresentation()
    }
}
