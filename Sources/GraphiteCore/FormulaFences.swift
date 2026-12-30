/**
 * File: FormulaFences.swift
 * -------------------------
 * Layer: Core
 * Description: Hides the lines of a display formula that look like a code fence from the readers that follow fences.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import Foundation

/// Lines of `~~~` or three backticks inside a `$$` formula. They are LaTeX there (`~~~x &= 1` starts with three spaces), but
/// `CodeFenceTracker` and the Markdown parser know no formulas: such a line made code of the rest of the note, whose links,
/// tags, headings and colors were then not found.
///
/// A formula counts here only when it is closed (`DisplayMathLines.opening`): under a `$$` that nothing closes, code stays code.
package enum FormulaFences {
    /// `text`, as long as before in characters and in bytes, with every run of three or more tildes or backticks inside a
    /// display formula written over. For readers that want places in the text, not its words.
    package static func hidden(in text: String) -> String {
        guard mayHoldAny(in: text) else { return text }
        var lines = text.components(separatedBy: "\n")
        let formulas = DisplayMathLines(lines)
        var fenceTracker = CodeFenceTracker()
        var hidesAny = false
        var lineIndex = 0
        while lineIndex < lines.count {
            if !fenceTracker.isCodeLine(quotedLine: lines[lineIndex]),
               let closingIndex = formulas.opening(at: lineIndex)?.closingLineIndex ?? closingLineIndex(ofListItemFormulaAt: lineIndex, in: lines) {
                while lineIndex < closingIndex {
                    lineIndex += 1
                    if let line = withoutFences(lines[lineIndex]) {
                        lines[lineIndex] = line
                        hidesAny = true
                    }
                    // The tracker follows list items too, so it reads every line.
                    _ = fenceTracker.isCodeLine(quotedLine: lines[lineIndex])
                }
            }
            lineIndex += 1
        }
        return hidesAny ? lines.joined(separator: "\n") : text
    }

    /// The line that closes a formula opened right after a list marker (`1. $$`); nil when the line at `lineIndex` opens none.
    /// `DisplayMathLines` reads that `$$` as standing after text, so a line of `~~~` below it ended the formula's paragraph. The
    /// formula is the item's: each line of it is indented as far as the item's text.
    private static func closingLineIndex(ofListItemFormulaAt lineIndex: Int, in lines: [String]) -> Int? {
        guard ASCIIMarkerSearch.contains("$$", inLine: lines[lineIndex]) else { return nil }
        let (depth, content) = MarkdownQuoteSyntax.markersRemoved(from: Substring(lines[lineIndex]), maximumDepth: .max)
        guard let item = MarkdownListSyntax.listLine(String(content)), !item.marker.isEmpty,
              DisplayMathLines.opensBlockAtLineStart((String(content) as NSString).substring(from: item.prefixLength)) else { return nil }
        let contentColumn = columns(of: item.indentation) + (item.marker + item.spacing).utf16.count
        for closingIndex in (lineIndex + 1)..<lines.count {
            let (lineDepth, lineContent) = MarkdownQuoteSyntax.markersRemoved(from: Substring(lines[closingIndex]), maximumDepth: depth)
            guard lineDepth == depth else { return nil }
            let text = lineContent.drop { character in character == " " || character == "\t" || character == "\r" }
            guard !text.isEmpty else { continue }
            guard columns(of: lineContent.prefix { character in character == " " || character == "\t" }) >= contentColumn else { return nil }
            if DisplayMathLines.closesOpenBlock(String(text)) { return closingIndex }
        }
        return nil
    }

    /// The columns leading spaces and tabs take, a tab reaching the next multiple of four.
    private static func columns(of indentation: some StringProtocol) -> Int {
        indentation.reduce(0) { columns, character in character == "\t" ? columns + 4 - columns % 4 : columns + 1 }
    }

    /// What the lines of `text` from `start` on leave open: a code fence, or a list item.
    static func codeTracker(atEndOf text: String, from start: Int) -> CodeFenceTracker {
        let lines = hidden(in: text) as NSString
        var tracker = CodeFenceTracker()
        var location = start
        while location < lines.length {
            let lineRange = lines.lineRange(for: NSRange(location: location, length: 0))
            _ = tracker.isCodeLine(quotedLine: MarkdownEditing.lineContents(in: lines, range: lineRange).first?.content ?? "")
            location = NSMaxRange(lineRange)
        }
        return tracker
    }

    /// Nil when `line` holds no such run.
    private static func withoutFences(_ line: String) -> String? {
        guard ASCIIMarkerSearch.contains("~~~", inLine: line) || ASCIIMarkerSearch.contains("```", inLine: line) else { return nil }
        var bytes = Array(line.utf8)
        var index = 0
        while index < bytes.count {
            let runLength = bytes[index...].prefix { byte in byte == bytes[index] }.count
            if bytes[index] == tilde || bytes[index] == backtick, runLength >= 3 {
                bytes.replaceSubrange(index..<(index + runLength), with: repeatElement(UInt8(ascii: "x"), count: runLength))
            }
            index += runLength
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static let tilde = UInt8(ascii: "~"), backtick = UInt8(ascii: "`"), lineFeed = UInt8(ascii: "\n")

    /// Whether some line that looks like a fence follows a `$$` which no line before it closes. Asked with every key typed, so
    /// only the lines that hold a `$$` or a fence are read, and more simply than `hidden(in:)` reads them, which decides.
    private static func mayHoldAny(in text: String) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            var formulaMarkers = MarkerSearch("$$"), tildeFences = MarkerSearch("~~~"), backtickFences = MarkerSearch("```")
            var isInFormula = false
            /// The character and the length of the code fence the lines are in.
            var openFence: (character: UInt8, length: Int)?
            var searchStart = 0
            while true {
                let fenceStart = min(tildeFences.next(in: bytes, from: searchStart), backtickFences.next(in: bytes, from: searchStart))
                let formulaStart = formulaMarkers.next(in: bytes, from: searchStart)
                // Without a formula or a fence further on nothing is to be hidden, and only a fence ends code.
                guard fenceStart < bytes.count, isInFormula || formulaStart < bytes.count else { return false }
                let markerStart = openFence == nil ? min(fenceStart, formulaStart) : fenceStart
                let lineStart = bytes[searchStart..<markerStart].lastIndex(of: lineFeed).map { index in index + 1 } ?? searchStart
                let lineEnd = memchr(bytes.baseAddress! + markerStart, Int32(lineFeed), bytes.count - markerStart)
                    .map { pointer in UnsafeRawPointer(pointer) - UnsafeRawPointer(bytes.baseAddress!) } ?? bytes.count
                let line = UnsafeBufferPointer(rebasing: bytes[lineStart..<lineEnd])
                searchStart = min(lineEnd + 1, bytes.count)
                let contentStart = contentStart(of: line)
                let fence = fence(in: line, at: contentStart)
                if isInFormula {
                    if fence != nil { return true }
                    if DisplayMathLines.closesOpenBlock(String(decoding: line, as: UTF8.self)) { isInFormula = false }
                } else if contentStart > 0 {
                    // In a quote, a list item or further in, code and formulas end in other ways too: that is read whole.
                    return true
                } else if let opening = openFence {
                    if let fence, fence.character == opening.character, fence.length >= opening.length,
                       line[fence.length...].allSatisfy({ byte in byte <= 0x20 }) { openFence = nil }
                } else if let fence {
                    openFence = fence
                } else {
                    let line = String(decoding: line, as: UTF8.self)
                    if DisplayMathLines.opensBlockAtLineStart(line) {
                        isInFormula = true
                    } else if DisplayMathLines.delimiterOffsets(in: line, skippingCodeSpans: true).count % 2 == 1 {
                        // A formula opened after other text goes on only within its paragraph: that is read whole.
                        return true
                    }
                }
            }
        }
    }

    /// Finds the places of one marker in order. Each part of the text is searched once.
    private struct MarkerSearch {
        private let marker: StaticString
        private var found = -1

        init(_ marker: StaticString) { self.marker = marker }

        /// The first place at or after `start`, which never moves back; the length of the text when there is none.
        mutating func next(in bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int {
            guard found < start else { return found }
            found = bytes.count
            if start < bytes.count, let baseAddress = bytes.baseAddress,
               let match = memmem(baseAddress + start, bytes.count - start, marker.utf8Start, marker.utf8CodeUnitCount) {
                found = UnsafeRawPointer(match) - UnsafeRawPointer(baseAddress)
            }
            return found
        }
    }

    /// The character and the length of the fence at `start` of `line`; nil for text, as "```code``` and text" is.
    private static func fence(in line: UnsafeBufferPointer<UInt8>, at start: Int) -> (character: UInt8, length: Int)? {
        let character = line[start], length = line[start...].prefix { byte in byte == character }.count
        guard length >= 3, character == tilde || character == backtick && !line[(start + length)...].contains(backtick) else { return nil }
        return (character, length)
    }

    /// Where the text of `line` starts, after its indentation, its quote markers and the marker of a list item.
    private static func contentStart(of line: UnsafeBufferPointer<UInt8>) -> Int {
        func isMarkerOrSpace(_ byte: UInt8) -> Bool {
            byte == 0x20 || byte == 0x09 || byte == UInt8(ascii: ">") || byte == UInt8(ascii: "-") || byte == UInt8(ascii: "*") || byte == UInt8(ascii: "+")
        }
        var index = 0
        while index < line.count, isMarkerOrSpace(line[index]) { index += 1 }
        let numberEnd = line[index...].firstIndex { byte in byte < UInt8(ascii: "0") || byte > UInt8(ascii: "9") } ?? line.count
        guard numberEnd > index, numberEnd < line.count, line[numberEnd] == UInt8(ascii: ".") || line[numberEnd] == UInt8(ascii: ")") else { return index }
        index = numberEnd + 1
        while index < line.count, isMarkerOrSpace(line[index]) { index += 1 }
        return index
    }
}
