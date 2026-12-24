/**
 * File: MathSnippetPlace.swift
 * ----------------------------
 * Layer: Core
 * Description: Whether the cursor is in text, a formula or code, and which commands and environments of the formula hold it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// Where a character is about to be typed, as far as a snippet cares.
public struct MathSnippetPlace: Equatable, Sendable {
    public enum Region: Equatable, Sendable {
        /// Frontmatter, where nothing expands.
        case none
        case text
        case inlineMath, displayMath
        /// A code block whose language counts as math.
        case mathCodeBlock
        case codeBlock(language: String)
        case inlineCode
    }

    public let region: Region
    /// The formula's LaTeX, and the formula with its `$` signs or fences; nil outside math.
    public let formulaRange: NSRange?
    public let wholeRange: NSRange?
    /// What holds the cursor in the formula, innermost first, in units of `formulaRange`.
    let enclosures: [LaTeXEnclosure]
    /// What the innermost argument that is not math holds; nil in math itself.
    let argumentKind: LaTeXArgumentKind?

    /// In a formula, but not in the text or a name it holds.
    var isStrictlyMath: Bool { formulaRange != nil && argumentKind != .text }

    private init(region: Region, formulaRange: NSRange? = nil, wholeRange: NSRange? = nil, enclosures: [LaTeXEnclosure] = [],
                 argumentKind: LaTeXArgumentKind? = nil) {
        self.region = region
        self.formulaRange = formulaRange
        self.wholeRange = wholeRange
        self.enclosures = enclosures
        self.argumentKind = argumentKind
    }

    /// The place of `cursor` in `text`.
    /// - Parameter blockCheckpoint: The scanner's state at a line's start, from the caller's
    ///   checkpoints, so a long note is not read from its top at each key.
    init(at cursor: Int, in text: NSString, rules: MathSnippetRules, blockCheckpoint: @escaping (Int) -> MarkdownBlockCheckpoint) {
        let finder = MathSnippetFormulaFinder(text: text, cursor: min(cursor, text.length), mathCodeLanguages: rules.mathCodeLanguages,
                                              blockCheckpoint: blockCheckpoint)
        let (region, formula) = finder.regionAndFormula()
        guard let formula else {
            self.init(region: region)
            return
        }
        let enclosures = LaTeXFormula(text.substring(with: formula.latexRange)).enclosures(at: finder.cursor - formula.latexRange.location)
        self.init(region: region, formulaRange: formula.latexRange, wholeRange: formula.range, enclosures: enclosures,
                  argumentKind: Self.argumentKind(of: enclosures, areas: rules.macroAreas))
    }

    /// Only the region and the formula, for what does not look inside it.
    public init(at cursor: Int, in text: NSString, mathCodeLanguages: Set<String>, blockCheckpoint: @escaping (Int) -> MarkdownBlockCheckpoint) {
        let finder = MathSnippetFormulaFinder(text: text, cursor: min(cursor, text.length), mathCodeLanguages: mathCodeLanguages,
                                              blockCheckpoint: blockCheckpoint)
        let (region, formula) = finder.regionAndFormula()
        self.init(region: region, formulaRange: formula?.latexRange, wholeRange: formula?.range)
    }

    private static func argumentKind(of enclosures: [LaTeXEnclosure], areas: LaTeXMacroAreas) -> LaTeXArgumentKind? {
        for enclosure in enclosures {
            switch enclosure.kind {
            case .environment: continue
            case .math: return nil
            case .argument(let command, let index):
                if let kind = areas.kind(command: command, argumentIndex: index) { return kind }
            }
        }
        return nil
    }

    /// Whether the cursor is in one of a snippet's excluded environments or macros. An
    /// environment does not end the macro around it: `align` in `\ce{…}` is still chemistry.
    func isInside(environments: [String], macros: [LaTeXMacroScope]) -> Bool {
        guard !environments.isEmpty || !macros.isEmpty else { return false }
        for enclosure in enclosures {
            switch enclosure.kind {
            case .environment(let name): if environments.contains(name) { return true }
            case .math: return false
            case .argument(let command, let index):
                if macros.contains(where: { scope in scope.contains(command: command, argumentIndex: index) }) { return true }
            }
        }
        return false
    }

    /// Whether `selection`, which ends at the cursor, begins where it ends: from the text before a formula into it, a
    /// command around the selection would take the formula's `$` with it.
    func holdsAll(of selection: NSRange) -> Bool { formulaRange.map { formula in formula.location <= selection.location } ?? true }

    /// Whether the innermost macro around the cursor is one a snippet asks to be in.
    func isDirectlyInside(macros: [LaTeXMacroScope]) -> Bool {
        for enclosure in enclosures {
            switch enclosure.kind {
            case .environment: continue
            case .math: return false
            case .argument(let command, let index): return macros.contains { scope in scope.contains(command: command, argumentIndex: index) }
            }
        }
        return false
    }
}

/// Finds the formula or code around a cursor with the rules Live Preview draws formulas by.
private struct MathSnippetFormulaFinder {
    typealias Region = MathSnippetPlace.Region
    typealias Formula = MarkdownInlineMathSyntax.Formula

    let text: NSString
    let cursor: Int
    let mathCodeLanguages: Set<String>
    let blockCheckpoint: (Int) -> MarkdownBlockCheckpoint
    private let lineRange: NSRange
    private let line: NSString

    private static let delimiterLength = 2
    private static let dollar = UInt16(UInt8(ascii: "$"))

    init(text: NSString, cursor: Int, mathCodeLanguages: Set<String>, blockCheckpoint: @escaping (Int) -> MarkdownBlockCheckpoint) {
        self.text = text
        self.cursor = cursor
        self.mathCodeLanguages = mathCodeLanguages
        self.blockCheckpoint = blockCheckpoint
        lineRange = text.lineRange(for: NSRange(location: cursor, length: 0))
        line = text.substring(with: lineRange) as NSString
    }

    private var cursorInLine: Int { cursor - lineRange.location }

    func regionAndFormula() -> (Region, Formula?) {
        let checkpoint = blockCheckpoint(lineRange.location)
        switch MarkdownStyleScanner.blockContext(ofLineAt: checkpoint, in: text) {
        case .frontmatter: return (.none, nil)
        case .fencedCode: return code(checkpoint)
        case .mathBlock: return formulaOfOpenBlock()
        case .normal: return formulaOfLine(startingAt: 0)
        }
    }

    // MARK: Code blocks

    private func code(_ checkpoint: MarkdownBlockCheckpoint) -> (Region, Formula?) {
        guard let block = checkpoint.state.fencedCodeBlock else { return (.codeBlock(language: ""), nil) }
        // On the closing fence the code is over.
        guard block.contains(cursor, in: text) else { return (.none, nil) }
        guard mathCodeLanguages.contains(block.language) else { return (.codeBlock(language: block.language), nil) }
        var codeRange = block.codeRange(in: text)
        let openingFence = text.lineRange(for: NSRange(location: max(0, codeRange.location - 1), length: 0))
        let closingFence = text.lineRange(for: NSRange(location: NSMaxRange(codeRange), length: 0))
        if codeRange.length > 0, isLineFeed(at: NSMaxRange(codeRange) - 1), cursor < NSMaxRange(codeRange) { codeRange.length -= 1 }
        var wholeRange = NSUnionRange(openingFence, closingFence)
        if NSMaxRange(wholeRange) > NSMaxRange(codeRange), isLineFeed(at: NSMaxRange(wholeRange) - 1) { wholeRange.length -= 1 }
        return (.mathCodeBlock, Formula(range: wholeRange, latexRange: codeRange))
    }

    private func isLineFeed(at location: Int) -> Bool { text.character(at: location) == UInt16(UInt8(ascii: "\n")) }

    // MARK: Display math

    /// The line begins inside a `$$` block opened on an earlier line.
    private func formulaOfOpenBlock() -> (Region, Formula?) {
        guard let opening = openingDelimiter() else { return (.displayMath, Formula(range: lineRange, latexRange: lineRange)) }
        let closing = closingDelimiter(from: lineRange.location)
        // After the closing `$$` the line is ordinary text again.
        if let closing, NSLocationInRange(closing, lineRange), cursor > closing {
            return formulaOfLine(startingAt: closing + Self.delimiterLength - lineRange.location)
        }
        return displayMath(opening: opening, closing: closing)
    }

    private func displayMath(opening: Int, closing: Int?) -> (Region, Formula?) {
        let start = opening + Self.delimiterLength, end = max(start, closing ?? text.length)
        let wholeEnd = closing.map { closing in closing + Self.delimiterLength } ?? text.length
        return (.displayMath, Formula(range: NSRange(location: opening, length: wholeEnd - opening), latexRange: NSRange(location: start, length: end - start)))
    }

    /// The `$$` that opened the block: the last one of the nearest line above with an odd number of them.
    private func openingDelimiter() -> Int? {
        var searchEnd = lineRange.location
        while searchEnd > 0 {
            let found = text.range(of: "$$", options: [.literal, .backwards], range: NSRange(location: 0, length: searchEnd))
            guard found.location != NSNotFound else { return nil }
            let candidate = text.lineRange(for: NSRange(location: found.location, length: 0))
            let offsets = DisplayMathLines.delimiterOffsets(in: text.substring(with: candidate), skippingCodeSpans: true)
            if offsets.count % 2 == 1, let last = offsets.last { return candidate.location + last }
            searchEnd = candidate.location
        }
        return nil
    }

    /// The `$$` that ends a block open at `start`, a line's start.
    private func closingDelimiter(from start: Int) -> Int? {
        var searchStart = start
        while searchStart < text.length {
            let found = text.range(of: "$$", options: .literal, range: NSRange(location: searchStart, length: text.length - searchStart))
            guard found.location != NSNotFound else { return nil }
            let candidate = text.lineRange(for: NSRange(location: found.location, length: 0))
            let candidateLine = text.substring(with: candidate)
            if DisplayMathLines.closesOpenBlock(candidateLine), let offset = DisplayMathLines.closingDelimiterOffset(in: candidateLine) {
                return candidate.location + offset
            }
            searchStart = NSMaxRange(candidate)
        }
        return nil
    }

    // MARK: Formulas in a line of text

    private func formulaOfLine(startingAt start: Int) -> (Region, Formula?) {
        let hasDollar = line.range(of: "$", options: .literal).location != NSNotFound
        let codeSpans = line.range(of: "`", options: .literal).location == NSNotFound
            ? [] : MarkdownCodeRanges.codeSpans(in: line, range: NSRange(location: start, length: line.length - start)).map(\.range)
        if codeSpans.contains(where: { span in cursorInLine > span.location && cursorInLine < NSMaxRange(span) }) { return (.inlineCode, nil) }
        guard hasDollar else { return paragraphFormula() ?? (.text, nil) }

        let isAfterClosedBlock = start > 0
        let delimiters = DisplayMathLines.delimiterOffsets(in: line as String, skippingCodeSpans: true).filter { offset in offset >= start }
        // Between two dollar signs with nothing else is an empty inline formula, whatever they become.
        if delimiters.contains(cursorInLine - 1), !closesFormula(at: cursorInLine - 1) { return (.inlineMath, emptyFormula(around: cursor)) }
        for pairStart in stride(from: 0, to: delimiters.count - 1, by: 2) where cursorInLine >= delimiters[pairStart] + Self.delimiterLength
            && cursorInLine <= delimiters[pairStart + 1] {
            return displayMath(opening: lineRange.location + delimiters[pairStart], closing: lineRange.location + delimiters[pairStart + 1])
        }
        if delimiters.count % 2 == 1, let last = delimiters.last, cursorInLine >= last + Self.delimiterLength,
           opensBlock(at: last, isAfterClosedBlock: isAfterClosedBlock) {
            return displayMath(opening: lineRange.location + last, closing: closingDelimiter(from: NSMaxRange(lineRange)))
        }
        if let formula = inlineFormula(from: start, codeSpans: codeSpans) { return (.inlineMath, formula) }
        return paragraphFormula() ?? (.text, nil)
    }

    /// Whether the `$` at `offset` ends a formula before it, as the first `$` of `$$` does in `$a$$`.
    private func closesFormula(at offset: Int) -> Bool {
        let before = line.substring(to: offset + 1)
        let formulas = MarkdownInlineMathSyntax.formulas(in: before, range: NSRange(location: 0, length: offset + 1))
        return formulas.last.map { formula in NSMaxRange(formula.range) } == offset + 1
    }

    private func emptyFormula(around cursor: Int) -> Formula {
        Formula(range: NSRange(location: cursor - 1, length: Self.delimiterLength), latexRange: NSRange(location: cursor, length: 0))
    }

    /// Whether an unpaired `$$` starts display math: at a line's start always, after other
    /// text only when its paragraph closes it.
    private func opensBlock(at offset: Int, isAfterClosedBlock: Bool) -> Bool {
        let textBefore = line.substring(to: offset)
        if !isAfterClosedBlock, textBefore.allSatisfy({ character in character == ">" || character == " " || character == "\t" }) { return true }
        let paragraph = [line as String] + linesOfParagraph(after: NSMaxRange(lineRange))
        return DisplayMathLines(paragraph).opening(at: 0) != nil
    }

    private static let maximumParagraphLines = 64

    private func linesOfParagraph(after start: Int) -> [String] {
        var lines: [String] = [], position = start
        while position < text.length, lines.count < Self.maximumParagraphLines {
            let range = text.lineRange(for: NSRange(location: position, length: 0))
            let line = text.substring(with: range)
            lines.append(line)
            if line.allSatisfy(\.isWhitespace) { break }
            position = NSMaxRange(range)
        }
        return lines
    }

    /// Display math opened after other text on an earlier line of the paragraph, which the
    /// block scanner does not follow.
    private func paragraphFormula() -> (Region, Formula?)? {
        var opening: Int?, position = lineRange.location, lineCount = 0
        while position > 0, lineCount < Self.maximumParagraphLines {
            let range = text.lineRange(for: NSRange(location: position - 1, length: 0))
            let earlierLine = text.substring(with: range)
            if earlierLine.allSatisfy(\.isWhitespace) { return nil }
            let offsets = DisplayMathLines.delimiterOffsets(in: earlierLine, skippingCodeSpans: true)
            if offsets.count % 2 == 1, let last = offsets.last {
                let paragraph = [earlierLine] + linesOfParagraph(after: NSMaxRange(range))
                guard let found = DisplayMathLines(paragraph).opening(at: 0), !found.isAtLineStart else { return nil }
                opening = range.location + last
                break
            }
            position = range.location
            lineCount += 1
        }
        guard let opening, let closing = closingDelimiter(from: NSMaxRange(text.lineRange(for: NSRange(location: opening, length: 0)))),
              cursor <= closing else { return nil }
        return displayMath(opening: opening, closing: closing)
    }

    /// The `$…$` that holds the cursor. White space just typed at the cursor would end the
    /// formula by Markdown's rule (`$x $` is text), so it is read as a letter: the formula is
    /// still being written.
    private func inlineFormula(from start: Int, codeSpans: [NSRange]) -> Formula? {
        let readLine = NSMutableString(string: line)
        for location in [cursorInLine - 1, cursorInLine] {
            var position = location
            while position >= start, position < readLine.length, isSpaceOrTab(readLine.character(at: position)) {
                readLine.replaceCharacters(in: NSRange(location: position, length: 1), with: "x")
                position += location < cursorInLine ? -1 : 1
            }
        }
        let formulas = MarkdownInlineMathSyntax.formulas(in: readLine as String, range: NSRange(location: start, length: readLine.length - start))
        guard let formula = formulas.first(where: { formula in cursorInLine >= formula.latexRange.location && cursorInLine <= NSMaxRange(formula.latexRange) }),
              !codeSpans.contains(where: { span in NSLocationInRange(formula.range.location, span) }) else { return nil }
        return Formula(range: offset(formula.range), latexRange: offset(withoutEmptyGroups(formula.latexRange)))
    }

    private func isSpaceOrTab(_ unit: UInt16) -> Bool { unit == 0x20 || unit == 0x09 }

    private func offset(_ range: NSRange) -> NSRange { NSRange(location: range.location + lineRange.location, length: range.length) }

    /// `${}x{}$` is how LaTeX Suite writes a formula that may end in a space: its `{}` belong to the dollar signs.
    private func withoutEmptyGroups(_ latexRange: NSRange) -> NSRange {
        let group = "{}" as NSString
        let trimmed = NSRange(location: latexRange.location + group.length, length: latexRange.length - 2 * group.length)
        guard trimmed.length >= 0, line.substring(with: latexRange).hasPrefix(group as String), line.substring(with: latexRange).hasSuffix(group as String),
              cursorInLine >= trimmed.location, cursorInLine <= NSMaxRange(trimmed) else { return latexRange }
        return trimmed
    }
}
