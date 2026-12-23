/**
 * File: PDFFileStamp.swift
 * ------------------------
 * Layer: UI
 * Description: What tells an open PDF's session that its file changed: the size and date a check looks at first, and the
 *              hash of the file it reads only when these differ.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

struct PDFFileStamp: Equatable {
    let modificationDate: Date
    let size: Int

    init?(of location: URL) {
        // A URL keeps the values it read; this one is read fresh each time.
        var freshLocation = location
        freshLocation.removeAllCachedResourceValues()
        guard let values = try? freshLocation.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]), // Then the file is hashed.
              let modificationDate = values.contentModificationDate, let size = values.fileSize else { return nil }
        self.modificationDate = modificationDate
        self.size = size
    }

    /// Hashes the file inside a coordinated read, so a sync provider that is writing it
    /// finishes first and the hash is never of a partly written file.
    static func revision(of location: URL, writer: AtomicFileWriter) throws -> FileRevision {
        var coordinationError: NSError?
        var readResult: Result<FileRevision, Error>?
        writer.makeCoordinator().coordinate(readingItemAt: location, options: [], error: &coordinationError) { coordinatedLocation in
            readResult = Result { try FileRevision.read(coordinatedLocation) }
        }
        if let coordinationError { throw coordinationError }
        guard let readResult else { throw GraphiteError.unavailable("The PDF is unavailable.") }
        return try readResult.get()
    }
}
