/**
 * File: DrawingRecordingService.swift
 * -----------------------------------
 * Layer: Apple
 * Description: Names a recording in the file of a drawing written on during it, and gives the recordings a drawing names
 *              their new address, without drawing the file again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import PencilKit
import GraphiteCore

/// Why a drawing's file cannot name a recording.
public enum DrawingRecordingError: LocalizedError, Equatable {
    case onlyInICloud
    /// Its picture is as Graphite wrote it, but the file around it is not, so its editing data cannot be put back alone.
    case savedByAnotherApp
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case .onlyInICloud: "The drawing is in iCloud and not on this device."
        case .savedByAnotherApp: "Another app saved the drawing in a form of its own."
        case .tooLarge: "The drawing is as large as its file can be."
        }
    }
}

/// A drawing's file before and after it was given other recordings, for the editor that has it open.
public struct RewrittenDrawing: Equatable, Sendable {
    public let previousRevision: FileRevision
    public let revision: FileRevision
}

/// Changes the recordings the files of drawings name (`DrawingPayload.inkRecordings`), and nothing else of them.
///
/// The bytes of what a drawing shows are kept, not drawn again: on every platform, by whatever version, the picture stays
/// the one that was saved. The file is replaced atomically, and only if no one changed it since it was read; once changed,
/// it is read again. A file without strokes that can be edited, and one that needs no change, is not written.
public actor DrawingRecordingService {
    private let writer: AtomicFileWriter

    public init(writer: AtomicFileWriter = AtomicFileWriter()) { self.writer = writer }

    /// Names `recording` in the drawing at `location` when a stroke of the file was written during it.
    /// - Returns: Nil when the file was not written: it has no such stroke, or names the recording already.
    public func linkWriting(inDrawingAt location: URL, to recording: InkRecording) throws -> RewrittenDrawing? {
        try rewritingRecordings(ofDrawingAt: location) { payload in
            guard !payload.inkRecordings.contains(recording),
                  let drawing = try? PKDrawing(data: payload.strokes), // Strokes that cannot be read have no dates to go by.
                  !PencilDrawingArchive.recordings(among: [recording], of: drawing).isEmpty else { return nil }
            return DrawingInkRecordings.adding(recording, to: payload.inkRecordings)
        }
    }

    /// Gives the recordings of the drawing at `location` the address `rewrite` returns for theirs, as after they moved.
    /// - Returns: Nil when the file was not written, as none of its recordings moved.
    public func rewriteRecordingAddresses(inDrawingAt location: URL, with rewrite: @Sendable (String) -> String?) throws -> RewrittenDrawing? {
        // An ordinary PDF can link to what moved and be larger than any drawing: it is not read for this.
        if location.pathExtension.lowercased() == DrawingFormat.pdf.fileExtension,
           DrawingMetadataReader.inkRecordings(atCoordinatedLocation: location).isEmpty { return nil }
        return try rewritingRecordings(ofDrawingAt: location) { payload in
            DrawingInkRecordings.rewritingAddresses(of: payload.inkRecordings, with: rewrite)
        }
    }

    private func rewritingRecordings(ofDrawingAt location: URL, to newRecordings: (DrawingPayload) -> [InkRecording]?) throws -> RewrittenDrawing? {
        do {
            return try rewriteRecordingsOnce(ofDrawingAt: location, to: newRecordings)
        } catch GraphiteError.conflict {
            return try rewriteRecordingsOnce(ofDrawingAt: location, to: newRecordings)
        }
    }

    private func rewriteRecordingsOnce(ofDrawingAt location: URL, to newRecordings: (DrawingPayload) -> [InkRecording]?) throws -> RewrittenDrawing? {
        guard let format = DrawingFormat(fileExtension: location.pathExtension) else { return nil }
        let snapshot = try writer.read(location, maximumBytes: DrawingMetadataReader.maximumFileBytes(for: format))
        guard let payload = try DrawingMetadataReader.readMetadata(snapshot.data, format: format).payload,
              let recordings = newRecordings(payload) else { return nil }
        let rewritten = try Self.fileData(snapshot.data, of: payload.replacingInkRecordings(recordings), format: format)
        return RewrittenDrawing(previousRevision: snapshot.revision, revision: try writer.write(rewritten, to: location, expecting: .revision(snapshot.revision)))
    }

    /// The file with `payload` in the place of its editing data, read back before it is handed on.
    static func fileData(_ fileData: Data, of payload: DrawingPayload, format: DrawingFormat) throws -> Data {
        let rewritten = switch format {
        case .png: try GraphitePNG.encode(imageData: fileData, drawing: payload)
        case .svg: try SVGDrawingFile.replacingPayload(in: fileData, with: payload)
        case .pdf: try PDFDrawingFile.replacingPayload(in: fileData, with: payload)
        }
        try DrawingMetadataReader.verifyEditingData(in: rewritten, format: format, payload: payload)
        return rewritten
    }
}

extension DrawingMetadataReader {
    /// The recordings the drawing at a location that is already coordinated was written during, for the index; none for any
    /// other picture or PDF, which costs a look at the PNG's chunk headers or the PDF's catalog.
    public static func inkRecordings(atCoordinatedLocation location: URL) -> [InkRecording] {
        guard let format = DrawingFormat(fileExtension: location.pathExtension) else { return [] }
        if format == .png, !pngNamesRecordings(at: location) { return [] }
        return readMetadata(atCoordinatedLocation: location, format: format)?.payload?.inkRecordings ?? []
    }

    /// Whether a PNG's editing data can name recordings: a property list keeps the name of the field as it is. Most drawings
    /// have none, and are not decoded to find that out.
    private static func pngNamesRecordings(at location: URL) -> Bool {
        guard pngHasDrawingChunk(at: location),
              let fileData = try? Data(contentsOf: location, options: .mappedIfSafe) else { return false } // Read again once it changes.
        return fileData.range(of: Data(DrawingPayload.inkRecordingFieldName.utf8)) != nil
    }
}
