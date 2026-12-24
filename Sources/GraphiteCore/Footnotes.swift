/**
 * File: Footnotes.swift
 * ---------------------
 * Layer: Core
 * Description: Obsidian's footnotes: references, definitions with all their paragraphs, inline footnotes, and the numbers they are shown as.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 24/12/2026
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
        // A footnote written inside a comment is not in the note, so it takes no number.
        let comments = ObsidianComments.rangesHidingText(inNoteText: text)
        let textForFences = FormulaFences.hidden(in: text)
        let sourceForFences = textForFences == text ? nil : textForFences as NSString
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
            let contentRange = NSRange(location: lineRange.location, length: contentsEnd - lineRange.location)
            let line = source.substring(with: contentRange)
            defer { lineStart = NSMaxRange(lineRange) }
            // Indented under a definition a line is the definition's, in its next paragraphs, its lists and its code alike.
            let isIndentedUnderDefinition = openDefinition != nil && ListItemContainers.leadingColumns(of: line) >= definitionIndentation
            if !isIndentedUnderDefinition, tracker.isCodeLine(quotedLine: sourceForFences?.substring(with: contentRange) ?? line) {
                closeDefinition()
                continue
            }
            let lineLength = (line as NSString).length
            // A line the comment hides altogether neither opens nor ends a definition.
            if contentsEnd > lineRange.location, comments.contains(contentRange) { continue }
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
        guard line.utf8.contains(UInt8(ascii: "]")) else { return [] }
        let source = line as NSString
        let wholeLine = NSRange(location: 0, length: source.length)
        let codeSpans = MarkdownCodeRanges.codeSpans(in: source, range: wholeLine).map(\.range)
        func isInComment(_ range: NSRange) -> Bool {
            !comments.isEmpty && comments.intersects(NSRange(location: lineStart + range.location, length: range.length))
        }
        // `$x^[2]$` is a formula.
        let formulas = line.utf8.contains(UInt8(ascii: "$"))
            ? MarkdownInlineMathSyntax.matches(of: ReadingMathPreparation.mathSpanPattern, in: line, range: wholeLine).map(\.range) : []
        let codeAndMath = SortedRangeSet(codeSpans + formulas)
        /// Whether both ends of a match are written outside code and formulas: an inline footnote may have them in its text.
        func isShown(_ range: NSRange) -> Bool {
            !codeAndMath.intersects(NSRange(location: range.location, length: 2))
                && !codeAndMath.intersects(NSRange(location: NSMaxRange(range) - 1, length: 1)) && !isInComment(range)
        }
        var references: [Reference] = []
        var inlineFootnotes = SortedRangeSet()
        for match in inlinePattern.matches(in: line, range: wholeLine) where isShown(match.range) {
            inlineFootnotes.insert(match.range)
            references.append(Reference(label: nil, inlineText: source.substring(with: match.range(at: 1)),
                                        range: NSRange(location: lineStart + match.range.location, length: match.range.length)))
        }
        // A reference written in an inline footnote (`^[see [^1]]`) is that footnote's text: replaced as well, it would take
        // the text after the footnote with it.
        for match in referencePattern.matches(in: line, range: wholeLine) where isShown(match.range) && !inlineFootnotes.intersects(match.range) {
            references.append(Reference(label: source.substring(with: match.range(at: 1)), inlineText: nil,
                                        range: NSRange(location: lineStart + match.range.location, length: match.range.length)))
        }
        return references
    }

    /// The footnotes as the Footnotes view lists them: numbered as when reading, each with
    /// where it is first referenced (or defined, when nothing refers to it). A footnote it refers to is named by its number, as `[2]`.
    public static func listed(in text: String) -> [(note: Note, location: Int)] {
        numbered(text).footnotes.enumerated().map { index, footnote in
            (footnote.note(number: index + 1) { number in "\\[\(number)\\]" }, footnote.location)
        }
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
        guard !numbering.footnotes.isEmpty || !numbering.definitionRanges.isEmpty else { return (text, [], ReplacedTextOffsets(replacements: [])) }
        let replacements = numbering.referenceNumbers.map { reference in (range: reference.range, text: render(reference.number)) }
            + numbering.definitionRanges.map { range in (range: range, text: "") }
        let prepared = NSMutableString(string: text)
        for replacement in replacements.sorted(by: { first, second in first.range.location > second.range.location }) {
            prepared.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        let offsets = ReplacedTextOffsets(replacements: replacements.map { replacement in (replacement.range, replacement.text.utf16.count) })
        let notes = numbering.footnotes.enumerated().map { index, footnote in footnote.note(number: index + 1, render: render) }
        return (prepared as String, notes, offsets)
    }

    /// A footnote's text with the header of each callout in it (`> [!note] Title`) made the quote's bold first line. A footnote
    /// is drawn as one piece of Markdown, which has no callouts: its `[!note]` stood there as written.
    package static func textWithCalloutTitles(_ text: String) -> String {
        guard text.contains("[!") else { return text }
        var fenceTracker = CodeFenceTracker()
        return text.components(separatedBy: "\n").map { line in
            guard !fenceTracker.isCodeLine(quotedLine: line), let callout = MarkdownQuoteSyntax.calloutHeader(in: line) else { return line }
            // Bold in the title would end the title's own.
            let mark = callout.title.contains("**") ? "" : "**"
            return "> " + mark + callout.title.trimmingCharacters(in: .whitespacesAndNewlines) + mark
        }.joined(separator: "\n")
    }

    /// `preparedForReadingKeepingOffsets` for a part of a note embedded in another: a heading's section or a block. A
    /// footnote's definition is usually at the end of its note, outside the part, so those the part refers to are taken
    /// from `body`, the whole text of the note without its frontmatter.
    public static func preparedForReadingKeepingOffsets(embeddedPart part: String, of body: String,
                                                        render: (Int) -> String) -> (text: String, notes: [Note], offsets: ReplacedTextOffsets) {
        guard part.contains("[^"), part.utf16.count < body.utf16.count else { return preparedForReadingKeepingOffsets(part, render: render) }
        let (ownDefinitions, references) = parse(part)
        var knownLabels = Set(ownDefinitions.map { definition in definition.label.lowercased() })
        var soughtLabels = labels(of: references, andInTextsOf: ownDefinitions).subtracting(knownLabels)
        guard !soughtLabels.isEmpty else { return preparedForReadingKeepingOffsets(part, render: render) }
        let bodySource = body as NSString
        let bodyDefinitions = parse(body).definitions
        var missingDefinitions: [Definition] = []
        // A footnote may refer to another one, which is taken too.
        while !soughtLabels.isEmpty {
            let found = bodyDefinitions.filter { definition in soughtLabels.contains(definition.label.lowercased()) }
            missingDefinitions += found
            knownLabels.formUnion(soughtLabels)
            soughtLabels = labels(of: [], andInTextsOf: found).subtracting(knownLabels)
        }
        // Written after the part, where they move nothing; they are taken out again as every definition is.
        let writtenDefinitions = missingDefinitions.map { definition in "\n\n" + bodySource.substring(with: definition.range) }
        return preparedForReadingKeepingOffsets(part + writtenDefinitions.joined(), render: render)
    }

    /// The labels `references` name, and those named in the footnotes' own texts.
    private static func labels(of references: [Reference], andInTextsOf definitions: [Definition]) -> Set<String> {
        var labels: Set<String> = []
        var remaining = references + definitions.flatMap { definition in Self.references(inFootnote: definition.text) }
        while let reference = remaining.popLast() {
            if let label = reference.label { labels.insert(label.lowercased()) }
            if let inlineText = reference.inlineText { remaining += Self.references(inFootnote: inlineText) }
        }
        return labels
    }

    /// The references written in a footnote's text.
    private static func references(inFootnote text: String) -> [Reference] {
        text.contains("[^") || text.contains("^[") ? parse(text).references : []
    }

    /// A footnote in the order it is numbered.
    private struct NumberedFootnote {
        /// Its text as written.
        let text: String
        /// The footnotes referred to in `text`.
        var referenceNumbers: [(range: NSRange, number: Int)] = []
        let isInline: Bool
        /// Where it is first referenced, or defined.
        let location: Int

        /// The footnote as it is listed: each reference in its text replaced by `render(number)`, as those of the body are.
        func note(number: Int, render: (Int) -> String) -> Note {
            guard !referenceNumbers.isEmpty else { return Note(number: number, text: text) }
            let renderedText = NSMutableString(string: text)
            for reference in referenceNumbers.reversed() { renderedText.replaceCharacters(in: reference.range, with: render(reference.number)) }
            return Note(number: number, text: renderedText as String)
        }
    }

    /// The footnotes as they get their numbers, one reference after another.
    private struct Numbering {
        let definitionsByLabel: [String: Definition]
        private(set) var footnotes: [NumberedFootnote] = []
        /// The place in `footnotes` of each label that has a number.
        private var indicesByLabel: [String: Int] = [:]

        init(definitions: [Definition]) {
            definitionsByLabel = Dictionary(definitions.map { definition in (definition.label.lowercased(), definition) },
                                            uniquingKeysWith: { first, _ in first })
        }

        /// The number of the footnote `reference` names, a new one the first time; nil when it has no definition.
        mutating func number(of reference: Reference, at location: Int) -> Int? {
            if let inlineText = reference.inlineText {
                footnotes.append(NumberedFootnote(text: inlineText, isInline: true, location: location))
                return footnotes.count
            }
            guard let label = reference.label?.lowercased(), definitionsByLabel[label] != nil else { return nil }
            return index(ofLabel: label, at: location).map { index in index + 1 }
        }

        /// The numbers of `references`, which are written in the footnote or definition at `location`.
        mutating func numbers(of references: [Reference], at location: Int) -> [(range: NSRange, number: Int)] {
            references.compactMap { reference in number(of: reference, at: location).map { number in (reference.range, number) } }
        }

        /// The place of a defined footnote, listed now when it is not yet.
        @discardableResult
        mutating func index(ofLabel label: String, at location: Int) -> Int? {
            if let index = indicesByLabel[label] { return index }
            guard let definition = definitionsByLabel[label] else { return nil }
            footnotes.append(NumberedFootnote(text: definition.text, isInline: false, location: location))
            indicesByLabel[label] = footnotes.count - 1
            return footnotes.count - 1
        }

        /// Numbers what the inline footnotes refer to, those written in one of them included.
        mutating func numberReferencesInInlineFootnotes() {
            var index = 0
            while index < footnotes.count {
                if footnotes[index].isInline {
                    footnotes[index].referenceNumbers = numbers(of: Footnotes.references(inFootnote: footnotes[index].text), at: footnotes[index].location)
                }
                index += 1
            }
        }

        mutating func setReferenceNumbers(_ numbers: [(range: NSRange, number: Int)], ofLabel label: String, at location: Int) {
            guard let index = index(ofLabel: label, at: location) else { return }
            footnotes[index].referenceNumbers = numbers
        }
    }

    /// Numbers footnotes in the order of their first reference; labels ignore case. As in Obsidian a reference in a
    /// definition counts where the definition is written, and an inline footnote there is a footnote of its own. What an
    /// inline footnote refers to is numbered after those, and a definition nothing refers to last.
    private static func numbered(_ text: String) -> (footnotes: [NumberedFootnote], referenceNumbers: [(range: NSRange, number: Int)],
                                                     definitionRanges: [NSRange]) {
        let (definitions, references) = parse(text)
        var numbering = Numbering(definitions: definitions)
        var referenceNumbers: [(range: NSRange, number: Int)] = []
        var numbersInDefinitions: [[(range: NSRange, number: Int)]] = []
        var remainingReferences = references[...]
        func numberReferences(before location: Int) {
            while let reference = remainingReferences.first, reference.range.location < location {
                remainingReferences.removeFirst()
                if let number = numbering.number(of: reference, at: reference.range.location) { referenceNumbers.append((reference.range, number)) }
            }
        }
        let shownDefinitions = definitions.filter { definition in numbering.definitionsByLabel[definition.label.lowercased()] == definition }
        for definition in shownDefinitions {
            numberReferences(before: definition.range.location)
            numbersInDefinitions.append(numbering.numbers(of: Self.references(inFootnote: definition.text), at: definition.range.location))
        }
        numberReferences(before: .max)
        numbering.numberReferencesInInlineFootnotes()
        for (definition, numbers) in zip(shownDefinitions, numbersInDefinitions) {
            numbering.setReferenceNumbers(numbers, ofLabel: definition.label.lowercased(), at: definition.range.location)
        }
        return (numbering.footnotes, referenceNumbers, definitions.map(\.range))
    }
}

/// The constant patterns of `Footnotes`; `StaticPatternTests` compiles every case.
enum FootnotesPattern: String, StaticPatternSet {
    /// After text on its line a reference may have a colon after it (`Two reasons[^1]:`); only spaces, quote markers
    /// or a list marker before one make it a definition, or what was meant as one.
    case referencePattern = #"(?:(?<=[^\s>*+\-][ \t]{0,3})|(?!\[\^[^\]\s]+\]:))\[\^([^\]\s]+)\]"#
    /// The text may hold brackets of its own, such as a `[[link]]` or `[text](url)`, nested two deep. It may follow any
    /// text (`Really!^[Yes.]`, `[^1]^[And this.]`) but the backslash that takes its meaning away.
    case inlinePattern = #"(?<!\\)\^\[((?:[^\[\]\n]|\[(?:[^\[\]\n]|\[[^\[\]\n]*\])*\])+)\]"#
    /// Indented by up to three columns it is a definition too, as any block is.
    case definitionPattern = #"^ {0,3}\[\^([^\]\s]+)\]:[ \t]?(.*)$"#
}
