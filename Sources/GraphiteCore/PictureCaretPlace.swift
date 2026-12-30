/**
 * File: PictureCaretPlace.swift
 * -----------------------------
 * Layer: Core
 * Description: Where the cursor goes when a tap lands beside, between, above or below the pictures of a line: next to
 *              the picture nearest the tap, on the side tapped, or on the empty line above or below them.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import CoreGraphics
import Foundation

/// A picture of a line and the side of it a tap was on: a tap beside the pictures names the nearest one, so there is no
/// room around them where a tap does nothing.
public struct PictureCaretPlace: Equatable, Sendable {
    public enum Side: Equatable, Sendable {
        case above, below
        /// Before or after the picture in the text: its left or right, the other way round in a note laid out from the right.
        case before, after
    }

    /// The picture's place among the line's pictures.
    public let pictureIndex: Int
    public let side: Side

    /// After every picture of the line, for a tap that cannot be told to be beside one of them.
    public static let endOfLine = PictureCaretPlace(pictureIndex: .max, side: .after)

    public init(pictureIndex: Int, side: Side) {
        self.pictureIndex = pictureIndex
        self.side = side
    }

    /// The nearest picture to `point` and the edge of it the point is at or past; nil without pictures. The pictures of the
    /// row at the point's height come first, so the empty end of a row belongs to its last picture. A point on a picture, as
    /// one at its very edge, counts for the edge it is closest to. Higher or lower than every picture is above or below them
    /// all, however far to the side: under the empty end of a last row, the nearest picture can be one of the row before.
    public init?(nearest point: CGPoint, pictureFrames: [CGRect], runsFromRightToLeft: Bool = false) {
        guard let top = pictureFrames.map(\.minY).min(), let bottom = pictureFrames.map(\.maxY).max() else { return nil }
        if point.y < top || point.y > bottom {
            let isAbove = point.y < top
            let outerIndices = pictureFrames.indices.filter { index in
                isAbove ? pictureFrames[index].minY == top : pictureFrames[index].maxY == bottom
            }
            let index = outerIndices.min { firstIndex, secondIndex in
                Self.distance(from: point, to: pictureFrames[firstIndex]) < Self.distance(from: point, to: pictureFrames[secondIndex])
            }
            pictureIndex = index ?? 0
            side = isAbove ? .above : .below
            return
        }
        let rowIndices = pictureFrames.indices.filter { index in (pictureFrames[index].minY...pictureFrames[index].maxY).contains(point.y) }
        guard let index = (rowIndices.isEmpty ? Array(pictureFrames.indices) : rowIndices).min(by: { firstIndex, secondIndex in
            Self.distance(from: point, to: pictureFrames[firstIndex]) < Self.distance(from: point, to: pictureFrames[secondIndex])
        }) else { return nil }
        let frame = pictureFrames[index]
        // How far past each edge the point is; negative inside the picture.
        let distancesPastEdges: [(side: Side, distance: CGFloat)] = [
            (runsFromRightToLeft ? .after : .before, frame.minX - point.x), (runsFromRightToLeft ? .before : .after, point.x - frame.maxX),
            (.above, frame.minY - point.y), (.below, point.y - frame.maxY),
        ]
        var nearestEdge = distancesPastEdges[0]
        for edge in distancesPastEdges where edge.distance > nearestEdge.distance { nearestEdge = edge }
        // Only the pictures at the top and the bottom have a line of text above or below them; above or below another one is a
        // place between two pictures of the line.
        switch nearestEdge.side {
        case .above: side = pictureFrames.contains { other in other.maxY <= frame.minY } ? .before : .above
        case .below: side = pictureFrames.contains { other in other.minY >= frame.maxY } ? .after : .below
        case .before, .after: side = nearestEdge.side
        }
        pictureIndex = index
    }

    /// Where the cursor goes in `text` for the pictures of the line at `lineLocation`. Above and below them it is the empty
    /// line there, so that what is typed stands on its own; without one, and beside a picture, it is right before or after
    /// the picture's embed. The line's end when the line has no such picture.
    public func caretLocation(onLineAt lineLocation: Int, in text: NSString) -> Int {
        let lineRange = text.lineRange(for: NSRange(location: min(lineLocation, text.length), length: 0))
        let pictures = EmbedMoveEditing.pictureEmbeds(onLineAt: lineRange.location, in: text)
        guard pictures.indices.contains(pictureIndex) else { return Self.contentEnd(ofLine: lineRange, in: text) }
        let picture = pictures[pictureIndex].range
        switch side {
        case .above: return Self.emptyLine(before: lineRange, in: text) ?? picture.location
        case .below: return Self.emptyLine(after: lineRange, in: text) ?? NSMaxRange(picture)
        case .before: return picture.location
        case .after: return NSMaxRange(picture)
        }
    }

    /// The empty line above or below the pictures of the line at `lineLocation`, for a place there; nil beside a picture and
    /// where the note has none.
    public func emptyLineLocation(besideLineAt lineLocation: Int, in text: NSString) -> Int? {
        let lineRange = text.lineRange(for: NSRange(location: min(lineLocation, text.length), length: 0))
        switch side {
        case .above: return Self.emptyLine(before: lineRange, in: text)
        case .below: return Self.emptyLine(after: lineRange, in: text)
        case .before, .after: return nil
        }
    }

    private static func emptyLine(before lineRange: NSRange, in text: NSString) -> Int? {
        guard lineRange.location > 0 else { return nil }
        return emptyLine(at: lineRange.location - 1, in: text)
    }

    private static func emptyLine(after lineRange: NSRange, in text: NSString) -> Int? {
        let nextLocation = NSMaxRange(lineRange)
        // A note's last line without a line break has no line after it; one with a line break has an empty one.
        guard contentEnd(ofLine: lineRange, in: text) < nextLocation else { return nil }
        return emptyLine(at: nextLocation, in: text)
    }

    /// The start of the line at `location` when it holds nothing but spaces.
    private static func emptyLine(at location: Int, in text: NSString) -> Int? {
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        let isEmpty = text.substring(with: lineRange).allSatisfy(\.isWhitespace)
        return isEmpty ? lineRange.location : nil
    }

    private static func contentEnd(ofLine lineRange: NSRange, in text: NSString) -> Int {
        var contentEnd = 0
        text.getLineStart(nil, end: nil, contentsEnd: &contentEnd, for: NSRange(location: lineRange.location, length: 0))
        return contentEnd
    }

    private static func distance(from point: CGPoint, to frame: CGRect) -> CGFloat {
        let horizontal = max(frame.minX - point.x, 0, point.x - frame.maxX)
        let vertical = max(frame.minY - point.y, 0, point.y - frame.maxY)
        return (horizontal * horizontal + vertical * vertical).squareRoot()
    }
}
