/**
 * File: PDFFileWriting.swift
 * --------------------------
 * Layer: Apple
 * Description: Writes a PDF document to a file, once and compacted, and checks that the file opens with every page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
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
        let pageOrigins = writesPagesAnew ? PDFPageOrigins(of: document) : nil
        let carriedEntries = document.carriedAnnotationEntries
        func isComplete(_ location: URL, withCarriedEntries: Bool = false) -> Bool {
            guard let written = PDFDocument(url: location), written.pageCount == document.pageCount else { return false }
            if withCarriedEntries, carriedEntries?.areKept(in: written) == false { return false }
            return pageOrigins?.areKept(in: written) ?? true
        }
        if let written = bytesHeldInMemory(of: document, upTo: largestFileHeldInMemory) {
            let report = try? PDFObjectCompaction.compact( // When it fails, PDFKit's file is written instead.
                written, writingTo: destination, pageOrigins: pageOrigins, carriedEntries: carriedEntries)
            if report != nil, isComplete(destination, withCarriedEntries: true) { return true }
            let isWritten = (try? written.write(to: destination, options: .atomic)) != nil // The caller throws when it is false.
            return isWritten && isComplete(destination)
        }
        guard document.write(to: destination) else { return false }
        let compactedLocation = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)-compacted.pdf")
        defer { try? FileManager.default.removeItem(at: compactedLocation) }
        if (try? PDFObjectCompaction.compact(fileAt: destination, writingTo: compactedLocation, pageOrigins: pageOrigins,
                                             carriedEntries: carriedEntries)) != nil,
           isComplete(compactedLocation, withCarriedEntries: true),
           (try? FileManager.default.replaceItemAt(destination, withItemAt: compactedLocation)) != nil {
            return true
        }
        return isComplete(destination)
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
