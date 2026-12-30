/**
 * File: PictureGap.swift
 * ----------------------
 * Layer: Core
 * Description: A place between, before or after the photos of a grid: where it is in the note's text, which one a tap means,
 *              and where its cursor is drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import CoreGraphics
import Foundation

/// A place to write at beside the photos of a line that holds nothing else, a grid's (`PictureRows`) or any other's.
public struct PictureGap: Equatable, Sendable {
    /// Where its cursor is drawn. At a row's end the photo before the gap and the one after it are far apart, and above and
    /// below the photos the cursor is where the text will be, not beside one of them.
    public enum CursorPlace: Equatable, Sendable {
        case beforePicture, afterPicture, above, below
    }

    /// The line a letter typed below the photos at a note's end starts: how far under the photos, and how high its cursor is.
    public struct LineAfterNote: Equatable, Sendable {
        public let distance: CGFloat
        public let height: CGFloat

        public init(distance: CGFloat, height: CGFloat) {
            self.distance = distance
            self.height = height
        }
    }

    /// How many photos are before it.
    public let index: Int
    public let cursorPlace: CursorPlace

    public init(index: Int, cursorPlace: CursorPlace) {
        self.index = index
        self.cursorPlace = cursorPlace
    }

    /// The gap after `index` of the line's photos, for a cursor no tap put there. A photo alone on its line is as wide as the
    /// column: what is written before it stands above it.
    public init(index: Int, pictureCount: Int) {
        let isAlone = pictureCount == 1
        if index <= 0 {
            self.init(index: 0, cursorPlace: isAlone ? .above : .beforePicture)
        } else {
            self.init(index: min(index, pictureCount), cursorPlace: isAlone ? .below : .afterPicture)
        }
    }

    /// The gap a tap means. Above the photos it is the one before them all and below them the one after them all, wherever
    /// along the row the tap was.
    public init(at place: PictureCaretPlace, pictureCount: Int) {
        switch place.side {
        case .above: self.init(index: 0, cursorPlace: .above)
        case .below: self.init(index: pictureCount, cursorPlace: .below)
        case .before where pictureCount == 1: self.init(index: 0, pictureCount: pictureCount)
        case .before: self.init(index: min(place.pictureIndex, pictureCount), cursorPlace: place.pictureIndex >= pictureCount ? .afterPicture : .beforePicture)
        case .after: self.init(index: place.pictureIndex >= pictureCount ? pictureCount : place.pictureIndex + 1, pictureCount: pictureCount)
        }
    }

    /// The gap nearest to a cursor at `location`, among the places `locations(onLineAt:in:)` gives.
    public init(nearest location: Int, among locations: [Int]) {
        let index = locations.indices.min { first, second in abs(locations[first] - location) < abs(locations[second] - location) }
        self.init(index: index ?? 0, pictureCount: locations.count - 1)
    }

    /// The empty line above or below the photos of the line at `lineLocation`, for a gap there; nil between two photos and
    /// where the note has none.
    public func emptyLineLocation(besideLineAt lineLocation: Int, in text: NSString) -> Int? {
        switch cursorPlace {
        case .above: PictureCaretPlace(pictureIndex: 0, side: .above).emptyLineLocation(besideLineAt: lineLocation, in: text)
        case .below: PictureCaretPlace(pictureIndex: 0, side: .below).emptyLineLocation(besideLineAt: lineLocation, in: text)
        case .beforePicture, .afterPicture: nil
        }
    }

    /// Where the gaps of the photos on the line at `lineLocation` are in `text`: before the first photo, then after each; nil
    /// when the line holds anything but photos.
    public static func locations(onLineAt lineLocation: Int, in text: NSString) -> [Int]? {
        guard lineLocation >= 0, lineLocation <= text.length else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: lineLocation, length: 0))
        let line = text.substring(with: lineRange).trimmingCharacters(in: .newlines)
        guard let pieces = LivePreviewBlockScanner.imageLinePieces(ofParagraphLine: line), PictureRows.areOnlyPictures(pieces) else { return nil }
        let pictures = EmbedMoveEditing.pictureEmbeds(onLineAt: lineRange.location, in: text).map(\.range)
        return pictures.first.map { first in [first.location] + pictures.map(NSMaxRange) }
    }

    /// Takes the photo before the gap `index` out of the line at `lineLocation`, the cursor in the gap it leaves;
    /// nil when there is none.
    public static func removingPicture(beforeGap index: Int, onLineAt lineLocation: Int, in text: NSString) -> MarkdownTextEdit? {
        guard let locations = locations(onLineAt: lineLocation, in: text), index > 0, locations.indices.contains(index) else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: lineLocation, length: 0))
        let line = NSRange(location: lineRange.location, length: BlockHandleEditing.contentEnd(of: lineRange, in: text) - lineRange.location)
        let picture = EmbedMoveEditing.pictureEmbeds(onLineAt: lineRange.location, in: text)[index - 1].range
        let removedRange = EmbedMoveEditing.pictureWithItsSpace(picture, onLine: line, in: text)
        return MarkdownTextEdit(range: removedRange, replacement: "", selectionAfter: NSRange(location: removedRange.location, length: 0))
    }

    /// How long the cursor lying between two lines is, and how far from the photos it lies.
    static let lyingCursorLength: CGFloat = 44
    static let lyingCursorDistance: CGFloat = 6

    /// The cursor's frame; nil when `pictureFrames` has no such photo. Beside a photo it is as high as the photo, in the
    /// middle of the `spacing`. Above and below the photos it lies flat, as there is no line yet for it to stand on, unless
    /// the note ends below them: there it stands where the first letter will be.
    public func cursorFrame(among pictureFrames: [CGRect], width: CGFloat, spacing: CGFloat, runsFromRightToLeft: Bool,
                            lineAfterNote: LineAfterNote? = nil) -> CGRect? {
        guard let first = pictureFrames.first else { return nil }
        let bounds = pictureFrames.dropFirst().reduce(first) { bounds, frame in bounds.union(frame) }
        func lying(at middle: CGFloat) -> CGRect {
            let length = min(Self.lyingCursorLength, bounds.width)
            return CGRect(x: runsFromRightToLeft ? bounds.maxX - length : bounds.minX, y: middle - width / 2, width: length, height: width)
        }
        switch cursorPlace {
        case .above: return lying(at: bounds.minY - Self.lyingCursorDistance)
        case .below:
            guard let lineAfterNote else { return lying(at: bounds.maxY + Self.lyingCursorDistance) }
            return CGRect(x: runsFromRightToLeft ? bounds.maxX - width : bounds.minX, y: bounds.maxY + lineAfterNote.distance, width: width,
                          height: lineAfterNote.height)
        case .beforePicture, .afterPicture:
            let isAfter = cursorPlace == .afterPicture
            let pictureIndex = isAfter ? index - 1 : index
            guard pictureFrames.indices.contains(pictureIndex) else { return nil }
            let picture = pictureFrames[pictureIndex]
            let middle = isAfter != runsFromRightToLeft ? picture.maxX + spacing / 2 : picture.minX - spacing / 2
            return CGRect(x: middle - width / 2, y: picture.minY, width: width, height: picture.height)
        }
    }
}
