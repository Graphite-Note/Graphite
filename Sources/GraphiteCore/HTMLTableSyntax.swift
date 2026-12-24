/**
 * File: HTMLTableSyntax.swift
 * ---------------------------
 * Layer: Core
 * Description: A table written in HTML on lines of its own (<table>, <tr>, <th>, <td>), found as Live Preview and the reading
 *              view find it, and read as the Markdown table the reading view draws.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import Foundation

/// A table written in HTML: a line that starts with `<table`, through the line that ends with
/// `</table>`, with no blank line between (CommonMark ends an HTML block at a blank line) and no
/// table inside. Obsidian draws it as a table; Graphite reads it as a Markdown table: its first
/// row is the header row, each cell keeps its inline HTML (sizes, colours, `<br>`), and a
/// `font-size` or `color` the table, the row or the cell gives in its `style` is kept on the
/// cell's text, the cell's own winning. A caption and the widths of cells spanning columns
/// are not drawn. Markdown inside a cell is read as Markdown, where Obsidian would show it as
/// written.
public enum HTMLTableSyntax {
    /// Tables longer than this many lines stay as written: a note's table, not a whole book.
    static let maximumLineCount = 2_000
    private static let tagPattern = HTMLTableSyntaxPattern.tag.compiled()
    private static let openingLinePattern = HTMLTableSyntaxPattern.openingLine.compiled()
    private static let closingTag = "</table>"

    /// The last line of the table that opens on line `lineIndex`; nil when no table opens there.
    public static func lastLineIndex(ofTableStartingAt lineIndex: Int, lineCount: Int, line: (Int) -> String) -> Int? {
        let opening = line(lineIndex)
        guard openingLinePattern.firstMatch(in: opening, range: NSRange(location: 0, length: (opening as NSString).length)) != nil else { return nil }
        for candidateIndex in lineIndex..<min(lineCount, lineIndex + maximumLineCount) {
            let candidate = line(candidateIndex)
            let trimmed = candidate.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return nil }
            // A second table opening before this one closes: nested tables stay as written.
            if candidateIndex > lineIndex, candidate.range(of: "<table", options: .caseInsensitive) != nil { return nil }
            if let closing = trimmed.range(of: closingTag, options: [.caseInsensitive, .backwards]) {
                return closing.upperBound == trimmed.endIndex ? candidateIndex : nil
            }
        }
        return nil
    }

    /// The Markdown table that `html`, a table's lines, is drawn as; nil when it has no cell.
    public static func markdownTable(fromLines html: String) -> String? {
        let source = html as NSString
        var rows: [[String]] = []
        var tableStyle = "", rowStyle = ""
        var openCell: (contentStart: Int, style: String)?
        func closeCell(at end: Int) {
            guard let cell = openCell else { return }
            openCell = nil
            let content = source.substring(with: NSRange(location: cell.contentStart, length: end - cell.contentStart))
            rows[rows.count - 1].append(markdownCell(content, style: [tableStyle, rowStyle, cell.style]))
        }
        for match in tagPattern.matches(in: html, range: NSRange(location: 0, length: source.length)) {
            let isClosing = match.range(at: 1).length > 0
            let name = source.substring(with: match.range(at: 2)).lowercased()
            let style = isClosing ? "" : ReadingInlineHTMLStyle.attributeValuesByName(in: source.substring(with: match.range(at: 3)))["style"] ?? ""
            closeCell(at: match.range.location)
            switch (name, isClosing) {
            case ("table", false): tableStyle = style
            case ("tr", false):
                rows.append([])
                rowStyle = style
            case ("th", false), ("td", false):
                if rows.isEmpty { rows.append([]) }
                openCell = (NSMaxRange(match.range), style)
            default: continue
            }
        }
        rows.removeAll { row in row.isEmpty }
        guard let columnCount = rows.map(\.count).max() else { return nil }
        func line(_ cells: [String]) -> String {
            "| " + (cells + Array(repeating: "", count: columnCount - cells.count)).joined(separator: " | ") + " |"
        }
        let delimiter = "|" + String(repeating: " --- |", count: columnCount)
        return ([line(rows[0]), delimiter] + rows.dropFirst().map(line)).joined(separator: "\n")
    }

    /// `markdown` with every table written in HTML on lines of its own, outside code, made the
    /// Markdown table it is drawn as, with a blank line around it.
    /// - Returns: The text, and for each of its lines the index of the line of `markdown` it was made
    ///   from, a table's lines all from its first; nil when there is no table and every line is itself.
    static func markdownTablesKeepingLineIndices(in markdown: String) -> (text: String, lineIndices: [Int]?) {
        let tables = markdownTables(in: markdown)
        guard !tables.isEmpty else { return (markdown, nil) }
        let source = markdown as NSString
        var text = "", lineIndices: [Int] = []
        var lineIndex = 0, copiedEnd = 0
        for table in tables {
            // Every table starts its line and ends before a line break.
            let textBefore = source.substring(with: NSRange(location: copiedEnd, length: table.range.location - copiedEnd))
            let breakCountBefore = lineBreakCount(of: textBefore)
            // The first line of `textBefore` is the end of the table above, or the text's first line.
            lineIndices += (0..<breakCountBefore).map { offset in lineIndex + offset }.dropFirst(copiedEnd == 0 ? 0 : 1)
            lineIndex += breakCountBefore
            lineIndices += Array(repeating: lineIndex, count: lineBreakCount(of: table.markdown) + 1)
            text += textBefore + table.markdown
            lineIndex += lineBreakCount(of: source.substring(with: table.range))
            copiedEnd = NSMaxRange(table.range)
        }
        let textAfter = source.substring(from: copiedEnd)
        lineIndices += (0...lineBreakCount(of: textAfter)).map { offset in lineIndex + offset }.dropFirst()
        return (text + textAfter, lineIndices)
    }

    private static func lineBreakCount(of text: String) -> Int {
        text.utf8.reduce(0) { count, byte in byte == UInt8(ascii: "\n") ? count + 1 : count }
    }

    /// The tables written in HTML on lines of their own, outside code, in order, each with the
    /// Markdown it is drawn as.
    private static func markdownTables(in markdown: String) -> [(range: NSRange, markdown: String)] {
        guard markdown.utf8.contains(UInt8(ascii: "<")), markdown.range(of: "<table", options: .caseInsensitive) != nil else { return [] }
        let source = markdown as NSString
        var lineRanges: [NSRange] = []
        source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: [.byLines, .substringNotRequired]) { _, lineRange, _, _ in
            lineRanges.append(lineRange)
        }
        let codeRanges = MarkdownCodeRanges.rangeSet(in: source)
        var tables: [(range: NSRange, markdown: String)] = []
        func isBlank(_ index: Int) -> Bool {
            !lineRanges.indices.contains(index) || source.substring(with: lineRanges[index]).trimmingCharacters(in: .whitespaces).isEmpty
        }
        var searchedIndex = 0
        while searchedIndex < lineRanges.count {
            let lineRange = lineRanges[searchedIndex]
            guard !codeRanges.intersects(NSRange(location: lineRange.location, length: 1)),
                  let lastIndex = lastLineIndex(ofTableStartingAt: searchedIndex, lineCount: lineRanges.count,
                                                line: { index in source.substring(with: lineRanges[index]) }) else {
                searchedIndex += 1
                continue
            }
            let tableRange = NSRange(location: lineRange.location, length: NSMaxRange(lineRanges[lastIndex]) - lineRange.location)
            if let table = markdownTable(fromLines: source.substring(with: tableRange)) {
                tables.append((tableRange, (isBlank(searchedIndex - 1) ? "" : "\n") + table + (isBlank(lastIndex + 1) ? "" : "\n")))
            }
            searchedIndex = lastIndex + 1
        }
        return tables
    }

    /// A cell's content on one line, its pipes escaped, in a span with the size and colour its
    /// table, row and cell give it (in that order, so the cell's own wins).
    private static func markdownCell(_ content: String, style styles: [String]) -> String {
        let text = content.split(whereSeparator: { character in character.isWhitespace }).joined(separator: " ")
            .replacingOccurrences(of: #"(?<!\\)\|"#, with: #"\\|"#, options: .regularExpression)
        let declarations = styles.flatMap { style in style.split(separator: ";") }.filter { declaration in
            let property = declaration.split(separator: ":", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces).lowercased()
            return property == "font-size" || property == "color"
        }.map { declaration in declaration.trimmingCharacters(in: .whitespaces) }
        guard !text.isEmpty, !declarations.isEmpty else { return text }
        return "<span style=\"\(declarations.joined(separator: "; "))\">\(text)</span>"
    }
}

/// The constant patterns of `HTMLTableSyntax`; `StaticPatternTests` compiles every case.
enum HTMLTableSyntaxPattern: String, StaticPatternSet {
    /// A table's tag: `/` when closing (group 1), its name (group 2) and its attributes (group 3).
    case tag = #"<(/?)(table|thead|tbody|tfoot|tr|th|td|caption)\b([^<>]*)>"#
    /// A line that opens a table: up to three spaces, then `<table>` or `<table` and its attributes.
    case openingLine = #"^ {0,3}<table(?:[\s>]|$)"#

    var options: NSRegularExpression.Options { [.caseInsensitive] }
}
