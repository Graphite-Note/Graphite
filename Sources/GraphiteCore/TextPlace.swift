/**
 * File: TextPlace.swift
 * ---------------------
 * Layer: Core
 * Description: A place in a text as a range and as the line and column an editor shows, and the lines it is counted by.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// A range of a text, counted in UTF-16 units as `NSRange` counts, with where it starts for an editor: lines and columns from 1.
public struct TextPlace: Equatable, Hashable, Sendable {
    public let range: NSRange
    public let line: Int
    /// In UTF-16 units, so a character outside the Basic Multilingual Plane takes two.
    public let column: Int
}

/// Where the lines of a text start, to give its ranges their line and column.
public struct TextLines: Sendable {
    /// The UTF-16 offset each line starts at; the first is 0.
    private let lineStarts: [Int]

    /// Lines end at "\n", "\r\n" and a lone "\r", as in Markdown.
    public init(_ text: String) {
        var lineStarts = [0]
        var offset = 0
        var followsCarriageReturn = false
        for unit in text.utf16 {
            offset += 1
            switch unit {
            case UInt16(UInt8(ascii: "\n")):
                // The second half of "\r\n" ends the line its first half did.
                if followsCarriageReturn { lineStarts[lineStarts.count - 1] = offset } else { lineStarts.append(offset) }
                followsCarriageReturn = false
            case UInt16(UInt8(ascii: "\r")):
                lineStarts.append(offset)
                followsCarriageReturn = true
            default:
                followsCarriageReturn = false
            }
        }
        self.lineStarts = lineStarts
    }

    public func place(of range: NSRange) -> TextPlace {
        // The first line that starts after the range; the one before it holds the range's start.
        var lowerIndex = 0, upperIndex = lineStarts.count
        while lowerIndex < upperIndex {
            let middleIndex = (lowerIndex + upperIndex) / 2
            if lineStarts[middleIndex] <= range.location { lowerIndex = middleIndex + 1 } else { upperIndex = middleIndex }
        }
        let lineIndex = max(lowerIndex - 1, 0)
        return TextPlace(range: range, line: lineIndex + 1, column: range.location - lineStarts[lineIndex] + 1)
    }

    /// The place at a line and column counted from 1, kept within the text's lines.
    public func place(line: Int, column: Int) -> TextPlace {
        let lineIndex = min(max(line - 1, 0), lineStarts.count - 1)
        return place(of: NSRange(location: lineStarts[lineIndex] + max(column - 1, 0), length: 0))
    }
}
