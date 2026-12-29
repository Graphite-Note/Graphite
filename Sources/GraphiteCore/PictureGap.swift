/**
 * File: PictureGap.swift
 * ----------------------
 * Layer: Core
 * Description: A place between, before or after the photos of a grid: where it is in the note's text, which one a tap means,
 *              and where its cursor is drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import CoreGraphics
import Foundation

/// A place to write at in a grid of photos (`PictureRows`), whose cursor is drawn as high as a photo.
public struct PictureGap: Equatable, Sendable {
    /// How many photos are before it.
    public let index: Int
    /// Whether its cursor is drawn beside the photo before it or the one after it: at a row's end the two are far apart.
    public let isShownAfterPicture: Bool

    public init(index: Int, isShownAfterPicture: Bool) {
        self.index = index
        self.isShownAfterPicture = isShownAfterPicture
    }

    /// The gap a tap means. Above the photos it is the one before them all and below them the one after them all, wherever
    /// along the row the tap was.
    public init(at place: PictureCaretPlace, pictureCount: Int) {
        switch place.side {
        case .above: self.init(index: 0, isShownAfterPicture: false)
        case .below: self.init(index: pictureCount, isShownAfterPicture: true)
        case .before: self.init(index: min(place.pictureIndex, pictureCount), isShownAfterPicture: place.pictureIndex >= pictureCount)
        case .after: self.init(index: place.pictureIndex >= pictureCount ? pictureCount : place.pictureIndex + 1, isShownAfterPicture: true)
        }
    }

    /// Where the gaps of the grid on the line at `lineLocation` are in `text`: before the first photo, then after each; nil
    /// when the line is no grid.
    public static func locations(onLineAt lineLocation: Int, in text: NSString) -> [Int]? {
        guard lineLocation >= 0, lineLocation <= text.length else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: lineLocation, length: 0))
        let line = text.substring(with: lineRange).trimmingCharacters(in: .newlines)
        guard let pieces = LivePreviewBlockScanner.imageLinePieces(ofParagraphLine: line), PictureRows.pictures(in: pieces) != nil else { return nil }
        let pictures = EmbedMoveEditing.pictureEmbeds(onLineAt: lineRange.location, in: text).map(\.range)
        return pictures.first.map { first in [first.location] + pictures.map(NSMaxRange) }
    }

    /// Takes the photo before the gap `index` out of the grid on the line at `lineLocation`, the cursor in the gap it leaves;
    /// nil when there is none.
    public static func removingPicture(beforeGap index: Int, onLineAt lineLocation: Int, in text: NSString) -> MarkdownTextEdit? {
        guard let locations = locations(onLineAt: lineLocation, in: text), index > 0, locations.indices.contains(index) else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: lineLocation, length: 0))
        let line = NSRange(location: lineRange.location, length: BlockHandleEditing.contentEnd(of: lineRange, in: text) - lineRange.location)
        let picture = EmbedMoveEditing.pictureEmbeds(onLineAt: lineRange.location, in: text)[index - 1].range
        let removedRange = EmbedMoveEditing.pictureWithItsSpace(picture, onLine: line, in: text)
        return MarkdownTextEdit(range: removedRange, replacement: "", selectionAfter: NSRange(location: removedRange.location, length: 0))
    }

    /// The cursor's frame: in the middle of the `spacing` beside its photo, as high as the photo. Nil when `pictureFrames`
    /// has no such photo.
    public func cursorFrame(among pictureFrames: [CGRect], width: CGFloat, spacing: CGFloat, runsFromRightToLeft: Bool) -> CGRect? {
        let pictureIndex = isShownAfterPicture ? index - 1 : index
        guard pictureFrames.indices.contains(pictureIndex) else { return nil }
        let picture = pictureFrames[pictureIndex]
        let middle = isShownAfterPicture != runsFromRightToLeft ? picture.maxX + spacing / 2 : picture.minX - spacing / 2
        return CGRect(x: middle - width / 2, y: picture.minY, width: width, height: picture.height)
    }
}
