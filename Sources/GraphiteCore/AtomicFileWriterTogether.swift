/**
 * File: AtomicFileWriterTogether.swift
 * ------------------------------------
 * Layer: Core
 * Description: Writes several files side by side, each as `AtomicFileWriter.write` does it alone, and flushes the drive's
 *              cache once for all of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import Foundation
import Synchronization

extension AtomicFileWriter {
    /// How many files `writeTogether` writes at once. About half of a write is waiting for the system's file coordination,
    /// so four at once take half the time of one after another or less; eight take no less.
    static let filesWrittenAtOnce = 4

    /// Writes several files, then flushes the drive's cache once instead of after each, which is most of a write's time: a
    /// rename's link updates to 200 notes took 1.5 s, flushed one by one. Each file is written or refused as `write` does it
    /// alone. The results are in the order of `writes`, and what they report is on permanent storage.
    func writeTogether(_ writes: [(data: Data, location: URL, expecting: WriteExpectation)]) -> [Result<FileRevision, any Error>] {
        let results: [Result<FileRevision, any Error>]
        // A file named twice is written in the order asked: the second write expects what the first one left.
        if writes.count > 1, Self.filesWrittenAtOnce > 1, !Self.nameAFileTwice(writes.map(\.location)) {
            results = writeSideBySide(writes)
        } else {
            results = writes.map { write in
                Result { try self.write(write.data, to: write.location, expecting: write.expecting, flushesDriveCache: false) }
            }
        }
        Self.flushToPermanentStorage(foldersOf: zip(writes, results).compactMap { write, result in
            if case .success = result { write.location } else { nil }
        })
        return results
    }

    /// On threads of its own, as a write waits for file coordination, and Swift's shared threads are few.
    private func writeSideBySide(_ writes: [(data: Data, location: URL, expecting: WriteExpectation)]) -> [Result<FileRevision, any Error>] {
        let results = Mutex([Result<FileRevision, any Error>?](repeating: nil, count: writes.count))
        let writers = OperationQueue()
        writers.qualityOfService = .userInitiated
        writers.maxConcurrentOperationCount = Self.filesWrittenAtOnce
        for (position, write) in writes.enumerated() {
            writers.addOperation {
                let result = Result { try self.write(write.data, to: write.location, expecting: write.expecting, flushesDriveCache: false) }
                results.withLock { results in results[position] = result }
            }
        }
        writers.waitUntilAllOperationsAreFinished()
        return results.withLock { results in results.map { result in result ?? .failure(CocoaError(.fileWriteUnknown)) } } // Every operation ran.
    }

    /// Names that differ only in capitals, or in composed and decomposed letters, are one file on most volumes.
    private static func nameAFileTwice(_ locations: [URL]) -> Bool {
        let comparableNames = locations.map { location in
            location.path.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil)
        }
        return Set(comparableNames).count < locations.count
    }
}
