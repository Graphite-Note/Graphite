/**
 * File: NoteFormulaDefinitions.swift
 * ----------------------------------
 * Layer: Core
 * Description: What the formulas of a note define for the formulas after them, gathered in the order they are
 *              written, and the reading of one formula after another that uses it.
 *
 * Authors: Bahey Shalash
 * Version: 0.0
 * Date: 24/12/2026
 */

import Foundation

/// Reads the formulas of a note one after another, each with the macros defined by those before it. A note has its own: a
/// definition ends with its note, where Obsidian's goes on to every note opened after it.
package struct FormulaDefinitionReading: Equatable, Sendable {
    /// What a formula is drawn from.
    enum Reading: Equatable {
        /// The formula itself: it uses nothing of the formulas before it, or cannot be read with it.
        case asWritten
        /// This LaTeX, with what the names of earlier formulas stand for in place of them.
        case expanded(String)
        /// It holds only definitions, or names that stand for nothing.
        case nothing

        var expandedLatex: String? {
            guard case .expanded(let latex) = self else { return nil }
            return latex
        }
    }

    /// What the formulas read so far define.
    package fileprivate(set) var macros: LaTeXMacros
    /// Whether a formula of nothing but definitions stays as its source, as in the editor, where it has to be found again.
    private let showsDefinitions: Bool

    package init(macros: LaTeXMacros = .none, showsDefinitions: Bool = false) {
        self.macros = macros
        self.showsDefinitions = showsDefinitions
    }

    /// The readings with which each of `blocks` is read when they stand one after another.
    package func readings(beforeEachOf blocks: [NotePreviewBlock]) -> [FormulaDefinitionReading] {
        var reading = self
        return blocks.map { block in
            defer { reading.readDefinitions(of: block) }
            return reading
        }
    }

    /// The reading after all the formulas of `markdown`.
    package func reading(after markdown: String) -> FormulaDefinitionReading {
        var reading = self
        if LaTeXMacroExpansion.definesMacros(in: markdown) {
            reading.macros.take(NoteFormulaDefinitions(noteText: markdown as NSString, following: macros).macros(before: .max))
        }
        return reading
    }

    private mutating func readDefinitions(of block: NotePreviewBlock) {
        switch block {
        case .markdown(let markdown), .displayMath(let markdown): self = reading(after: markdown)
        case .heading(_, let text, _): self = reading(after: text)
        case .callout(_, let title, _, let body):
            self = reading(after: title)
            for bodyBlock in body { readDefinitions(of: bodyBlock) }
        case .embed, .baseDefinition, .pluginCodeBlock, .mermaidDiagram, .webFrame, .pictureRow: break
        }
    }

    mutating func read(_ latex: String) -> Reading {
        let usesEarlierMacros = macros.areUsed(in: latex), definesMacros = LaTeXMacroExpansion.definesMacros(in: latex)
        guard usesEarlierMacros || definesMacros else { return .asWritten }
        let outcome = LaTeXMacroExpansion.outcome(of: latex, with: macros)
        macros.take(outcome.defined)
        guard let expandedLatex = outcome.latex else { return .asWritten }
        if expandedLatex.allSatisfy(\.isWhitespace) { return showsDefinitions ? .asWritten : .nothing }
        return usesEarlierMacros ? .expanded(expandedLatex) : .asWritten
    }

    /// Whether `latex` has equation numbers, read here without taking in what it defines.
    func numbersEquation(_ latex: String) -> Bool {
        LaTeXCompatibility.numberedEquation(LaTeXMacroExpansion.expanding(latex, with: macros)) != nil
    }
}

/// The formulas of a note that define macros, environments and colors, where they are, and what each name stands for at any
/// place of the note: what the last formula before that place gave it.
package struct NoteFormulaDefinitions: Equatable, Sendable {
    /// A formula with definitions, from its opening dollars to its closing ones.
    private struct Formula: Equatable, Sendable {
        var range: NSRange
        let defined: LaTeXMacros
    }

    /// In the order of the note.
    private var formulas: [Formula] = []
    /// The formulas that define each name, by their places in `formulas`.
    private var formulaIndices: [LaTeXMacros.Name: [Int]] = [:]

    package static let none = NoteFormulaDefinitions()

    private init() {}

    package var isEmpty: Bool { formulas.isEmpty }

    // MARK: Gathering

    /// Reads all of `noteText`: only for a note that may have definitions, and not at every key (`mayDefine(in:range:)`).
    /// - Parameter macros: What is known before the text, which `\let` and `\providecommand` ask for.
    package init(noteText: NSString, following macros: LaTeXMacros = .none) {
        let wholeText = NSRange(location: 0, length: noteText.length)
        guard Self.mayDefine(in: noteText, range: wholeText) else { return }
        // Nothing in a comment is read, as in the reading view, and every offset stays where it is.
        let text = LivePreviewBlockScanner.commentsBlankedOut(of: noteText, commentRanges: ObsidianComments.rangesHidingLivePreviewBlocks(inNoteText: noteText))
        let bodyLocation = FrontmatterLocator.length(in: noteText)
        let lines = text.substring(from: bodyLocation).components(separatedBy: "\n")
        let mathLines = DisplayMathLines(lines)
        var reading = FormulaDefinitionReading(macros: macros)
        var fenceTracker = CodeFenceTracker()
        var lineIndex = 0
        var lineLocation = bodyLocation
        while lineIndex < lines.count {
            let line = lines[lineIndex], location = lineLocation
            lineLocation += line.utf16.count + 1
            if fenceTracker.isCodeLine(quotedLine: line) {
                lineIndex += 1
                continue
            }
            guard let opening = mathLines.opening(at: lineIndex) else {
                readInlineFormulas(of: line, at: location, with: &reading)
                lineIndex += 1
                continue
            }
            let formula = ReadingMathPreparation.DisplayFormula(opening: opening, in: lines)
            readInlineFormulas(of: formula.leadingText, at: location, with: &reading)
            for followingLine in lines[(lineIndex + 1)..<(opening.lastLineIndex + 1)] { lineLocation += followingLine.utf16.count + 1 }
            let formulaLocation = location + opening.delimiterOffset
            let trailingLocation = lineLocation - 1 - formula.trailingText.utf16.count
            read(formula.latex, range: NSRange(location: formulaLocation, length: trailingLocation - formulaLocation), with: &reading)
            readInlineFormulas(of: formula.trailingText, at: trailingLocation, with: &reading)
            lineIndex = opening.lastLineIndex + 1
        }
    }

    private mutating func readInlineFormulas(of line: String, at location: Int, with reading: inout FormulaDefinitionReading) {
        guard LaTeXMacroExpansion.definesMacros(in: line) else { return }
        let source = line as NSString
        let codeRanges = MarkdownCodeRanges.codeSpans(in: source, range: NSRange(location: 0, length: source.length)).map(\.range)
        for span in ReadingMathPreparation.mathSpans(in: line, codeRanges: codeRanges) {
            read(source.substring(with: span.contentRange), range: NSRange(location: location + span.range.location, length: span.range.length), with: &reading)
        }
    }

    private mutating func read(_ latex: String, range: NSRange, with reading: inout FormulaDefinitionReading) {
        // A formula without definitions changes nothing for those after it.
        guard LaTeXMacroExpansion.definesMacros(in: latex) else { return }
        let defined = reading.readDefinitions(of: latex)
        guard !defined.isEmpty else { return }
        for name in defined.names { formulaIndices[name, default: []].append(formulas.count) }
        formulas.append(Formula(range: range, defined: defined))
    }

    /// Whether `range` of `text` holds a command that defines something, in a formula or not: a fast look at its characters.
    package static func mayDefine(in text: NSString, range: NSRange) -> Bool {
        let backslash = unichar(UInt8(ascii: "\\")), initials = LaTeXMacroExpansion.definitionCommandInitials.map(unichar.init)
        var characters = [unichar](repeating: 0, count: min(4096, range.length))
        var location = range.location
        while location < NSMaxRange(range) {
            let count = min(characters.count, NSMaxRange(range) - location)
            text.getCharacters(&characters, range: NSRange(location: location, length: count))
            for offset in 0..<count where characters[offset] == backslash {
                let commandLocation = location + offset
                guard commandLocation + 1 < text.length, initials.contains(text.character(at: commandLocation + 1)) else { continue }
                let commandLength = min(LaTeXMacroExpansion.longestDefinitionCommandLength + 1, text.length - commandLocation)
                if LaTeXMacroExpansion.definesMacros(in: text.substring(with: NSRange(location: commandLocation, length: commandLength))) { return true }
            }
            location += count
        }
        return false
    }

    // MARK: What a place of the note knows

    /// What the names `text` uses stand for at `location`, with those that stand in what they stand for: nothing for a formula
    /// that uses none, so that it is the same before and after a change of the others.
    package func macros(neededBy text: String, before location: Int) -> LaTeXMacros {
        guard !isEmpty else { return .none }
        return LaTeXMacros.neededMacros(by: [text]) { name in definition(of: name, before: location) }
    }

    /// Everything defined before `location`.
    package func macros(before location: Int) -> LaTeXMacros {
        formulas.prefix { formula in formula.range.location < location }.reduce(into: LaTeXMacros.none) { macros, formula in macros.take(formula.defined) }
    }

    private func definition(of name: LaTeXMacros.Name, before location: Int) -> LaTeXMacros.Definition? {
        guard let indices = formulaIndices[name] else { return nil }
        // The first formula at or after `location`: the one before it was the last to define the name.
        var lowerBound = 0, upperBound = indices.count
        while lowerBound < upperBound {
            let middle = (lowerBound + upperBound) / 2
            if formulas[indices[middle]].range.location < location { lowerBound = middle + 1 } else { upperBound = middle }
        }
        return lowerBound > 0 ? formulas[indices[lowerBound - 1]].defined[name] : nil
    }

    // MARK: While the note is edited

    /// Moves the formulas past an edit that left what they define as it is.
    package mutating func moveRanges(_ movedRange: (NSRange) -> NSRange) {
        for formulaIndex in formulas.indices { formulas[formulaIndex].range = movedRange(formulas[formulaIndex].range) }
    }

    /// Whether `range`, or the cursor there, is in a formula with definitions or right at its dollars.
    package func touchesFormula(in range: NSRange) -> Bool {
        formulas.contains { formula in formula.range.location <= NSMaxRange(range) && range.location <= NSMaxRange(formula.range) }
    }

    /// The lines of `text` that use a name which stands for something else than with `earlierDefinitions`, directly or through
    /// what another name stands for.
    package func lines(of text: NSString, changedSince earlierDefinitions: NoteFormulaDefinitions) -> [NSRange] {
        var changedNames = Set(formulaIndices.keys).union(earlierDefinitions.formulaIndices.keys).filter { name in
            !hasSameDefinitions(of: name, as: earlierDefinitions)
        }
        guard !changedNames.isEmpty else { return [] }
        var nameCount = 0
        while nameCount != changedNames.count {
            nameCount = changedNames.count
            for formula in formulas + earlierDefinitions.formulas { changedNames.formUnion(formula.defined.namesUsing(changedNames)) }
        }
        var lines: [NSRange] = []
        var searchLocation = 0
        while true {
            let backslash = text.range(of: "\\", options: .literal, range: NSRange(location: searchLocation, length: text.length - searchLocation))
            guard backslash.location != NSNotFound else { return lines }
            let line = text.lineRange(for: backslash)
            if LaTeXMacros.firstName(in: text.substring(with: line), where: changedNames.contains) != nil { lines.append(line) }
            searchLocation = NSMaxRange(line)
        }
    }

    private func hasSameDefinitions(of name: LaTeXMacros.Name, as other: NoteFormulaDefinitions) -> Bool {
        let indices = formulaIndices[name] ?? [], otherIndices = other.formulaIndices[name] ?? []
        guard indices.count == otherIndices.count else { return false }
        return zip(indices, otherIndices).allSatisfy { index, otherIndex in
            let formula = formulas[index], otherFormula = other.formulas[otherIndex]
            return formula.range.location == otherFormula.range.location && formula.defined[name] == otherFormula.defined[name]
        }
    }
}

extension FormulaDefinitionReading {
    /// Takes in what `latex` defines, and gives that alone.
    fileprivate mutating func readDefinitions(of latex: String) -> LaTeXMacros {
        let defined = LaTeXMacroExpansion.outcome(of: latex, with: macros).defined
        macros.take(defined)
        return defined
    }
}
