/**
 * File: MarkdownTableLineLayout.swift
 * -----------------------------------
 * Layer: Core
 * Description: One line of a table's source: where its pipes, its cells and their text are, in UTF-16 offsets, with the `%%` comments
 *              in its cells and beside them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

/// The table syntax's UTF-16 units; internal so the edits in `MarkdownTableCopyingAndSorting.swift` read the same layout.
enum MarkdownTableUnit {
    static let pipe = UInt16(UInt8(ascii: "|"))
    static let backslash = UInt16(UInt8(ascii: "\\"))
    static let space = UInt16(UInt8(ascii: " "))
    static let tab = UInt16(UInt8(ascii: "\t"))
    static let lineFeed = UInt16(UInt8(ascii: "\n"))
    static let carriageReturn = UInt16(UInt8(ascii: "\r"))

    static func isSpace(_ unit: UInt16) -> Bool { unit == space || unit == tab }
    static func isLineBreak(_ unit: UInt16) -> Bool { unit == lineFeed || unit == carriageReturn }
}

/// A change to the source, in UTF-16 offsets of the source as it was before any change.
struct MarkdownTableReplacement {
    let range: Range<Int>
    let units: [UInt16]
}

struct MarkdownTableCellLayout {
    /// Everything between the pipes around the cell, spaces included.
    let segmentRange: Range<Int>
    /// The trimmed text. For an empty cell, an empty range where text typed into it goes:
    /// after the first space when there is one, so `|   |` becomes `| text  |`.
    let textRange: Range<Int>
    /// Whether a pipe ends the cell, which the last cell of a line has only with a trailing pipe.
    let isFollowedByPipe: Bool
    /// Whether the text is `%%` comments alone. At a line's edge such a cell is one only between two pipes, as an
    /// empty cell is.
    let isOnlyComments: Bool

    var isEmpty: Bool { textRange.isEmpty }
}

struct MarkdownTableLineLayout {
    /// The line without its line break: indentation, text and trailing spaces.
    let contentRange: Range<Int>
    let endingRange: Range<Int>
    /// The line without indentation and trailing spaces, outer pipes included.
    let trimmedRange: Range<Int>
    let hasLeadingPipe: Bool
    let hasTrailingPipe: Bool
    let cells: [MarkdownTableCellLayout]

    /// Nil for a blank line, which ends a table.
    /// - Parameters:
    ///   - units: The source with its comments read as spaces, which says where the line's text and cells are.
    ///   - written: The source as it is.
    ///   - commentsOverLines: The source with only the comments that go on over a line break read as spaces: such a one is
    ///     outside the cells at a line's edge, as its other part is on another line.
    ///   - keepsCommentsInCells: Whether a cell's text reaches to a comment at its ends. A delimiter row's does
    ///     not: its text is rewritten as a whole by a change of alignment, which leaves the comment.
    static func make(units: [UInt16], written: [UInt16], commentsOverLines: [UInt16], keepsCommentsInCells: Bool = true,
                     contentRange: Range<Int>, endingRange: Range<Int>) -> MarkdownTableLineLayout? {
        var trimmedStart = contentRange.lowerBound
        var trimmedEnd = contentRange.upperBound
        while trimmedStart < trimmedEnd, MarkdownTableUnit.isSpace(units[trimmedStart]) { trimmedStart += 1 }
        guard trimmedStart < trimmedEnd else { return nil }
        while MarkdownTableUnit.isSpace(units[trimmedEnd - 1]) { trimmedEnd -= 1 }

        func isSeparatingPipe(at location: Int) -> Bool {
            units[location] == MarkdownTableUnit.pipe && !(location > trimmedStart && units[location - 1] == MarkdownTableUnit.backslash)
        }
        let hasLeadingPipe = units[trimmedStart] == MarkdownTableUnit.pipe
        let hasTrailingPipe = trimmedEnd - 1 > trimmedStart && isSeparatingPipe(at: trimmedEnd - 1)
        if keepsCommentsInCells {
            // Without a pipe between them, a comment before the first text or after the last one is its cell's.
            func isWritten(at location: Int) -> Bool { !MarkdownTableUnit.isSpace(commentsOverLines[location]) }
            let isPipeAlone = hasLeadingPipe && trimmedEnd - trimmedStart == 1 // No row.
            if !hasLeadingPipe { trimmedStart = (contentRange.lowerBound..<trimmedStart).first(where: isWritten) ?? trimmedStart }
            if !hasTrailingPipe, !isPipeAlone {
                trimmedEnd = (trimmedEnd..<contentRange.upperBound).last(where: isWritten).map { last in last + 1 } ?? trimmedEnd
            }
        }
        let cellsStart = hasLeadingPipe ? trimmedStart + 1 : trimmedStart
        let cellsEnd = hasTrailingPipe ? trimmedEnd - 1 : trimmedEnd

        var cells: [MarkdownTableCellLayout] = []
        var segmentStart = cellsStart
        var location = cellsStart
        while location <= cellsEnd {
            if location == cellsEnd || isSeparatingPipe(at: location) {
                let isLastCell = location == cellsEnd
                cells.append(cellLayout(units: keepsCommentsInCells ? written : units, written: written, segmentRange: segmentStart..<location,
                                        isFollowedByPipe: !isLastCell || hasTrailingPipe,
                                        isBlankWithoutComments: units[segmentStart..<location].allSatisfy(MarkdownTableUnit.isSpace)))
                segmentStart = location + 1
            }
            location += 1
        }
        return MarkdownTableLineLayout(
            contentRange: contentRange, endingRange: endingRange, trimmedRange: trimmedStart..<trimmedEnd,
            hasLeadingPipe: hasLeadingPipe, hasTrailingPipe: hasTrailingPipe, cells: cells)
    }

    private static func cellLayout(units: [UInt16], written: [UInt16], segmentRange: Range<Int>, isFollowedByPipe: Bool,
                                   isBlankWithoutComments: Bool) -> MarkdownTableCellLayout {
        var textStart = segmentRange.lowerBound
        var textEnd = segmentRange.upperBound
        while textStart < textEnd, MarkdownTableUnit.isSpace(units[textStart]) { textStart += 1 }
        guard textStart < textEnd else {
            // Never inside a comment that a delimiter cell starts with.
            let startsWithSpace = !segmentRange.isEmpty && MarkdownTableUnit.isSpace(written[segmentRange.lowerBound])
            let insertionPoint = startsWithSpace ? segmentRange.lowerBound + 1 : segmentRange.lowerBound
            return MarkdownTableCellLayout(segmentRange: segmentRange, textRange: insertionPoint..<insertionPoint, isFollowedByPipe: isFollowedByPipe,
                                           isOnlyComments: false)
        }
        while MarkdownTableUnit.isSpace(units[textEnd - 1]) { textEnd -= 1 }
        return MarkdownTableCellLayout(segmentRange: segmentRange, textRange: textStart..<textEnd, isFollowedByPipe: isFollowedByPipe,
                                       isOnlyComments: isBlankWithoutComments)
    }
}
