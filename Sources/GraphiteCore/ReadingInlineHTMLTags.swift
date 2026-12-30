/**
 * File: ReadingInlineHTMLTags.swift
 * ---------------------------------
 * Layer: Core
 * Description: The simple tags of a note's text made the Markdown marks or markers the reading view draws, in pairs only.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import Foundation

/// What each match of `ReadingInlineHTMLPattern.tagPattern` is replaced by. As in Obsidian a closing tag whose opening tag is
/// not before it in its paragraph, or is text there (`\<b>x</b>`), is not shown, nor are the delimiters of a tag never closed
/// there or empty. In code no other delimiter stands for anything, so a tag inside `<kbd>` or `<code>` is only hidden, as is bold in bold, and a
/// character reference (`<code>&lt;div&gt;</code>`), which Markdown's code shows as written, is made its character.
///
/// The tags are paired first, so that a `<code>` never closed hides nothing after it. The time grows with the text alone,
/// however many tags are left open.
struct ReadingInlineHTMLTags {
    typealias Replacement = (range: NSRange, text: String)

    /// The tags made Markdown delimiters, which are only shown as what they stand for in pairs.
    private static let delimiterTagNames: Set<String> = ["b", "strong", "i", "em", "s", "del", "strike", "kbd", "code"]
    private static let codeDelimiter = "`"
    /// Between two keys side by side (`<kbd>⌘</kbd><kbd>K</kbd>`), which are two pieces of code; a narrow space.
    private static let codeSeparator = "\u{2009}"
    /// Beside a space Markdown neither opens nor closes bold or italic (`<b>Note: </b>text`), nor between a letter and
    /// punctuation (`w<s>(x)</s>e`), and two delimiters side by side read as one longer run; with this between, each is its own.
    private static let join = String(ReadingMarkers.emphasisJoinMarker)

    private static let characterReferencePattern = ReadingInlineHTMLPattern.characterReferencePattern.compiled()

    private let source: NSString
    private let matches: [NSTextCheckingResult]
    /// For each closing tag that closes something, the tag that opened it, both given by their place in `matches`.
    private let openingTags: [Int: Int]
    private let closedTags: Set<Int>
    /// What each match so far is made: nothing for a hidden tag.
    private var texts: [String] = []
    private var characterReferences: [Replacement] = []
    /// The pieces of code between a tag and the one that closes it.
    private var codeRanges: [NSRange] = []
    /// How many tags of each delimiter are open; those of code are one kind, and so are `<b>` and `<strong>`.
    private var openTagCounts: [String: Int] = [:]

    /// - Returns: A replacement of each match and of each character reference in the code, and where that code is.
    static func replacements(for matches: [NSTextCheckingResult], in source: NSString) -> (replacements: [Replacement], codeRanges: SortedRangeSet) {
        var tags = ReadingInlineHTMLTags(matches: matches, source: source)
        for index in matches.indices { tags.texts.append(tags.text(ofMatchAt: index)) }
        let shownTags = matches.indices.map { index in (matches[index].range, tags.textKeptApart(ofMatchAt: index)) }
        return (shownTags + tags.characterReferences, SortedRangeSet(tags.codeRanges))
    }

    private init(matches: [NSTextCheckingResult], source: NSString) {
        self.source = source
        self.matches = matches
        openingTags = Self.pairs(among: matches, in: source)
        closedTags = Set(openingTags.values)
    }

    // MARK: Which tags belong together

    private static func pairs(among matches: [NSTextCheckingResult], in source: NSString) -> [Int: Int] {
        var pairs: [Int: Int] = [:]
        var openTags: [String: [(index: Int, shownTextCount: Int)]] = [:]
        // How many times text was seen between tags: a pair with none in it is empty.
        var shownTextCount = 0
        var previousEnd = 0
        for (index, match) in matches.enumerated() {
            let textBefore = NSRange(location: previousEnd, length: match.range.location - previousEnd)
            if !openTags.isEmpty, InlineHTMLStyleTags.containsBlankLine(in: source, from: previousEnd, to: match.range.location) { openTags.removeAll() }
            if !source.substring(with: textBefore).allSatisfy(\.isWhitespace) { shownTextCount += 1 }
            previousEnd = NSMaxRange(match.range)
            guard let tag = tag(of: match, in: source) else {
                if match.range(at: 1).location != NSNotFound { shownTextCount += 1 } // Raised or lowered text.
                continue
            }
            if tag.isOpening {
                openTags[tag.name, default: []].append((index, shownTextCount))
            } else if let openTag = openTags[tag.name]?.popLast(), !delimiterTagNames.contains(tag.name) || shownTextCount > openTag.shownTextCount {
                pairs[index] = openTag.index
                if delimiterTagNames.contains(tag.name) { discardDelimiterTags(openedAfter: openTag.index, from: &openTags) }
            }
        }
        return pairs
    }

    /// A tag opened inside a pair that closes first, the `<s>` of `<b><s>x</b></s>`, is left without its closing tag: Markdown's
    /// delimiters cannot cross, and one of the two marks stayed on the page. Each tag is discarded once at most.
    private static func discardDelimiterTags(openedAfter openingIndex: Int, from openTags: inout [String: [(index: Int, shownTextCount: Int)]]) {
        for name in delimiterTagNames {
            while let lastIndex = openTags[name]?.last?.index, lastIndex > openingIndex { openTags[name]?.removeLast() }
        }
    }

    /// Nil for a line break and for raised or lowered text, which are replaced whole.
    private static func tag(of match: NSTextCheckingResult, in source: NSString) -> (name: String, isOpening: Bool)? {
        let nameRange = match.range(at: 4)
        guard nameRange.location != NSNotFound else { return nil }
        return (source.substring(with: nameRange).lowercased(), nameRange.location == match.range.location + 1)
    }

    // MARK: What each is made

    private var isInsideCode: Bool { openTagCounts[Self.codeDelimiter, default: 0] > 0 }

    private mutating func text(ofMatchAt index: Int) -> String {
        let delimiter = ReadingInlineHTML.replacement(for: matches[index], in: source)
        guard let tag = Self.tag(of: matches[index], in: source) else { return delimiter }
        guard Self.delimiterTagNames.contains(tag.name) else { return tag.isOpening || openingTags[index] != nil ? delimiter : "" }
        if tag.isOpening, closedTags.contains(index) {
            // Bold in bold is no bolder, and its delimiter could close the other.
            let isHidden = isInsideCode || openTagCounts[delimiter, default: 0] > 0
            openTagCounts[delimiter, default: 0] += 1
            return isHidden ? "" : delimiter
        }
        guard let openingIndex = openingTags[index] else { return "" }
        openTagCounts[delimiter, default: 0] -= 1
        // Tags closed in another order than they were opened in, as `<code>a <b>b</code> c</b>`: the pair is hidden.
        guard !isInsideCode, !texts[openingIndex].isEmpty else {
            texts[openingIndex] = ""
            return ""
        }
        guard delimiter == Self.codeDelimiter else { return delimiter }
        let codeStart = NSMaxRange(matches[openingIndex].range)
        let code = NSRange(location: codeStart, length: matches[index].range.location - codeStart)
        codeRanges.append(code)
        let backtickCount = showCharacterReferences(in: code, tagsInside: matches[(openingIndex + 1)..<index])
        guard backtickCount > 0 else { return delimiter }
        // The backtick's own key, or a fence's: more of them than the code holds delimit it.
        let longerDelimiter = String(repeating: Self.codeDelimiter, count: backtickCount + 1)
        texts[openingIndex] = longerDelimiter + " "
        return " " + longerDelimiter
    }

    /// Makes the character references of a piece of code their characters.
    /// - Returns: How many backticks the code holds then.
    private mutating func showCharacterReferences(in code: NSRange, tagsInside: ArraySlice<NSTextCheckingResult>) -> Int {
        var backtickCount = source.substring(with: code).utf16.count { unit in unit == UInt16(UInt8(ascii: "`")) }
        var tagsAfter = tagsInside
        for match in Self.characterReferencePattern.matches(in: source as String, range: code) {
            tagsAfter = tagsAfter.drop { tag in NSMaxRange(tag.range) <= match.range.location }
            if let tag = tagsAfter.first, tag.range.location < NSMaxRange(match.range) { continue }
            let character = HTMLToMarkdown.readingCharacterReferences(in: source.substring(with: match.range))
            if character == Self.codeDelimiter { backtickCount += 1 }
            characterReferences.append((match.range, ReadingMarkers.codeText(ofCharacterReference: character)))
        }
        return backtickCount
    }

    // MARK: What stands beside it

    /// The delimiter with what keeps it apart from the text beside it, whose hidden tags are passed over.
    private func textKeptApart(ofMatchAt index: Int) -> String {
        let text = texts[index]
        guard !text.isEmpty, let tag = Self.tag(of: matches[index], in: source), Self.delimiterTagNames.contains(tag.name) else { return text }
        var firstIndex = index, lastIndex = index
        while firstIndex > 0, NSMaxRange(matches[firstIndex - 1].range) == matches[firstIndex].range.location, texts[firstIndex - 1].isEmpty { firstIndex -= 1 }
        while lastIndex + 1 < matches.count, matches[lastIndex + 1].range.location == NSMaxRange(matches[lastIndex].range), texts[lastIndex + 1].isEmpty { lastIndex += 1 }
        if text.contains(Self.codeDelimiter) {
            guard tag.isOpening, firstIndex > 0, NSMaxRange(matches[firstIndex - 1].range) == matches[firstIndex].range.location,
                  texts[firstIndex - 1].hasSuffix(Self.codeDelimiter) else { return text }
            return Self.codeSeparator + text
        }
        let isTextBefore = isText(at: matches[firstIndex].range.location - 1), isTextAfter = isText(at: NSMaxRange(matches[lastIndex].range))
        return (isTextBefore == tag.isOpening ? Self.join : "") + text + (isTextAfter == tag.isOpening ? "" : Self.join)
    }

    /// Whether a character that is no space is there; a tag counts.
    private func isText(at location: Int) -> Bool {
        guard location >= 0, location < source.length else { return false }
        // Half of a character written with two units, such as an emoji, is no space.
        return Unicode.Scalar(source.character(at: location))?.properties.isWhitespace != true
    }
}
