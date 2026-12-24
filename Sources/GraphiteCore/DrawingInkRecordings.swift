/**
 * File: DrawingInkRecordings.swift
 * --------------------------------
 * Layer: Core
 * Description: The recordings a drawing was written on during, as its editing data keeps them: one small record, which a
 *              recording joins only when a stroke of the drawing was written while it ran.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// The recordings some of a drawing's strokes were written during (`DrawingPayload.inkRecordings`).
///
/// A drawing keeps them as a PDF page does: the audio file's address, and the stretches of the clock it took
/// (`InkRecording.spanText`). When a stroke was written is the stroke's own PencilKit date, so nothing is kept for it.
///
/// They are one value of the editing data, however many there are. A Graphite from before them refuses a record of more
/// property list objects than a drawing had then, so a list of its own could have cost a drawing its strokes there.
public enum DrawingInkRecordings {
    /// More recordings than a drawing is written during; the earliest go first.
    static let maximumRecordingCount = 64
    /// Beside the strokes this is nothing: a recording takes about 200 bytes, and 60 more for each pause.
    static let maximumRecordBytes = 262_144

    private struct Entry: Codable {
        let address: String
        let span: String
    }

    /// The record of the recordings; nil without any, so a drawing without one is written as before.
    static func encoded(_ recordings: [InkRecording]) -> Data? {
        var kept = recordings.suffix(maximumRecordingCount)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        while !kept.isEmpty {
            let entries = kept.compactMap { recording in recording.spanText.map { spanText in Entry(address: recording.address, span: spanText) } }
            guard !entries.isEmpty, let record = try? encoder.encode(entries) else { return nil } // Text only, which always encodes.
            if record.count <= maximumRecordBytes { return record }
            kept = kept.dropFirst()
        }
        return nil
    }

    /// The recordings of a record; none for a damaged one, which costs the drawing nothing else.
    static func recordings(in record: Data) -> [InkRecording] {
        guard record.count <= maximumRecordBytes,
              let entries = try? JSONDecoder().decode([Entry].self, from: record) else { return [] } // As above.
        return entries.prefix(maximumRecordingCount).compactMap { entry in InkRecording(address: entry.address, spanText: entry.span) }
    }

    /// The recordings during which a stroke of the drawing was written: ink taken back by Undo, erased or never made names none.
    /// - Parameter strokeDates: When each stroke was written, in seconds since the reference date.
    public static func named(among recordings: [InkRecording], byStrokesWrittenAt strokeDates: [Double]) -> [InkRecording] {
        recordings.filter { recording in strokeDates.contains { strokeDate in recording.seconds(ofWritingAt: strokeDate) != nil } }
    }

    /// The recordings with one more, in the order they were made; one already among them, by its address, is replaced.
    public static func adding(_ recording: InkRecording, to recordings: [InkRecording]) -> [InkRecording] {
        (recordings.filter { other in other.address != recording.address } + [recording]).sorted { earlier, later in earlier.start < later.start }
    }

    /// The recordings with the address `rewrite` returns for theirs, as after their files were moved; nil when none changes.
    public static func rewritingAddresses(of recordings: [InkRecording], with rewrite: (String) -> String?) -> [InkRecording]? {
        let rewritten = recordings.map { recording in
            rewrite(recording.address).flatMap { newAddress in InkRecording(address: newAddress, spans: recording.spans) } ?? recording
        }
        return rewritten == recordings ? nil : rewritten
    }

    /// What the index reads of a drawing: a line with a link for each recording's file, as of a PDF
    /// (`PDFTypedAnnotationText.indexedText`), so moving the recording finds the drawing. Empty for a drawing without any.
    public static func indexedText(of recordings: [InkRecording]) -> String {
        recordings.compactMap { recording in recording.file.map { file in SectionLink(filePath: file).writtenLink + "\n" } }.joined()
    }
}
