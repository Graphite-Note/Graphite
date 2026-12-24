import Foundation

/// Prepares a note's math for the reading view: display math in table cells made inline,
/// every formula protected from Markdown parsing, and formulas with equation numbers kept
/// between `ReadingMarkers` for the view to lay out. A formula stays as it is written, which
/// a copy of the text takes; the view draws it from `drawnLatex(of:isBlock:)`.
package enum ReadingMathPreparation {
    private static let tableDisplayMathPattern = ReadingMathPreparationPattern.tableDisplayMathPattern.compiled()
    /// `$$…$$` within a line, or inline `$…$` as `MarkdownInlineMathSyntax` reads it, in one
    /// pass over each line (`InlineMathRuleTests` holds the second half to that rule).
    static let mathSpanPattern = ReadingMathPreparationPattern.mathSpanPattern.compiled()
    private static let quotePrefixPattern = ReadingMathPreparationPattern.quotePrefixPattern.compiled()

    /// A `$$…$$` inside a table row would render as a block and break the row, so it is
    /// shown as inline math there. A table written in a code block is left as written.
    static func displayMathInTableCellsMadeInline(_ markdown: String) -> String {
        guard markdown.contains("$$") else { return markdown }
        var fenceTracker = CodeFenceTracker()
        return markdown.components(separatedBy: "\n").map { line in
            if fenceTracker.isCodeLine(untrimmedLine: line) { return line }
            guard line.trimmingCharacters(in: .whitespaces).hasPrefix("|") else { return line }
            let source = line as NSString
            return tableDisplayMathPattern.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: source.length), withTemplate: "\\$$1\\$")
        }.joined(separator: "\n")
    }

    /// Makes every formula reach the math renderer exactly as written. The renderer finds
    /// math in the text Markdown leaves behind, so a display block is put on one line (a
    /// line break would split it), and Markdown punctuation inside math is backslash-escaped
    /// so `\\{`, `\\\\`, `*` and `_` survive parsing as LaTeX. Code is left alone. With the
    /// text comes the index in `markdown` of the line each line of the result starts with:
    /// a display block written over several lines becomes one.
    /// - Parameter definitions: What the formulas before `markdown` define; those of `markdown` are added.
    static func protectingMathKeepingLineIndices(in markdown: String,
                                                 definitions: inout FormulaDefinitionReading) -> (text: String, lineIndices: [Int]) {
        let lines = markdown.components(separatedBy: "\n")
        let mathLines = DisplayMathLines(lines)
        var fenceTracker = CodeFenceTracker()
        var outputLines: [String] = []
        var outputLineIndices: [Int] = []
        var lineIndex = 0
        while lineIndex < lines.count {
            let line = lines[lineIndex]
            outputLineIndices.append(lineIndex)
            if fenceTracker.isCodeLine(quotedLine: line) {
                outputLines.append(line)
                lineIndex += 1
                continue
            }
            guard let opening = mathLines.opening(at: lineIndex) else {
                outputLines.append(protectingInlineMath(in: line, definitions: &definitions, isIndentedCode: isIndentedCode(lineAt: lineIndex, of: lines)))
                lineIndex += 1
                continue
            }
            // An unclosed display block runs to the end, as in Obsidian, or to the end of its quote.
            let formula = DisplayFormula(opening: opening, in: lines)
            // Read in the order they are written: a formula of the leading text defines what the display formula may use.
            let leadingText = opening.isAtLineStart
                ? String(line.prefix(quotePrefixLength(of: line)))
                : protectingInlineMath(in: formula.leadingText, definitions: &definitions)
            let math = displayMath(formula.latex, definitions: &definitions)
            outputLines.append(leadingText + math + protectingInlineMath(in: formula.trailingText, definitions: &definitions))
            lineIndex = opening.lastLineIndex + 1
        }
        return (outputLines.joined(separator: "\n"), outputLineIndices)
    }

    /// A display formula written over several lines: the text before the opening `$$`, the LaTeX between the delimiters in
    /// one line, and any text after the closing `$$`.
    struct DisplayFormula {
        let leadingText: String
        let latex: String
        let trailingText: String

        init(opening: DisplayMathLines.Opening, in lines: [String]) {
            let openingSource = lines[opening.openingLineIndex] as NSString
            leadingText = openingSource.substring(to: opening.delimiterOffset)
            var latexLines = [openingSource.substring(from: opening.delimiterOffset + 2)]
            var trailingText = ""
            for lineIndex in (opening.openingLineIndex + 1)..<(opening.lastLineIndex + 1) {
                let line = lines[lineIndex], lineSource = line as NSString
                let quotePrefixEnd = (String(line.prefix(quotePrefixLength(of: line))) as NSString).length
                guard lineIndex == opening.closingLineIndex, let closingOffset = DisplayMathLines.closingDelimiterOffset(in: line) else {
                    latexLines.append(lineSource.substring(from: quotePrefixEnd))
                    continue
                }
                let latexStart = min(quotePrefixEnd, closingOffset)
                latexLines.append(lineSource.substring(with: NSRange(location: latexStart, length: closingOffset - latexStart)))
                trailingText = lineSource.substring(from: closingOffset + 2)
            }
            latex = latexLines.map(withoutLaTeXComment).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            self.trailingText = trailingText
        }
    }

    /// The LaTeX the typesetter draws for a formula of the prepared text: a display formula's equation numbers after
    /// their rows, as where a number cannot stand at the right of the column.
    package static func drawnLatex(of preparedLatex: String, isBlock: Bool) -> String {
        let latex = expandedParts(of: preparedLatex)?.expanded ?? preparedLatex
        return (isBlock ? LaTeXCompatibility.numberedEquation(latex)?.latexWithTagsInline : nil) ?? LaTeXCompatibility.normalized(latex)
    }

    /// A formula of the prepared text as the note writes it, which a copy of the text takes.
    package static func writtenLatex(of preparedLatex: String) -> String {
        expandedParts(of: preparedLatex)?.written ?? preparedLatex
    }

    /// The formula drawn in place of one that uses macros of the formulas before it, and that one; nil for any other formula.
    private static func expandedParts(of preparedLatex: String) -> (expanded: String, written: String)? {
        let scalars = preparedLatex.unicodeScalars
        guard let start = scalars.firstIndex(of: ReadingMarkers.expandedFormulaStartScalar),
              let end = scalars[start...].firstIndex(of: ReadingMarkers.expandedFormulaEndScalar) else { return nil }
        return (String(scalars[scalars.index(after: start)..<end]), String(scalars[scalars.index(after: end)...]))
    }

    /// `latex` between its delimiters, with what it is drawn from before it when it uses macros of the formulas before it.
    private static func protectedLatex(_ latex: String, drawnFrom expandedLatex: String?, isInTableRow: Bool) -> String {
        let writtenLatex = escapedForMarkdown(latex, isInTableRow: isInTableRow)
        guard let expandedLatex else { return writtenLatex }
        return String(ReadingMarkers.expandedFormulaStartMarker) + escapedForMarkdown(expandedLatex, isInTableRow: false)
            + String(ReadingMarkers.expandedFormulaEndMarker) + writtenLatex
    }

    /// A display formula as the reading view takes it: between `$$`, or, when it has
    /// equation numbers, between the numbered-equation markers. Empty when nothing is drawn for it.
    private static func displayMath(_ latex: String, definitions: inout FormulaDefinitionReading) -> String {
        let reading = definitions.read(latex)
        if reading == .nothing { return "" }
        guard LaTeXCompatibility.numberedEquation(reading.expandedLatex ?? latex) != nil else {
            return "$$ " + protectedLatex(latex, drawnFrom: reading.expandedLatex, isInTableRow: false) + " $$"
        }
        return String(ReadingMarkers.numberedEquationStartMarker) + protectedLatex(latex, drawnFrom: reading.expandedLatex, isInTableRow: false)
            + String(ReadingMarkers.numberedEquationEndMarker)
    }

    /// The display formula with equation numbers that is all of `markdown`, which the
    /// reading view draws with each number at the right of the text column.
    package static func numberedEquation(aloneIn markdown: String) -> NumberedEquation? {
        // Markers are single scalars and are found as scalars: one followed by a combining
        // mark is one Character with it.
        let scalars = markdown.unicodeScalars
        guard let start = scalars.firstIndex(where: { scalar in !scalar.properties.isWhitespace }),
              scalars[start] == ReadingMarkers.numberedEquationStartScalar,
              let end = scalars.lastIndex(where: { scalar in !scalar.properties.isWhitespace }),
              scalars[end] == ReadingMarkers.numberedEquationEndScalar else { return nil }
        let escapedLatex = scalars[scalars.index(after: start)..<end]
        guard !escapedLatex.contains(ReadingMarkers.numberedEquationStartScalar),
              !escapedLatex.contains(ReadingMarkers.numberedEquationEndScalar) else { return nil }
        let latex = unescapedFromMarkdown(String(String.UnicodeScalarView(escapedLatex)))
        return LaTeXCompatibility.numberedEquation(expandedParts(of: latex)?.expanded ?? latex)
    }

    /// Writes every display formula with equation numbers between `$$`, for text drawn where
    /// a number cannot stand at the right of the column (`drawnLatex(of:isBlock:)`).
    package static func inliningEquationNumbers(in markdown: String) -> String {
        let scalars = markdown.unicodeScalars
        guard scalars.contains(ReadingMarkers.numberedEquationStartScalar) else { return markdown }
        var output = String.UnicodeScalarView()
        var remainder = scalars[...]
        while let start = remainder.firstIndex(of: ReadingMarkers.numberedEquationStartScalar),
              let end = remainder[start...].firstIndex(of: ReadingMarkers.numberedEquationEndScalar) {
            output.append(contentsOf: remainder[..<start])
            output.append(contentsOf: "$$ ".unicodeScalars)
            output.append(contentsOf: remainder[remainder.index(after: start)..<end])
            output.append(contentsOf: " $$".unicodeScalars)
            remainder = remainder[remainder.index(after: end)...]
        }
        output.append(contentsOf: remainder)
        return String(output)
    }

    /// - Parameter isIndentedCode: The line is code by its indentation, where `\$` is written as it is.
    private static func protectingInlineMath(in line: String, definitions: inout FormulaDefinitionReading,
                                             isIndentedCode: @autoclosure () -> Bool = false) -> String {
        guard line.contains("$") else { return line }
        let source = line as NSString
        let wholeLine = NSRange(location: 0, length: source.length)
        let codeRanges = MarkdownCodeRanges.codeSpans(in: source, range: wholeLine).map(\.range)
        let isInTableRow = line.trimmingCharacters(in: .whitespaces).hasPrefix("|")
        let output = NSMutableString(string: line)
        let mathSpans = mathSpans(in: line, codeRanges: codeRanges)
        // An escaped `$` is a dollar. Unescaped by the parse, two of them would be read as a formula after it.
        let escapedDollars = escapedDollarRanges(in: source)
        if !escapedDollars.isEmpty, !isIndentedCode() {
            let otherRanges = SortedRangeSet(codeRanges + mathSpans.map(\.range) + MarkdownInlineMathSyntax.linkTargetRanges(in: line, range: wholeLine))
            for dollarRange in escapedDollars where !otherRanges.intersects(dollarRange) {
                // Of the same length, so the ranges of `line` stay those of `output`.
                output.replaceCharacters(in: dollarRange, with: ReadingMarkers.escapedDollar)
            }
        }
        // Read in the order they are written, as each knows the macros of those before it, and put in from the last one.
        let replacements = mathSpans.map { span -> (range: NSRange, text: String) in
            let latex = source.substring(with: span.contentRange)
            // An equation number belongs to a display formula. Inline math has none, as in
            // MathJax, and neither has a formula in a table cell, which is drawn inline.
            guard span.isDisplayMath, !isInTableRow, definitions.numbersEquation(latex) else {
                let reading = definitions.read(isInTableRow ? latex.replacingOccurrences(of: "\\|", with: "|") : latex)
                if reading == .nothing { return (span.range, "") }
                return (span.contentRange, protectedLatex(latex, drawnFrom: reading.expandedLatex, isInTableRow: isInTableRow))
            }
            return (span.range, displayMath(latex.trimmingCharacters(in: .whitespaces), definitions: &definitions))
        }
        for replacement in replacements.reversed() { output.replaceCharacters(in: replacement.range, with: replacement.text) }
        return output as String
    }

    /// A formula written within one line.
    struct MathSpan {
        /// The formula with its dollars.
        let range: NSRange
        /// The LaTeX between them.
        let contentRange: NSRange
        let isDisplayMath: Bool
    }

    /// The formulas within `line`, in order. `codeRanges` are its code spans.
    static func mathSpans(in line: String, codeRanges: [NSRange]) -> [MathSpan] {
        let codeRangeSet = SortedRangeSet(codeRanges)
        let wholeLine = NSRange(location: 0, length: (line as NSString).length)
        return MarkdownInlineMathSyntax.matches(of: mathSpanPattern, in: withoutDollars(in: codeRanges, of: line), range: wholeLine).compactMap { match in
            guard !codeRangeSet.intersects(match.range) else { return nil }
            let isDisplayMath = match.range(at: 1).location != NSNotFound
            return MathSpan(range: match.range, contentRange: isDisplayMath ? match.range(at: 1) : match.range(at: 2), isDisplayMath: isDisplayMath)
        }
    }

    /// `line` with every dollar in its code spans replaced, as long as before: one of `` `$$` `` opened a formula that ended at the
    /// `$$` of the formula after it, which was then none.
    private static func withoutDollars(in codeRanges: [NSRange], of line: String) -> String {
        guard !codeRanges.isEmpty else { return line }
        let result = NSMutableString(string: line)
        for codeRange in codeRanges { result.replaceOccurrences(of: "$", with: "-", options: .literal, range: codeRange) }
        return result as String
    }

    /// Whether the line at `lineIndex` is code by its indentation: four columns past the text of the list item it is in, or
    /// of the note, and no more lines of the paragraph above it.
    static func isIndentedCode(lineAt lineIndex: Int, of lines: [String]) -> Bool {
        let codeColumns = MarkdownFenceSyntax.maximumIndentation + 1
        var reachedColumn = ListItemContainers.leadingColumns(of: lines[lineIndex])
        guard reachedColumn >= codeColumns else { return false }
        let indentation = reachedColumn
        var isAfterBlankLine = false
        for line in lines[..<lineIndex].reversed() {
            let lineStart = ListItemContainers.LineStart(of: line)
            guard !lineStart.isBlank else { isAfterBlankLine = true; continue }
            if let contentColumn = lineStart.listItemContentColumn, contentColumn <= reachedColumn {
                return isAfterBlankLine && indentation >= contentColumn + codeColumns
            }
            // Text right above it, which is no code itself, goes on in the line.
            if !isAfterBlankLine, lineStart.indentation < codeColumns { return false }
            reachedColumn = min(reachedColumn, lineStart.indentation)
            guard reachedColumn > 0 else { break }
        }
        return true
    }

    /// Each `\$` of `source`: a dollar after a backslash that is not itself escaped.
    private static func escapedDollarRanges(in source: NSString) -> [NSRange] {
        guard source.range(of: "\\$", options: .literal).location != NSNotFound else { return [] }
        var ranges: [NSRange] = []
        var location = 0
        while location + 1 < source.length {
            guard source.character(at: location) == unichar(UInt8(ascii: "\\")) else { location += 1; continue }
            if source.character(at: location + 1) == unichar(UInt8(ascii: "$")) { ranges.append(NSRange(location: location, length: 2)) }
            location += 2
        }
        return ranges
    }

    /// Backslash-escapes ASCII punctuation, which CommonMark then reads as the character
    /// itself. In a table row, `\\|` is how a pipe is written inside a cell, so it stays one.
    private static func escapedForMarkdown(_ latex: String, isInTableRow: Bool) -> String {
        let text = isInTableRow ? latex.replacingOccurrences(of: "\\|", with: "|") : latex
        var escaped = ""
        escaped.reserveCapacity(text.utf8.count * 2)
        for character in text {
            if character.isASCII, character.isPunctuation || character.isSymbol { escaped.append("\\") }
            escaped.append(character)
        }
        return escaped
    }

    /// The text `escapedForMarkdown` was given, outside a table row.
    private static func unescapedFromMarkdown(_ escapedText: String) -> String {
        var text = ""
        text.reserveCapacity(escapedText.utf8.count)
        var isEscaped = false
        for character in escapedText {
            if character == "\\", !isEscaped {
                isEscaped = true
            } else {
                text.append(character)
                isEscaped = false
            }
        }
        return text
    }

    /// LaTeX ignores everything after an unescaped `%`; joined lines must not inherit that. In text, `\text{50% off}`, and in
    /// the address of an `\href`, it is a percent sign, as in Obsidian.
    private static func withoutLaTeXComment(_ line: String) -> String {
        guard line.contains("%") else { return line }
        var isEscaped = false
        var commandName: String?
        /// How many braces of a text command's argument are open.
        var openTextBraces = 0
        for (offset, character) in line.enumerated() {
            if character == "%", !isEscaped, openTextBraces == 0 { return String(line.prefix(offset)) }
            let isTextCommand = commandName.map { name in name == "href" || LaTeXCommandRewriting.textCommands.contains(name) } == true
            if character == "{", !isEscaped, openTextBraces > 0 || isTextCommand {
                openTextBraces += 1
            } else if character == "}", !isEscaped, openTextBraces > 0 {
                openTextBraces -= 1
            }
            if character == "\\", !isEscaped {
                commandName = ""
            } else if character.isASCII, character.isLetter, commandName != nil {
                commandName?.append(character)
            } else if character != " " {
                commandName = nil
            }
            isEscaped = character == "\\" && !isEscaped
        }
        return line
    }

    private static func quotePrefixLength(of line: String) -> Int {
        guard line.hasPrefix(">") || line.first?.isWhitespace == true else { return 0 }
        let prefixRange = quotePrefixPattern.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))?.range
        // Only a quote prefix counts; plain indentation stays part of the line.
        guard let prefixRange, (line as NSString).substring(with: prefixRange).contains(">") else { return 0 }
        return (line as NSString).substring(with: prefixRange).count
    }
}

/// The constant patterns of `ReadingMathPreparation`; `StaticPatternTests` compiles every case.
enum ReadingMathPreparationPattern: String, StaticPatternSet {
    case tableDisplayMathPattern = #"\$\$([^$\n]+)\$\$"#
    /// `$$…$$`, or `MarkdownInlineMathPattern.formula` after the `|`.
    case mathSpanPattern = #"\$\$(?!\$)([^\n]+?)\$\$|(?<![\\$])\$(?![\s$])((?:[^$\r\n\\]++|\\.)++)(?<!\s)\$(?![$\d])"#
    case quotePrefixPattern = #"^\s*(?:>\s?)*"#
}
