/**
 * File: MathSnippetEditingHelpers.swift
 * -------------------------------------
 * Layer: Core
 * Description: LaTeX Suite's helpers inside a formula: fractions from `/`, matrix keys, Tab out of brackets, and Backspace in an empty formula.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// The helpers that work on the formula around the cursor. Each returns nil when the key is
/// not theirs, and the key then does what it always does.
struct MathSnippetEditingHelpers {
    let text: NSString
    let selection: NSRange
    let place: MathSnippetPlace
    let rules: MathSnippetRules

    /// A replacement of part of the text, with its tabstops still in the replacement's units.
    struct Change: Equatable {
        let range: NSRange
        var replacement: MathSnippetReplacement
    }

    private var cursor: Int { NSMaxRange(selection) }

    // MARK: Fractions

    private static let greekLetters: Set<String> = [
        "alpha", "beta", "gamma", "Gamma", "delta", "Delta", "epsilon", "varepsilon", "zeta", "eta", "theta", "Theta", "iota", "kappa",
        "lambda", "Lambda", "mu", "nu", "omicron", "xi", "Xi", "pi", "Pi", "rho", "sigma", "Sigma", "tau", "upsilon", "Upsilon",
        "varphi", "phi", "Phi", "chi", "psi", "Psi", "omega", "Omega"
    ]
    private static let space = UInt16(UInt8(ascii: " "))
    private static let openingByClosing: [UInt16: UInt16] = [UInt16(UInt8(ascii: ")")): UInt16(UInt8(ascii: "(")),
                                                             UInt16(UInt8(ascii: "]")): UInt16(UInt8(ascii: "[")),
                                                             UInt16(UInt8(ascii: "}")): UInt16(UInt8(ascii: "{"))]

    /// The term before the cursor, or the selection, as the numerator of a fraction.
    func fraction(_ fractions: MathSnippetRules.Fractions) -> Change? {
        guard place.isStrictlyMath, let formulaRange = place.formulaRange, cursor >= formulaRange.location, place.holdsAll(of: selection),
              !isInExcludedEnvironment(fractions, formulaRange: formulaRange) else { return nil }
        let start: Int
        if selection.length > 0 {
            start = selection.location
        } else {
            let before = Array(text.substring(with: NSRange(location: formulaRange.location, length: cursor - formulaRange.location)).utf16)
            guard let termStart = Self.termStart(in: before, breakingCharacters: fractions.breakingCharacters) else { return nil }
            start = formulaRange.location + termStart
        }
        guard start < cursor else { return nil }
        let range = NSRange(location: start, length: cursor - start)
        let numerator = Self.withoutOuterParentheses(text.substring(with: range))
        let nodes: [MathSnippetNode] = [.text(fractions.command + "{"), numerator.isEmpty ? .tabstop(index: 0, text: "") : .text(numerator), .text("}{"),
                                        .tabstop(index: 1, text: ""), .text("}"), .tabstop(index: 2, text: "")]
        return Change(range: range, replacement: MathSnippetReplacement(nodes: nodes, captures: MathSnippetCaptures()))
    }

    /// Where the term that ends `units` starts: after the last space, sign or opening
    /// bracket, a closed pair of brackets counting as part of the term, and the space after
    /// a Greek letter too, as in `\alpha x`.
    private static func termStart(in units: [UInt16], breakingCharacters: Set<UInt16>) -> Int? {
        var position = units.count - 1
        while position >= 0 {
            let unit = units[position]
            if let opening = openingByClosing[unit] {
                guard let start = matchingOpening(of: unit, opening: opening, at: position, in: units) else { return nil }
                position = start
            } else if breakingCharacters.contains(unit), !(unit == space && followsGreekLetter(position, in: units)) {
                return position + 1
            }
            position -= 1
        }
        return 0
    }

    private static func followsGreekLetter(_ position: Int, in units: [UInt16]) -> Bool {
        guard position + 1 < units.count, units[position + 1] != space else { return false }
        // The longest names first, so `\varepsilon` is found as itself; any that ends here will do.
        return (2...10).contains { length in
            position >= length && greekLetters.contains(String(decoding: units[(position - length)..<position], as: UTF16.self))
        }
    }

    private static func matchingOpening(of closing: UInt16, opening: UInt16, at position: Int, in units: [UInt16]) -> Int? {
        var level = 0
        for index in stride(from: position, through: 0, by: -1) {
            if units[index] == closing { level += 1 } else if units[index] == opening { level -= 1 }
            if level == 0 { return index }
        }
        return nil
    }

    private static func withoutOuterParentheses(_ numerator: String) -> String {
        guard numerator.hasPrefix("("), numerator.hasSuffix(")") else { return numerator }
        var level = 0
        for (offset, character) in numerator.enumerated() {
            if character == "(" { level += 1 } else if character == ")" { level -= 1 }
            if level == 0, offset < numerator.count - 1 { return numerator }
        }
        return level == 0 ? String(numerator.dropFirst().dropLast()) : numerator
    }

    /// Whether the cursor is between an excluded environment's two texts, such as `^{` and `}`.
    private func isInExcludedEnvironment(_ fractions: MathSnippetRules.Fractions, formulaRange: NSRange) -> Bool {
        var units = Array(text.substring(with: formulaRange).utf16)[...]
        var position = cursor - formulaRange.location
        // Math inside the formula's text is a formula of its own.
        if let nested = place.enclosures.first(where: { enclosure in enclosure.kind == .math }) {
            units = units[nested.innerRange.clamped(to: units.startIndex..<units.endIndex)]
            position -= nested.innerRange.lowerBound
        }
        let searched = Array(units)
        return fractions.excludedEnvironments.contains { environment in Self.isPosition(position, inside: environment, in: searched) }
    }

    private static func isPosition(_ position: Int, inside environment: MathSnippetRules.ExcludedEnvironment, in units: [UInt16]) -> Bool {
        let opening = Array(environment.opening.utf16), closing = Array(environment.closing.utf16)
        // `}` also ends every other group, so the opening `{` is counted, not the whole `^{`.
        let sharesBracket = closing.count == 1 && opening.last.map { last in openingByClosing[closing[0]] == last } ?? false
        let counted = sharesBracket ? Array(opening.suffix(1)) : opening
        func isAt(_ offset: Int, _ searched: [UInt16]) -> Bool {
            offset + searched.count <= units.count && units[offset..<(offset + searched.count)].elementsEqual(searched)
        }
        for start in stride(from: position - 1, through: 0, by: -1) where isAt(start, opening) && position >= start + opening.count {
            var level = 0, offset = start + opening.count - counted.count, end: Int?
            while offset < units.count {
                if isAt(offset, counted) { level += 1 } else if isAt(offset, closing) { level -= 1 }
                if level == 0 { end = offset; break }
                offset += 1
            }
            guard let end else { return false }
            if end >= position { return true }
        }
        return false
    }

    // MARK: Matrices

    /// The environment or macro around the cursor, when it is one the matrix keys work in.
    private func matrix(_ matrices: MathSnippetRules.Matrices) -> LaTeXEnclosure? {
        guard place.isStrictlyMath, let enclosure = place.enclosures.first else { return nil }
        switch enclosure.kind {
        case .environment(let name): return matrices.environments.contains(name) ? enclosure : nil
        case .argument(let command, _): return matrices.macros.contains(command) ? enclosure : nil
        case .math: return nil
        }
    }

    private func isMultiline(_ range: NSRange) -> Bool { text.rangeOfCharacter(from: .newlines, range: range).location != NSNotFound }

    private func textRange(_ range: Range<Int>) -> NSRange {
        let start = (place.formulaRange?.location ?? 0) + range.lowerBound
        return NSRange(location: start, length: max(0, min(range.count, text.length - start)))
    }

    private static let addedCellsPattern = MathSnippetEditingHelpersPattern.addedCells.compiled()
    private static let environmentEndPattern = MathSnippetEditingHelpersPattern.environmentEnd.compiled()

    /// Tab in a matrix: past a bracket the cursor is in, or on to a new cell.
    func matrixCell(_ matrices: MathSnippetRules.Matrices, tabout: MathSnippetRules.Tabout?) -> MathSnippetResponse.Outcome? {
        guard matrix(matrices) != nil else { return nil }
        if let tabout, tabout.key == matrices.cellKey, let end = endOfEnclosingBracket(closingSymbols: tabout.closingSymbols) {
            return .select(NSRange(location: end, length: 0))
        }
        guard selection.length == 0 else { return nil }
        return .change(Change(range: selection, replacement: MathSnippetReplacement(text: " & ")))
    }

    /// Return in a matrix: a new row, with the `&` signs this one starts with.
    func matrixRow(_ matrices: MathSnippetRules.Matrices) -> MathSnippetResponse.Outcome? {
        guard selection.length == 0, let matrix = matrix(matrices) else { return nil }
        let line = lineText(at: cursor).drop { character in character == ">" || character == " " }
        let searched = String(line) as NSString
        var cells = ""
        if let match = Self.addedCellsPattern.firstMatch(in: searched as String, range: NSRange(location: 0, length: searched.length)) {
            cells = String(searched.substring(with: match.range(at: 1)).drop(while: \.isWhitespace))
        }
        let row = isMultiline(textRange(matrix.outerRange)) ? " \\\\\n" + cells : " \\\\  " + cells
        return .change(Change(range: selection, replacement: MathSnippetReplacement(text: row)))
    }

    /// Shift-Return in a matrix: to the end of the next row, or out of the matrix.
    func matrixExit(_ matrices: MathSnippetRules.Matrices) -> MathSnippetResponse.Outcome? {
        guard let matrix = matrix(matrices) else { return nil }
        let outerRange = textRange(matrix.outerRange)
        guard isMultiline(outerRange) else { return .select(NSRange(location: NSMaxRange(outerRange), length: 0)) }
        let nextLineStart = NSMaxRange(text.lineRange(for: NSRange(location: cursor, length: 0)))
        let nextLine = contentsRange(ofLineAt: nextLineStart)
        var end = NSMaxRange(nextLine)
        if let match = Self.environmentEndPattern.firstMatch(in: text as String, range: nextLine),
           matrices.environments.contains(text.substring(with: match.range(at: 1))) { end = NSMaxRange(match.range) }
        return .select(NSRange(location: end, length: 0))
    }

    private func contentsRange(ofLineAt location: Int) -> NSRange {
        var start = 0, contentsEnd = 0
        text.getLineStart(&start, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: min(location, text.length), length: 0))
        return NSRange(location: start, length: contentsEnd - start)
    }

    private func lineText(at location: Int) -> String { text.substring(with: contentsRange(ofLineAt: location)) }

    // MARK: Tab out

    private static let leftCommands: Set<String> = ["\\left", "\\bigl", "\\Bigl", "\\biggl", "\\Biggl"]
    private static let rightCommands: Set<String> = ["\\right", "\\bigr", "\\Bigr", "\\biggr", "\\Biggr"]
    private static let delimiters: Set<String> = [
        "(", ")", "[", "]", "\\lbrack", "\\rbrack", "\\{", "\\}", "\\lbrace", "\\rbrace", "<", ">", "\\langle", "\\rangle", "\\lt", "\\gt",
        "|", "\\vert", "\\lvert", "\\rvert", "\\|", "\\Vert", "\\lVert", "\\rVert", "\\lfloor", "\\rfloor", "\\lceil", "\\rceil",
        "\\ulcorner", "\\urcorner", "/", "\\\\", "\\backslash", "\\uparrow", "\\downarrow", "\\Uparrow", "\\Downarrow", "."
    ]
    private static let closingByOpening = [
        "(": ")", "[": "]", "{": "}", "\\lbrack": "\\rbrack", "\\lbrace": "\\rbrace", "\\langle": "\\rangle", "\\lvert": "\\rvert",
        "\\lVert": "\\rVert", "\\lfloor": "\\rfloor", "\\lceil": "\\rceil", "\\ulcorner": "\\urcorner", "<": ">"
    ]

    /// The end of the first bracket after the cursor, on its line, that was opened before it.
    private func endOfEnclosingBracket(closingSymbols: Set<String>) -> Int? {
        let line = contentsRange(ofLineAt: cursor)
        let formula = LaTeXFormula(text.substring(with: NSRange(location: cursor, length: max(0, NSMaxRange(line) - cursor))))
        let closing = Set(Self.closingByOpening.values).intersection(closingSymbols)
        let opening = Set(Self.closingByOpening.filter { pair in closing.contains(pair.value) }.keys)
        var level = 0
        for token in formula.tokens {
            let written = formula.text(token.range)
            if closing.contains(written) {
                if level == 0 { return cursor + token.range.upperBound }
                level -= 1
            } else if opening.contains(written) {
                level += 1
            }
        }
        return nil
    }

    /// Past the next closing bracket, or out of the formula from its end.
    func tabout(_ tabout: MathSnippetRules.Tabout) -> MathSnippetResponse.Outcome? {
        guard selection.length == 0, let formulaRange = place.formulaRange, let wholeRange = place.wholeRange,
              NSMaxRange(wholeRange) > cursor else { return nil }
        let formula = LaTeXFormula(text.substring(with: formulaRange))
        let position = cursor - formulaRange.location
        let tokens = formula.tokens
        if let start = tokens.firstIndex(where: { token in token.range.upperBound > position }) {
            for index in start..<tokens.count where isStop(tokens, at: index, in: formula, closingSymbols: tabout.closingSymbols) {
                return .select(NSRange(location: formulaRange.location + tokens[index].range.upperBound, length: 0))
            }
        }
        let remaining = text.substring(with: NSRange(location: cursor, length: max(0, NSMaxRange(formulaRange) - cursor)))
        let isAtEnd = remaining.allSatisfy { character in character.isWhitespace || character == ">" }
        guard isAtEnd || !tabout.leavesOnlyAtEnd else { return nil }
        guard isMultiline(wholeRange) else { return .select(NSRange(location: NSMaxRange(wholeRange), length: 0)) }
        return exitFromBlock(wholeRange)
    }

    private func isStop(_ tokens: [LaTeXToken], at index: Int, in formula: LaTeXFormula, closingSymbols: Set<String>) -> Bool {
        let written = formula.text(tokens[index].range)
        if index > 0, Self.delimiters.contains(written) {
            let previous = formula.text(tokens[index - 1].range)
            if Self.rightCommands.contains(previous) { return true }
            if Self.leftCommands.contains(previous) { return false }
        }
        if closingSymbols.contains(written) { return true }
        // A `\right` still without its delimiter is where typing goes on.
        return Self.rightCommands.contains(written) && !(index + 1 < tokens.count && Self.delimiters.contains(formula.text(tokens[index + 1].range)))
    }

    /// To the line after a display formula, made when there is none, leaving no white space
    /// at the end of the line the cursor was on.
    private func exitFromBlock(_ wholeRange: NSRange) -> MathSnippetResponse.Outcome {
        let lastLine = contentsRange(ofLineAt: NSMaxRange(wholeRange))
        let firstLine = lineText(at: wholeRange.location)
        let lineStart = String(firstLine.prefix { character in character == ">" || character == " " || character == "\t" })
        let lineAfterStart = NSMaxRange(text.lineRange(for: NSRange(location: lastLine.location, length: lastLine.length)))
        var changeEnd = NSMaxRange(lastLine), added = "", cursorAfter: Int
        if lineAfterStart == NSMaxRange(lastLine) {
            added = MarkdownEditing.lineBreakForNewLine(at: lastLine.location, in: text) + lineStart
            cursorAfter = NSMaxRange(lastLine) + (added as NSString).length
        } else {
            let lineAfter = contentsRange(ofLineAt: lineAfterStart)
            if text.substring(with: lineAfter).allSatisfy({ character in character.isWhitespace || character == ">" }) {
                added = text.substring(with: NSRange(location: NSMaxRange(lastLine), length: lineAfterStart - NSMaxRange(lastLine))) + lineStart
                changeEnd = NSMaxRange(lineAfter)
                cursorAfter = lineAfterStart + (lineStart as NSString).length
            } else {
                cursorAfter = lineAfterStart
            }
        }
        let cursorLine = contentsRange(ofLineAt: cursor)
        var contentEnd = NSMaxRange(cursorLine)
        while contentEnd > cursorLine.location, isSpaceOrTab(text.character(at: contentEnd - 1)) { contentEnd -= 1 }
        let trailingLength = NSMaxRange(cursorLine) - contentEnd
        guard trailingLength > 0 || changeEnd > NSMaxRange(lastLine) || !added.isEmpty else { return .select(NSRange(location: cursorAfter, length: 0)) }
        let start = trailingLength > 0 ? contentEnd : NSMaxRange(lastLine)
        let kept = NSRange(location: start + trailingLength, length: NSMaxRange(lastLine) - start - trailingLength)
        var replacement = text.substring(with: kept) + added
        // The cursor goes past the change when the line after the formula has text of its own.
        let end = max(changeEnd, added.isEmpty ? cursorAfter : changeEnd)
        if end > changeEnd { replacement += text.substring(with: NSRange(location: changeEnd, length: end - changeEnd)) }
        let range = NSRange(location: start, length: end - start), selectionAfter = NSRange(location: cursorAfter - trailingLength, length: 0)
        // The line after the formula often is empty already. Writing it again would be a step of Undo that changes nothing.
        guard replacement != text.substring(with: range) else { return .select(selectionAfter) }
        return .edit(MarkdownTextEdit(range: range, replacement: replacement, selectionAfter: selectionAfter))
    }

    private func isSpaceOrTab(_ unit: UInt16) -> Bool { unit == 0x20 || unit == 0x09 }

    // MARK: Backspace

    /// Backspace between the two `$` of an empty formula removes both.
    func deletingEmptyFormula() -> Change? {
        guard selection.length == 0, place.region == .inlineMath, place.formulaRange?.length == 0, let wholeRange = place.wholeRange else { return nil }
        return Change(range: wholeRange, replacement: MathSnippetReplacement(text: ""))
    }
}

/// The constant patterns of `MathSnippetEditingHelpers`; `StaticPatternTests` compiles every case.
enum MathSnippetEditingHelpersPattern: String, StaticPatternSet {
    /// The `&` signs a row starts with, after `\begin{…}`, `\\` or the line's start.
    case addedCells = #"(?:\\begin\{[^\]]*\}|\\\\|^)((?:\s|&)+)"#
    case environmentEnd = #"\\end\{([^}]*)\}"#
}
