/**
 * File: InkReplayTimeline.swift
 * -----------------------------
 * Layer: Core
 * Description: What a replay of a recording shows at a time: which strokes of a page are written by then, which page is
 *              being written on, and what of a page's picture has to be drawn when the time moves.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation

/// The writing of a whole document made during one recording, in the order it was written: only a time and a page for
/// each stroke, so a course's notebook takes kilobytes.
public struct InkReplayTimeline: Equatable, Sendable {
    public struct Moment: Equatable, Sendable {
        public let seconds: Double
        public let pageIndex: Int

        public init(seconds: Double, pageIndex: Int) {
            self.seconds = seconds
            self.pageIndex = pageIndex
        }
    }

    public let moments: [Moment]

    /// - Parameter strokeDatesByPage: The dates of each page's strokes, in seconds since the reference date.
    public init(strokeDatesByPage: [[Double]], recording: InkRecording) {
        moments = strokeDatesByPage.enumerated().flatMap { pageIndex, dates in
            dates.compactMap { date in recording.seconds(ofWritingAt: date).map { seconds in (date, Moment(seconds: seconds, pageIndex: pageIndex)) } }
        }
        // Writing made in a pause is all at one moment: the page written on last is the one shown.
        .sorted { first, second in (first.1.seconds, first.0, first.1.pageIndex) < (second.1.seconds, second.0, second.1.pageIndex) }
        .map(\.1)
    }

    /// The page written on last by `seconds`; before the first stroke, the page it goes on. Nil without any writing.
    public func pageIndex(at seconds: Double) -> Int? {
        let writtenCount = InkReplaySearch.countOfMoments(until: seconds, in: moments, seconds: \.seconds)
        return writtenCount > 0 ? moments[writtenCount - 1].pageIndex : moments.first?.pageIndex
    }
}

/// When each stroke of one page was written during the recording replayed.
public struct InkReplayPageTimes: Equatable, Sendable {
    /// For each stroke in drawing order, when it was written; nil for one not written during the recording, which shows throughout.
    public let secondsByStroke: [Double?]
    /// The strokes written during the recording, the first written first.
    public let strokeIndicesInWritingOrder: [Int]
    private let secondsInWritingOrder: [Double]

    public init(secondsByStroke: [Double?]) {
        self.secondsByStroke = secondsByStroke
        let timed = secondsByStroke.enumerated().compactMap { strokeIndex, seconds in seconds.map { seconds in (strokeIndex, seconds) } }
            .sorted { first, second in (first.1, first.0) < (second.1, second.0) }
        strokeIndicesInWritingOrder = timed.map(\.0)
        secondsInWritingOrder = timed.map(\.1)
    }

    /// How many of the strokes written during the recording are on the page at `seconds`.
    public func writtenCount(at seconds: Double) -> Int {
        InkReplaySearch.countOfMoments(until: seconds, in: secondsInWritingOrder, seconds: \.self)
    }

    /// The strokes on the page once `writtenCount` of the recording's are written, in drawing order: those, and every
    /// stroke that was not written during the recording.
    public func strokeIndices(whenWritten writtenCount: Int) -> [Int] {
        let laterStrokes = Set(strokeIndicesInWritingOrder.dropFirst(writtenCount))
        return secondsByStroke.indices.filter { strokeIndex in !laterStrokes.contains(strokeIndex) }
    }
}

/// What a page shows of a replay, and what a new time asks to be drawn. The page has one picture of the writing up to a
/// count, and small pictures over it of strokes that came since; nothing is drawn while no stroke comes.
public enum InkReplayPageStep: Equatable, Sendable {
    case nothing
    /// The strokes at these places of the writing order came: a small picture of them alone goes over what is shown.
    case add(Range<Int>)
    /// The time went back, or too much came at once or since the last whole picture: the page's writing is drawn as a whole.
    case drawWhole

    /// So many small pictures over a page are drawn into its whole picture.
    public static let maximumAddedPictures = 24
    /// More strokes than this at once, as after a seek, are drawn as a whole.
    public static let maximumStrokesAddedAtOnce = 64

    public init(shownCount: Int, wantedCount: Int, addedPictureCount: Int) {
        if wantedCount == shownCount {
            self = .nothing
        } else if wantedCount < shownCount || wantedCount - shownCount > Self.maximumStrokesAddedAtOnce
                    || addedPictureCount >= Self.maximumAddedPictures {
            self = .drawWhole
        } else {
            self = .add(shownCount..<wantedCount)
        }
    }
}

private enum InkReplaySearch {
    /// How many of the elements, sorted by their time, are at or before `limit`.
    static func countOfMoments<Element>(until limit: Double, in elements: [Element], seconds: (Element) -> Double) -> Int {
        var low = 0, high = elements.count
        while low < high {
            let middle = (low + high) / 2
            if seconds(elements[middle]) <= limit { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
