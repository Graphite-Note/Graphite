/**
 * File: DrawingIndexText.swift
 * ----------------------------
 * Layer: Index
 * Description: What the index reads of a drawing: links to the recordings it was written during, so moving one finds it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

/// Reads which recordings a drawing's file names. The index knows no drawing format: the app gives it the reader
/// (`DrawingMetadataReader.inkRecordings(atCoordinatedLocation:)`), and an index without one keeps drawings as any picture.
public struct DrawingRecordingReader: Sendable {
    /// The recordings the drawing at a coordinated location names; none for another picture or PDF. Nil for no reader.
    private let readRecordings: (@Sendable (URL) -> [InkRecording])?

    public init(recordings: @escaping @Sendable (URL) -> [InkRecording]) { readRecordings = recordings }

    private init() { readRecordings = nil }

    public static let none = DrawingRecordingReader()

    /// Whether the picture is read when it comes or changes.
    func reads(_ path: VaultPath) -> Bool { readRecordings != nil && Self.isPossibleDrawing(path) }

    func recordings(ofDrawingAt coordinatedLocation: URL) -> [InkRecording] { readRecordings?(coordinatedLocation) ?? [] }
}

/// A picture that is a drawing is read for the recordings it names, as a canvas is for its links: its row holds the links,
/// and Search finds the file by its name alone. Any other picture keeps the row it always had.
extension DrawingRecordingReader {
    /// The pictures a drawing is saved as; one saved as a PDF is read with the PDFs.
    static func isPossibleDrawing(_ path: VaultPath) -> Bool {
        DrawingFormat(fileExtension: path.fileExtension).map { format in format != .pdf } ?? false
    }

    /// The bytes a scan's batch counts for a picture: what is read of most is their first few hundred.
    static let countedBytesOfPicture = 4_096

    func reading(ofPictureAt coordinatedLocation: URL) -> VaultIndex.NoteReading {
        .text(DrawingInkRecordings.indexedText(of: recordings(ofDrawingAt: coordinatedLocation)))
    }

    /// The same, under a file coordination of its own, as a refresh of one file reads it.
    func coordinatedReading(ofPictureAt location: URL) -> VaultIndex.NoteReading {
        PDFIndexText.coordinated(location) { coordinatedLocation in reading(ofPictureAt: coordinatedLocation) }
    }
}
