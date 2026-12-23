import Foundation

/// Where a table starts, read from its first two lines: a header row with a pipe over a
/// delimiter row, as GitHub-flavored Markdown and Obsidian read tables, outer pipes optional.
enum MarkdownTableSyntax {
    private static let pipe = UInt16(UInt8(ascii: "|"))
    private static let hyphen = UInt16(UInt8(ascii: "-"))
    /// The characters a delimiter row is written with.
    private static let delimiterRowUnits = Set("|-: \t".utf16)

    /// A table's first two lines: a header row with a pipe, over a delimiter row. Without
    /// a leading pipe, the delimiter row needs one too, so text over a `---` rule is no table.
    static func startsTable(header trimmedHeader: String, delimiter: String) -> Bool {
        guard isDelimiterRow(delimiter) else { return false }
        if trimmedHeader.hasPrefix("|") { return true }
        return trimmedHeader.contains("|") && delimiter.contains("|")
    }

    /// `startsTable` for lines read as UTF-16 code units, each without its indentation and
    /// trailing spaces, for a caller that holds the table's units.
    static func startsTable<HeaderUnits: Collection<UInt16>, DelimiterUnits: Collection<UInt16>>(
        trimmedHeaderUnits: HeaderUnits, trimmedDelimiterUnits: DelimiterUnits) -> Bool {
        guard isDelimiterRow(trimmedUnits: trimmedDelimiterUnits) else { return false }
        if trimmedHeaderUnits.first == pipe { return true }
        return trimmedHeaderUnits.contains(pipe) && trimmedDelimiterUnits.contains(pipe)
    }

    /// Whether a table's line without a leading pipe reads as another block, which ends the table: a list item, a
    /// heading, a quote, a code fence or a block of HTML. `<b>`, `<span>` or `<br>` start none before other text.
    static func startsAnotherBlock(_ line: String) -> Bool {
        let trimmedLine = line.trimmingCharacters(in: .whitespaces)
        if trimmedLine.hasPrefix(">") || MarkdownListSyntax.isListItem(line) || MarkdownHeadingSyntax.level(of: line) != nil
            || MarkdownFenceSyntax.opening(trimmedLine) != nil { return true }
        guard trimmedLine.hasPrefix("<") else { return false }
        let afterBracket = trimmedLine.dropFirst()
        if afterBracket.hasPrefix("!") || afterBracket.hasPrefix("?") { return true }
        let afterSlash = afterBracket.hasPrefix("/") ? afterBracket.dropFirst() : afterBracket
        let name = afterSlash.prefix { character in character.isASCII && (character.isLetter || character.isNumber) }
        guard blockTagNames.contains(name.lowercased()) else { return false }
        let afterName = afterSlash.dropFirst(name.count)
        return afterName.first.map { next in next == " " || next == "\t" || next == ">" } ?? true || afterName.hasPrefix("/>")
    }

    /// The tags that start a block of HTML also right under other text, as CommonMark lists them.
    private static let blockTagNames: Set<String> = [
        "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption", "center", "col", "colgroup", "dd", "details",
        "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer", "form", "frame", "frameset", "h1", "h2", "h3",
        "h4", "h5", "h6", "head", "header", "hr", "html", "iframe", "legend", "li", "link", "main", "menu", "menuitem", "nav", "noframes",
        "ol", "optgroup", "option", "p", "param", "pre", "script", "section", "source", "style", "summary", "table", "tbody", "td",
        "textarea", "tfoot", "th", "thead", "title", "tr", "track", "ul"
    ]

    /// A delimiter row has only pipes, dashes, colons and spaces, with a dash among them.
    static func isDelimiterRow(_ line: String) -> Bool {
        isDelimiterRow(trimmedUnits: line.trimmingCharacters(in: .whitespaces).utf16)
    }

    /// `isDelimiterRow` for a line read as UTF-16 code units, without its indentation and
    /// trailing spaces.
    static func isDelimiterRow<Units: Collection<UInt16>>(trimmedUnits: Units) -> Bool {
        trimmedUnits.contains(hyphen) && trimmedUnits.allSatisfy { unit in delimiterRowUnits.contains(unit) }
    }
}
