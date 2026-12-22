/**
 * File: Footnotes.swift
 * ---------------------
 * Layer: Core
 * Description: Obsidian's footnotes: references, definitions with all their paragraphs, inline footnotes, and the numbers they are shown as.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 01/11/2026
 */

import Foundation

/// Obsidian's footnotes: references `[^label]`, definitions `[^label]: text` (with lines
/// that continue its paragraph or are indented under it), and inline footnotes `^[text]`. Footnotes are numbered in the
/// order they are first referenced, as Obsidian numbers them.
public enum Footnotes {
    public struct Definition: Equatable, Sendable {
        public let label: String
        public let text: String
        /// The definition's lines, with their line breaks.
        public let range: NSRange
    }

    public struct Reference: Equatable, Sendable {
        /// Nil for an inline footnote.
        public let label: String?
        /// The text of an inline footnote.
        public let inlineText: String?
        public let range: NSRange
    }

    /// One footnote as the reading view lists it.
    public struct Note: Equatable, Sendable {
        public let number: Int
        public let text: String
    }

    /// `[^label]`, unless it starts its line with a `:` after it, as a definition does. The editor's styling reads references with it too.
    static let referencePattern = FootnotesPattern.referencePattern.compiled()
    /// `^[text]`, an inline footnote. The editor's styling reads inline footnotes with it too.
    static let inlinePattern = FootnotesPattern.inlinePattern.compiled()
    private static let definitionPattern = FootnotesPattern.definitionPattern.compiled()

    /// The definitions and references in `text`, outside code.
    public static func parse(_ text: String) -> (definitions: [Definition], references: [Reference]) {
        let source = text as NSString
        var definitions: [Definition] = []
        var references: [Reference] = []
        var tracker = CodeFenceTracker()
        var lineStart = FrontmatterLocator.length(in: source)
        var openDefinition: (label: String, text: String, start: Int, end: Int)?
        // Blank lines after a definition's last line: they belong to it only when an indented line follows.
        var blankLinesAfterDefinition = 0
        // A footnote written inside a `%%` comment is not in the note, so it takes no number.
        let comments = SortedRangeSet(ObsidianComments.commentRanges(inNoteText: text))
        func closeDefinition() {
            blankLinesAfterDefinition = 0
            guard let definition = openDefinition else { return }
            definitions.append(Definition(label: definition.label, text: definition.text.trimmingCharacters(in: .whitespacesAndNewlines),
                                          range: NSRange(location: definition.start, length: definition.end - definition.start)))
            openDefinition = nil
        }
        while lineStart < source.length {
            let lineRange = source.lineRange(for: NSRange(location: lineStart, length: 0))
            var contentsEnd = 0
            source.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: lineRange)
            let line = source.substring(with: NSRange(location: lineRange.location, length: contentsEnd - lineRange.location))
            defer { lineStart = NSMaxRange(lineRange) }
            // Indented under a definition a line is the definition's, in its next paragraphs, its lists and its code alike.
            let isIndentedUnderDefinition = openDefinition != nil && ListItemContainers.leadingColumns(of: line) >= definitionIndentation
            if !isIndentedUnderDefinition, tracker.isCodeLine(untrimmedLine: line) { closeDefinition(); continue }
            let lineLength = (line as NSString).length
            // A line the comment hides altogether neither opens nor ends a definition.
            if !comments.isEmpty, contentsEnd > lineRange.location, comments.intervals.contains(where: { interval in
                interval.location <= lineRange.location && NSMaxRange(interval) >= contentsEnd
            }) { continue }
            if openDefinition != nil, line.trimmingCharacters(in: .whitespaces).isEmpty {
                blankLinesAfterDefinition += 1
                continue
            }
            if let match = definitionPattern.firstMatch(in: line, range: NSRange(location: 0, length: lineLength)) {
                closeDefinition()
                openDefinition = ((line as NSString).substring(with: match.range(at: 1)), (line as NSString).substring(with: match.range(at: 2)),
                                  lineRange.location, NSMaxRange(lineRange))
                continue
            }
            // Lines indented under a definition continue it, after blank lines too: they are its next paragraph. A line right
            // under its text that starts no block continues that text without being indented, as in any paragraph.
            func continuesText() -> Bool {
                guard blankLinesAfterDefinition == 0, NoteBlocks.continuesTextLazily(line), EmbedLocator.standaloneEmbed(onLine: line) == nil else {
                    return false
                }
                // A heading underlined on the next line, or a table's first row, starts a block too.
                let nextLineStart = NSMaxRange(lineRange)
                guard nextLineStart < source.length else { return true }
                let nextLine = source.substring(with: source.lineRange(for: NSRange(location: nextLineStart, length: 0)))
                    .trimmingCharacters(in: .newlines)
                return MarkdownHeadingSyntax.setextHeadingLevel(ofLine: line, nextLine: nextLine) == nil
                    && !MarkdownTableSyntax.startsTable(header: line.trimmingCharacters(in: .whitespaces), delimiter: nextLine)
            }
            if var definition = openDefinition, isIndentedUnderDefinition || continuesText() {
                definition.text += String(repeating: "\n", count: blankLinesAfterDefinition + 1) + lineInDefinition(line)
                definition.end = NSMaxRange(lineRange)
                openDefinition = definition
                blankLinesAfterDefinition = 0
                continue
            }
            closeDefinition()
            references += Self.references(inLine: line, startingAt: lineRange.location, hiddenBy: comments)
        }
        closeDefinition()
        return (definitions, references.sorted { first, second in first.range.location < second.range.location })
    }

    /// The columns a definition's own lines are indented by.
    private static let definitionIndentation = 4

    /// `line` without the indentation that makes it a definition's, so a list or code in the definition keeps its own.
    private static func lineInDefinition(_ line: String) -> String {
        var content = Substring(line)
        var columns = 0
        while columns < definitionIndentation, let first = content.first, first == " " || first == "\t" {
            columns += first == "\t" ? definitionIndentation - columns % definitionIndentation : 1
            content = content.dropFirst()
        }
        while let last = content.last, last == " " || last == "\t" { content = content.dropLast() }
        return String(content)
    }

    /// The references on one line outside fenced code, so only its code spans can hold code,
    /// leaving out those a comment hides. `lineStart` is where the line is in the note.
    private static func references(inLine line: String, startingAt lineStart: Int, hiddenBy comments: SortedRangeSet) -> [Reference] {
        let source = line as NSString
        let wholeLine = NSRange(location: 0, length: source.length)
        let codeSpans = SortedRangeSet(MarkdownCodeRanges.codeSpans(in: source, range: wholeLine).map(\.range))
        func isShown(_ range: NSRange) -> Bool {
            !codeSpans.intersects(range) && (comments.isEmpty || !comments.intersects(NSRange(location: lineStart + range.location, length: range.length)))
        }
        var references: [Reference] = []
        for match in referencePattern.matches(in: line, range: wholeLine) where isShown(match.range) {
            references.append(Reference(label: source.substring(with: match.range(at: 1)), inlineText: nil,
                                        range: NSRange(location: lineStart + match.range.location, length: match.range.length)))
        }
        for match in inlinePattern.matches(in: line, range: wholeLine) where isShown(match.range) {
            references.append(Reference(label: nil, inlineText: source.substring(with: match.range(at: 1)),
                                        range: NSRange(location: lineStart + match.range.location, length: match.range.length)))
        }
        return references
    }

    /// The footnotes as the Footnotes view lists them: numbered as when reading, each with
    /// where it is first referenced (or defined, when nothing refers to it).
    public static func listed(in text: String) -> [(note: Note, location: Int)] {
        numbered(text).notes
    }

    /// Where each reference that has a footnote is in `text` and the number it is shown as,
    /// as reading view numbers them. Live Preview's rendered blocks (a callout, a table)
    /// show a reference in the same number.
    public static func referenceNumbers(in text: String) -> [(range: NSRange, number: Int)] {
        numbered(text).referenceNumbers
    }

    /// The note for reading: definitions removed, each reference replaced by `render(number)`,
    /// and the footnotes in number order. A reference without a definition stays as written,
    /// as does a definition nothing refers to, which Obsidian lists last.
    public static func preparedForReading(_ text: String, render: (Int) -> String) -> (text: String, notes: [Note]) {
        let prepared = preparedForReadingKeepingOffsets(text, render: render)
        return (prepared.text, prepared.notes)
    }

    /// `preparedForReading`, with where the characters of the prepared text were in `text`.
    public static func preparedForReadingKeepingOffsets(_ text: String, render: (Int) -> String) -> (text: String, notes: [Note], offsets: ReplacedTextOffsets) {
        let numbering = numbered(text)
        guard !numbering.notes.isEmpty || !numbering.definitionRanges.isEmpty else { return (text, [], ReplacedTextOffsets(replacements: [])) }
        let replacements = numbering.referenceNumbers.map { reference in (range: reference.range, text: render(reference.number)) }
            + numbering.definitionRanges.map { range in (range: range, text: "") }
        let prepared = NSMutableString(string: text)
        for replacement in replacements.sorted(by: { first, second in first.range.location > second.range.location }) {
            prepared.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        let offsets = ReplacedTextOffsets(replacements: replacements.map { replacement in (replacement.range, replacement.text.utf16.count) })
        return (prepared as String, numbering.notes.map(\.note), offsets)
    }

    /// `preparedForReadingKeepingOffsets` for a part of a note embedded in another: a heading's section or a block. A
    /// footnote's definition is usually at the end of its note, outside the part, so those the part refers to are taken
    /// from `body`, the whole text of the note without its frontmatter.
    public static func preparedForReadingKeepingOffsets(embeddedPart part: String, of body: String,
                                                        render: (Int) -> String) -> (text: String, notes: [Note], offsets: ReplacedTextOffsets) {
        guard part.contains("[^"), part.utf16.count < body.utf16.count else { return preparedForReadingKeepingOffsets(part, render: render) }
        let (ownDefinitions, references) = parse(part)
        var missingLabels = Set(references.compactMap { reference in reference.label?.lowercased() })
        missingLabels.subtract(ownDefinitions.map { definition in definition.label.lowercased() })
        guard !missingLabels.isEmpty else { return preparedForReadingKeepingOffsets(part, render: render) }
        let bodySource = body as NSString
        // Written after the part, where they move nothing; they are taken out again as every definition is.
        let missingDefinitions = parse(body).definitions.filter { definition in missingLabels.contains(definition.label.lowercased()) }
            .map { definition in "\n\n" + bodySource.substring(with: definition.range) }
        return preparedForReadingKeepingOffsets(part + missingDefinitions.joined(), render: render)
    }

    /// Numbers footnotes in the order of their first reference; labels ignore case.
    private static func numbered(_ text: String) -> (notes: [(note: Note, location: Int)], referenceNumbers: [(range: NSRange, number: Int)], definitionRanges: [NSRange]) {
        let (definitions, references) = parse(text)
        var definitionsByLabel: [String: Definition] = [:]
        for definition in definitions where definitionsByLabel[definition.label.lowercased()] == nil { definitionsByLabel[definition.label.lowercased()] = definition }
        var numbersByLabel: [String: Int] = [:]
        var notes: [(note: Note, location: Int)] = []
        var referenceNumbers: [(range: NSRange, number: Int)] = []
        for reference in references {
            if let inlineText = reference.inlineText {
                notes.append((Note(number: notes.count + 1, text: inlineText), reference.range.location))
                referenceNumbers.append((reference.range, notes.count))
            } else if let label = reference.label?.lowercased(), let definition = definitionsByLabel[label] {
                let number: Int
                if let existing = numbersByLabel[label] { number = existing } else {
                    notes.append((Note(number: notes.count + 1, text: definition.text), reference.range.location))
                    number = notes.count
                    numbersByLabel[label] = number
                }
                referenceNumbers.append((reference.range, number))
            }
        }
        for definition in definitions where numbersByLabel[definition.label.lowercased()] == nil {
            notes.append((Note(number: notes.count + 1, text: definition.text), definition.range.location))
            numbersByLabel[definition.label.lowercased()] = notes.count
        }
        return (notes, referenceNumbers, definitions.map(\.range))
    }
}

/// The constant patterns of `Footnotes`; `StaticPatternTests` compiles every case.
enum FootnotesPattern: String, StaticPatternSet {
    /// After text on its line a reference may have a colon after it (`Two reasons[^1]:`); only spaces, quote markers
    /// or a list marker before one make it a definition, or what was meant as one.
    case referencePattern = #"(?:(?<=[^\s>*+\-][ \t]{0,3})|(?!\[\^[^\]\s]+\]:))\[\^([^\]\s]+)\]"#
    /// The text may hold brackets of its own, such as a `[[link]]` or `[text](url)`, nested two deep.
    case inlinePattern = #"(?<![\\!\]])\^\[((?:[^\[\]\n]|\[(?:[^\[\]\n]|\[[^\[\]\n]*\])*\])+)\]"#
    /// Indented by up to three columns it is a definition too, as any block is.
    case definitionPattern = #"^ {0,3}\[\^([^\]\s]+)\]:[ \t]?(.*)$"#
}
