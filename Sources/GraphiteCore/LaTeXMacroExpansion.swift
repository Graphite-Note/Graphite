/**
 * File: LaTeXMacroExpansion.swift
 * -------------------------------
 * Layer: Core
 * Description: Replaces the macros, environments and colors a formula or the formulas before it define (`\newcommand`,
 *              `\def`, `\newenvironment`, `\definecolor`) by what they stand for, as the typesetter
 *              knows no definitions.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// The macros of a formula, and of the formulas before it in its note (`NoteFormulaDefinitions`), put in where they are
/// called. A definition holds from where it is written on. A formula is left as written, to be shown as its source, when a
/// definition is of a form not read here, when a call lacks an argument or never ends, and when it holds nothing but definitions.
package struct LaTeXMacroExpansion {
    private typealias Macro = LaTeXMacros.Macro
    private typealias Environment = LaTeXMacros.Environment
    private typealias Meaning = LaTeXMacros.Meaning

    /// What reading a formula gives.
    struct Outcome {
        /// The formula without its definitions, and what the names it uses stand for in place of them; nil when it has to stay as it
        /// is written. Blank for a formula that holds nothing but definitions.
        let latex: String?
        /// What the formula itself defines: the macros after it are those it was given with these in their place.
        let defined: LaTeXMacros
    }

    /// An environment of the formula's own whose `\end` is still to come.
    private struct OpenEnvironment {
        let name: String
        let end: [Character]
        /// The other environments of the formula's own that `end` ends.
        let endedNames: [String]
        let isGroup: Bool
    }

    /// A level of braces, or the brackets of an optional argument.
    private struct Level {
        /// How many of the next symbols here are arguments of a command, which a macro has to fill as one group.
        var pendingArgumentCount = 0
        var isOptionalArgument = false
    }

    private static let definitionCommands = ["newcommand", "renewcommand", "providecommand", "def", "let", "DeclareMathOperator",
                                             "newenvironment", "renewenvironment", "definecolor"]
    static let longestDefinitionCommandLength = definitionCommands.map(\.count).max() ?? 0
    /// The letters those commands start with: most commands of a formula start with another one and need no closer look.
    static let definitionCommandInitials = Array(Set(definitionCommands.compactMap(\.utf8.first)))
    /// Enough for any formula written by hand; a macro that calls itself reaches it.
    private static let maximumExpansionCount = 1_000
    private static let maximumCharacterCount = 20_000

    private static let argumentCounts: [String: Int] = [
        "frac": 2, "dfrac": 2, "tfrac": 2, "cfrac": 2, "binom": 2, "dbinom": 2, "tbinom": 2, "overset": 2, "underset": 2, "stackrel": 2,
        "sqrt": 1, "boxed": 1, "overline": 1, "underline": 1, "overbrace": 1, "underbrace": 1, "operatorname": 1, "xrightarrow": 1, "xleftarrow": 1,
        "mathbf": 1, "mathrm": 1, "mathit": 1, "mathsf": 1, "mathtt": 1, "mathcal": 1, "mathbb": 1, "mathfrak": 1, "mathscr": 1, "bm": 1, "boldsymbol": 1,
        "hat": 1, "widehat": 1, "bar": 1, "vec": 1, "tilde": 1, "widetilde": 1, "dot": 1, "ddot": 1, "overrightarrow": 1,
        "mathrel": 1, "mathbin": 1, "mathop": 1, "mathord": 1, "mathopen": 1, "mathclose": 1, "phantom": 1, "cancel": 1,
        "href": 2, "textcolor": 2, "colorbox": 2, "underrightarrow": 1, "underleftarrow": 1, "llap": 1, "rlap": 1, "pod": 1, "rule": 2,
    ]
    private static let commandsWithColorArgument: Set<String> = ["color", "textcolor", "colorbox"]
    private static let commandsWithOptionalArgument: Set<String> = ["sqrt", "cfrac", "xrightarrow", "xleftarrow", "rule"]

    private var source: LaTeXArgumentReader
    private var output: [Character] = []
    /// What is defined at `position`, by the formulas before this one and by this one.
    private var macros: LaTeXMacros
    /// What this formula has defined.
    private var defined = LaTeXMacros()
    private var openEnvironments: [OpenEnvironment] = []
    private var levels = [Level()]
    private var mayStartOptionalArgument = false
    private var expansionCount = 0

    private init(_ latex: String, macros: LaTeXMacros) {
        source = LaTeXArgumentReader(characters: Array(latex))
        self.macros = macros
    }

    /// Whether `latex` may define a macro. Read for every formula, so it makes nothing.
    package static func definesMacros(in latex: String) -> Bool {
        let bytes = latex.utf8
        var searchStart = bytes.startIndex
        while let backslash = bytes[searchStart...].firstIndex(of: UInt8(ascii: "\\")) {
            searchStart = bytes.index(after: backslash)
            let name = bytes[searchStart...]
            guard let initial = name.first, definitionCommandInitials.contains(initial) else { continue }
            if definitionCommands.contains(where: { command in name.starts(with: command.utf8) }) { return true }
        }
        return false
    }

    /// `latex` without its definitions, and what they and `macros`, those of the formulas before it, define in place of each call.
    package static func expanding(_ latex: String, with macros: LaTeXMacros = .none) -> String {
        guard let expandedLatex = outcome(of: latex, with: macros).latex,
              expandedLatex.contains(where: { character in !character.isWhitespace }) else { return latex }
        return expandedLatex
    }

    /// Reads `latex` after formulas that defined `macros`.
    static func outcome(of latex: String, with macros: LaTeXMacros) -> Outcome {
        guard definesMacros(in: latex) || macros.areUsed(in: latex) else { return Outcome(latex: latex, defined: .none) }
        var expansion = LaTeXMacroExpansion(latex, macros: macros)
        let isRead = expansion.walk()
        return Outcome(latex: isRead ? String(expansion.output) : nil, defined: expansion.defined)
    }

    /// False when the formula has to stay as it is written.
    private mutating func walk() -> Bool {
        while source.position < source.characters.count {
            let character = source.characters[source.position]
            if character == "\\", source.position + 1 < source.characters.count {
                guard rewriteCommand() else { return false }
                continue
            }
            followLevels(at: character)
            output.append(character)
            source.position += 1
        }
        return openEnvironments.isEmpty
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
        let commandStart = source.position
        guard let name = source.readCommandName() else { return false }
        if Self.definitionCommands.contains(name) {
            guard readDefinition(by: name) else { return false }
            // The letters around a definition do not become one command.
            if output.last?.isLetter == true { output.append(" ") }
            return true
        }
        switch macros.meaning(ofCommand: name) {
        case .macro(let macro):
            return expand(macro, calledAt: commandStart)
        case .command(let command):
            copyCommand(command)
        case nil:
            if name == "begin" || name == "end", let isReplaced = rewriteEnvironment(isBeginning: name == "begin", from: commandStart) { return isReplaced }
            copyCommand(name)
            if !macros.isEmpty, Self.commandsWithColorArgument.contains(name) { return replaceColorName() }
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
        if source.position < source.characters.count, source.characters[source.position].isLetter, LaTeXArgumentReader.endsWithControlWord(output) {
            output.append(" ")
        }
    }

    /// Puts what a call stands for in its place, to be read next: it may call macros itself.
    private mutating func expand(_ macro: Macro, calledAt callStart: Int) -> Bool {
        guard let arguments = readArguments(of: macro), let text = Self.substituting(arguments, in: macro.body) else { return false }
        return putIn(text, from: callStart)
    }

    /// Replaces what is written from `callStart` to here, as one argument where a command waits for one. False when the formula has
    /// grown too long, or was changed too often.
    private mutating func putIn(_ replacement: [Character], from callStart: Int, isOneArgument: Bool = true) -> Bool {
        expansionCount += 1
        guard expansionCount <= Self.maximumExpansionCount else { return false }
        var text = replacement
        if isOneArgument, levels[levels.count - 1].pendingArgumentCount > 0 {
            text = ["{"] + text + ["}"]
        } else if source.position < source.characters.count, source.characters[source.position].isLetter, LaTeXArgumentReader.endsWithControlWord(text) {
            text.append(" ")
        }
        // Nor does a letter that now stands right after a command become a part of it: `\alpha\x` with an `x` that stands for `b`.
        let nextCharacter = text.first ?? (source.position < source.characters.count ? source.characters[source.position] : nil)
        if nextCharacter?.isLetter == true, LaTeXArgumentReader.endsWithControlWord(output) { output.append(" ") }
        source.characters.replaceSubrange(callStart..<source.position, with: text)
        source.position = callStart
        return source.characters.count <= Self.maximumCharacterCount
    }

    /// `\begin{name}` or `\end{name}` of an environment the formula defines, by what it stands for; nil for any other environment.
    private mutating func rewriteEnvironment(isBeginning: Bool, from commandStart: Int) -> Bool? {
        let nameStart = source.position
        guard let name = source.readArgument().map({ name in String(name) }), let environment = macros.environment(named: name) else {
            source.position = nameStart
            return nil
        }
        guard isBeginning else {
            guard let openIndex = openEnvironments.lastIndex(where: { open in open.name == name }) else { return false }
            let open = openEnvironments.remove(at: openIndex)
            // The environments of the formula it began itself are still open: what it ends with has to end them.
            guard open.endedNames == openEnvironments[openIndex...].reversed().map(\.name) else { return false }
            return putIn(open.end + (open.isGroup ? ["}"] : []), from: commandStart, isOneArgument: false)
        }
        guard let arguments = readArguments(of: environment.beginning), let text = Self.substituting(arguments, in: environment.beginning.body)
        else { return false }
        // The content is a group, in which declarations end. Around another environment alone the braces would only hide its rows.
        let isGroup = !environment.isAnotherEnvironment || levels[levels.count - 1].pendingArgumentCount > 0
        let endedNames = Self.namesOfEndedEnvironments(in: environment.end).filter { name in macros.environment(named: name) != nil }
        openEnvironments.append(OpenEnvironment(name: name, end: environment.end, endedNames: endedNames, isGroup: isGroup))
        return putIn((isGroup ? ["{"] : []) + text, from: commandStart, isOneArgument: false)
    }

    /// What each `\end{…}` in `text` names.
    private static func namesOfEndedEnvironments(in text: [Character]) -> [String] {
        var names: [String] = []
        var reader = LaTeXArgumentReader(characters: text)
        while reader.position < text.count {
            guard text[reader.position] == "\\" else {
                reader.position += 1
                continue
            }
            guard reader.readCommandName() == "end", let name = reader.readArgument() else { continue }
            names.append(String(name))
        }
        return names
    }

    /// Puts a color the formula defines in place of its name in the argument at `position`, which is read next. False when the
    /// formula was changed too often.
    private mutating func replaceColorName() -> Bool {
        let argumentStart = source.position
        guard let name = source.readArgument(), let color = macros.color(named: String(name).trimmingCharacters(in: .whitespaces)) else {
            source.position = argumentStart
            return true
        }
        return putIn(["{"] + color + ["}"], from: argumentStart, isOneArgument: false)
    }

    private mutating func readArguments(of macro: Macro) -> [[Character]]? {
        if !macro.argumentSeparators.isEmpty { return source.readArguments(separatedBy: macro.argumentSeparators) }
        var arguments: [[Character]] = []
        if let defaultArgument = macro.defaultArgument {
            arguments.append(source.readBracketedArgument() ?? defaultArgument)
        }
        while arguments.count < macro.parameterCount {
            guard let argument = source.readArgument() else { return nil }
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
            if argument.first?.isLetter == true, LaTeXArgumentReader.endsWithControlWord(text) { text.append(" ") }
            text += argument
            guard text.count <= maximumCharacterCount else { return nil }
            if offset < body.count, body[offset].isLetter, LaTeXArgumentReader.endsWithControlWord(text) { text.append(" ") }
        }
        return text
    }
}

// MARK: - Reading

extension LaTeXMacroExpansion {
    private mutating func define(_ name: LaTeXMacros.Name, as definition: LaTeXMacros.Definition) {
        macros[name] = definition
        defined[name] = definition
    }

    /// Reads the definition after `command`; false when it is not of a form read here.
    private mutating func readDefinition(by command: String) -> Bool {
        var isStarred = false
        if command != "def", command != "let", source.skipSpaces(), source.characters[source.position] == "*" {
            isStarred = true
            source.position += 1
        }
        if command == "definecolor" { return readColorDefinition() }
        if command.hasSuffix("environment") { return readEnvironmentDefinition() }
        guard let name = source.readDefinedName() else { return false }
        switch command {
        case "let":
            return readAlias(for: name)
        case "def":
            guard let separators = source.readArgumentSeparators(), let body = source.readArgument() else { return false }
            define(.command(name), as: .command(.macro(Macro(parameterCount: separators.count - 1,
                                                             argumentSeparators: separators.allSatisfy(\.isEmpty) ? [] : separators, body: body))))
        case "DeclareMathOperator":
            guard let operatorName = source.readArgument() else { return false }
            define(.command(name), as: .command(.macro(Macro(body: Array(isStarred ? "\\operatorname*{" : "\\operatorname{") + operatorName + ["}"]))))
        default:
            guard let macro = readMacro() else { return false }
            // `\providecommand` leaves a command there is as it is.
            if command != "providecommand" || macros.meaning(ofCommand: name) == nil && Self.argumentCounts[name] == nil {
                define(.command(name), as: .command(.macro(macro)))
            }
        }
        return true
    }

    /// `[2][default]{body}`, as `\newcommand` and `\newenvironment` have it after the name.
    private mutating func readMacro() -> Macro? {
        var parameterCount = 0
        if let writtenCount = source.readBracketedArgument() {
            guard let count = Int(String(writtenCount).trimmingCharacters(in: .whitespaces)), (0...9).contains(count) else { return nil }
            parameterCount = count
        }
        let defaultArgument = parameterCount > 0 ? source.readBracketedArgument() : nil
        guard let body = source.readArgument() else { return nil }
        return Macro(parameterCount: parameterCount, defaultArgument: defaultArgument, body: body)
    }

    /// `{name}[2][default]{beginning}{end}`. The arguments are the beginning's alone, as in LaTeX.
    private mutating func readEnvironmentDefinition() -> Bool {
        guard let name = source.readArgument(), !name.isEmpty, let beginning = readMacro(), let writtenEnd = source.readArgument(),
              let end = Self.substituting([], in: writtenEnd) else { return false }
        let trimmedEnd = String(end).trimmingCharacters(in: .whitespacesAndNewlines)
        let isAnotherEnvironment = String(beginning.body).trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("\\begin{")
            && trimmedEnd.hasPrefix("\\end{") && trimmedEnd.firstIndex(of: "}") == trimmedEnd.indices.last
        define(.environment(String(name)), as: .environment(Environment(beginning: beginning, end: end, isAnotherEnvironment: isAnotherEnvironment)))
        return true
    }

    /// `{name}{model}{value}`; false for a model that is not read here.
    private mutating func readColorDefinition() -> Bool {
        guard let name = source.readArgument(), let model = source.readArgument(), let value = source.readArgument(),
              let color = LaTeXCommandRewriting.colorArgument(model: String(model).trimmingCharacters(in: .whitespaces), value: String(value))
        else { return false }
        define(.color(String(name).trimmingCharacters(in: .whitespaces)), as: .color(color))
        return true
    }

    /// `\let\name=\command`, or a character.
    private mutating func readAlias(for name: String) -> Bool {
        guard source.skipSpaces() else { return false }
        if source.characters[source.position] == "=" { source.position += 1 }
        guard source.skipSpaces() else { return false }
        guard source.characters[source.position] == "\\" else {
            define(.command(name), as: .command(.macro(Macro(body: [source.characters[source.position]]))))
            source.position += 1
            return true
        }
        guard let command = source.readCommandName() else { return false }
        if command != name { define(.command(name), as: .command(macros.meaning(ofCommand: command) ?? .command(command))) }
        return true
    }
}
