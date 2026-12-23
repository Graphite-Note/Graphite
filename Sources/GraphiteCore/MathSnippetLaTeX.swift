/**
 * File: MathSnippetLaTeX.swift
 * ----------------------------
 * Layer: Core
 * Description: The tokens, enclosing commands and environments, and bracket pairs of a formula being typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// A command, an escaped sign, one character or a comment of LaTeX, in UTF-16 units from the
/// formula's start. White space makes no token.
struct LaTeXToken: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// `\frac`
        case command
        /// `\{`, `\\`
        case escapedSign
        case character(UInt16)
        case comment
    }

    let range: Range<Int>
    let kind: Kind

    func isCharacter(_ scalar: Unicode.Scalar) -> Bool { kind == .character(UInt16(truncatingIfNeeded: scalar.value)) }
}

/// A command's argument, an environment or math inside text that holds the cursor.
struct LaTeXEnclosure: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case argument(command: String, index: Int)
        case environment(name: String)
        /// `$…$` or `\(…\)` inside a formula's text.
        case math
    }

    let kind: Kind
    let innerRange: Range<Int>
    let outerRange: Range<Int>
}

/// Two brackets that belong together, `\left` and `\right` with their delimiters included.
struct LaTeXBracketPair: Equatable, Sendable {
    let opening: Range<Int>
    let closing: Range<Int>
    /// How many other pairs are around it.
    var depth: Int
}

/// A formula's LaTeX, read tolerantly: it is looked at while it is half typed.
struct LaTeXFormula: Sendable {
    let units: [UInt16]
    let tokens: [LaTeXToken]

    init(_ latex: String) {
        units = Array(latex.utf16)
        tokens = Self.tokens(of: units)
    }

    func text(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }

    // MARK: Tokens

    private static func isLetter(_ unit: UInt16) -> Bool { (0x41...0x5A).contains(unit) || (0x61...0x7A).contains(unit) }
    private static func isSpace(_ unit: UInt16) -> Bool { unit == 0x20 || (0x09...0x0D).contains(unit) || unit == 0xA0 }

    private static func tokens(of units: [UInt16]) -> [LaTeXToken] {
        var tokens: [LaTeXToken] = []
        tokens.reserveCapacity(units.count / 2)
        var position = 0
        while position < units.count {
            let start = position
            let unit = units[position]
            position += 1
            if isSpace(unit) { continue }
            switch unit {
            case UInt16(UInt8(ascii: "%")):
                while position < units.count, units[position] != UInt16(UInt8(ascii: "\n")) { position += 1 }
                tokens.append(LaTeXToken(range: start..<position, kind: .comment))
            case UInt16(UInt8(ascii: "\\")):
                if position < units.count, isLetter(units[position]) {
                    while position < units.count, isLetter(units[position]) { position += 1 }
                    tokens.append(LaTeXToken(range: start..<position, kind: .command))
                } else {
                    position = min(position + 1, units.count)
                    tokens.append(LaTeXToken(range: start..<position, kind: .escapedSign))
                }
            default:
                tokens.append(LaTeXToken(range: start..<position, kind: .character(unit)))
            }
        }
        return tokens
    }

    // MARK: Enclosures

    /// What holds `cursor`, innermost first. A command's argument that is not closed yet
    /// reaches to the end of what holds it; an environment counts only with its `\end`.
    func enclosures(at cursor: Int) -> [LaTeXEnclosure] {
        var reader = LaTeXEnclosureReader(formula: self, cursor: cursor)
        return reader.read()
    }

    /// The `{name}` after `\begin` or `\end`, whose first token is at `tokenIndex`.
    fileprivate func environmentName(at tokenIndex: Int) -> (name: String, range: Range<Int>, nextTokenIndex: Int)? {
        guard tokenIndex < tokens.count, tokens[tokenIndex].isCharacter("{") else { return nil }
        guard let end = tokens[(tokenIndex + 1)...].firstIndex(where: { token in token.isCharacter("}") || token.isCharacter("{") }),
              tokens[end].isCharacter("}") else { return nil }
        let range = tokens[tokenIndex].range.lowerBound..<tokens[end].range.upperBound
        return (text((range.lowerBound + 1)..<(range.upperBound - 1)), range, end + 1)
    }

    // MARK: Brackets

    /// Commands that act as brackets, with the one that closes each.
    private static let bracketCommands = ["\\langle": "\\rangle", "\\lvert": "\\rvert", "\\lVert": "\\rVert", "\\lbrace": "\\rbrace", "\\lbrack": "\\rbrack",
                                          "\\lceil": "\\rceil", "\\lfloor": "\\rfloor", "\\lgroup": "\\rgroup", "\\llcorner": "\\lrcorner",
                                          "\\ulcorner": "\\urcorner", "\\lmoustache": "\\rmoustache", "\\lparen": "\\rparen",
                                          "\\{": "\\}", "(": ")", "[": "]"]
    private static let closingBrackets = Set(bracketCommands.values)
    static let sizeCommands: Set<String> = ["\\big", "\\Big", "\\bigg", "\\Bigg", "\\bigl", "\\Bigl", "\\biggl", "\\Biggl", "\\bigr", "\\Bigr", "\\biggr",
                                            "\\Biggr", "\\left", "\\right"]

    /// The bracket pairs in the order they open, and the brackets without a partner. Braces
    /// and `\left…\right` go before the others: a `(` inside a group never pairs with a `)`
    /// outside it.
    func brackets() -> (pairs: [LaTeXBracketPair], unpaired: [Range<Int>]) {
        enum GroupEnd { case brace, right, parenthesis }
        struct Group {
            let opening: Range<Int>
            let end: GroupEnd?
            var openBrackets: [(closing: String, range: Range<Int>)] = []
        }
        var pairs: [LaTeXBracketPair] = [], unpaired: [Range<Int>] = []
        var groups = [Group(opening: 0..<0, end: nil)]
        func closeGroup(_ end: GroupEnd, _ range: Range<Int>) {
            guard let index = groups.lastIndex(where: { group in group.end == end }) else { unpaired.append(range); return }
            while groups.count > index + 1, let group = groups.popLast() { unpaired += [group.opening] + group.openBrackets.map(\.range) }
            let group = groups.removeLast()
            unpaired += group.openBrackets.map(\.range)
            pairs.append(LaTeXBracketPair(opening: group.opening, closing: range, depth: 0))
        }
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            index += 1
            if token.kind == .comment { continue }
            // Plain characters are most of a formula, and only six of them matter here.
            if case .character(let unit) = token.kind, !Self.bracketUnits.contains(unit) { continue }
            let written = text(token.range)
            switch written {
            case "{": groups.append(Group(opening: token.range, end: .brace))
            case "}": closeGroup(.brace, token.range)
            case "\\(": groups.append(Group(opening: token.range, end: .parenthesis))
            case "\\)": closeGroup(.parenthesis, token.range)
            case "\\left", "\\right":
                guard index < tokens.count else { continue }
                let range = token.range.lowerBound..<tokens[index].range.upperBound
                index += 1
                if written == "\\left" { groups.append(Group(opening: range, end: .right)) } else { closeGroup(.right, range) }
            default:
                if let closing = Self.bracketCommands[written] {
                    groups[groups.count - 1].openBrackets.append((closing, token.range))
                } else if Self.closingBrackets.contains(written) {
                    guard let openIndex = groups[groups.count - 1].openBrackets.lastIndex(where: { open in open.closing == written }) else {
                        unpaired.append(token.range)
                        continue
                    }
                    unpaired += groups[groups.count - 1].openBrackets[(openIndex + 1)...].map(\.range)
                    pairs.append(LaTeXBracketPair(opening: groups[groups.count - 1].openBrackets[openIndex].range, closing: token.range, depth: 0))
                    groups[groups.count - 1].openBrackets.removeSubrange(openIndex...)
                }
            }
        }
        unpaired += groups[0].openBrackets.map(\.range)
        for group in groups.dropFirst() { unpaired += [group.opening] + group.openBrackets.map(\.range) }
        return (Self.withDepths(pairs), unpaired.sorted { left, right in left.lowerBound < right.lowerBound })
    }

    private static let bracketUnits = Set("{}()[]".utf16)

    private static func withDepths(_ pairs: [LaTeXBracketPair]) -> [LaTeXBracketPair] {
        var sorted = pairs.sorted { left, right in left.opening.lowerBound < right.opening.lowerBound }
        var openEnds: [Int] = []
        for index in sorted.indices {
            while let end = openEnds.last, end <= sorted[index].opening.lowerBound { openEnds.removeLast() }
            sorted[index].depth = openEnds.count
            openEnds.append(sorted[index].closing.upperBound)
        }
        return sorted
    }

    /// The brackets that grow when what they hold needs it: pairs around one of `commands`
    /// that have no size of their own yet.
    func bracketsToEnlarge(around commands: [String]) -> [LaTeXBracketPair] {
        guard commands.contains(where: { command in !command.isEmpty && text(0..<units.count).contains(command) }) else { return [] }
        return brackets().pairs.filter { pair in
            let opening = text(pair.opening)
            guard opening != "{", opening != "\\(", !opening.hasPrefix("\\left") else { return false }
            if let previous = tokens.last(where: { token in token.range.upperBound <= pair.opening.lowerBound && token.kind != .comment }) {
                let written = text(previous.range)
                if Self.sizeCommands.contains(written) || opening == "[" && Self.commandsWithOptionalArgument.contains(written) { return false }
            }
            let content = text(pair.opening.upperBound..<pair.closing.lowerBound)
            return commands.contains { command in !command.isEmpty && content.contains(command) }
                && !holdsEndOfCellOrRow(pair.opening.upperBound..<pair.closing.lowerBound)
        }
    }

    /// Whether a cell or a row of what is around `range` ends in it, those of an environment or a group inside it aside. No
    /// `\left…\right` reaches over one: LaTeX and MathJax refuse such a formula.
    private func holdsEndOfCellOrRow(_ range: Range<Int>) -> Bool {
        var depth = 0
        for token in tokens where range.contains(token.range.lowerBound) {
            switch token.kind {
            case .comment: continue
            case .command:
                let command = text(token.range)
                if command == "\\begin" { depth += 1 } else if command == "\\end" { depth -= 1 }
            case .escapedSign:
                if depth == 0, text(token.range) == "\\\\" { return true }
            case .character:
                if token.isCharacter("{") { depth += 1 } else if token.isCharacter("}") { depth -= 1 }
                if depth == 0, token.isCharacter("&") { return true }
            }
        }
        return false
    }

    /// A `[` after one of these holds an argument or a line's extra space, not a bracket of the formula.
    private static let commandsWithOptionalArgument: Set<String> = ["\\sqrt", "\\\\", "\\xrightarrow", "\\xleftarrow", "\\smash", "\\cfrac"]
}

/// Finds what holds the cursor in one pass over a formula's tokens.
private struct LaTeXEnclosureReader {
    /// A group still open while the formula is read.
    private struct OpenGroup {
        enum Kind {
            /// A braced group; the command it is an argument of, if any.
            case braces(command: (name: String, index: Int)?)
            /// `[…]` after a command, whose arguments go on after it.
            case optionalArgument(command: (name: String, index: Int))
            case environment(name: String)
            case dollarMath, parenthesisMath
        }

        let kind: Kind
        let outerStart: Int
        let innerStart: Int
    }

    private enum GroupKind { case braces, optionalArgument, dollarMath, parenthesisMath }

    let formula: LaTeXFormula
    let cursor: Int
    private var openGroups: [OpenGroup] = []
    private var found: [LaTeXEnclosure] = []
    /// The command whose next argument could start here, and which one that would be.
    private var pendingCommand: (name: String, index: Int)?

    init(formula: LaTeXFormula, cursor: Int) {
        self.formula = formula
        self.cursor = cursor
    }

    mutating func read() -> [LaTeXEnclosure] {
        var index = 0
        while index < formula.tokens.count {
            let token = formula.tokens[index]
            index += 1
            switch token.kind {
            case .comment: break
            case .command: index = readCommand(token, nextTokenIndex: index)
            case .escapedSign:
                pendingCommand = nil
                let sign = formula.units[token.range].last
                if sign == UInt16(UInt8(ascii: "(")) { open(.parenthesisMath, at: token) }
                if sign == UInt16(UInt8(ascii: ")")) { close(.parenthesisMath, at: token) }
            case .character(let unit): readCharacter(unit, token)
            }
        }
        dropGroups(above: -1, end: formula.units.count)
        return found
    }

    /// Reads a command, with the name of a `\begin` or `\end`; returns the token to go on at.
    private mutating func readCommand(_ token: LaTeXToken, nextTokenIndex: Int) -> Int {
        let name = formula.text((token.range.lowerBound + 1)..<token.range.upperBound)
        guard name == "begin" || name == "end", let argument = formula.environmentName(at: nextTokenIndex) else {
            pendingCommand = (name, 0)
            return nextTokenIndex
        }
        let nameGroup = OpenGroup(kind: .braces(command: (name, 0)), outerStart: argument.range.lowerBound, innerStart: argument.range.lowerBound + 1)
        record(.argument(command: name, index: 0), nameGroup, innerEnd: argument.range.upperBound - 1, outerEnd: argument.range.upperBound)
        pendingCommand = nil
        if name == "begin" {
            openGroups.append(OpenGroup(kind: .environment(name: argument.name), outerStart: token.range.lowerBound,
                                        innerStart: argument.range.upperBound))
        } else if let openIndex = openGroups.lastIndex(where: { group in Self.isEnvironment(group.kind, named: argument.name) }) {
            dropGroups(above: openIndex, end: token.range.lowerBound)
            record(.environment(name: argument.name), openGroups.removeLast(), innerEnd: token.range.lowerBound, outerEnd: argument.range.upperBound)
        }
        return argument.nextTokenIndex
    }

    private mutating func readCharacter(_ unit: UInt16, _ token: LaTeXToken) {
        switch unit {
        case UInt16(UInt8(ascii: "{")): open(.braces(command: pendingCommand), at: token)
        case UInt16(UInt8(ascii: "}")): close(.braces, at: token)
        case UInt16(UInt8(ascii: "[")):
            if let command = pendingCommand { open(.optionalArgument(command: command), at: token) }
        case UInt16(UInt8(ascii: "]")): close(.optionalArgument, at: token)
        case UInt16(UInt8(ascii: "$")):
            if let last = openGroups.last, Self.matches(last.kind, .dollarMath) {
                close(.dollarMath, at: token)
            } else {
                open(.dollarMath, at: token)
            }
        default: pendingCommand = nil
        }
    }

    private mutating func open(_ kind: OpenGroup.Kind, at token: LaTeXToken) {
        openGroups.append(OpenGroup(kind: kind, outerStart: token.range.lowerBound, innerStart: token.range.upperBound))
        pendingCommand = nil
    }

    private mutating func close(_ kind: GroupKind, at token: LaTeXToken) {
        pendingCommand = nil
        guard let index = openGroups.lastIndex(where: { group in Self.matches(group.kind, kind) }) else { return }
        // A stray `]` or `)` does not reach out of the braces it stands in.
        if kind == .optionalArgument, index != openGroups.count - 1 { return }
        dropGroups(above: index, end: token.range.lowerBound)
        let group = openGroups.removeLast()
        switch group.kind {
        case .braces(let command?):
            record(.argument(command: command.name, index: command.index), group, innerEnd: token.range.lowerBound, outerEnd: token.range.upperBound)
            pendingCommand = (command.name, command.index + 1)
        case .optionalArgument(let command): pendingCommand = command
        case .dollarMath, .parenthesisMath: record(.math, group, innerEnd: token.range.lowerBound, outerEnd: token.range.upperBound)
        case .braces(nil), .environment: break
        }
    }

    /// Closes every group above `index`, none of which found its own end.
    private mutating func dropGroups(above index: Int, end: Int) {
        while openGroups.count > index + 1, let group = openGroups.popLast() {
            if case .braces(let command?) = group.kind, cursor >= group.innerStart, cursor <= end {
                record(.argument(command: command.name, index: command.index), group, innerEnd: end, outerEnd: end + 1)
            }
        }
    }

    private mutating func record(_ kind: LaTeXEnclosure.Kind, _ group: OpenGroup, innerEnd: Int, outerEnd: Int) {
        guard group.outerStart < cursor, cursor < outerEnd else { return }
        found.append(LaTeXEnclosure(kind: kind, innerRange: group.innerStart..<max(group.innerStart, innerEnd), outerRange: group.outerStart..<outerEnd))
    }

    private static func matches(_ group: OpenGroup.Kind, _ kind: GroupKind) -> Bool {
        switch group {
        case .braces: kind == .braces
        case .optionalArgument: kind == .optionalArgument
        case .environment: false
        case .dollarMath: kind == .dollarMath
        case .parenthesisMath: kind == .parenthesisMath
        }
    }

    private static func isEnvironment(_ group: OpenGroup.Kind, named name: String) -> Bool {
        if case .environment(let openName) = group { openName == name } else { false }
    }
}
