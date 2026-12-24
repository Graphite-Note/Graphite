/**
 * File: InkRecording.swift
 * ------------------------
 * Layer: Core
 * Description: A recording some of a PDF page's or a drawing's writing was made during: the audio file's address and the
 *              stretches of the clock it took, by which a stroke's own date says when in the recording it was written.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import Foundation

/// A stretch of the clock a recording ran without a pause, and where in the recording's file it is.
public struct InkRecordingSpan: Equatable, Hashable, Sendable {
    /// When the stretch began, in seconds since the reference date (1 January 2001), as PencilKit's dates count.
    public let start: Double
    /// The stretch's place in the file, in seconds from the file's start.
    public let fileSeconds: Double
    public let lengthSeconds: Double

    public init(start: Double, fileSeconds: Double, lengthSeconds: Double) {
        self.start = start
        self.fileSeconds = fileSeconds
        self.lengthSeconds = lengthSeconds
    }

    fileprivate var end: Double { start + lengthSeconds }

    fileprivate var isWellFormed: Bool {
        start.isFinite && fileSeconds.isFinite && lengthSeconds.isFinite && fileSeconds >= 0 && lengthSeconds >= 0
    }
}

/// A recording a PDF page's ink was written during, as the page keeps it (`PDFPageManager.inkRecordingKey`), or a drawing's
/// (`DrawingInkRecordings`).
///
/// Nothing is written for each stroke: PencilKit already keeps the date a stroke was written, through every move,
/// recolouring, cut of the pixel eraser and copy to another page. The page keeps only which stretches of the clock the
/// recording took, so a stroke's date tells the moment in the recording. A recording made without a pause takes one; each
/// pause, which the file leaves out, begins another.
public struct InkRecording: Equatable, Hashable, Sendable {
    /// Obsidian's address of the audio file (`obsidian://open?vault=…&file=Lecture.m4a`), as a section's picture keeps its note's.
    public let address: String
    /// In the order they were recorded; never empty.
    public let spans: [InkRecordingSpan]

    public init(address: String, start: Double, lengthSeconds: Double) {
        self.address = address
        spans = [InkRecordingSpan(start: start, fileSeconds: 0, lengthSeconds: lengthSeconds)]
    }

    /// Nil without a stretch.
    public init?(address: String, spans: [InkRecordingSpan]) {
        guard !spans.isEmpty else { return nil }
        self.address = address
        self.spans = spans
    }

    /// When the recording started, in seconds since the reference date.
    public var start: Double { spans[0].start }
    /// The file's length as far as the recording knows it: where its last stretch ends.
    public var lengthSeconds: Double { spans[spans.count - 1].fileSeconds + spans[spans.count - 1].lengthSeconds }

    /// A stroke's date can differ from the recording's by the rounding of the numbers a file keeps.
    private static let toleranceSeconds = 0.001

    /// How far into the recording writing dated `creationDate` was made; nil for writing made before or after it.
    public func seconds(ofWritingAt creationDate: Date) -> Double? {
        seconds(ofWritingAt: creationDate.timeIntervalSinceReferenceDate)
    }

    /// Writing made in a pause is at the place of the pause: it was made after what was said before it and before what
    /// was said next.
    public func seconds(ofWritingAt secondsSinceReferenceDate: Double) -> Double? {
        let containing = spans.first { span in
            secondsSinceReferenceDate >= span.start - Self.toleranceSeconds && secondsSinceReferenceDate <= span.end + Self.toleranceSeconds
        }
        if let containing {
            return containing.fileSeconds + min(max(secondsSinceReferenceDate - containing.start, 0), containing.lengthSeconds)
        }
        return zip(spans, spans.dropFirst()).first { earlier, later in
            secondsSinceReferenceDate > earlier.end && secondsSinceReferenceDate < later.start
        }?.1.fileSeconds
    }

    /// The audio file as its address names it: its vault path; nil for an address of another kind.
    public var file: VaultPath? {
        guard let url = URL(string: address), let link = SectionLink(openingURL: url), link.subpath == nil else { return nil }
        return try? VaultPath(link.note) // An address that names no path of a vault names no file.
    }

    /// The recording's name to a person: the file's, without its extension.
    public var name: String {
        file.map { file in (file.name as NSString).deletingPathExtension } ?? "Recording"
    }

    // MARK: The page's record

    private struct Record: Codable {
        struct Span: Codable {
            let at: Double
            let seconds: Double
            let start: Double
        }

        let seconds: Double
        let start: Double
        /// Only for a recording that was paused. A Graphite from before pauses were kept reads the two numbers above, by
        /// which the writing up to the first pause is right.
        let spans: [Span]?
    }

    /// The stretches of the clock as the page keeps them beside the address: `{"seconds":18.9,"start":781234567.5}`; one
    /// that was paused adds each stretch, with its place in the file: `"spans":[{"at":0,"seconds":10,"start":781234567.5},…]`.
    public var spanText: String? {
        guard spans.allSatisfy(\.isWellFormed) else { return nil }
        let isOneStretch = spans.count == 1 && spans[0].fileSeconds == 0
        let record = Record(seconds: lengthSeconds, start: start, spans: isOneStretch ? nil : spans.map { span in
            Record.Span(at: span.fileSeconds, seconds: span.lengthSeconds, start: span.start)
        })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(record)).flatMap { data in String(data: data, encoding: .utf8) } // Finite numbers only.
    }

    /// Longer text is no record Graphite wrote: `RecordingStretches.maximumSpanCount` stretches take less than half of it.
    private static let maximumSpanTextBytes = 65_536

    /// The recording a page's record names; nil for a record that is damaged.
    public init?(address: String, spanText: String) {
        guard !address.isEmpty, spanText.utf8.count <= Self.maximumSpanTextBytes,
              let record = try? JSONDecoder().decode(Record.self, from: Data(spanText.utf8)) else { return nil } // Damaged text is no record.
        let spans = record.spans?.map { span in InkRecordingSpan(start: span.start, fileSeconds: span.at, lengthSeconds: span.seconds) }
            ?? [InkRecordingSpan(start: record.start, fileSeconds: 0, lengthSeconds: record.seconds)]
        guard spans.allSatisfy(\.isWellFormed),
              zip(spans, spans.dropFirst()).allSatisfy({ earlier, later in earlier.fileSeconds <= later.fileSeconds }) else { return nil }
        self.init(address: address, spans: spans)
    }
}
