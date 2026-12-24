/**
 * File: ImportedInkRecordings.swift
 * ---------------------------------
 * Layer: Apple
 * Description: Dates an imported notebook's strokes by when they were written during its recordings, and says which
 *              recordings a page's ink was written during.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import NotebookImport

/// The recordings of a notebook as its pages keep them (`InkRecording`): each has a stretch of the clock of its own, and
/// a stroke written during one is dated in it.
public struct ImportedInkRecordings: Sendable {
    /// A notebook without recordings: every stroke has the import's date.
    public static let none = ImportedInkRecordings(plan: ImportedRecordingsPlan(recordings: [], report: []), addresses: [:], importDate: .distantPast)

    private let spans: [ImportedRecordingSpan]
    private let addresses: [Int: String]

    /// - Parameters:
    ///   - addresses: Where each recording was copied to, as a link's address, by its position in the plan; one that could not
    ///     be copied has none, and no page names it.
    ///   - importDate: The date of the strokes not written during a recording, which every recording's stretch comes before.
    public init(plan: ImportedRecordingsPlan, addresses: [Int: String], importDate: Date) {
        spans = ImportedRecordingSpan.spans(of: plan, before: importDate)
        self.addresses = addresses
    }

    /// When the stroke was written; `importDate` for one not written during a recording.
    func creationDate(of stroke: ImportedStroke, importDate: Date) -> Date {
        guard let writingTime = stroke.writingTime, spans.indices.contains(writingTime.recordingIndex) else { return importDate }
        return spans[writingTime.recordingIndex].start.addingTimeInterval(writingTime.secondsFromRecordingStart)
    }

    /// The recordings, copied beside the PDF, that some of these strokes were written during, in the notebook's order.
    func recordings(of strokes: [ImportedStroke]) -> [InkRecording] {
        Set(strokes.compactMap(\.writingTime?.recordingIndex)).sorted().compactMap { recordingIndex in
            guard let address = addresses[recordingIndex], spans.indices.contains(recordingIndex) else { return nil }
            let span = spans[recordingIndex]
            return InkRecording(address: address, start: span.start.timeIntervalSinceReferenceDate, lengthSeconds: span.lengthSeconds)
        }
    }
}
