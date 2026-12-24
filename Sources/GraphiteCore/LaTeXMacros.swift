/**
 * File: LaTeXMacros.swift
 * -----------------------
 * Layer: Core
 * Description: The macros, environments and colors defined by formulas, as the formulas after them know
 *              them, and which of them a text uses.
 *
 * Authors: Bahey Shalash
 * Version: 0.0
 * Date: 24/12/2026
 */

import Foundation

/// What `\newcommand`, `\def`, `\let`, `\DeclareMathOperator`, `\newenvironment` and `\definecolor` have given names to
/// so far. MathJax keeps these for every formula after the definition; Graphite keeps them to the end of the note
/// (`NoteFormulaDefinitions`).
package struct LaTeXMacros: Equatable, Sendable {
    struct Macro: Equatable, Sendable {
        var parameterCount = 0
        /// What the first parameter is when a call gives none in brackets.
        var defaultArgument: [Character]?
        /// What a call writes before its first argument and after each, as in `\def\pair(#1,#2){…}`; empty when the arguments
        /// stand side by side.
        var argumentSeparators: [[Character]] = []
        var body: [Character]

        fileprivate var signature: String {
            "\(parameterCount) \(defaultArgument.map { argument in "[" + String(argument) + "]" } ?? "") "
                + argumentSeparators.map { separator in String(separator) }.joined(separator: "#") + "{" + String(body) + "}"
        }
    }

    struct Environment: Equatable, Sendable {
        /// The macro its `\begin` stands for, with the arguments after it.
        let beginning: Macro
        let end: [Character]
        /// It begins and ends another environment, and adds nothing after that one.
        let isAnotherEnvironment: Bool
    }

    enum Meaning: Equatable, Sendable {
        case macro(Macro)
        /// The typesetter's own command, which `\let` gave another name. It stays what it was when that command is redefined.
        case command(String)
    }

    /// A name a definition gives a meaning. A command, an environment and a color may share their letters.
    package enum Name: Hashable, Sendable {
        case command(String)
        case environment(String)
        case color(String)
    }

    /// What a name stands for.
    enum Definition: Equatable, Sendable {
        case command(Meaning)
        case environment(Environment)
        case color(String)

        /// The definition as text, which equal ones alone share.
        fileprivate var signature: String {
            switch self {
            case .command(.macro(let macro)): "macro " + macro.signature
            case .command(.command(let command)): "command " + command
            case .environment(let environment):
                "environment \(environment.isAnotherEnvironment) " + environment.beginning.signature + "|" + String(environment.end)
            case .color(let color): "color " + color
            }
        }

        /// The LaTeX a use of the name puts in its place, whose own names are looked up where it is used.
        fileprivate var texts: [String] {
            switch self {
            case .command(.macro(let macro)): [String(macro.body), String(macro.defaultArgument ?? [])]
            case .command(.command), .color: []
            case .environment(let environment):
                [String(environment.beginning.body), String(environment.beginning.defaultArgument ?? []), String(environment.end)]
            }
        }
    }

    package static let none = LaTeXMacros()

    private var definitions: [Name: Definition] = [:]

    package init() {}

    package var isEmpty: Bool { definitions.isEmpty }
    var names: some Collection<Name> { definitions.keys }

    subscript(name: Name) -> Definition? {
        get { definitions[name] }
        set { definitions[name] = newValue }
    }

    func meaning(ofCommand name: String) -> Meaning? {
        guard case .command(let meaning) = definitions[.command(name)] else { return nil }
        return meaning
    }

    func environment(named name: String) -> Environment? {
        guard case .environment(let environment) = definitions[.environment(name)] else { return nil }
        return environment
    }

    func color(named name: String) -> String? {
        guard case .color(let color) = definitions[.color(name)] else { return nil }
        return color
    }

    /// These macros with `other`'s in place of those of the same name.
    mutating func take(_ other: LaTeXMacros) {
        definitions.merge(other.definitions) { _, laterDefinition in laterDefinition }
    }

    /// Whether `latex` writes one of the names.
    package func areUsed(in latex: String) -> Bool {
        !isEmpty && Self.firstName(in: latex) { name in definitions[name] != nil } != nil
    }

    /// A text that is the same for equal macros, for a key that has to tell blocks apart.
    package var signature: String {
        guard !isEmpty else { return "" }
        return definitions.map { name, definition in "\(name)=" + definition.signature }.sorted().joined(separator: "\n")
    }

    // MARK: Names in a text

    /// The names in `texts` and, through `definition`, those that what they stand for writes in turn, with their definitions.
    static func neededMacros(by texts: [String], definition: (Name) -> Definition?) -> LaTeXMacros {
        var needed = LaTeXMacros()
        var unreadTexts = texts
        while let text = unreadTexts.popLast() {
            _ = firstName(in: text) { name in
                guard needed.definitions[name] == nil, let definition = definition(name) else { return false }
                needed.definitions[name] = definition
                unreadTexts += definition.texts
                return false
            }
        }
        return needed
    }

    /// The names of the definitions in whose place a name of `names` is written.
    func namesUsing(_ names: Set<Name>) -> [Name] {
        definitions.compactMap { name, definition in
            definition.texts.contains { text in Self.firstName(in: text, where: names.contains) != nil } ? name : nil
        }
    }

    /// The first name `text` writes that fulfils `condition`: each command, the environment of a `\begin` or an `\end`, and
    /// the color of a `\color`. Read for every formula of a note that has definitions, so it copies only names.
    static func firstName(in text: String, where condition: (Name) -> Bool) -> Name? {
        let bytes = text.utf8
        var searchStart = bytes.startIndex
        while let backslash = bytes[searchStart...].firstIndex(of: UInt8(ascii: "\\")) {
            let nameStart = bytes.index(after: backslash)
            guard nameStart < bytes.endIndex else { return nil }
            var nameEnd = bytes[nameStart...].firstIndex { byte in !isLetter(byte) } ?? bytes.endIndex
            // One sign is a name too, `\*`.
            if nameEnd == nameStart { nameEnd = text.index(after: nameStart) }
            searchStart = nameEnd
            let command = String(text[nameStart..<nameEnd])
            if condition(.command(command)) { return .command(command) }
            guard let kind = argumentKind(ofCommand: command), let argument = bracedArgument(in: text, from: nameEnd) else { continue }
            if condition(kind(argument)) { return kind(argument) }
        }
        return nil
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | 0x20)
    }

    private static func argumentKind(ofCommand command: String) -> ((String) -> Name)? {
        switch command {
        case "begin", "end": Name.environment
        case "color", "textcolor", "colorbox": Name.color
        default: nil
        }
    }

    private static func bracedArgument(in text: String, from start: String.Index) -> String? {
        guard let opening = text[start...].firstIndex(where: { character in !character.isWhitespace }), text[opening] == "{",
              let closing = text[opening...].firstIndex(of: "}") else { return nil }
        return text[text.index(after: opening)..<closing].trimmingCharacters(in: .whitespaces)
    }
}
