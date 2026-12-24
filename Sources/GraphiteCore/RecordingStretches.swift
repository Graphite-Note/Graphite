/**
 * File: RecordingStretches.swift
 * ------------------------------
 * Layer: Core
 * Description: The stretches of the clock a recording under way has taken so far, each with its place in the recording's
 *              file: a pause ends one, and going on begins the next.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// Where the recording began, or went on after a pause. Both are plain seconds: the recovery manifest's dates are written
/// to whole seconds, too coarse to say which word was heard while a stroke was drawn.
public struct RecordingStretch: Codable, Equatable, Hashable, Sendable {
    /// In seconds since the reference date, as PencilKit's dates count.
    public var start: Double
    /// The place in the file, which leaves pauses out.
    public var fileSeconds: Double

    public init(start: Double, fileSeconds: Double) {
        self.start = start
        self.fileSeconds = fileSeconds
    }
}

/// Only where each stretch begins is kept: it lasts until the place in the file where the next one begins, and the last
/// until the file ends. So a recording Graphite did not finish needs nothing more to be replayed.
public struct RecordingStretches: Codable, Equatable, Sendable {
    public private(set) var stretches: [RecordingStretch] = []

    public init() {}

    public init(from decoder: any Decoder) throws {
        stretches = try decoder.singleValueContainer().decode([RecordingStretch].self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(stretches)
    }

    /// Sound is recorded from `date` on, at `fileSeconds` of the file.
    public mutating func begin(at date: Date, fileSeconds: Double) {
        let clockSeconds = date.timeIntervalSinceReferenceDate
        guard let last = stretches.last else {
            // The file begins with the first stretch, though a moment of it can be over by now.
            stretches = [RecordingStretch(start: clockSeconds - max(fileSeconds, 0), fileSeconds: 0)]
            return
        }
        // Nothing was recorded since the last one began: a recording resumed and paused at once.
        if fileSeconds <= last.fileSeconds { stretches.removeLast() }
        stretches.append(RecordingStretch(start: clockSeconds, fileSeconds: max(fileSeconds, last.fileSeconds)))
    }

    /// The longest the audio hardware takes to deliver its first sound. A larger difference is not its delay: an
    /// interruption told late, during which nothing was recorded any more.
    static let longestStartDelaySeconds = 2.0

    /// Sound was recorded until `date`, up to `fileSeconds` of the file. When less was recorded than the clock says passed,
    /// the hardware began that much later, and so did the stretch.
    public mutating func end(at date: Date, fileSeconds: Double) {
        guard let last = stretches.last, fileSeconds > last.fileSeconds else { return }
        let firstSound = date.timeIntervalSinceReferenceDate - (fileSeconds - last.fileSeconds)
        guard (0...Self.longestStartDelaySeconds).contains(firstSound - last.start) else { return }
        stretches[stretches.count - 1].start = firstSound
    }

    /// More pauses than a lecture has. A page keeps every stretch, so there is a bound.
    public static let maximumSpanCount = 500

    /// The recording as a page keeps it, once its file is `lengthSeconds` long; nil when nothing was recorded.
    public func inkRecording(address: String, lengthSeconds: Double) -> InkRecording? {
        guard lengthSeconds.isFinite else { return nil }
        let ends = stretches.dropFirst().map(\.fileSeconds) + [lengthSeconds]
        let spans = zip(stretches, ends).compactMap { stretch, end -> InkRecordingSpan? in
            // The place of a stretch is the recorder's word, which can lie a little past the end of the finished file.
            let length = min(end, lengthSeconds) - stretch.fileSeconds
            guard stretch.start.isFinite, length > 0 else { return nil }
            return InkRecordingSpan(start: stretch.start, fileSeconds: stretch.fileSeconds, lengthSeconds: length)
        }
        return InkRecording(address: address, spans: Self.longest(spans))
    }

    private static func longest(_ spans: [InkRecordingSpan]) -> [InkRecordingSpan] {
        guard spans.count > maximumSpanCount else { return spans }
        let kept = spans.indices.sorted { first, second in spans[first].lengthSeconds > spans[second].lengthSeconds }.prefix(maximumSpanCount)
        return kept.sorted().map { index in spans[index] }
    }
}
