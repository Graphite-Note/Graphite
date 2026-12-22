import Foundation

/// Where a note is named in other notes: linked mentions (backlinks) with the line around
/// each link, and unlinked mentions, the note's name or an alias written as plain text,
/// which Obsidian offers to turn into links.
public enum Mentions {
    /// Links in `text` that a caller-supplied test says reach the note; the test gets each
    /// link that could name it (by its last path component), so resolution is rare. A note shown in another (`![[Note]]`)
    /// is linked there too, as in Obsidian.
    /// - Parameter names: The note's name without extension and its aliases.
    public static func linkCandidates(in text: String, names: [String]) throws -> [NoteLink] {
        let keys = Set(names.map { name in WikiLinkResolver.comparisonKey(name).lowercased() })
        return try NoteLinkScanner.links(in: text).filter { link in
            var pathPart = WikiLinkResolver.pathPart(link.target)
            if !link.isWiki { pathPart = pathPart.removingPercentEncoding ?? pathPart }
            guard !pathPart.isEmpty, URL(string: pathPart)?.scheme == nil else { return false }
            let lastComponent = (pathPart as NSString).lastPathComponent
            let stem = lastComponent.lowercased().hasSuffix(".md") ? String(lastComponent.dropLast(3)) : lastComponent
            return keys.contains(WikiLinkResolver.comparisonKey(stem).lowercased())
        }
    }

    /// The places in `text` where one of `names` is written as whole words, ignoring case,
    /// outside links, embeds, code, math, comments, tags, web addresses and frontmatter.
    /// Longer names are preferred where names overlap ("Zebra note" over "Zebra").
    public static func unlinkedMentions(of names: [String], in text: String) -> [NSRange] {
        let source = text as NSString
        let searchedNames = names.map { name in name.trimmingCharacters(in: .whitespaces) }.filter { name in !name.isEmpty }
            .sorted { first, second in (first as NSString).length > (second as NSString).length }
        guard !searchedNames.isEmpty else { return [] }
        let excluded = SortedRangeSet(excludedRanges(in: source))
        var mentions: [NSRange] = []
        var mentionedRanges = SortedRangeSet()
        for name in searchedNames {
            // An accent left out still names the note, but a tone mark makes another word: Thai ไม้ (wood) and ไม่ (not).
            let options: NSString.CompareOptions = SearchTextTokens.containsLettersMatchedInsideWords(name)
                ? .caseInsensitive : [.caseInsensitive, .diacriticInsensitive]
            var searchRange = NSRange(location: 0, length: source.length)
            while searchRange.length > 0 {
                let found = source.range(of: name, options: options, range: searchRange)
                guard found.location != NSNotFound else { break }
                searchRange = NSRange(location: NSMaxRange(found), length: source.length - NSMaxRange(found))
                guard isWholeWords(found, in: source), !excluded.intersects(found), !mentionedRanges.intersects(found) else { continue }
                mentions.append(found)
                mentionedRanges.insert(found)
            }
        }
        return mentions.sorted { first, second in first.location < second.location }
    }

    /// The edit that turns an unlinked mention into a link to the note, keeping the words
    /// as written: `[[Note]]` when they match the link text, else `[[Note|words]]`, or
    /// `[[Note\|words]]` in a table's row, where a bare bar would end the cell.
    /// - Parameters:
    ///   - linkTarget: The note as the vault's link format names it (without `.md` for Wikilinks).
    ///   - markdownDestination: The encoded destination for a Markdown link, with `.md`.
    public static func linkingEdit(mention range: NSRange, in text: String, linkTarget: String, usesWikilinks: Bool, markdownDestination: String) -> MarkdownTextEdit {
        let words = (text as NSString).substring(with: range)
        let link: String
        if usesWikilinks, LinkRewriter.canBeWrittenInWikilink(linkTarget) {
            let aliasBar = LinkCompletion.followsRowBar(range.location, in: text as NSString) ? "\\|" : "|"
            link = words == linkTarget ? "[[\(linkTarget)]]" : "[[\(linkTarget)\(aliasBar)\(words)]]"
        } else {
            let label = words.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
            link = "[\(label)](\(markdownDestination))"
        }
        return MarkdownTextEdit(range: range, replacement: link, selectionAfter: NSRange(location: range.location + (link as NSString).length, length: 0))
    }

    // MARK: Private

    /// Wikilinks and embeds, Markdown links and images, inline math, tags, web addresses
    /// and HTML tags: every case of `MentionsPattern`.
    private static let excludedPatterns: [NSRegularExpression] = MentionsPattern.allCases.map { pattern in pattern.compiled() }

    private static func excludedRanges(in source: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        let frontmatterLength = FrontmatterLocator.length(in: source)
        if frontmatterLength > 0 { ranges.append(NSRange(location: 0, length: frontmatterLength)) }
        ranges += MarkdownCodeRanges.ranges(in: source)
        ranges += ObsidianComments.commentRanges(inNoteText: source as String)
        let wholeText = NSRange(location: 0, length: source.length)
        for pattern in excludedPatterns {
            ranges += pattern.matches(in: source as String, range: wholeText).map(\.range)
        }
        // Fenced code and display math, line by line.
        var tracker = CodeFenceTracker()
        var isInsideMath = false
        var location = 0
        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            let untrimmedLine = source.substring(with: lineRange)
            let isCode = tracker.isCodeLine(untrimmedLine: untrimmedLine)
            let line = untrimmedLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let togglesMath = !isCode && line.hasPrefix("$$")
            let closesOnSameLine = togglesMath && line.count > 2 && line.hasSuffix("$$")
            if isCode || isInsideMath || togglesMath { ranges.append(lineRange) }
            if togglesMath && !closesOnSameLine { isInsideMath.toggle() }
            location = NSMaxRange(lineRange)
        }
        return ranges
    }

    /// Whether no word goes on past either end of `range`. Chinese, Japanese, Thai and the like are written without spaces,
    /// so a name in them, or beside them, ends where it ends.
    private static func isWholeWords(_ range: NSRange, in source: NSString) -> Bool {
        func scalar(at index: Int) -> Unicode.Scalar? {
            index >= 0 && index < source.length ? Unicode.Scalar(source.character(at: index)) : nil
        }
        func isWordCharacter(_ scalar: Unicode.Scalar?) -> Bool {
            guard let scalar, !SearchTextTokens.isMatchedInsideWords(scalar) else { return false }
            return CharacterSet.alphanumerics.contains(scalar) || scalar == "_"
        }
        func endsWord(at edge: Int, before neighbor: Int) -> Bool {
            !isWordCharacter(scalar(at: neighbor)) || scalar(at: edge).map(SearchTextTokens.isMatchedInsideWords) == true
        }
        return endsWord(at: range.location, before: range.location - 1) && endsWord(at: NSMaxRange(range) - 1, before: NSMaxRange(range))
    }
}

/// The spans of a note that `Mentions` never links: each case is one kind; `StaticPatternTests` compiles every case.
enum MentionsPattern: String, StaticPatternSet {
    case wikilinkOrEmbed = #"!?\[\[[^\]\n]*\]\]"#
    case markdownLinkOrImage = #"!?\[[^\]\n]*\]\([^)\n]*\)"#
    /// A formula has no space inside its dollars and no digit after them: `$5 and $6` is money.
    case inlineMath = #"(?<![\\$])\$(?=[^\s$])[^$\n]*?(?<=[^\s\\])\$(?![\d$])"#
    case tag = #"(?<![\p{L}\p{N}_/&#])#[\p{L}\p{N}_/\-]+"#
    case webAddress = #"[A-Za-z][A-Za-z0-9+.-]*://[^\s)>\]]+"#
    case htmlTag = #"<[^>\n]+>"#
}
