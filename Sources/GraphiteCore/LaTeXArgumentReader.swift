/**
 * File: LaTeXArgumentReader.swift
 * -------------------------------
 * Layer: Core
 * Description: Reads the arguments and the names of commands in a formula, as TeX reads them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// A formula being read from its beginning on: a group is one argument, and a sign after a backslash is a part of its command.
struct LaTeXArgumentReader {
    var characters: [Character]
    var position = 0
    private static let maximumNameLength = 100

    /// What stands before, between and after the parameters `#1#2` of a `\def`, up to its body; nil when they are not numbered in order.
    mutating func readArgumentSeparators() -> [[Character]]? {
        guard skipSpaces() else { return nil }
        var separators: [[Character]] = [[]]
        while position < characters.count, characters[position] != "{" {
            let character = characters[position]
            position += 1
            if character == "#" {
                guard position < characters.count, characters[position].wholeNumberValue == separators.count else { return nil }
                separators.append([])
            } else {
                guard character != "}" else { return nil }
                separators[separators.count - 1].append(character)
                guard character == "\\" else { continue }
                guard position < characters.count else { return nil }
                separators[separators.count - 1].append(characters[position])
            }
            position += 1
        }
        // A space before the body alone is there for the eye.
        if separators.dropLast().allSatisfy(\.isEmpty), separators[separators.count - 1].allSatisfy(\.isWhitespace) { separators[separators.count - 1] = [] }
        return separators
    }

    /// The arguments of a call that writes `separators` around them; nil when it does not.
    mutating func readArguments(separatedBy separators: [[Character]]) -> [[Character]]? {
        guard skipSpaces(), skip(separators[0]) else { return nil }
        var arguments: [[Character]] = []
        for separator in separators.dropFirst() {
            guard let argument = separator.isEmpty ? readArgument() : readArgument(endingBefore: separator) else { return nil }
            arguments.append(argument)
        }
        return arguments
    }

    /// Everything up to `separator`, which is read past; one written inside a group does not count. An argument that is one group
    /// loses its braces.
    mutating func readArgument(endingBefore separator: [Character]) -> [Character]? {
        let argumentStart = position
        var isOneGroup = false
        while position < characters.count {
            let argumentEnd = position
            if skip(separator) {
                return Array(isOneGroup ? characters[(argumentStart + 1)..<(argumentEnd - 1)] : characters[argumentStart..<argumentEnd])
            }
            isOneGroup = false
            switch characters[position] {
            case "{":
                guard let groupEnd = Self.groupEnd(in: characters, from: position) else { return nil }
                isOneGroup = position == argumentStart
                position = groupEnd
            case "}":
                return nil
            case "\\":
                guard readCommandName() != nil else { return nil }
            default:
                position += 1
            }
        }
        return nil
    }

    /// Steps over `text` when it stands at `position`. A command at its end is not the beginning of a longer one.
    mutating func skip(_ text: [Character]) -> Bool {
        guard characters[position...].starts(with: text) else { return false }
        let end = position + text.count
        if end < characters.count, characters[end].isLetter, Self.endsWithControlWord(text) { return false }
        position = end
        return true
    }

    /// The name of the command at `position`, letters or one sign, read past.
    mutating func readCommandName() -> String? {
        let nameStart = position + 1
        guard nameStart < characters.count else { return nil }
        position = nameStart
        while position < characters.count, characters[position].isASCII, characters[position].isLetter { position += 1 }
        if position == nameStart { position += 1 }
        return String(characters[nameStart..<position])
    }

    /// The name of the command a definition is for, in braces or without.
    mutating func readDefinedName() -> String? {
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

    /// An argument as TeX reads it: a group without its braces, a command, or one character. Nil when there is none.
    mutating func readArgument() -> [Character]? {
        guard skipSpaces(), characters[position] != "}" else { return nil }
        let argumentStart = position
        switch characters[position] {
        case "{":
            guard let groupEnd = Self.groupEnd(in: characters, from: position) else { return nil }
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
    mutating func readBracketedArgument() -> [Character]? {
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
    mutating func skipSpaces() -> Bool {
        while position < characters.count, characters[position].isWhitespace { position += 1 }
        return position < characters.count
    }

    /// The offset just past the brace that closes the one at `openingOffset`; nil when none does.
    static func groupEnd(in characters: [Character], from openingOffset: Int) -> Int? {
        var depth = 0
        var offset = openingOffset
        while offset < characters.count {
            switch characters[offset] {
            case "\\": offset += 1
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth == 0 { return offset + 1 }
            default: break
            }
            offset += 1
        }
        return nil
    }

    /// Whether the brace at `offset` opens the comma of a number, `0{,}5`. The typesetter puts the room of a list after a comma, in
    /// braces or not.
    static func isDecimalComma(in characters: [Character], at offset: Int) -> Bool {
        offset > 0 && offset + 3 < characters.count && characters[offset + 1] == "," && characters[offset + 2] == "}"
            && characters[offset - 1].isNumber && characters[offset + 3].isNumber
    }

    /// Whether `text` ends in a command of letters, which a letter after it would become a part of.
    static func endsWithControlWord(_ text: [Character]) -> Bool {
        // No name is longer. The limit keeps a macro called many times among letters from reading them all each time.
        guard let nameStart = text.suffix(maximumNameLength).lastIndex(where: { character in !(character.isASCII && character.isLetter) }).map({ $0 + 1 })
        else { return false }
        guard nameStart < text.count else { return false }
        let backslashCount = text[..<nameStart].reversed().prefix { character in character == "\\" }.count
        return !backslashCount.isMultiple(of: 2)
    }
}
