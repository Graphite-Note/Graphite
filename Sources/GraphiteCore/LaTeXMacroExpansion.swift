/**
 * File: LaTeXMacroExpansion.swift
 * -------------------------------
 * Layer: Core
 * Description: Replaces the macros a formula defines for itself (`\newcommand`, `\def`, `\let`)
 *              by what they stand for, as the typesetter knows no macros.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// The macros of one formula, put in where they are called. A definition holds from where it is written to the end of
/// its formula; MathJax keeps it for the formulas after it too, which are drawn here each on its own. A formula is left
/// as written, to be shown as its source, when a definition is of a form not read here (`\def\pair(#1,#2){…}`), when a
/// call lacks an argument or never ends, and when it holds nothing but definitions.
package struct LaTeXMacroExpansion {
    private struct Macro {
        var parameterCount = 0
        /// What the first parameter is when a call gives none in brackets.
        var defaultArgument: [Character]?
        var body: [Character]
    }

    private enum Meaning {
        case macro(Macro)
        /// The typesetter's own command, which `\let` gave another name. It stays what it was when that command is redefined.
        case command(String)
    }

    /// A level of braces, or the brackets of an optional argument.
    private struct Level {
        /// How many of the next symbols here are arguments of a command, which a macro has to fill as one group.
        var pendingArgumentCount = 0
        var isOptionalArgument = false
    }

    private static let definitionCommands = ["newcommand", "renewcommand", "def", "let", "DeclareMathOperator"]
    /// Enough for any formula written by hand; a macro that calls itself reaches it.
    private static let maximumExpansionCount = 1_000
    private static let maximumCharacterCount = 20_000
    private static let maximumNameLength = 100

    private static let argumentCounts: [String: Int] = [
        "frac": 2, "dfrac": 2, "tfrac": 2, "cfrac": 2, "binom": 2, "dbinom": 2, "tbinom": 2, "overset": 2, "underset": 2, "stackrel": 2,
        "sqrt": 1, "boxed": 1, "overline": 1, "underline": 1, "overbrace": 1, "underbrace": 1, "operatorname": 1, "xrightarrow": 1, "xleftarrow": 1,
        "mathbf": 1, "mathrm": 1, "mathit": 1, "mathsf": 1, "mathtt": 1, "mathcal": 1, "mathbb": 1, "mathfrak": 1, "mathscr": 1, "bm": 1, "boldsymbol": 1,
        "hat": 1, "widehat": 1, "bar": 1, "vec": 1, "tilde": 1, "widetilde": 1, "dot": 1, "ddot": 1, "overrightarrow": 1,
        "mathrel": 1, "mathbin": 1, "mathop": 1, "mathord": 1, "mathopen": 1, "mathclose": 1, "phantom": 1, "cancel": 1,
    ]
    private static let commandsWithOptionalArgument: Set<String> = ["sqrt", "cfrac", "xrightarrow", "xleftarrow"]

    private var characters: [Character]
    private var position = 0
    private var output: [Character] = []
    private var meanings: [String: Meaning] = [:]
    private var levels = [Level()]
    private var mayStartOptionalArgument = false
    private var expansionCount = 0

    private init(_ latex: String) {
        characters = Array(latex)
    }

    /// Whether `latex` may define a macro. Read for every formula, so it makes nothing.
    package static func definesMacros(in latex: String) -> Bool {
        let bytes = latex.utf8
        var searchStart = bytes.startIndex
        while let backslash = bytes[searchStart...].firstIndex(of: UInt8(ascii: "\\")) {
            searchStart = bytes.index(after: backslash)
            let name = bytes[searchStart...]
            if definitionCommands.contains(where: { command in name.starts(with: command.utf8) }) { return true }
        }
        return false
    }

    /// `latex` without its definitions, and what they define in place of each call.
    static func expanding(_ latex: String) -> String {
        guard definesMacros(in: latex) else { return latex }
        var expansion = LaTeXMacroExpansion(latex)
        guard expansion.walk(), expansion.output.contains(where: { character in !character.isWhitespace }) else { return latex }
        return String(expansion.output)
    }

    /// False when the formula has to stay as it is written.
    private mutating func walk() -> Bool {
        while position < characters.count {
            let character = characters[position]
            if character == "\\", position + 1 < characters.count {
                guard rewriteCommand() else { return false }
                continue
            }
            followLevels(at: character)
            output.append(character)
            position += 1
        }
        return true
    }

    /// Keeps count of the arguments still to come, at a character that is no command.
    private mutating func followLevels(at character: Character) {
        let last = levels.count - 1
        switch character {
        case _ where character.isWhitespace:
            return
        case "[" where mayStartOptionalArgument:
            levels.append(Level(isOptionalArgument: true))
        case "]" where levels[last].isOptionalArgument && last > 0:
            levels.removeLast()
        case "{":
            takeArgument()
            levels.append(Level())
        case "}":
            if last > 0 { levels.removeLast() }
        case "^", "_":
            levels[last].pendingArgumentCount = 1
        default:
            takeArgument()
        }
        mayStartOptionalArgument = false
    }

    private mutating func takeArgument() {
        levels[levels.count - 1].pendingArgumentCount = max(0, levels[levels.count - 1].pendingArgumentCount - 1)
    }

    /// The command at `position`: a definition, a call, or one the typesetter reads.
    private mutating func rewriteCommand() -> Bool {
        let commandStart = position
        guard let name = readCommandName() else { return false }
        if Self.definitionCommands.contains(name) {
            guard readDefinition(by: name) else { return false }
            // The letters around a definition do not become one command.
            if output.last?.isLetter == true { output.append(" ") }
            return true
        }
        switch meanings[name] {
        case .macro(let macro):
            return expand(macro, calledAt: commandStart)
        case .command(let command):
            copyCommand(command)
        case nil:
            copyCommand(name)
        }
        return true
    }

    private mutating func copyCommand(_ name: String) {
        takeArgument()
        let last = levels.count - 1
        levels[last].pendingArgumentCount = max(levels[last].pendingArgumentCount, Self.argumentCounts[name] ?? 0)
        mayStartOptionalArgument = Self.commandsWithOptionalArgument.contains(name)
        output.append("\\")
        output += name
        if position < characters.count, characters[position].isLetter, Self.endsWithControlWord(output) { output.append(" ") }
    }

    /// Puts what a call stands for in its place, to be read next: it may call macros itself.
    private mutating func expand(_ macro: Macro, calledAt callStart: Int) -> Bool {
        expansionCount += 1
        guard expansionCount <= Self.maximumExpansionCount, let arguments = readArguments(of: macro),
              var text = Self.substituting(arguments, in: macro.body) else { return false }
        if levels[levels.count - 1].pendingArgumentCount > 0 {
            text = ["{"] + text + ["}"]
        } else if position < characters.count, characters[position].isLetter, Self.endsWithControlWord(text) {
            text.append(" ")
        }
        characters.replaceSubrange(callStart..<position, with: text)
        position = callStart
        return characters.count <= Self.maximumCharacterCount
    }

    private mutating func readArguments(of macro: Macro) -> [[Character]]? {
        var arguments: [[Character]] = []
        if let defaultArgument = macro.defaultArgument {
            arguments.append(readBracketedArgument() ?? defaultArgument)
        }
        while arguments.count < macro.parameterCount {
            guard let argument = readArgument() else { return nil }
            arguments.append(argument)
        }
        return arguments
    }

    /// `body` with the arguments in place of its parameters. Nil when it names one the macro does not have, and when it grows
    /// past the longest formula read: a long argument put in many times would else be written out whole before that is seen.
    private static func substituting(_ arguments: [[Character]], in body: [Character]) -> [Character]? {
        guard body.contains("#") else { return body }
        var text: [Character] = []
        var offset = 0
        while offset < body.count {
            let character = body[offset]
            offset += 1
            if character == "\\", offset < body.count {
                // The sign after a backslash is part of a command: `\#` is a number sign, no parameter.
                text += [character, body[offset]]
                offset += 1
                continue
            }
            guard character == "#" else {
                text.append(character)
                continue
            }
            guard offset < body.count else { return nil }
            let parameter = body[offset]
            offset += 1
            if parameter == "#" {
                // `##1` is a parameter of a definition inside this one.
                text.append(parameter)
                continue
            }
            guard let number = parameter.wholeNumberValue, arguments.indices.contains(number - 1) else { return nil }
            let argument = arguments[number - 1]
            if argument.first?.isLetter == true, endsWithControlWord(text) { text.append(" ") }
            text += argument
            guard text.count <= maximumCharacterCount else { return nil }
            if offset < body.count, body[offset].isLetter, endsWithControlWord(text) { text.append(" ") }
        }
        return text
    }

    /// Whether `text` ends in a command of letters, which a letter after it would become a part of.
    private static func endsWithControlWord(_ text: [Character]) -> Bool {
        // No name is longer. The limit keeps a macro called many times among letters from reading them all each time.
        guard let nameStart = text.suffix(maximumNameLength).lastIndex(where: { character in !(character.isASCII && character.isLetter) }).map({ $0 + 1 })
        else { return false }
        guard nameStart < text.count else { return false }
        let backslashCount = text[..<nameStart].reversed().prefix { character in character == "\\" }.count
        return !backslashCount.isMultiple(of: 2)
    }
}

// MARK: - Reading

extension LaTeXMacroExpansion {
    /// Reads the definition after `command`; false when it is not of a form read here.
    private mutating func readDefinition(by command: String) -> Bool {
        var isStarred = false
        if command != "def", command != "let", skipSpaces(), characters[position] == "*" {
            isStarred = true
            position += 1
        }
        guard let name = readDefinedName() else { return false }
        switch command {
        case "let":
            return readAlias(for: name)
        case "def":
            guard let parameterCount = readParameters(), let body = readArgument() else { return false }
            meanings[name] = .macro(Macro(parameterCount: parameterCount, body: body))
        case "DeclareMathOperator":
            guard let operatorName = readArgument() else { return false }
            meanings[name] = .macro(Macro(body: Array(isStarred ? "\\operatorname*{" : "\\operatorname{") + operatorName + ["}"]))
        default:
            var parameterCount = 0
            if let writtenCount = readBracketedArgument() {
                guard let count = Int(String(writtenCount).trimmingCharacters(in: .whitespaces)), (0...9).contains(count) else { return false }
                parameterCount = count
            }
            let defaultArgument = parameterCount > 0 ? readBracketedArgument() : nil
            guard let body = readArgument() else { return false }
            meanings[name] = .macro(Macro(parameterCount: parameterCount, defaultArgument: defaultArgument, body: body))
        }
        return true
    }

    /// `\let\name=\command`, or a character.
    private mutating func readAlias(for name: String) -> Bool {
        guard skipSpaces() else { return false }
        if characters[position] == "=" { position += 1 }
        guard skipSpaces() else { return false }
        guard characters[position] == "\\" else {
            meanings[name] = .macro(Macro(body: [characters[position]]))
            position += 1
            return true
        }
        guard let command = readCommandName() else { return false }
        if command != name { meanings[name] = meanings[command] ?? .command(command) }
        return true
    }

    /// The name being defined, in braces or without.
    private mutating func readDefinedName() -> String? {
        guard skipSpaces() else { return nil }
        let isBraced = characters[position] == "{"
        if isBraced { position += 1 }
        guard skipSpaces(), characters[position] == "\\", let name = readCommandName() else { return nil }
        if isBraced {
            guard skipSpaces(), characters[position] == "}" else { return nil }
            position += 1
        }
        return name
    }

    /// How many parameters `#1#2` of a `\def` are; nil when anything stands between them.
    private mutating func readParameters() -> Int? {
        var parameterCount = 0
        guard skipSpaces() else { return nil }
        while characters[position] == "#" {
            parameterCount += 1
            guard position + 2 < characters.count, characters[position + 1].wholeNumberValue == parameterCount else { return nil }
            position += 2
        }
        return characters[position] == "{" ? parameterCount : nil
    }

    /// The name of the command at `position`, letters or one sign, read past.
    private mutating func readCommandName() -> String? {
        let nameStart = position + 1
        guard nameStart < characters.count else { return nil }
        position = nameStart
        while position < characters.count, characters[position].isASCII, characters[position].isLetter { position += 1 }
        if position == nameStart { position += 1 }
        return String(characters[nameStart..<position])
    }

    /// An argument as TeX reads it: a group without its braces, a command, or one character. Nil when there is none.
    private mutating func readArgument() -> [Character]? {
        guard skipSpaces(), characters[position] != "}" else { return nil }
        let argumentStart = position
        switch characters[position] {
        case "{":
            guard let groupEnd = LaTeXCommandRewriting.groupEnd(in: characters, from: position) else { return nil }
            position = groupEnd
            return Array(characters[(argumentStart + 1)..<(groupEnd - 1)])
        case "\\":
            return readCommandName().map { name in ["\\"] + name }
        default:
            position += 1
            return [characters[argumentStart]]
        }
    }

    /// The argument in brackets at `position`, or nil when there is none.
    private mutating func readBracketedArgument() -> [Character]? {
        let start = position
        guard skipSpaces(), characters[position] == "[" else {
            position = start
            return nil
        }
        var depth = 0
        var offset = position + 1
        while offset < characters.count {
            switch characters[offset] {
            case "\\": offset += 1
            case "{": depth += 1
            case "}": depth -= 1
            case "]" where depth == 0:
                let argument = Array(characters[(position + 1)..<offset])
                position = offset + 1
                return argument
            default: break
            }
            offset += 1
        }
        position = start
        return nil
    }

    /// Steps over spaces; false at the end of the formula.
    private mutating func skipSpaces() -> Bool {
        while position < characters.count, characters[position].isWhitespace { position += 1 }
        return position < characters.count
    }
}
