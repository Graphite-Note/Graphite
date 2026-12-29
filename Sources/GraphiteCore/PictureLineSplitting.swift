/**
 * File: PictureLineSplitting.swift
 * --------------------------------
 * Layer: Core
 * Description: Making room to write beside a picture of a line, as Markdown only: the line is split there, or a line is added
 *              above or below it, with the cursor on a line of its own between empty lines.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation

/// The edit behind every way of writing between the pictures of a line (Docs/Inline-images-todo.md section 4).
public enum PictureLineSplitting {
    /// Splits the line of pictures at `location`, the start or the end of one of its pictures: what is before it, an empty
    /// line, the line to write on, an empty line, what is after it, no space left at either side. Nothing before it adds the
    /// line above, nothing after it below. Empty lines that are there already are used, so the edit can change nothing but
    /// where the cursor is.
    ///
    /// Nil when no picture of the vault starts or ends there, and in a list item, a quote, a table or a heading, whose line
    /// would lose what its marker says of it.
    public static func openingLine(at location: Int, in text: NSString) -> MarkdownTextEdit? {
        guard location >= 0, location <= text.length else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        let contentEnd = BlockHandleEditing.contentEnd(of: lineRange, in: text)
        let line = text.substring(with: NSRange(location: lineRange.location, length: contentEnd - lineRange.location))
        guard splits(line: line),
              EmbedMoveEditing.pictureEmbeds(onLineAt: lineRange.location, in: text).contains(where: { picture in
                  picture.range.location == location || NSMaxRange(picture.range) == location
              }) else { return nil }
        let lineBreak = BlockHandleEditing.lineBreak(of: text)
        let indentation = String(line.prefix { character in character == " " || character == "\t" })
        let textBefore = text.substring(with: NSRange(location: lineRange.location, length: location - lineRange.location))
        if textBefore.trimmingCharacters(in: .whitespaces).isEmpty {
            return openingLine(above: lineRange, indentation: indentation, lineBreak: lineBreak, in: text)
        }
        let textAfter = text.substring(with: NSRange(location: location, length: contentEnd - location)).trimmingCharacters(in: .whitespaces)
        // An `^id` at the line's end names the line it stands on, and stays with it.
        if textAfter.isEmpty || MarkdownBlockIdentifierSyntax.identifierOnOwnLine(textAfter) != nil {
            return openingLine(below: lineRange, indentation: indentation, lineBreak: lineBreak, in: text)
        }
        let spacesBefore = trailingSpaceCount(of: textBefore)
        let split = NSRange(location: location - spacesBefore, length: spacesBefore + leadingSpaceCount(at: location, upTo: contentEnd, in: text))
        let above = lineBreak + lineBreak + indentation
        return MarkdownTextEdit(range: split, replacement: above + lineBreak + lineBreak + indentation,
                                selectionAfter: NSRange(location: split.location + above.utf16.count, length: 0))
    }

    /// Whether `line` is one that `openingLine` splits: a paragraph's line with a picture on it.
    public static func splits(line: String) -> Bool {
        LivePreviewBlockScanner.imageLinePieces(ofParagraphLine: line) != nil
    }

    /// Return typed between two pictures of a line whose Markdown shows, as after a tap between two on the iPad and the Mac: the
    /// same split. Nil for anything else typed, and with text between the pictures or none after the cursor.
    public static func returnBetweenPictures(typed: String, replacing range: NSRange, in text: NSString) -> MarkdownTextEdit? {
        guard typed == "\n", range.length == 0, range.location <= text.length else { return nil }
        let pictures = EmbedMoveEditing.pictureEmbeds(onLineAt: range.location, in: text).map(\.range)
        for (picture, nextPicture) in zip(pictures, pictures.dropFirst())
        where NSMaxRange(picture) <= range.location && range.location <= nextPicture.location {
            let between = text.substring(with: NSRange(location: NSMaxRange(picture), length: nextPicture.location - NSMaxRange(picture)))
            return between.trimmingCharacters(in: .whitespaces).isEmpty ? openingLine(at: nextPicture.location, in: text) : nil
        }
        return nil
    }

    /// `writtenText` on the line opened at `location`, as one edit, the cursor after it.
    public static func writing(_ writtenText: String, at location: Int, in text: NSString) -> MarkdownTextEdit? {
        guard let opening = openingLine(at: location, in: text) else { return nil }
        let place = NSRange(location: opening.selectionAfter.location - opening.range.location, length: 0)
        return MarkdownTextEdit(range: opening.range, replacement: (opening.replacement as NSString).replacingCharacters(in: place, with: writtenText),
                                selectionAfter: NSRange(location: opening.selectionAfter.location + writtenText.utf16.count, length: 0))
    }

    /// Moves text that landed beside a picture of a line to a line of its own there, the cursor after it, as if room had been
    /// made before it was written.
    public static func movingToItsLine(_ arrivedText: NSRange, in text: NSString) -> MarkdownTextEdit? {
        guard arrivedText.length > 0, NSMaxRange(arrivedText) <= text.length else { return nil }
        let textBefore = text.replacingCharacters(in: arrivedText, with: "") as NSString
        guard let writing = writing(text.substring(with: arrivedText), at: arrivedText.location, in: textBefore) else { return nil }
        let result = textBefore.replacingCharacters(in: writing.range, with: writing.replacement) as NSString
        return BlockHandleEditing.smallestEdit(from: text, to: result, selectionAfter: writing.selectionAfter)
    }

    /// The line to write on above `lineRange`: an empty line parts it from the pictures, and another from the text above.
    private static func openingLine(above lineRange: NSRange, indentation: String, lineBreak: String, in text: NSString) -> MarkdownTextEdit {
        var emptyLines: [NSRange] = []
        var start = lineRange.location
        while start > 0 {
            let previousLine = text.lineRange(for: NSRange(location: start - 1, length: 0))
            guard BlockHandleEditing.isBlank(previousLine, in: text) else { break }
            emptyLines.insert(previousLine, at: 0)
            start = previousLine.location
        }
        // At the note's start no text above has to be parted from the new line.
        let neededCount = start == 0 ? 2 : 3
        guard emptyLines.count < neededCount else {
            return writing(on: emptyLines[emptyLines.count - 2], indentation: indentation, in: text)
        }
        let insertion = String(repeating: lineBreak, count: neededCount - emptyLines.count)
        return adding(insertion, at: lineRange.location, lineToWriteOn: { result in
            let picturesStart = lineRange.location + insertion.utf16.count
            let above = result.lineRange(for: NSRange(location: picturesStart - 1, length: 0))
            return result.lineRange(for: NSRange(location: above.location - 1, length: 0))
        }, indentation: indentation, in: text)
    }

    /// The line to write on below `lineRange`, and below an `^id` that names it on the line after.
    private static func openingLine(below lineRange: NSRange, indentation: String, lineBreak: String, in text: NSString) -> MarkdownTextEdit {
        var lastLine = lineRange
        if NSMaxRange(lineRange) < text.length,
           MarkdownBlockIdentifierSyntax.identifierOnOwnLine(BlockHandleEditing.line(at: NSMaxRange(lineRange), in: text)) != nil {
            lastLine = text.lineRange(for: NSRange(location: NSMaxRange(lineRange), length: 0))
        }
        let contentEnd = BlockHandleEditing.contentEnd(of: lastLine, in: text)
        var emptyLines: [NSRange] = []
        var end = NSMaxRange(lastLine)
        while end < text.length {
            let nextLine = text.lineRange(for: NSRange(location: end, length: 0))
            guard BlockHandleEditing.isBlank(nextLine, in: text) else { break }
            emptyLines.append(nextLine)
            end = NSMaxRange(nextLine)
        }
        let endsNote = end == text.length
        // After a line break at its very end a note has one more line, which holds nothing.
        if endsNote, endsWithLineBreak(text) { emptyLines.append(NSRange(location: end, length: 0)) }
        let neededCount = endsNote ? 2 : 3
        guard emptyLines.count < neededCount else { return writing(on: emptyLines[1], indentation: indentation, in: text) }
        let insertion = String(repeating: lineBreak, count: neededCount - emptyLines.count)
        return adding(insertion, at: contentEnd, lineToWriteOn: { result in
            let below = result.lineRange(for: NSRange(location: NSMaxRange(result.lineRange(for: NSRange(location: contentEnd, length: 0))), length: 0))
            return result.lineRange(for: NSRange(location: NSMaxRange(below), length: 0))
        }, indentation: indentation, in: text)
    }

    /// Adds line breaks, then makes the empty line found in the result the one to write on.
    private static func adding(_ insertion: String, at location: Int, lineToWriteOn: (NSString) -> NSRange, indentation: String,
                               in text: NSString) -> MarkdownTextEdit {
        let withLines = text.replacingCharacters(in: NSRange(location: location, length: 0), with: insertion) as NSString
        let edit = writing(on: lineToWriteOn(withLines), indentation: indentation, in: withLines)
        guard edit.changesText(withLines) else {
            return MarkdownTextEdit(range: NSRange(location: location, length: 0), replacement: insertion, selectionAfter: edit.selectionAfter)
        }
        let result = withLines.replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return BlockHandleEditing.smallestEdit(from: text, to: result, selectionAfter: edit.selectionAfter) ?? edit
    }

    /// The cursor on an empty line, which takes the pictures' indentation: in a list item, the text stays the item's.
    private static func writing(on emptyLine: NSRange, indentation: String, in text: NSString) -> MarkdownTextEdit {
        let content = NSRange(location: emptyLine.location, length: BlockHandleEditing.contentEnd(of: emptyLine, in: text) - emptyLine.location)
        return MarkdownTextEdit(range: content, replacement: indentation,
                                selectionAfter: NSRange(location: emptyLine.location + indentation.utf16.count, length: 0))
    }

    private static func endsWithLineBreak(_ text: NSString) -> Bool {
        text.length > 0 && Unicode.Scalar(text.character(at: text.length - 1)).map(CharacterSet.newlines.contains) == true
    }

    private static func trailingSpaceCount(of string: String) -> Int {
        string.reversed().prefix { character in character == " " || character == "\t" }.count
    }

    private static func leadingSpaceCount(at location: Int, upTo end: Int, in text: NSString) -> Int {
        text.substring(with: NSRange(location: location, length: end - location)).prefix { character in character == " " || character == "\t" }.count
    }
}
