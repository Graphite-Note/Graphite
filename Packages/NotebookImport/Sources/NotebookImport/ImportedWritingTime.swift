/**
 * File: ImportedWritingTime.swift
 * -------------------------------
 * Layer: Planning
 * Description: When an imported stroke was written during which recording, and the times on the clock the recordings of
 *              one notebook are given.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
import Foundation

/// When a stroke was written, as the source times it against one of the notebook's recordings.
public struct ImportedWritingTime: Sendable, Equatable {
    /// The recording's position in `ImportedRecordingsPlan.recordings`.
    public let recordingIndex: Int
    public let secondsFromRecordingStart: Double
    /// How long the stroke took to write; nil when the source does not say (Goodnotes).
    public let durationSeconds: Double?

    public init(recordingIndex: Int, secondsFromRecordingStart: Double, durationSeconds: Double?) {
        self.recordingIndex = recordingIndex
        self.secondsFromRecordingStart = secondsFromRecordingStart
        self.durationSeconds = durationSeconds
    }

    /// The time read from the source, or nil when it is no time of a recording (a damaged number).
    static func reading(recordingIndex: Int, secondsFromRecordingStart: Double, durationSeconds: Double?) -> ImportedWritingTime? {
        guard secondsFromRecordingStart.isFinite, secondsFromRecordingStart >= 0 else { return nil }
        let usableDuration = durationSeconds.flatMap { duration in duration.isFinite && duration >= 0 ? duration : nil }
        return ImportedWritingTime(recordingIndex: recordingIndex, secondsFromRecordingStart: secondsFromRecordingStart, durationSeconds: usableDuration)
    }
}

/// What a source names an element it times by.
public enum ImportedTimedElement: Sendable, Hashable {
    /// A curve of a Notability note, by its position in the note.
    case curve(Int)
    /// An element of a Goodnotes page, by its identifier.
    case element(String)
}

/// The stretch of the clock one recording took: a stroke written during the recording has a creation date in it.
public struct ImportedRecordingSpan: Sendable, Equatable {
    public let start: Date
    public let lengthSeconds: Double

    public init(start: Date, lengthSeconds: Double) {
        self.start = start
        self.lengthSeconds = lengthSeconds
    }

    /// What is left free between two recordings, and before the import's own date.
    static let gapSeconds = 1.0

    /// A span for each recording of a plan, in the plan's order, none of which meets another or reaches `importDate`, the
    /// date of the strokes that were not written during a recording.
    ///
    /// A recording is where the source says it was made. One the source does not date, or whose time would run into the
    /// next recording's or past the import, is moved back to just before it: only the times inside a recording are shown to
    /// anyone, and two recordings that met could not be told apart by a stroke's date.
    public static func spans(of plan: ImportedRecordingsPlan, before importDate: Date) -> [ImportedRecordingSpan] {
        let lengths = plan.recordings.indices.map { recordingIndex in length(ofRecordingAt: recordingIndex, in: plan) }
        // Undated recordings keep the plan's order, each just before the next one that has a place.
        let order = plan.recordings.indices.sorted { left, right in
            switch (plan.recordings[left].startDate, plan.recordings[right].startDate) {
            case (let leftDate?, let rightDate?) where leftDate != rightDate: leftDate < rightDate
            case (.some, nil): true
            case (nil, .some): false
            case (.some, .some), (nil, nil): left < right
            }
        }
        var spans = [ImportedRecordingSpan?](repeating: nil, count: plan.recordings.count)
        var latestEnd = importDate.addingTimeInterval(-gapSeconds)
        for recordingIndex in order.reversed() {
            let latestStart = latestEnd.addingTimeInterval(-lengths[recordingIndex])
            let start = plan.recordings[recordingIndex].startDate.map { startDate in min(startDate, latestStart) } ?? latestStart
            spans[recordingIndex] = ImportedRecordingSpan(start: start, lengthSeconds: lengths[recordingIndex])
            latestEnd = start.addingTimeInterval(-gapSeconds)
        }
        return spans.compactMap { span in span }
    }

    /// The recording's own length, or as far as the writing timed against it reaches when that is longer (or the length is
    /// not known), so every stroke's date lies in the span.
    private static func length(ofRecordingAt recordingIndex: Int, in plan: ImportedRecordingsPlan) -> Double {
        let latestWriting = plan.writingTimes.values.reduce(0) { latest, time in
            time.recordingIndex == recordingIndex ? max(latest, time.secondsFromRecordingStart) : latest
        }
        let recordedLength = plan.recordings[recordingIndex].durationSeconds.flatMap { duration in duration.isFinite ? duration : nil } ?? 0
        return max(recordedLength, latestWriting)
    }
}
