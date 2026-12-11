/**
 * File: NoteViewSwitchPlacement.swift
 * -----------------------------------
 * Layer: Core
 * Description: Where a note's view starts after a switch between Live Preview, the reading view and Source, so the
 *              text that was on screen stays where it was: the views say where runs of the note are drawn, and the
 *              run near the top that both draw alike is kept at the same height.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 10/12/2026
 */

import Foundation

/// Where a run of the note is drawn in one of its views: from the note's character at `location` (UTF-16, frontmatter
/// included) to the next run's, between `top` and `bottom`, in points from the view's top edge.
public struct NoteViewSpan: Equatable, Sendable {
    public let location: Int
    public let top: Double
    public let bottom: Double
    /// Whether the run is text the person reads, rather than a picture, a formula, a table or an embed drawn in its
    /// place, which the views can draw at different sizes.
    public let isText: Bool
    /// How far below `top` the run's first line of text stands, its baseline, nil when not known. A heading's line is
    /// taller in one view than in another, its text the same: the text is kept by its baseline.
    public let firstBaseline: Double?

    public init(location: Int, top: Double, bottom: Double, isText: Bool = true, firstBaseline: Double? = nil) {
        self.location = location
        self.top = top
        self.bottom = bottom
        self.isText = isText
        self.firstBaseline = firstBaseline
    }

    public var height: Double { bottom - top }
}

/// What a view showed as the note switched away from it.
public struct NoteViewSwitchSnapshot: Equatable, Sendable {
    /// The runs the view drew on and around the screen, measured from its top edge.
    public let spans: [NoteViewSpan]
    /// The height of the part of the view the text shows in.
    public let visibleHeight: Double
    /// Whether the view showed the note's very top, where the next view starts too.
    public let isAtTop: Bool

    public init(spans: [NoteViewSpan], visibleHeight: Double, isAtTop: Bool) {
        self.spans = spans
        self.visibleHeight = visibleHeight
        self.isAtTop = isAtTop
    }

    /// The first and last characters the runs start at, nil without runs.
    public var locationRange: ClosedRange<Int>? {
        guard let first = spans.map(\.location).min(), let last = spans.map(\.location).max() else { return nil }
        return first...last
    }

    /// The character of the run across or nearest below the top edge, which the next view brings into its layout
    /// first, nil without runs.
    public var topLocation: Int? {
        spans.filter { span in span.bottom > 0 }.min { first, second in first.top < second.top }?.location
    }
}

/// Places the view a note switches to. The views do not draw alike: Live Preview shows the note's blank lines, the
/// reading view spaces its paragraphs, Source shows a picture as its link. Each view tells where runs of the note
/// start. A run both views tell of is drawn from its start to the next such run. The run kept still is the first one on
/// screen that both views draw at the same height, a line or a paragraph of text: its distance from the top is kept,
/// or, for a run across the top edge, the part of it above the edge. A run of which only a sliver shows under the top
/// edge is not read, nor a line a third of which is above the edge, and the next one is kept instead. Text is kept rather than a picture, a formula or a
/// table: a picture that Source shows as one line, or the reading view draws a few points smaller, is not kept still,
/// the text after it is.
public enum NoteViewSwitchPlacement {
    /// How much two drawings of a run may differ in height and still be the same text: the reading view's lines are
    /// half a point shorter than the editor's, a paragraph of ten lines five points.
    static let heightTolerance = 0.1
    /// The difference in height always taken as the same drawing, for a short line.
    static let heightAllowancePoints = 2.0
    /// How much of a run must show below the top edge to be read: about half a line.
    static let minimumReadPoints = 14.0

    /// How far down the incoming view scrolls from where it is, its `incomingSpans` measured from its present top edge,
    /// to show the note as `snapshot` shows it. Nil when the views tell of no run in common on screen.
    public static func scrollDistance(showing snapshot: NoteViewSwitchSnapshot, incomingSpans: [NoteViewSpan]) -> Double? {
        let commonLocations = Set(snapshot.spans.map(\.location)).intersection(incomingSpans.map(\.location)).sorted()
        guard !commonLocations.isEmpty else { return nil }
        let outgoingRuns = runs(of: snapshot.spans, startingAt: commonLocations)
        let incomingRuns = runs(of: incomingSpans, startingAt: commonLocations)
        let shownRuns = outgoingRuns.filter { location, run in run.bottom > 0.5 && run.top < snapshot.visibleHeight && incomingRuns[location] != nil }
            .sorted { first, second in first.key < second.key }
        guard let fallback = shownRuns.first else { return nil }
        // A run read on screen first: a line whose last few points show under the top edge is not read, the one after it is.
        let readRuns = shownRuns.filter { _, run in isRead(run) }
        // Text first: a picture drawn a few points taller in one view would move the text after it.
        func isAlike(_ location: Int, _ run: NoteViewSpan) -> Bool { incomingRuns[location].map { incoming in drawsAlike(run, incoming) } ?? false }
        // Text in both views: Source shows a formula's or a picture's source as lines of text, which the others draw.
        func isTextInBoth(_ location: Int, _ run: NoteViewSpan) -> Bool { run.isText && incomingRuns[location]?.isText == true }
        let kept = readRuns.first { location, run in isTextInBoth(location, run) }
            ?? readRuns.first { location, run in isAlike(location, run) }
            ?? shownRuns.first { location, run in isAlike(location, run) } ?? fallback
        guard let incoming = incomingRuns[kept.key] else { return nil }
        return incomingTop(keeping: kept.value, drawnIncomingAs: incoming)
    }

    /// How tall a line of text is for the height of its first baseline, about: 18 points for a baseline of 15, 27 for
    /// a heading's 22.
    static let lineHeightPerBaseline = 1.25

    /// Whether the person reads the run on screen: enough of it shows, and when its first line is cut by the top edge
    /// and no other line of it shows, most of that line shows. A heading cut a third of the way down is the line above
    /// the one read. The views space the two differently, and the one read stays.
    static func isRead(_ run: NoteViewSpan) -> Bool {
        guard run.bottom - max(0, run.top) >= min(minimumReadPoints, run.height) else { return false }
        guard run.top < 0, let firstBaseline = run.firstBaseline, run.top + firstBaseline > 0 else { return true }
        let firstLineBottom = run.top + firstBaseline * lineHeightPerBaseline
        return run.bottom > firstLineBottom + minimumReadPoints || -run.top <= firstBaseline / 3
    }

    /// Where the incoming view's top edge goes, from its present top: the run's first baseline at the same distance
    /// below it while that line shows, or else the same part of the run above it.
    private static func incomingTop(keeping outgoing: NoteViewSpan, drawnIncomingAs incoming: NoteViewSpan) -> Double {
        if let outgoingBaseline = outgoing.firstBaseline, let incomingBaseline = incoming.firstBaseline, outgoing.top + outgoingBaseline > 0 {
            return incoming.top + incomingBaseline - (outgoing.top + outgoingBaseline)
        }
        guard outgoing.top < 0, outgoing.height > 0 else { return incoming.top - outgoing.top }
        let partAbove = min(1, -outgoing.top / outgoing.height)
        return incoming.top + partAbove * incoming.height
    }

    private static func drawsAlike(_ outgoing: NoteViewSpan, _ incoming: NoteViewSpan) -> Bool {
        abs(outgoing.height - incoming.height) <= max(heightAllowancePoints, heightTolerance * outgoing.height)
    }

    /// Each common location's run: the spans from it to the next common location, joined.
    private static func runs(of spans: [NoteViewSpan], startingAt commonLocations: [Int]) -> [Int: NoteViewSpan] {
        var runs: [Int: NoteViewSpan] = [:]
        for span in spans {
            // The last common location at or before the span's start.
            var lowerIndex = 0
            var upperIndex = commonLocations.count
            while lowerIndex < upperIndex {
                let middleIndex = (lowerIndex + upperIndex) / 2
                if commonLocations[middleIndex] <= span.location { lowerIndex = middleIndex + 1 } else { upperIndex = middleIndex }
            }
            guard lowerIndex > 0 else { continue }
            let location = commonLocations[lowerIndex - 1]
            // The run is text when the span at its start is.
            // The run's baseline is its first span's, the one at its start.
            let joined = runs[location].map { run in
                let startsHere = span.location == location
                return NoteViewSpan(location: location, top: min(run.top, span.top), bottom: max(run.bottom, span.bottom),
                                    isText: startsHere ? span.isText && run.isText : run.isText,
                                    firstBaseline: startsHere ? span.firstBaseline.map { baseline in span.top + baseline - min(run.top, span.top) }
                                        : run.firstBaseline.map { baseline in run.top + baseline - min(run.top, span.top) })
            }
            runs[location] = joined ?? NoteViewSpan(location: location, top: span.top, bottom: span.bottom, isText: span.location != location || span.isText,
                                                     firstBaseline: span.location == location ? span.firstBaseline : nil)
        }
        return runs
    }
}
