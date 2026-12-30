/**
 * File: PictureRows.swift
 * -----------------------
 * Layer: Core
 * Description: A line of a note that holds only pictures of the vault, written one after another on that line
 *              (`![[a.jpg]] ![[b.jpg]]`), which the phone draws as a grid; and the reading view's blocks with such
 *              lines taken out of their paragraphs.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import Foundation

/// Several photos added at once go on one line, embeds separated by a space: plain Markdown
/// that Obsidian draws as the pictures side by side, each at most the column's width. Graphite's
/// phone draws such a line as a grid of square tiles. A picture given a size (`|200`) keeps
/// Obsidian's drawing at that size, and a line with text, a list item, a quote or a heading keeps
/// its own drawing.
public enum PictureRows {
    /// The fewest pictures a row needs to be drawn as a grid.
    public static let minimumPictureCount = 2

    /// The line several pictures added at once are written on: their embeds one after another,
    /// a space between each two.
    public static func rowText(of embeds: [String]) -> String {
        embeds.map { embed in embed.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ")
    }

    /// The pictures of `line` when it is a paragraph line holding nothing but two or more embeds
    /// of the vault's images, none of them sized; nil otherwise. Pictures that are links are not
    /// taken out of their text, where they can be followed.
    public static func pictures(onLine line: String) -> [EmbedReference]? {
        guard line.first.map({ character in character != " " && character != "\t" }) == true,
              let pieces = LivePreviewBlockScanner.imageLinePieces(ofParagraphLine: line) else { return nil }
        guard let pictures = pictures(in: pieces),
              pictures.allSatisfy({ picture in EmbedLocator.link(holding: picture.range, in: line as NSString) == nil }) else { return nil }
        return pictures
    }

    /// The pictures of an image line's pieces (`ImageLinePiece`) when they are two or more embeds
    /// of the vault's images, none of them sized, with no text or list marker; nil otherwise.
    public static func pictures(in pieces: [ImageLinePiece]) -> [EmbedReference]? {
        var pictures: [EmbedReference] = []
        for piece in pieces {
            guard case .image(let embed) = piece, embed.displaySize == nil,
                  DocumentKind(fileExtension: (WikiLinkResolver.pathPart(embed.target) as NSString).pathExtension) == .image else { return nil }
            pictures.append(embed)
        }
        return pictures.count >= minimumPictureCount ? pictures : nil
    }

    /// Whether an image line's pieces are pictures of the vault and nothing else, one or more, whatever their sizes.
    static func areOnlyPictures(_ pieces: [ImageLinePiece]) -> Bool {
        !pieces.isEmpty && pieces.allSatisfy { piece in
            guard case .image(let embed) = piece else { return false }
            return DocumentKind(fileExtension: (WikiLinkResolver.pathPart(embed.target) as NSString).pathExtension) == .image
        }
    }

    /// The reading view's blocks, each Markdown run with its lines of pictures taken out as
    /// `.pictureRow` blocks of their own, the lines before and after them left as runs. A line
    /// right after a list item, a quote or a table continues it, and a line inside fenced code is
    /// code: neither is taken out.
    public static func separatingPictureRows(_ blocks: [NotePreviewDocument.LocatedBlock]) -> [NotePreviewDocument.LocatedBlock] {
        var blocksWithRows: [NotePreviewDocument.LocatedBlock] = []
        for block in blocks {
            guard case .markdown(let markdown) = block.block, markdown.contains("!["),
                  let parts = separated(markdown, lineStartOffsets: block.lineStartOffsets) else {
                blocksWithRows.append(block)
                continue
            }
            blocksWithRows.append(contentsOf: parts)
        }
        return blocksWithRows
    }

    /// The run cut around its picture lines; nil when it has none.
    private static func separated(_ markdown: String, lineStartOffsets: [Int]) -> [NotePreviewDocument.LocatedBlock]? {
        let lines = markdown.components(separatedBy: "\n")
        guard lines.count == lineStartOffsets.count else { return nil }
        var parts: [NotePreviewDocument.LocatedBlock] = []
        var pendingLines: [Int] = []
        var fenceTracker = CodeFenceTracker()
        var foundRow = false
        func flush() {
            let text = pendingLines.map { index in lines[index] }.joined(separator: "\n")
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parts.append(NotePreviewDocument.LocatedBlock(block: .markdown(text), startOffset: lineStartOffsets[pendingLines[0]],
                                                              lineStartOffsets: pendingLines.map { index in lineStartOffsets[index] }, body: []))
            }
            pendingLines.removeAll()
        }
        for (index, line) in lines.enumerated() {
            let isCode = fenceTracker.isCodeLine(untrimmedLine: line)
            if !isCode, index == 0 || startsNewParagraph(after: lines[index - 1]), let pictures = pictures(onLine: line) {
                flush()
                parts.append(NotePreviewDocument.LocatedBlock(block: .pictureRow(pictures), startOffset: lineStartOffsets[index],
                                                              lineStartOffsets: [], body: []))
                foundRow = true
            } else {
                pendingLines.append(index)
            }
        }
        guard foundRow else { return nil }
        flush()
        return parts
    }

    /// Whether a line after `previousLine` is read on its own rather than as the continuation of
    /// a list item, a quote, a table or indented text.
    private static func startsNewParagraph(after previousLine: String) -> Bool {
        let trimmed = previousLine.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return true }
        guard let first = previousLine.first, first != " ", first != "\t" else { return false }
        return !MarkdownListSyntax.isListItem(previousLine) && first != ">" && first != "|"
    }
}
