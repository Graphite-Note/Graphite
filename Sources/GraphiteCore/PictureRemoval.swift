/**
 * File: PictureRemoval.swift
 * --------------------------
 * Layer: Core
 * Description: Taking a picture out of a note, as Markdown only: its embed with the space that parts it from the next, or
 *              its whole line when nothing else is on it, and which embed of a block a drawn picture is.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import Foundation

/// What "Remove from Note" and "Delete Picture…" change in the note (Docs/Inline-images-todo.md section 3).
public enum PictureRemoval {
    /// The note's text without the picture named `fileName` embedded at `location`; nil when no such picture is there, as
    /// after the note changed.
    ///
    /// A picture alone on its line takes the line with it, and one of the two blank lines it stood between. A list item with
    /// lines of its own under it keeps its marker, as those lines would go to the item before it.
    public static func removing(pictureNamed fileName: String, at location: Int, from text: NSString) -> NSString? {
        guard location >= 0, location < text.length,
              let embed = EmbedMoveEditing.pictureEmbeds(onLineAt: location, in: text).first(where: { embed in NSLocationInRange(location, embed.range) }),
              CalloutPictures.written([embed], drawnAs: [fileName]) == [0] else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        let line = NSRange(location: lineRange.location, length: BlockHandleEditing.contentEnd(of: lineRange, in: text) - lineRange.location)
        let embedWithSpace = EmbedMoveEditing.pictureWithItsSpace(embed.range, onLine: line, in: text)
        let embedInLine = NSRange(location: embedWithSpace.location - line.location, length: embedWithSpace.length)
        let restOfLine = (text.substring(with: line) as NSString).replacingCharacters(in: embedInLine, with: "")
        guard holdsNothing(restOfLine), !hasLinesOfItsItem(under: lineRange, in: text) else {
            return text.replacingCharacters(in: embedWithSpace, with: "") as NSString
        }
        let isQuoted = !EmbedMoveEditing.quotePrefix(of: restOfLine).trimmingCharacters(in: .whitespaces).isEmpty
        var removedRange = EmbedMoveEditing.wholeLine(line, in: text)
        guard !isQuoted else { return text.replacingCharacters(in: removedRange, with: "") as NSString }
        if let blankLine = blankLineLeftOver(around: lineRange, in: text) { removedRange = NSUnionRange(lineRange, blankLine) }
        return text.replacingCharacters(in: removedRange, with: BlockHandleEditing.quoteSeparator(takingOut: removedRange, of: text)) as NSString
    }

    /// Where the embed of a picture drawn in a block is in the note: `drawnFileNames` are the pictures the block draws, in
    /// order, and `index` the one meant. Nil when it cannot be told which embed it is, or the picture is not written in the
    /// block, as one inside a note the block embeds.
    public static func location(ofDrawnPicture index: Int, among drawnFileNames: [String], inBlock blockRange: NSRange, of text: NSString) -> Int? {
        guard drawnFileNames.indices.contains(index), blockRange.location >= 0, NSMaxRange(blockRange) <= text.length else { return nil }
        let embeds = EmbedMoveEditing.pictureEmbeds(inLinesOf: blockRange, in: text)
        return CalloutPictures.written(embeds, drawnAs: drawnFileNames)[index].map { embedIndex in embeds[embedIndex].range.location }
    }

    /// Whether a line without its picture has no text left: only `>` markers, a list marker, or the `^id` that named the line.
    private static func holdsNothing(_ line: String) -> Bool {
        let afterQuote = String(line.dropFirst(EmbedMoveEditing.quotePrefix(of: line).count))
        let listLine = MarkdownListSyntax.listLine(afterQuote)
        let prefixLength = listLine.map { listLine in listLine.isListItem ? listLine.prefixLength : 0 } ?? 0
        let content = (afterQuote as NSString).substring(from: prefixLength)
        return content.trimmingCharacters(in: .whitespaces).isEmpty || MarkdownBlockIdentifierSyntax.identifierOnOwnLine(content) != nil
    }

    /// Whether the list item on `lineRange` has a line under it that is indented deeper, which is the item's own.
    private static func hasLinesOfItsItem(under lineRange: NSRange, in text: NSString) -> Bool {
        let line = BlockHandleEditing.line(at: lineRange.location, in: text)
        guard MarkdownListSyntax.isListItem(line), NSMaxRange(lineRange) < text.length else { return false }
        let nextLine = BlockHandleEditing.line(at: NSMaxRange(lineRange), in: text)
        return !nextLine.trimmingCharacters(in: .whitespaces).isEmpty
            && ListItemContainers.leadingColumns(of: nextLine) > ListItemContainers.leadingColumns(of: line)
    }

    /// The blank line that would stand beside another, or at the note's start, once the line at `lineRange` is gone.
    private static func blankLineLeftOver(around lineRange: NSRange, in text: NSString) -> NSRange? {
        guard NSMaxRange(lineRange) < text.length else { return nil }
        let nextLine = text.lineRange(for: NSRange(location: NSMaxRange(lineRange), length: 0))
        guard BlockHandleEditing.isBlank(nextLine, in: text) else { return nil }
        guard lineRange.location > 0 else { return nextLine }
        return BlockHandleEditing.isBlank(text.lineRange(for: NSRange(location: lineRange.location - 1, length: 0)), in: text) ? nextLine : nil
    }
}
