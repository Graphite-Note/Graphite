/**
 * File: NoteEntityText.swift
 * --------------------------
 * Layer: Core
 * Description: A whole note as plain text for the system's index: its names, its properties and table rows as readable
 *              lines, its lists, tasks and callouts, and links as their visible text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// A note read for the system's index. Nothing depends on how a vault is organised: any property is a line, whatever its
/// name, and a note needs no heading, title or tag. Comments (`%%…%%` and `<!--…-->`) are left out, and so is what an embed shows, but
/// for the embedded file's name.
public struct NoteEntityText: Equatable, Sendable {
    /// The most text read of one note, in UTF-16 units; the rest of a longer note is left out.
    public static let maximumLength = 2_000_000

    /// The file's name without its extension, which links and lists use: always the note's name.
    public let name: String
    /// The note's `title` property, first heading and aliases, where they differ from `name` and from each other.
    public let addedNames: [String]
    /// The folder the note is in, empty at the top of the vault.
    public let folder: String
    /// The dates of the file name, written out in full.
    public let fileNameDates: [String]
    /// One line for each property that has a value.
    public let propertyLines: [String]
    /// The note's text in lines; an empty one sets blocks apart.
    let bodyLines: [NoteEntityLine]

    /// The note as plain text: the dates of its file name, its properties, then its text.
    public var text: String {
        (fileNameDates + propertyLines + (fileNameDates.isEmpty && propertyLines.isEmpty ? [] : [""]) + bodyLines.map(\.text))
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// - Parameters:
    ///   - locale: The language dates are written out in, beside the way the note writes them.
    ///   - maximumLength: The most text to read, in UTF-16 units.
    public static func read(_ markdown: String, at path: VaultPath, locale: Locale = .current,
                            maximumLength: Int = NoteEntityText.maximumLength) -> NoteEntityText {
        let source = markdown.replacingOccurrences(of: "\r\n", with: "\n") as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        let dates = NoteEntityDates(locale: locale)
        var reader = NoteEntityReader(dates: dates, maximumLength: maximumLength)
        if frontmatterLength > 0 { reader.readProperties(source.substring(to: frontmatterLength)) }
        reader.readBody(source.substring(from: frontmatterLength))
        return NoteEntityText(name: path.stem, addedNames: reader.names(besides: path.stem), folder: path.parent.rawValue,
                              fileNameDates: dates.fullDates(inFileName: path.stem), propertyLines: reader.propertyLines, bodyLines: reader.finishedLines())
    }
}

/// A line of a note's text (`NoteEntityText.bodyLines`).
struct NoteEntityLine: Equatable, Sendable {
    let text: String
    let isHeading: Bool
}

/// The constant pattern of `NoteEntityReader`; `StaticPatternTests` compiles it.
enum NoteEntityReaderPattern: String, StaticPatternSet {
    /// The marker that starts a footnote's text.
    case footnoteDefinition = #"^ {0,3}\[\^[^\]\s]{1,200}\]:[ \t]*"#
}

/// Reads a note into lines of text, up to a length.
private struct NoteEntityReader {
    private static let footnoteDefinitionPattern = NoteEntityReaderPattern.footnoteDefinition.compiled()
    /// Properties that say how a note looks and nothing about what it holds.
    private static let propertiesOfLooks: Set<String> = ["cssclass", "cssclasses"]
    /// Code that asks for a list and is not itself text of the note.
    private static let languagesOfQueries: Set<String> = ["base", "dataview", "dataviewjs", "query", "tasks"]
    /// A heading can be a paragraph long; a name is not.
    private static let maximumNameLength = 120

    private let dates: NoteEntityDates
    private(set) var propertyLines: [String] = []
    private var bodyLines: [NoteEntityLine] = []
    private var titleProperty: String?
    private var aliases: [String] = []
    private var firstHeading: String?
    private var remainingLength: Int

    init(dates: NoteEntityDates, maximumLength: Int) {
        self.dates = dates
        remainingLength = maximumLength
    }

    /// The lines read, without an empty one at the end.
    func finishedLines() -> [NoteEntityLine] {
        bodyLines.last?.text.isEmpty == true ? Array(bodyLines.dropLast()) : bodyLines
    }

    func names(besides fileName: String) -> [String] {
        var names = [fileName]
        for candidate in [titleProperty, firstHeading].compactMap(\.self) + aliases {
            let oneLine = String(candidate.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(Self.maximumNameLength))
            guard !oneLine.isEmpty, !names.contains(where: { name in name.compare(oneLine, options: .caseInsensitive) == .orderedSame }) else { continue }
            names.append(oneLine)
        }
        return Array(names.dropFirst())
    }

    /// The part of `line` there is still room for, never ending in half a character, and nil once there is none.
    private mutating func taken(_ line: String) -> String? {
        guard remainingLength > 0 else { return nil }
        let length = line.utf16.count
        guard length > remainingLength else {
            remainingLength -= length + 1
            return line
        }
        let source = line as NSString
        let beginning = source.substring(to: source.rangeOfComposedCharacterSequence(at: remainingLength).location)
        remainingLength = 0
        return beginning.isEmpty ? nil : beginning
    }

    private mutating func append(_ line: String, isHeading: Bool = false) {
        // One empty line sets blocks apart, however many the note has.
        if line.isEmpty, bodyLines.last?.text.isEmpty ?? true { return }
        if let line = taken(line) { bodyLines.append(NoteEntityLine(text: line, isHeading: isHeading)) }
    }

    // MARK: Properties

    mutating func readProperties(_ frontmatter: String) {
        let yaml = frontmatter.split(separator: "\n", omittingEmptySubsequences: false).dropFirst()
            .prefix { line in !["---", "..."].contains(line.trimmingCharacters(in: .whitespaces)) }.joined(separator: "\n")
        for entry in BaseFrontmatter.entries(fromYAML: yaml) ?? [] {
            let key = entry.key.trimmingCharacters(in: .whitespaces)
            guard !Self.propertiesOfLooks.contains(key.lowercased()) else { continue }
            let value = text(of: entry.node)
            guard !value.isEmpty else { continue }
            switch key.lowercased() {
            case "title": titleProperty = titleProperty ?? value
            case "aliases", "alias": aliases += Self.names(in: entry.node)
            default: break
            }
            if let line = taken("\(Self.readableName(ofProperty: key)): \(value)") { propertyLines.append(line) }
        }
    }

    /// Aliases are a list, or one text with commas, as Obsidian reads them.
    private static func names(in node: BaseFrontmatterNode) -> [String] {
        switch node {
        case .scalar(let text, _): text.split(separator: ",").map { name in name.trimmingCharacters(in: .whitespaces) }
        case .sequence(let items): items.compactMap { item in if case .scalar(let text, _) = item { text } else { nil } }
        case .mapping: []
        }
    }

    /// `unit_price` reads "Unit price".
    private static func readableName(ofProperty key: String) -> String {
        let words = key.split { character in character == "_" || character == "-" || character == " " }.joined(separator: " ")
        return words.isEmpty ? key : words.prefix(1).uppercased() + words.dropFirst()
    }

    /// A value as written, so an amount keeps its zeros (`42.50`); a date is followed by the same date in full.
    private func text(of node: BaseFrontmatterNode) -> String {
        switch node {
        case .scalar(let text, _):
            let value = NoteEntityLineText.text(of: text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
            return dates.fullDate(ofPropertyValue: value).map { fullDate in "\(value) (\(fullDate))" } ?? value
        case .sequence(let items):
            return items.map(text(of:)).filter { item in !item.isEmpty }.joined(separator: ", ")
        case .mapping(let entries):
            return entries.compactMap { entry in
                let value = text(of: entry.node)
                return value.isEmpty ? nil : "\(Self.readableName(ofProperty: entry.key)): \(value)"
            }.joined(separator: "; ")
        }
    }

    // MARK: The note's text

    mutating func readBody(_ body: String) {
        let sourceLines = ObsidianComments.removingComments(from: body).components(separatedBy: "\n")
        var fenceTracker = CodeFenceTracker()
        var isCodeAQuery = false, isInHTMLComment = false
        var lineIndex = 0
        while lineIndex < sourceLines.count, remainingLength > 0 {
            var sourceLine = sourceLines[lineIndex]
            lineIndex += 1
            // A line of nothing but a comment is no empty line, which would set blocks apart.
            if !fenceTracker.isInsideFence, Self.removeHTMLComments(from: &sourceLine, isInComment: &isInHTMLComment),
               sourceLine.allSatisfy(\.isWhitespace) { continue }
            let wasInsideFence = fenceTracker.isInsideFence
            let (quoteDepth, content) = MarkdownQuoteSyntax.markersRemoved(from: sourceLine)
            if fenceTracker.isCodeLine(quotedLine: sourceLine) {
                if !wasInsideFence {
                    let opening = MarkdownFenceSyntax.opening(content.trimmingCharacters(in: .whitespaces))
                        ?? MarkdownFenceSyntax.openingAfterListMarker(content)
                    isCodeAQuery = Self.languagesOfQueries.contains(MarkdownFenceSyntax.language(ofInfo: opening?.info ?? "").lowercased())
                } else if fenceTracker.isInsideFence, !isCodeAQuery {
                    append(content)
                }
                continue
            }
            if let table = Self.table(startingAt: lineIndex - 1, header: content, in: sourceLines) {
                read(table.table)
                lineIndex += table.lineCount - 1
                continue
            }
            let nextLine = lineIndex < sourceLines.count ? sourceLines[lineIndex] : nil
            if quoteDepth == 0, MarkdownHeadingSyntax.setextHeadingLevel(ofLine: content, nextLine: nextLine) != nil {
                readHeading(content, isInQuote: false)
                lineIndex += 1
                continue
            }
            readLine(content, quoteDepth: quoteDepth)
        }
    }

    /// Takes the part of a line outside `<!--…-->`, which may run over lines. One in a code span goes too: a comment is
    /// better missed in the text than sent. True when the line held any of a comment.
    private static func removeHTMLComments(from line: inout String, isInComment: inout Bool) -> Bool {
        guard isInComment || line.contains("<!--") else { return false }
        var remaining = Substring(line), shown = ""
        while !remaining.isEmpty {
            guard let marker = remaining.range(of: isInComment ? "-->" : "<!--") else {
                if !isInComment { shown += remaining }
                break
            }
            if !isInComment { shown += remaining[..<marker.lowerBound] }
            remaining = remaining[marker.upperBound...]
            isInComment.toggle()
        }
        line = shown
        return true
    }

    private mutating func readLine(_ content: String, quoteDepth: Int) {
        if content.allSatisfy(\.isWhitespace) { return append("") }
        if MarkdownListSyntax.isThematicBreak(content) || content.trimmingCharacters(in: .whitespaces) == "$$" { return }
        if MarkdownBlockIdentifierSyntax.identifierOnOwnLine(content) != nil { return }
        if let heading = MarkdownHeadingSyntax.titledHeading(in: content) { return readHeading(heading.text, isInQuote: quoteDepth > 0) }
        if quoteDepth > 0, let callout = MarkdownQuoteSyntax.calloutHeader(in: "> " + content) {
            let typeName = MarkdownQuoteSyntax.titleOfUntitledCallout(ofType: callout.type)
            return appendText(callout.title, after: callout.title == typeName ? "" : typeName + ": ")
        }
        var text = Self.withoutBlockIdentifier(content)
        if let definition = Self.footnoteDefinitionPattern.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) {
            text = (text as NSString).substring(from: definition.range.length)
        }
        guard let listLine = MarkdownListSyntax.listLine(text), listLine.isListItem else { return appendText(text, after: "") }
        // The state of a task stays as it is written: `[x]` says the same in every language.
        let checkbox = listLine.taskStatus.map { status in "[\(status)] " } ?? ""
        appendText((text as NSString).substring(from: listLine.prefixLength),
                   after: listLine.indentation + (listLine.orderedNumber == nil ? "-" : listLine.marker) + " " + checkbox)
    }

    private static func withoutBlockIdentifier(_ line: String) -> String {
        guard let identifier = MarkdownBlockIdentifierSyntax.trailingIdentifier(in: line) else { return line }
        return (line as NSString).replacingCharacters(in: identifier.markerRange, with: "")
    }

    private mutating func readHeading(_ written: String, isInQuote: Bool) {
        let text = NoteEntityLineText.text(of: Self.withoutBlockIdentifier(written)).trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        if firstHeading == nil, !isInQuote { firstHeading = text }
        append("")
        append(text, isHeading: true)
    }

    private mutating func appendText(_ written: String, after prefix: String) {
        let text = NoteEntityLineText.text(of: written).trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { append(prefix + text) }
    }

    // MARK: Tables

    /// The table whose header is at `startIndex`, and how many lines it takes; nil when none starts there. A quoted
    /// table's lines are read without their quote markers.
    private static func table(startingAt startIndex: Int, header: String, in sourceLines: [String]) -> (table: MarkdownTable, lineCount: Int)? {
        guard header.contains("|"), startIndex + 1 < sourceLines.count,
              MarkdownTableSyntax.startsTable(header: header.trimmingCharacters(in: .whitespaces),
                                              delimiter: MarkdownQuoteSyntax.markersRemoved(from: sourceLines[startIndex + 1]).content) else { return nil }
        let tableLines = Array(sourceLines[startIndex...].lazy.map { line in MarkdownQuoteSyntax.markersRemoved(from: line).content }
            .prefix { line in !line.allSatisfy(\.isWhitespace) })
        return MarkdownTable.parse(tableLines.joined(separator: "\n")).map { table in (table, tableLines.count) }
    }

    /// Each row as its cells with their columns' names ("Item: Washing machine; Price: 499.00"), so an amount is read
    /// with what it is the amount of, wherever a long table is split. A table of nothing but its header is that one line.
    private mutating func read(_ table: MarkdownTable) {
        func texts(ofRow row: [MarkdownTable.Cell]) -> [String] {
            row.map { cell in NoteEntityLineText.text(of: cell.source).trimmingCharacters(in: .whitespaces) }
        }
        guard let header = table.rows.first else { return }
        let columnNames = texts(ofRow: header)
        append("")
        if table.bodyRowCount == 0 { append(columnNames.filter { name in !name.isEmpty }.joined(separator: "; ")) }
        for row in table.rows.dropFirst() where remainingLength > 0 {
            let cells = texts(ofRow: row).enumerated().compactMap { column, text -> String? in
                guard !text.isEmpty else { return nil }
                let columnName = column < columnNames.count ? columnNames[column] : ""
                return columnName.isEmpty ? text : "\(columnName): \(text)"
            }
            if !cells.isEmpty { append(cells.joined(separator: "; ")) }
        }
        append("")
    }
}
