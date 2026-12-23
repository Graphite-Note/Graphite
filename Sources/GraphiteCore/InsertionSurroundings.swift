/**
 * File: InsertionSurroundings.swift
 * ---------------------------------
 * Layer: Core
 * Description: A place in a note kept as the text on its two sides, to find it again in the note as it is later: where a
 *              drawing recovered after the app ended goes, never inside other text or a code block.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Which text stood before and after a place in a note, as digests: small enough to keep beside a draft however long the
/// note is.
public struct InsertionSurroundings: Codable, Equatable, Sendable {
    let textBefore: FileRevision
    let textAfter: FileRevision

    /// - Parameter location: The place in UTF-16 units of `text`, as editors count.
    public init(of location: Int, in text: String) {
        let source = text as NSString
        let place = min(max(location, 0), source.length)
        textBefore = FileRevision.of(Data(source.substring(to: place).utf8))
        textAfter = FileRevision.of(Data(source.substring(from: place).utf8))
    }

    /// Where a block goes in `text`, the same note's text some time later: at the place itself while the text on both sides
    /// is the same. When only one side is, the text beside the place can have grown over it, so the block goes to the
    /// nearest place outside text; when neither is, to the end of the note.
    public func insertionLocation(in text: String) -> Int {
        let bytes = Data(text.utf8)
        let byteCountOfTextBefore = Int(clamping: textBefore.size), byteCountOfTextAfter = Int(clamping: textAfter.size)
        let isTextBeforeKept = FileRevision.of(bytes.prefix(byteCountOfTextBefore)) == textBefore
        let isTextAfterKept = FileRevision.of(bytes.suffix(byteCountOfTextAfter)) == textAfter
        guard isTextBeforeKept || isTextAfterKept else { return Self.endOfNote(in: text) }
        let byteCountBeforePlace = isTextBeforeKept ? byteCountOfTextBefore : bytes.count - byteCountOfTextAfter
        let location = String(decoding: bytes.prefix(byteCountBeforePlace), as: UTF8.self).utf16.count
        let isWholeNoteKept = isTextBeforeKept && isTextAfterKept && byteCountOfTextBefore + byteCountOfTextAfter == bytes.count
        return isWholeNoteKept ? location : Self.locationOutsideText(nearest: location, in: text)
    }

    /// The end of the note, or before a code or formula block that is not closed, which would take what follows it as its own.
    public static func endOfNote(in text: String) -> Int {
        locationOutsideText(nearest: (text as NSString).length, in: text)
    }

    /// `location`, moved to the end of the line it is in, and past the table, quote, callout, code or formula it is in.
    private static func locationOutsideText(nearest location: Int, in text: String) -> Int {
        let source = text as NSString
        var place = location
        let line = source.lineRange(for: NSRange(location: place, length: 0))
        if place > line.location { place = BlockHandleEditing.contentEnd(of: line, in: source) }
        // With a paragraph after the note's text, a block that is not closed reaches into it.
        for block in BlockHandleEditing.blocks(in: text + "\n\nA paragraph.") {
            switch block.kind {
            case .paragraph, .listItem, .heading, .rule: continue
            case .quote, .callout, .table, .code, .math: break
            }
            guard block.range.location < place else { continue }
            if NSMaxRange(block.range) > source.length { return source.lineRange(for: NSRange(location: block.range.location, length: 0)).location }
            if place < NSMaxRange(block.range) { place = NSMaxRange(block.range) }
        }
        return startOfOpenCode(at: place, in: source) ?? place
    }

    /// The line of the fence whose code a line put at `location` would be part of, as in a list item (`- ``` `), which
    /// is one block with its code; nil outside code.
    private static func startOfOpenCode(at location: Int, in source: NSString) -> Int? {
        let textWithLine = (source.substring(to: location) + "\nx") as NSString
        let line = NSRange(location: textWithLine.length - 1, length: 1)
        let codeSpan = MarkdownStyleScanner.spans(in: textWithLine, range: line).first { span in span.style == .codeBlock }
        guard let codeStart = codeSpan?.fencedCodeBlock?.codeStart, codeStart > 0 else { return nil }
        return source.lineRange(for: NSRange(location: codeStart - 1, length: 0)).location
    }
}
