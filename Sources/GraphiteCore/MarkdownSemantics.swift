/**
 * File: MarkdownSemantics.swift
 * -----------------------------
 * Layer: Core
 * Description: Reads a note's links, headings, tags, aliases and properties, with where each link is written.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

import Foundation
import Markdown
import Yams

public struct NoteLink: Codable, Hashable, Sendable {
    public let target: String
    public let label: String?
    public let isEmbed: Bool
    public let isWiki: Bool
    public let location: Int
    /// 0 for a Markdown link whose source text could not be located exactly (see
    /// MarkdownSemantics.parse); such a link is indexed but never rewritten.
    public let length: Int
    public var range: NSRange { NSRange(location: location, length: length) }

    /// Whether this is a Markdown link with `link` in its text, as the picture of `[![a](a.png)](b.md)` is.
    public func holdsInItsText(_ link: NoteLink) -> Bool {
        !isWiki && !isEmbed && location < link.location && NSMaxRange(link.range) < NSMaxRange(range)
    }
}

public struct NoteSemantics: Sendable {
    public let links: [NoteLink]
    public let headings: [String]
    public let tags: [String]
    public let aliases: [String]
    public let body: String
    public let frontmatter: String?

    /// Text that is not Markdown, such as a PDF's text boxes: searchable, with no links,
    /// headings, tags, aliases or properties of its own.
    public static func plainText(_ text: String) -> NoteSemantics {
        NoteSemantics(links: [], headings: [], tags: [], aliases: [], body: text, frontmatter: nil)
    }

    /// A PDF's indexed text (`PDFTypedAnnotationText.indexedText`): searchable, with the
    /// links written in it, such as the sections its pictures link to, and no headings, tags,
    /// aliases or properties of its own.
    public static func pdfText(_ text: String) throws -> NoteSemantics {
        NoteSemantics(links: try MarkdownSemantics.parse(text).links, headings: [], tags: [], aliases: [], body: text, frontmatter: nil)
    }
}

public enum MarkdownSemantics {
    /// Captures the YAML between the delimiters; works for LF and CRLF files and for
    /// empty frontmatter.
    private static let frontmatterPattern = MarkdownSemanticsPattern.frontmatterPattern.compiled()
    /// Group 1 is the embed's `!`, group 2 the link's content.
    private static let wikilinkPattern = MarkdownSemanticsPattern.wikilinkPattern.compiled()

    /// What the wikilinks of `range` hold between their brackets, where that has a backtick or a `<`. A link's brackets win
    /// over the code and HTML that start inside them, as in `[[Plan|the `plan`]]` and `[[The `plan` file]]`, as Obsidian
    /// reads a line from its start: they are then words of the link, not code or HTML of the note. Code that starts before
    /// the brackets wins over them.
    static func wikilinkWords(in text: NSString, range: NSRange) -> SortedRangeSet {
        guard text.range(of: "[[", options: .literal, range: range).location != NSNotFound else { return SortedRangeSet() }
        let links = wikilinkPattern.matches(in: text as String, range: range).filter { match in
            let words = match.range(at: 2)
            let holdsCodeOrHTML = text.range(of: "`", options: .literal, range: words).location != NSNotFound
                || text.range(of: "<", options: .literal, range: words).location != NSNotFound
            return holdsCodeOrHTML && !MarkdownLinkSyntax.isEscaped(words.location - 2, in: text)
        }
        guard !links.isEmpty else { return SortedRangeSet() }
        var words: [NSRange] = []
        var search = MarkdownCodeRanges.CodeSpanSearch(in: text, range: range)
        var codeSpan = search.next()?.range
        for link in links {
            while let span = codeSpan, NSMaxRange(span) <= link.range.location { codeSpan = search.next()?.range }
            if let span = codeSpan, span.location < link.range.location { continue }
            words.append(link.range(at: 2))
            if let span = codeSpan, span.location < NSMaxRange(link.range) {
                search.searchStart = NSMaxRange(link.range)
                codeSpan = search.next()?.range
            }
        }
        return SortedRangeSet(words)
    }

    /// The inline code and HTML the parser finds in a note, without what stands in the words of a wikilink.
    private struct InlineMarkupBesideWikilinks {
        private var codeRanges: [NSRange] = []
        private var otherRanges: [NSRange] = []
        /// Lines on which the parser pairs a backtick in a wikilink with one outside, and so misses the code written there.
        private var linesWithMispairedCode: [NSRange] = []

        /// What was found, with the code of `lines` and of those with a wrong pair found in the text itself.
        func ranges(readingAgain lines: Set<NSRange>, in text: NSString) -> [NSRange] {
            let mispairedLines = SortedRangeSet(linesWithMispairedCode)
            let codeOnOtherLines = mispairedLines.isEmpty ? codeRanges : codeRanges.filter { code in !mispairedLines.contains(code) }
            let codeReadAgain = lines.union(mispairedLines.intervals).flatMap { line in MarkdownCodeRanges.codeSpans(in: text, range: line).map(\.range) }
            return otherRanges + codeOnOtherLines + codeReadAgain
        }

        mutating func add(_ range: NSRange, isCode: Bool, wikilinkWords: SortedRangeSet, in text: NSString) {
            if !wikilinkWords.intersects(NSRange(location: range.location, length: 1)) {
                if isCode { codeRanges.append(range) } else { otherRanges.append(range) }
            } else if isCode, !wikilinkWords.contains(range), linesWithMispairedCode.last.map({ line in NSLocationInRange(range.location, line) }) != true {
                linesWithMispairedCode.append(text.lineRange(for: NSRange(location: range.location, length: 0)))
            }
        }
    }

    public static func parse(_ source: String) throws -> NoteSemantics {
        var body = source
        var frontmatter: String?
        var prefixCount = 0
        var aliases: [String] = []
        var tags: [String] = []
        // Frontmatter stays byte-for-byte in source. Yams reads properties only.
        let sourceString = source as NSString
        if let match = frontmatterPattern.firstMatch(in: source, range: NSRange(location: 0, length: sourceString.length)) {
            let yamlRange = match.range(at: 1)
            var yaml = yamlRange.location == NSNotFound ? "" : sourceString.substring(with: yamlRange)
            yaml.makeContiguousUTF8()
            frontmatter = yaml; prefixCount = match.range.length
            body = sourceString.substring(from: prefixCount)
            // As `yaml` above: a part of an `NSString` is otherwise read one character at a time through it.
            body.makeContiguousUTF8()
            // Invalid properties do not make the note body unsearchable. The
            // original YAML remains untouched for correction in the source editor.
            (aliases, tags) = aliasesAndTags(inFrontmatter: yaml)
        }
        // A note nested too deeply for swift-markdown keeps its wikilinks and tags; it only
        // loses Markdown-syntax links, headings and code exclusions (see MarkdownNesting).
        let bodyForParser = FormulaFences.hidden(in: Footnotes.textForParser(ObsidianComments.hidingUnclosedFences(in: body)))
        let document = BoundedMarkdownParser.document(parsing: bodyForParser)
        var links: [NoteLink] = []
        var headings: [String] = []
        var excluded: [NSRange] = [], codeBlocks: [NSRange] = [], inlineHTML: [NSRange] = []
        let bodyString = body as NSString
        // Ranges are converted after the walk: a link can end on a line whose columns
        // only a node the walk reaches later calibrates.
        var locationConverter = MarkdownSourceLocationConverter(body)
        var pendingRanges: [(role: SourceRangeRole, range: SourceRange, containerIndex: Int?)] = []
        /// The links whose place is looked for in the text after the others have theirs, by their index in `links`.
        var unplacedLinkIndexes: [Int] = []
        /// The places of the tables under a paragraph the parser gives no place: it gives the table the paragraph's lines too.
        var rangesOfTablesUnderText: [SourceRange] = []
        var currentContainerIndex: Int?
        var nodeTypes = MarkdownNodeTypes()
        var stack: [(node: any Markup, traits: MarkdownNodeTypes.Traits, followsLineBreak: Bool)] = document.map { document in
            [(document, nodeTypes.traits(of: document), false)]
        } ?? []
        while let (node, traits, followsLineBreak) = stack.popLast() {
            if traits.holdsInlineText {
                currentContainerIndex = locationConverter.addInlineContainer(node)
            } else if !traits.isInline {
                currentContainerIndex = nil
            }
            let role = traits.hasRole ? SourceRangeRole(of: node) : nil
            if let range = node.range {
                if let currentContainerIndex, traits.isInline {
                    locationConverter.recordInlineRange(range, of: role, startsLineText: followsLineBreak, inContainer: currentContainerIndex)
                }
                if let role { pendingRanges.append((role, range, currentContainerIndex)) }
            } else if case .link(let target, let label, let isEmbed) = role {
                unplacedLinkIndexes.append(links.count)
                links.append(NoteLink(target: target, label: label, isEmbed: isEmbed, isWiki: false, location: prefixCount, length: 0))
            }
            // Before the look at the children: a line holding only `#` is a heading without any.
            if traits.holdsInlineText, let heading = node as? Heading { headings.append(heading.plainText) }
            if traits.isCodeOrHTML || node.childCount == 0 { continue }
            let firstChildIndex = stack.count
            var isAfterBreak = false, isAfterBreakBeforeThat = false
            var previousChild: (any Markup)?
            for child in node.children {
                let childTraits = nodeTypes.traits(of: child)
                // A break right after another is a line holding only a backslash hard
                // break, so the node after it does not start the first break's line.
                stack.append((child, childTraits, isAfterBreak && !isAfterBreakBeforeThat))
                (isAfterBreakBeforeThat, isAfterBreak) = (isAfterBreak, childTraits.isLineBreak)
                if childTraits.isTable, let previousChild, previousChild.range == nil, let range = child.range { rangesOfTablesUnderText.append(range) }
                previousChild = child
            }
            stack[firstChildIndex...].reverse()
        }
        locationConverter.resolveInlineLines()
        // A range that does not hold the syntax of its node was misplaced (see
        // MarkdownSourceLocationConverter). A rename rewrites Markdown links at their
        // ranges, so such a link is looked for in the text, and code in its paragraph
        // or its table's row is found from the text too.
        lazy var destinationsByLabel = MarkdownWrittenLinks.destinationsByLabel(in: bodyString, outside: MarkdownCodeRanges.rangeSet(in: bodyString))
        lazy var wikilinkWords = Self.wikilinkWords(in: bodyString, range: NSRange(location: 0, length: bodyString.length))
        var unreliableContainerIndexes = Set<Int>()
        let tablesUnderText = rangesOfTablesUnderText.map { range in
            bodyString.lineRange(for: locationConverter.utf16Range(of: range, role: nil, containerIndex: nil))
        }
        var linesWithMisplacedCode = Set(tablesUnderText)
        var inlineMarkup = InlineMarkupBesideWikilinks()
        var lastLineWithMisplacedCode = NSRange()
        var markdownLinkRanges = Set<NSRange>()
        for pending in pendingRanges {
            let range = locationConverter.utf16Range(of: pending.range, role: pending.role, containerIndex: pending.containerIndex)
            let sourceText = bodyString.substring(with: range)
            switch pending.role {
            case .codeBlock:
                codeBlocks.append(range)
            case .inlineCode, .inlineHTML:
                let delimiters = pending.role == .inlineCode ? ("`", "`") : ("<", ">")
                if sourceText.hasPrefix(delimiters.0) && sourceText.hasSuffix(delimiters.1) {
                    if pending.role == .inlineHTML { inlineHTML.append(range) }
                    inlineMarkup.add(range, isCode: pending.role == .inlineCode, wikilinkWords: wikilinkWords, in: bodyString)
                } else if let containerIndex = pending.containerIndex {
                    unreliableContainerIndexes.insert(containerIndex)
                } else if !NSLocationInRange(range.location, lastLineWithMisplacedCode) {
                    // A table's row of thousands of code spans is one line, which is long to find the ends of.
                    lastLineWithMisplacedCode = bodyString.lineRange(for: NSRange(location: range.location, length: 0))
                    linesWithMisplacedCode.insert(lastLineWithMisplacedCode)
                }
            case .link(let target, let label, let isEmbed):
                let isWritten = MarkdownLinkSource.isWritten(sourceText, destination: target, plainText: label, isImage: isEmbed,
                                                             destinationsByLabel: destinationsByLabel)
                if isWritten, Self.isWikilinkBeforeParentheses(sourceText, to: target) { continue }
                if isWritten, markdownLinkRanges.insert(range).inserted {
                    links.append(NoteLink(target: target, label: label, isEmbed: isEmbed, isWiki: false, location: prefixCount + range.location, length: range.length))
                    excluded += Self.rangesAroundEmbeds(inTextOfLinkAt: range, of: bodyString)
                } else {
                    unplacedLinkIndexes.append(links.count)
                    links.append(NoteLink(target: target, label: label, isEmbed: isEmbed, isWiki: false, location: prefixCount + range.location, length: 0))
                    if let containerIndex = pending.containerIndex { unreliableContainerIndexes.insert(containerIndex) }
                }
            }
        }
        for containerIndex in unreliableContainerIndexes {
            let containerRange = locationConverter.utf16Range(ofContainer: containerIndex)
            excluded += MarkdownCodeRanges.codeSpans(in: bodyString, range: containerRange).map(\.range)
        }
        excluded += inlineMarkup.ranges(readingAgain: linesWithMisplacedCode, in: bodyString)
        if !unplacedLinkIndexes.isEmpty || !tablesUnderText.isEmpty {
            // In the text the parser read, where a footnote's `[^1]: Paper.pdf` defines no link.
            excluded += placeLinks(unplacedLinkIndexes, of: &links, in: bodyForParser as NSString, startingAt: prefixCount, tablesUnderText: tablesUnderText,
                                   outside: codeBlocks + inlineHTML, except: markdownLinkRanges)
        }
        excluded += codeBlocks
        let codeAndMarkdownLinks = SortedRangeSet(excluded)
        for match in wikilinkPattern.matches(in: body, range: NSRange(location: 0, length: bodyString.length)) {
            var linkRange = match.range
            var isEmbed = match.range(at: 1).length > 0
            if MarkdownLinkSyntax.isEscaped(linkRange.location, in: bodyString) {
                // `\![[E]]` is a literal `!` before an ordinary link; `\[[E]]` is no link.
                guard isEmbed else { continue }
                isEmbed = false
                linkRange = NSRange(location: linkRange.location + 1, length: linkRange.length - 1)
            }
            guard !codeAndMarkdownLinks.intersects(linkRange) else { continue }
            let wikilinkContent = bodyString.substring(with: match.range(at: 2))
            let (target, label) = WikiLinkResolver.targetAndLabel(of: wikilinkContent)
            guard !target.isEmpty else { continue }
            links.append(NoteLink(target: target, label: label, isEmbed: isEmbed, isWiki: true, location: prefixCount + linkRange.location, length: linkRange.length))
        }
        // `[[#Heading]]` names a heading, not a tag.
        excluded += links.filter(\.isWiki).map { link in NSRange(location: link.location - prefixCount, length: link.length) }
        let codeAndLinks = SortedRangeSet(excluded)
        for match in TagSyntax.pattern.matches(in: body, range: NSRange(location: 0, length: bodyString.length))
        where !codeAndLinks.intersects(match.range) && !MarkdownLinkSyntax.isEscaped(match.range.location, in: bodyString) {
            tags.append(bodyString.substring(with: match.range(at: 1)))
        }
        return NoteSemantics(links: links.sorted { leftLink, rightLink in leftLink.location < rightLink.location }, headings: headings,
                             tags: Array(Set(tags)).sorted(), aliases: aliases, body: body, frontmatter: frontmatter)
    }

    /// Whether what the parser takes for a link, `[[Smith 2020]](p.12)` or `![[a.png]](left)`, is a Wikilink or an embed with
    /// parentheses right after it, as Obsidian and the editor read it. `[[1]](https://example.com/one)`, the reference mark of a
    /// saved web page, stays the web link it was.
    private static func isWikilinkBeforeParentheses(_ writtenLink: String, to destination: String) -> Bool {
        guard writtenLink.hasPrefix("![[")
                || (writtenLink.hasPrefix("[[") && !WikiLinkResolver.isExternalAddress(destination, isWiki: false)) else { return false }
        return wikilinkPattern.firstMatch(in: writtenLink, options: .anchored, range: NSRange(location: 0, length: (writtenLink as NSString).length)) != nil
    }

    /// The place of a Markdown link, less the embeds in its text: the picture of `[![[Plate.png]]](https://example.com)` is an
    /// embed of the note, as in Obsidian, while the link's other brackets are its own. An image's text holds no embed.
    private static func rangesAroundEmbeds(inTextOfLinkAt linkRange: NSRange, of text: NSString) -> [NSRange] {
        guard linkRange.length > 0, text.range(of: "![[", options: .literal, range: linkRange).location != NSNotFound,
              text.character(at: linkRange.location) != MarkdownLinkSyntax.exclamationMark,
              let textEnd = MarkdownLinkSyntax.labelEnd(in: text, openingBracket: linkRange.location, limit: NSMaxRange(linkRange)) else { return [linkRange] }
        var ranges: [NSRange] = []
        var start = linkRange.location
        let textRange = NSRange(location: linkRange.location, length: textEnd - linkRange.location)
        for match in wikilinkPattern.matches(in: text as String, range: textRange)
        where match.range(at: 1).length > 0 && !MarkdownLinkSyntax.isEscaped(match.range.location, in: text) {
            ranges.append(NSRange(location: start, length: match.range.location - start))
            start = NSMaxRange(match.range)
        }
        return ranges + [NSRange(location: start, length: NSMaxRange(linkRange) - start)]
    }

    /// Gives the links at `linkIndexes`, which the parser places nowhere or wrongly, the place where `text` writes them, adds
    /// those it misses because their definition stands right above a table, and returns the places of both in `text`, less the
    /// embeds in their texts. A link that is not found keeps its length of 0.
    private static func placeLinks(_ linkIndexes: [Int], of links: inout [NoteLink], in text: NSString, startingAt textLocation: Int,
                                   tablesUnderText: [NSRange], outside codeAndHTML: [NSRange], except placedRanges: Set<NSRange>) -> [NSRange] {
        let codeSpans = MarkdownCodeRanges.codeSpans(in: text, range: NSRange(location: 0, length: text.length)).map(\.range)
        var writtenLinks = MarkdownWrittenLinks(in: text, outside: SortedRangeSet(codeAndHTML + codeSpans))
        var foundRanges: Set<NSRange> = []
        var wikilinkIndexes: [Int] = []
        for linkIndex in linkIndexes {
            let link = links[linkIndex]
            guard let range = writtenLinks.takeRange(to: link.target, isImage: link.isEmbed, except: placedRanges) else { continue }
            if isWikilinkBeforeParentheses(text.substring(with: range), to: link.target) {
                wikilinkIndexes.append(linkIndex)
                continue
            }
            links[linkIndex] = NoteLink(target: link.target, label: link.label, isEmbed: link.isEmbed, isWiki: false,
                                        location: textLocation + range.location, length: range.length)
            foundRanges.insert(range)
        }
        for wikilinkIndex in wikilinkIndexes.reversed() { links.remove(at: wikilinkIndex) }
        for reference in writtenLinks.references(toDefinitionsAboveTables: tablesUnderText, in: text)
        where !placedRanges.contains(reference.range) && foundRanges.insert(reference.range).inserted {
            let written = text.substring(with: reference.range)
            if isWikilinkBeforeParentheses(written, to: reference.destination) {
                foundRanges.remove(reference.range)
                continue
            }
            let label = written.drop { character in character == "!" || character == "[" }.prefix { character in character != "]" }
            links.append(NoteLink(target: reference.destination, label: String(label), isEmbed: reference.isImage, isWiki: false,
                                  location: textLocation + reference.range.location, length: reference.range.length))
        }
        return foundRanges.flatMap { range in rangesAroundEmbeds(inTextOfLinkAt: range, of: text) }
    }

    private static func aliasesAndTags(inFrontmatter yaml: String) -> (aliases: [String], tags: [String]) {
        guard let properties = BoundedYAML.loadedRoot(yaml)?.mapping else { return ([], []) }
        let keys = properties.compactMap { property in property.key.string }
        func texts(of names: [String]) -> [String] {
            guard let writtenKey = writtenKey(of: names, among: keys),
                  let value = properties.first(where: { property in property.key.string == writtenKey })?.value else { return [] }
            return textItems(value)
        }
        // Obsidian also reads `tags: fiction, classic` (text) as separate tags.
        let tags = texts(of: ["tags", "tag"])
            .flatMap { tag in tag.split(whereSeparator: { character in character == "," || character.isWhitespace }).map(String.init) }
            .map { tag in tag.hasPrefix("#") ? String(tag.dropFirst()) : tag }
            .filter { tag in !tag.isEmpty }
        // Without the spaces around them, and none that is empty, as Obsidian reads them.
        let aliases = texts(of: ["aliases", "alias"]).map { alias in alias.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { alias in !alias.isEmpty }
        return (aliases, tags)
    }

    /// How a note's `keys` write the first of the properties `names` it holds, whatever the capitals: Obsidian reads `Tags`
    /// and `Aliases` too. The usual spelling leads when a note holds several.
    static func writtenKey(of names: [String], among keys: [String]) -> String? {
        for name in names {
            let spellings = keys.filter { key in key.lowercased() == name }
            if let writtenKey = spellings.contains(name) ? name : spellings.min() { return writtenKey }
        }
        return nil
    }

    /// Text items of a property as they are written, so the alias `2026-12-22` or `12:30` is found by that name, as in
    /// Obsidian. Numbers and `true` count as text too, where Obsidian leaves them out: `tags: [fiction, 2024]` keeps both.
    private static func textItems(_ value: Node) -> [String] {
        guard case .sequence(let items) = value else { return scalarText(value).map { text in [text] } ?? [] }
        return items.compactMap(scalarText)
    }

    /// Nil for a list, a mapping and an item without a value (`-`, `null`).
    private static func scalarText(_ node: Node) -> String? {
        guard case .scalar(let scalar) = node else { return nil }
        let isEmptyValue = scalar.style == .plain && ["", "~", "null", "Null", "NULL"].contains(scalar.string)
        return isEmptyValue ? nil : scalar.string
    }
}

/// What reading a note asks of a node's type, found once for each type: asking every node whether it is one of a dozen
/// types was a fifth of the time of reading a note.
private struct MarkdownNodeTypes {
    struct Traits {
        /// A paragraph or heading.
        let holdsInlineText: Bool
        let isInline: Bool
        let isLineBreak: Bool
        let isTable: Bool
        let isCodeOrHTML: Bool
        /// Its place in the note is used (`SourceRangeRole`).
        let hasRole: Bool
    }

    private var traitsByType: [ObjectIdentifier: Traits] = [:]

    mutating func traits(of node: any Markup) -> Traits {
        let type = ObjectIdentifier(type(of: node))
        if let traits = traitsByType[type] { return traits }
        let isCodeOrHTML = node is CodeBlock || node is InlineCode || node is HTMLBlock || node is InlineHTML
        let traits = Traits(holdsInlineText: node is Paragraph || node is Heading, isInline: node is InlineMarkup,
                            isLineBreak: node is SoftBreak || node is LineBreak, isTable: node is Markdown.Table,
                            isCodeOrHTML: isCodeOrHTML, hasRole: isCodeOrHTML || node is Link || node is Markdown.Image)
        traitsByType[type] = traits
        return traits
    }
}

/// What a Markdown node's source range is used for.
enum SourceRangeRole: Equatable {
    /// A code or HTML block, where wikilinks and tags are text.
    case codeBlock
    /// Inline code or HTML, where wikilinks and tags are text too.
    case inlineCode, inlineHTML
    /// A Markdown link or image; its text is not searched for wikilinks or tags either.
    case link(target: String, label: String, isEmbed: Bool)

    init?(of node: any Markup) {
        switch node {
        case is CodeBlock, is HTMLBlock: self = .codeBlock
        case is InlineCode: self = .inlineCode
        case is InlineHTML: self = .inlineHTML
        case let link as Link:
            guard let destination = link.destination else { return nil }
            self = .link(target: destination, label: link.plainText, isEmbed: false)
        case let image as Markdown.Image:
            guard let source = image.source else { return nil }
            self = .link(target: source, label: image.plainText, isEmbed: true)
        default: return nil
        }
    }
}

/// How a misplaced range is recognized: a Markdown link's source text has the shape of
/// a link, `[text](destination)`, `[text][label]`, `[text]` or `<destination>`.
enum MarkdownLinkSource {
    private static let escapedPunctuation = MarkdownLinkSourcePattern.escapedPunctuation.compiled()
    /// A CommonMark entity or numeric character reference, such as `&amp;` or `&#38;`.
    private static let characterReference = MarkdownLinkSourcePattern.characterReference.compiled()
    private static let backslash = UInt16(UInt8(ascii: "\\"))
    private static let backtick = UInt16(UInt8(ascii: "`"))
    private static let openingBracket = UInt16(UInt8(ascii: "["))
    private static let closingBracket = UInt16(UInt8(ascii: "]"))
    private static let openingParenthesis = UInt16(UInt8(ascii: "("))
    private static let closingParenthesis = UInt16(UInt8(ascii: ")"))

    /// `text` without the backslashes that escape its punctuation.
    static func unescaped(_ text: String) -> String {
        escapedPunctuation.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "$1")
    }

    /// Whether `sourceText` is one link (or image) to `destination`, written whole. A rename rewrites the destination it finds
    /// in the text, so that has to be this link's: `[i](a.png)](b.md)` is a piece of a picture linked to `b.md`.
    /// - Parameter destinationsByLabel: Where the note's definitions lead, asked for only for a link by its label.
    static func isWritten(_ sourceText: String, destination: String, plainText: String, isImage: Bool,
                          destinationsByLabel: @autoclosure () -> [String: [String]]) -> Bool {
        let units = Array(sourceText.utf16)
        let textStart = isImage ? 1 : 0
        guard !isImage || sourceText.hasPrefix("!"), !units.isEmpty else { return false }
        // The parser decodes character references (`Fish&amp;Chips.md`). They are not decoded here, so a link written with one
        // is accepted by its shape.
        func hasCharacterReference(_ text: String) -> Bool {
            characterReference.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
        }
        guard textStart < units.count, units[textStart] == openingBracket else {
            // An autolink, `<https://…>`, or a bare web address.
            return !isImage && (sourceText == "<" + plainText + ">" || sourceText == plainText
                || (sourceText.hasPrefix("<") && sourceText.hasSuffix(">") && hasCharacterReference(sourceText)))
        }
        guard let textEnd = closingBracketIndex(in: units, openingAt: textStart) else { return false }
        func leads(labelledFrom start: Int, to end: Int) -> Bool {
            let label = MarkdownWrittenLinks.foldedLabel(String(decoding: units[start..<end], as: UTF16.self))
            return destinationsByLabel()[label]?.contains(destination) == true
        }
        let restStart = textEnd + 1
        // A shortcut reference, `[text]`.
        guard restStart < units.count else { return leads(labelledFrom: textStart + 1, to: textEnd) }
        switch units[restStart] {
        case openingBracket:
            // A full or collapsed reference; its label holds no unescaped bracket.
            guard closingBracketIndex(in: units, openingAt: restStart) == units.count - 1 else { return false }
            return restStart + 1 == units.count - 1 ? leads(labelledFrom: textStart + 1, to: textEnd) : leads(labelledFrom: restStart + 1, to: units.count - 1)
        case openingParenthesis:
            let source = sourceText as NSString
            guard units.last == closingParenthesis, let destinationRange = MarkdownLinkSyntax.destinationRange(inLinkText: source) else {
                // `[text]()` leads nowhere.
                return destination.isEmpty && units.count == restStart + 2
            }
            if let link = MarkdownLinkSyntax.inlineLink(in: source, openingBracket: textStart, limit: units.count),
               NSMaxRange(link.range) != units.count { return false }
            let writtenDestination = source.substring(with: destinationRange)
            return MarkdownWrittenLinks.destination(written: writtenDestination) == destination || hasCharacterReference(writtenDestination)
        default:
            return false
        }
    }

    /// The index of the `]` matching the `[` at `openingIndex`, skipping escaped
    /// characters and code spans.
    private static func closingBracketIndex(in units: [UInt16], openingAt openingIndex: Int) -> Int? {
        var depth = 0
        var index = openingIndex
        while index < units.count {
            let unit = units[index]
            if unit == backslash {
                index += 2
                continue
            }
            if unit == backtick {
                var runEnd = index
                while runEnd < units.count && units[runEnd] == backtick { runEnd += 1 }
                index = closingBacktickRunEnd(in: units, from: runEnd, length: runEnd - index) ?? runEnd
                continue
            }
            if unit == openingBracket { depth += 1 }
            if unit == closingBracket {
                depth -= 1
                if depth == 0 { return index }
            }
            index += 1
        }
        return nil
    }

    private static func closingBacktickRunEnd(in units: [UInt16], from start: Int, length: Int) -> Int? {
        var index = start
        while index < units.count {
            guard units[index] == backtick else {
                index += 1
                continue
            }
            var runEnd = index
            while runEnd < units.count && units[runEnd] == backtick { runEnd += 1 }
            if runEnd - index == length { return runEnd }
            index = runEnd
        }
        return nil
    }
}

/// The constant patterns of `MarkdownSemantics`; `StaticPatternTests` compiles every case.
enum MarkdownSemanticsPattern: String, StaticPatternSet {
    case frontmatterPattern = #"\A---\r?\n(?:([\s\S]*?)\r?\n)??(?:---|\.\.\.)[ \t]*(?:\r?\n|$)"#
    /// Of two `[[` before one `]]` the later one opens the link, as in Obsidian: "Type `[[` for a link, as in [[Plan]]".
    case wikilinkPattern = #"(!?)\[\[((?:(?!\[\[)[^\]\n])++)\]\]"#
}

/// The constant patterns of `MarkdownLinkSource`; `StaticPatternTests` compiles every case.
enum MarkdownLinkSourcePattern: String, StaticPatternSet {
    case escapedPunctuation = #"\\([!-/:-@\[-`{-~])"#
    case characterReference = "&(?:#[0-9]{1,7}|#[xX][0-9A-Fa-f]{1,6}|[A-Za-z][A-Za-z0-9]{1,31});"
}
