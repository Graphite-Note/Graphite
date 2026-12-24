/**
 * File: MarkdownStyleScannerStateChanges.swift
 * --------------------------------------------
 * Layer: Core
 * Description: Finds the lines that open or close code, display math or a comment, for the styles of the lines below them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

extension MarkdownStyleScanner {
    /// Whether `edited`, lines at `editedLines` of `text`, and `before`, the lines they took the place of, leave a comment
    /// open differently, so that every line below them is in one or not, unlike before. In code and in math `%%` opens none.
    public static func changesCommentBelow(from before: NSString, to edited: NSString, editedLines: NSRange, in text: NSString) -> Bool {
        let marker = "%%"
        guard before.range(of: marker, options: .literal).location != NSNotFound || edited.range(of: marker, options: .literal).location != NSNotFound,
              blockContext(atLineContaining: editedLines.location, in: text) == .normal else { return false }
        func continuesAfter(_ lines: NSString, startsInComment: Bool) -> Bool {
            var isInComment = startsInComment
            var lineStart = 0
            while lineStart < lines.length {
                let line = lines.lineRange(for: NSRange(location: lineStart, length: 0))
                isInComment = ObsidianComments.continuesAfter(line: lines.substring(with: line) as NSString, startsInComment: isInComment)
                lineStart = NSMaxRange(line)
            }
            return isInComment
        }
        return [false, true].contains { startsInComment in
            continuesAfter(before, startsInComment: startsInComment) != continuesAfter(edited, startsInComment: startsInComment)
        }
    }

    // MARK: The search for such a line

    private static let unitsPerChunk = 4_096
    private static let percentSign = UInt16(UInt8(ascii: "%"))
    private static let listMarkerUnits = Set("-*+.)0123456789".utf16)
    private static let greaterThan = UInt16(UInt8(ascii: ">"))
    private static let space = UInt16(UInt8(ascii: " "))
    private static let lineFeed = UInt16(UInt8(ascii: "\n"))
    private static let carriageReturn = UInt16(UInt8(ascii: "\r"))
    /// Next line, line separator and paragraph separator, which also end NSString lines.
    private static let unicodeLineTerminators: [UInt16] = [0x0085, 0x2028, 0x2029]

    /// The characters a line that opens or closes code or math may start with, after its indentation and markers.
    private static func unitsThatMayChange(_ state: BlockState) -> [UInt16] {
        switch state.context {
        case .normal, .frontmatter: [UInt16(UInt8(ascii: "`")), UInt16(UInt8(ascii: "~")), dollar]
        case .fencedCode: [state.openFence?.first == "~" ? UInt16(UInt8(ascii: "~")) : UInt16(UInt8(ascii: "`"))]
        case .mathBlock: [dollar]
        }
    }

    /// Where the first line in `range` that may change `state` starts, or nil. `range`
    /// starts at a line start. A cheap, conservative test before building the line's
    /// string; the line's string then decides.
    static func firstLineThatMayChangeState(_ state: BlockState, in text: NSString, range: NSRange) -> Int? {
        let isMathBlock = state.context == .mathBlock
        let significantUnits = unitsThatMayChange(state)
        var chunk = [UInt16](repeating: 0, count: unitsPerChunk)
        var lineStart = range.location
        // A fence may follow a list item's marker, but no line inside a fence is read past one.
        let passesListMarkers = state.context != .fencedCode
        // Outside display math: whether the line holds only indentation, quote and list markers so far.
        var lineIsIndentationSoFar = true
        // In display math: whether the previous character on the line is `$`; in other text, `%`, of which two open or close a comment.
        var previousIsPaired = false
        let pairedUnit = isMathBlock ? dollar : percentSign, readsPairs = state.context != .fencedCode
        var chunkStart = range.location
        while chunkStart < NSMaxRange(range) {
            let chunkLength = min(unitsPerChunk, NSMaxRange(range) - chunkStart)
            text.getCharacters(&chunk, range: NSRange(location: chunkStart, length: chunkLength))
            for offset in 0..<chunkLength {
                let unit = chunk[offset]
                if unit == lineFeed || unit == carriageReturn || unicodeLineTerminators.contains(unit) {
                    lineStart = chunkStart + offset + 1
                    lineIsIndentationSoFar = true
                    previousIsPaired = false
                    continue
                }
                if readsPairs {
                    if unit == pairedUnit {
                        if previousIsPaired { return lineStart }
                        previousIsPaired = true
                    } else {
                        previousIsPaired = false
                    }
                }
                if lineIsIndentationSoFar && !isMathBlock {
                    if significantUnits.contains(unit) { return lineStart }
                    lineIsIndentationSoFar = unit == greaterThan || isWhitespaceOrNewline(unit) || (passesListMarkers && listMarkerUnits.contains(unit))
                }
            }
            chunkStart += chunkLength
        }
        return nil
    }

    private static let whitespaceAndNewlineCharacters = CharacterSet.whitespacesAndNewlines

    private static func isWhitespaceOrNewline(_ unit: UInt16) -> Bool {
        if unit == space { return true }
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return whitespaceAndNewlineCharacters.contains(scalar)
    }
}
