/**
 * File: EmbedLocator.swift
 * ------------------------
 * Layer: Core
 * Description: Finds the embeds in note source, the one that is all of a line or of a list item, and
 *              the pictures of a line or list item that shows images among its text.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 24/12/2026
 */

import Foundation

public enum EmbedLocator {
    private static let wikiEmbedPattern = EmbedLocatorPattern.wikiEmbedPattern.compiled()
    /// The parentheses hold a `<…>` destination and an optional title, or text with at
    /// most one balanced `(…)` in it, which is how a `(title)` is written.
    private static let markdownEmbedPattern = EmbedLocatorPattern.markdownEmbedPattern.compiled()
    private static let standaloneEmbedPattern = EmbedLocatorPattern.standaloneEmbedPattern.compiled()
    private static let listItemEmbedPattern = EmbedLocatorPattern.listItemEmbedPattern.compiled()

    /// The embed that is alone on `line`, indentation and trailing spaces aside, which the
    /// reading view and Live Preview draw as a block of its own. Its destination may hold
    /// one balanced `(…)`, as `embed(at:in:)` reads it, so `![](photo (1).png)` is an image
    /// block too.
    ///
    /// An embed alone in a list item (`- ![[Other note]]`) is a block too, unless it is an
    /// image, which sits in the item beside its bullet. The block stands for the whole item,
    /// so the bullet is not drawn.
    static func standaloneEmbed(onLine line: String) -> EmbedReference? {
        let source = line as NSString
        let wholeLine = NSRange(location: 0, length: source.length)
        if standaloneEmbedPattern.firstMatch(in: line, range: wholeLine) != nil {
            return embed(at: source.range(of: "!").location + 1, in: source)
        }
        guard listItemEmbedPattern.firstMatch(in: line, range: wholeLine) != nil,
              let embedInItem = embed(at: source.range(of: "!").location + 1, in: source) else { return nil }
        let path = embedInItem.target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? embedInItem.target
        return DocumentKind(fileExtension: (path as NSString).pathExtension) == .image ? nil : embedInItem
    }

    /// The pieces of `line` when it embeds at least one image or PDF of the vault and is not
    /// that embed alone: its text between the embeds, trimmed, and the embeds in order, as in
    /// `![[a.jpg|200]] ![[b.jpg|200]]` or `See ![alt|120](a.png) here`. Obsidian draws such
    /// a line as its text with the pictures side by side at their sizes, and a PDF as its
    /// viewer: two PDFs on one line were left as link text (HUNT-351). A web image, a note or
    /// any other file embedded in the line stays text, and so does an embed in code. An audio
    /// file stays in the text too, which draws it as a player among the words, as Obsidian
    /// does: a line embedding one is drawn as well. A picture that is a link
    /// (`[![[a.png]]](https://example.com)`) is the picture, without the link's brackets and
    /// address beside it, and words beside it in the link are a link each side of it.
    /// Nil when the line embeds no image, PDF or audio file.
    static func imageLinePieces(onLine line: String) -> [ImageLinePiece]? {
        guard line.contains("!["), line.contains("]") else { return nil }
        let source = line as NSString
        let wholeLine = NSRange(location: 0, length: source.length)
        let codeRanges = MarkdownCodeRanges.rangeSet(in: source)
        let embedRanges = (wikiEmbedPattern.matches(in: line, range: wholeLine) + markdownEmbedPattern.matches(in: line, range: wholeLine))
            .map(\.range).filter { range in !codeRanges.intersects(range) }.sorted { leftRange, rightRange in leftRange.location < rightRange.location }
        var reading = ImageLineReading(source: source)
        var embedsAudio = false
        for embedRange in embedRanges where embedRange.location >= reading.textStart {
            guard let embed = embed(at: embedRange.location + 1, in: source), embed.range == embedRange, !embed.isRemoteImage else { continue }
            let fileExtension = (WikiLinkResolver.pathPart(embed.target) as NSString).pathExtension.lowercased()
            embedsAudio = embedsAudio || DocumentKind.audioFileExtensions.contains(fileExtension)
            guard [.image, .pdf].contains(DocumentKind(fileExtension: fileExtension)) else { continue }
            reading.add(embed, inLink: link(holding: embedRange, in: source))
        }
        guard reading.textStart > 0 || embedsAudio else { return nil }
        return reading.finished()
    }

    /// The Markdown link of `line` whose text holds the embed at `embedRange`; nil when there is none.
    static func link(holding embedRange: NSRange, in line: NSString) -> MarkdownLinkSyntax.InlineLink? {
        let textAfter = NSRange(location: NSMaxRange(embedRange), length: line.length - NSMaxRange(embedRange))
        guard line.range(of: "](", options: .literal, range: textAfter).location != NSNotFound else { return nil }
        var textBefore = NSRange(location: 0, length: embedRange.location)
        for _ in 0..<maximumBracketsBeforeEmbed {
            let opening = line.range(of: "[", options: [.literal, .backwards], range: textBefore)
            guard opening.location != NSNotFound else { return nil }
            textBefore.length = opening.location
            guard !MarkdownLinkSyntax.isEscaped(opening.location, in: line),
                  let link = MarkdownLinkSyntax.inlineLink(in: line, openingBracket: opening.location, limit: line.length),
                  NSMaxRange(embedRange) <= NSMaxRange(link.labelRange) else { continue }
            let isPicture = opening.location > 0 && line.character(at: opening.location - 1) == MarkdownLinkSyntax.exclamationMark
            return isPicture ? nil : link
        }
        return nil
    }

    /// Whether the embed at `embedRange` of `text` is in the text of a Markdown link on its line, which holds no other link.
    package static func isInLinkText(_ embedRange: NSRange, of text: NSString) -> Bool {
        let lineRange = text.lineRange(for: embedRange)
        let rangeInLine = NSRange(location: embedRange.location - lineRange.location, length: embedRange.length)
        return link(holding: rangeInLine, in: text.substring(with: lineRange) as NSString) != nil
    }

    /// The opening brackets before an embed that are tried for the link around it, which bounds the work on a line of thousands.
    private static let maximumBracketsBeforeEmbed = 32

    /// The place of the embed at `embedRange` with the link that holds nothing else around it, which moves or goes with it.
    static func rangeWithItsLink(_ embedRange: NSRange, in line: NSString) -> NSRange {
        guard let link = link(holding: embedRange, in: line),
              line.substring(with: link.labelRange).trimmingCharacters(in: .whitespaces) == line.substring(with: embedRange) else { return embedRange }
        return link.range
    }

    /// The Markdown embeds of vault files in `text` (`![alt|200](Photos/a.png)`), outside code,
    /// in order, their ranges counted in `text`; a web image is no vault file and is left out.
    /// A table or callout drawn by the reading view's renderer finds its images with this and
    /// the Wikilink embeds, as the reading view does.
    public static func markdownEmbeds(in text: String) -> [EmbedReference] {
        guard text.contains("![") else { return [] }
        let source = text as NSString
        let codeRanges = MarkdownCodeRanges.rangeSet(in: source)
        return markdownEmbedPattern.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap { match in
            guard !codeRanges.intersects(match.range) else { return nil }
            let destination = linkDestination(in: source.substring(with: match.range(at: 2)))
            guard !destination.isEmpty else { return nil }
            let embed = EmbedReference(target: destination, isWiki: false, displaySize: EmbedDisplaySize.parse(label: source.substring(with: match.range(at: 1))),
                                       range: match.range)
            return embed.isRemoteImage ? nil : embed
        }
    }

    /// The embed whose source text contains `location` (or ends exactly there).
    public static func embed(at location: Int, in text: NSString) -> EmbedReference? {
        guard location >= 0, location <= text.length else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        let line = text.substring(with: lineRange)
        let localLocation = location - lineRange.location
        func contains(_ range: NSRange) -> Bool { localLocation >= range.location && localLocation <= NSMaxRange(range) }
        let lineLength = (line as NSString).length
        if let match = wikiEmbedPattern.matches(in: line, range: NSRange(location: 0, length: lineLength)).first(where: { match in contains(match.range) }) {
            let content = (line as NSString).substring(with: match.range(at: 1))
            let parts = content.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            // Only the `\` of a table's escaped `\|` goes: other backslashes are the name's.
            var target = parts[0]
            if parts.count > 1, target.hasSuffix("\\") { target.removeLast() }
            return EmbedReference(target: target, isWiki: true, displaySize: parts.count > 1 ? EmbedDisplaySize.parse(label: parts[1]) : nil,
                                  range: NSRange(location: lineRange.location + match.range.location, length: match.range.length))
        }
        if let match = markdownEmbedPattern.matches(in: line, range: NSRange(location: 0, length: lineLength)).first(where: { match in contains(match.range) }) {
            let label = (line as NSString).substring(with: match.range(at: 1))
            let destination = linkDestination(in: (line as NSString).substring(with: match.range(at: 2)))
            guard !destination.isEmpty else { return nil }
            return EmbedReference(target: destination, isWiki: false, displaySize: EmbedDisplaySize.parse(label: label),
                                  range: NSRange(location: lineRange.location + match.range.location, length: match.range.length), label: label)
        }
        return nil
    }

    /// The destination of a Markdown image, by CommonMark's rules: the text inside `<…>`,
    /// or else the text up to the first whitespace. A `"title"`, `'title'` or `(title)`
    /// after it is not part of the destination, so `![a](a.png "Title")` embeds `a.png`.
    static func linkDestination(in parenthesizedText: String) -> String {
        let trimmedText = parenthesizedText.trimmingCharacters(in: .whitespaces)
        if trimmedText.hasPrefix("<"), let closingIndex = trimmedText.firstIndex(of: ">") {
            return String(trimmedText[trimmedText.index(after: trimmedText.startIndex)..<closingIndex])
        }
        return trimmedText.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
    }
}

/// A piece of a line that shows images among its text (`EmbedLocator.imageLinePieces(onLine:)`).
public enum ImageLinePiece: Equatable, Sendable {
    /// The bullet or number of a list item whose text shows images; when there is one, it is
    /// the first piece.
    case listMarker(ImageLineListMarker)
    /// Text between pictures, drawn as Markdown; an audio file embedded in it is a player.
    case text(String)
    /// An image of the vault, or a PDF, which is shown as its viewer; its range counted in the line.
    case image(EmbedReference)
}

/// The marker of a list item whose text shows images, with the whitespace around it as the
/// line has it, so the item is drawn as indented as the editor draws its other items.
public struct ImageLineListMarker: Equatable, Sendable {
    /// The spaces and tabs before the marker.
    public let indentation: String
    /// `-`, `*`, `+`, or a number with `.` or `)`.
    public let marker: String
    /// The whitespace between the marker and the item's text.
    public let spacing: String

    public init(indentation: String, marker: String, spacing: String) {
        self.indentation = indentation
        self.marker = marker
        self.spacing = spacing
    }

    /// Whether the item is a bullet, drawn as a dot, rather than a number, drawn as written.
    public var isBullet: Bool { marker == "-" || marker == "*" || marker == "+" }
}

/// The constant patterns of `EmbedLocator`; `StaticPatternTests` compiles every case.
enum EmbedLocatorPattern: String, StaticPatternSet {
    case wikiEmbedPattern = #"!\[\[((?:(?!\[\[)[^\]\n])++)\]\]"#
    case markdownEmbedPattern = #"!\[([^\]\n]*+)\]\((<[^<>\n]*>[^)\n]*|[^()\n]*(?:\([^()\n]*\)[^()\n]*)?)\)"#
    /// A list item's marker (and a task's checkbox) before an embed that is all its text.
    case listItemEmbedPattern = #"^[ \t]*(?:[-*+]|[0-9]{1,9}[.)])[ \t]+(?:\[.\][ \t]+)?(!\[\[[^\]\n]+\]\]|!\[[^\]\n]*\]\((?:<[^<>\n]*>[^)\n]*|[^()\n]+(?:\([^()\n]*\)[^()\n]*)?)\))[ \t]*$"#
    case standaloneEmbedPattern = #"^[ \t]*(!\[\[[^\]\n]+\]\]|!\[[^\]\n]*\]\((?:<[^<>\n]*>[^)\n]*|[^()\n]+(?:\([^()\n]*\)[^()\n]*)?)\))[ \t]*$"#
}

/// Splits a line at its pictures (`EmbedLocator.imageLinePieces`). A link around a picture is taken apart: its words on each
/// side of the picture become a link of their own.
private struct ImageLineReading {
    let source: NSString
    private var pieces: [ImageLinePiece] = []
    /// Where the text not yet in a piece starts.
    private(set) var textStart = 0
    /// The link whose text the last picture is in, until its end is reached.
    private var openLink: MarkdownLinkSyntax.InlineLink?

    init(source: NSString) { self.source = source }

    mutating func add(_ embed: EmbedReference, inLink link: MarkdownLinkSyntax.InlineLink?) {
        leaveLink(before: embed.range.location)
        if openLink == nil, let link, link.range.location >= textStart {
            appendText(upTo: link.range.location)
            openLink = link
            textStart = link.labelRange.location
        }
        appendText(upTo: embed.range.location)
        pieces.append(.image(embed))
        textStart = NSMaxRange(embed.range)
    }

    mutating func finished() -> [ImageLinePiece] {
        leaveLink(before: source.length)
        appendText(upTo: source.length)
        return pieces
    }

    private mutating func appendText(upTo end: Int) {
        let text = source.substring(with: NSRange(location: textStart, length: end - textStart)).trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        guard let openLink else { pieces.append(.text(text)); return }
        let labelEnd = NSMaxRange(openLink.labelRange)
        let addressPart = source.substring(with: NSRange(location: labelEnd, length: NSMaxRange(openLink.range) - labelEnd))
        pieces.append(.text("[" + text + addressPart))
    }

    private mutating func leaveLink(before location: Int) {
        guard let link = openLink, NSMaxRange(link.labelRange) <= location else { return }
        appendText(upTo: NSMaxRange(link.labelRange))
        openLink = nil
        textStart = NSMaxRange(link.range)
    }
}
