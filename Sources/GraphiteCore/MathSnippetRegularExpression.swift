/**
 * File: MathSnippetRegularExpression.swift
 * ----------------------------------------
 * Layer: Core
 * Description: A snippet's JavaScript regular expression, rewritten for Foundation's engine so it matches the same text,
 *              with the characters a match can end with.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// The characters a trigger can end with. A snippet is checked only for a key that can
/// complete it, which leaves a handful of the 200 of a real vault to try at each key.
struct MathSnippetFinalCharacters: Equatable, Sendable {
    /// One bit for each ASCII character.
    private var lowBits: UInt64 = 0
    private var highBits: UInt64 = 0
    private(set) var includesOtherCharacters = false

    static let none = MathSnippetFinalCharacters()
    static let all: MathSnippetFinalCharacters = {
        var characters = MathSnippetFinalCharacters()
        characters.lowBits = .max
        characters.highBits = .max
        characters.includesOtherCharacters = true
        return characters
    }()

    init() {}

    init(_ unit: UInt16) { insert(unit) }

    mutating func insert(_ unit: UInt16) {
        switch unit {
        case 0..<64: lowBits |= 1 << UInt64(unit)
        case 64..<128: highBits |= 1 << UInt64(unit - 64)
        default: includesOtherCharacters = true
        }
    }

    mutating func formUnion(_ other: MathSnippetFinalCharacters) {
        lowBits |= other.lowBits
        highBits |= other.highBits
        includesOtherCharacters = includesOtherCharacters || other.includesOtherCharacters
    }

    /// Every character the set leaves out; non-ASCII characters are never ruled out.
    var inverted: MathSnippetFinalCharacters {
        var characters = self
        characters.lowBits = ~lowBits
        characters.highBits = ~highBits
        characters.includesOtherCharacters = true
        return characters
    }

    /// With both cases of each letter, for a pattern that ignores case.
    var ignoringCase: MathSnippetFinalCharacters {
        var characters = self
        for upperCase in UInt16(0x41)...0x5A {
            let lowerCase = upperCase + 0x20
            if contains(upperCase) { characters.insert(lowerCase) }
            if contains(lowerCase) { characters.insert(upperCase) }
        }
        // Two letters outside ASCII are cases of k and s.
        characters.includesOtherCharacters = true
        return characters
    }

    func contains(_ unit: UInt16) -> Bool {
        switch unit {
        case 0..<64: lowBits & (1 << UInt64(unit)) != 0
        case 64..<128: highBits & (1 << UInt64(unit - 64)) != 0
        default: includesOtherCharacters
        }
    }
}

/// A JavaScript regular expression, written so that `NSRegularExpression` matches what
/// JavaScript would: ASCII `\d`, `\w` and `\b`, a literal `{`, `$` only at the very end,
/// group names with `_`.
struct MathSnippetPatternTranslation: Equatable, Sendable {
    let pattern: String
    let options: NSRegularExpression.Options
    /// The number of each named group, counted from 1 as groups are.
    let groupNumbers: [String: Int]
    let finalCharacters: MathSnippetFinalCharacters

    static func == (left: MathSnippetPatternTranslation, right: MathSnippetPatternTranslation) -> Bool {
        left.pattern == right.pattern && left.options.rawValue == right.options.rawValue && left.groupNumbers == right.groupNumbers
            && left.finalCharacters == right.finalCharacters
    }

    /// Nil for a pattern JavaScript would refuse too, such as one with an unclosed group.
    init?(source: String, flags: String) {
        var translator = MathSnippetPatternTranslator(source: source, flags: flags)
        guard let sequence = translator.translate() else { return nil }
        pattern = translator.output
        groupNumbers = translator.groupNumbers
        var options: NSRegularExpression.Options = []
        if flags.contains("i") { options.insert(.caseInsensitive) }
        if flags.contains("m") { options.insert(.anchorsMatchLines) }
        self.options = options
        // A pattern that can match nothing, or that ends with an anchor, says little about the last character.
        let finals = sequence.canBeEmpty ? MathSnippetFinalCharacters.all : sequence.finalCharacters
        finalCharacters = flags.contains("i") ? finals.ignoringCase : finals
    }
}

private struct MathSnippetPatternTranslator {
    /// What part of a pattern can end with, and whether it can match no character at all.
    struct Ending {
        var finalCharacters = MathSnippetFinalCharacters.none
        var canBeEmpty = true

        /// This part followed by `next`.
        func followed(by next: Ending) -> Ending {
            guard next.canBeEmpty else { return next }
            var finals = next.finalCharacters
            finals.formUnion(finalCharacters)
            return Ending(finalCharacters: finals, canBeEmpty: canBeEmpty)
        }
    }

    private static let digits = "0-9", wordCharacters = "A-Za-z0-9_"
    /// JavaScript's white space.
    private static let spaces = #"\t-\r\p{Z}\uFEFF"#
    private static let wordBoundary = "(?:(?<=[A-Za-z0-9_])(?![A-Za-z0-9_])|(?<![A-Za-z0-9_])(?=[A-Za-z0-9_]))"
    private static let notWordBoundary = "(?:(?<=[A-Za-z0-9_])(?=[A-Za-z0-9_])|(?<![A-Za-z0-9_])(?![A-Za-z0-9_]))"
    private static let maximumDepth = 100

    private let units: [UInt16]
    private let flags: String
    private var position = 0
    private var depth = 0
    private var groupCount = 0
    private(set) var output = ""
    private(set) var groupNumbers: [String: Int] = [:]

    init(source: String, flags: String) {
        units = flags.contains("u") || flags.contains("v") ? Self.withCharactersForCodePoints(Array(source.utf16)) : Array(source.utf16)
        self.flags = flags
        groupNumbers = Self.groupNumbers(in: units)
    }

    private var current: UInt16? { position < units.count ? units[position] : nil }

    private func isAt(_ text: String) -> Bool { units[position...].starts(with: text.utf16) }

    mutating func translate() -> Ending? {
        guard let ending = translateAlternatives() else { return nil }
        // Anything left is a `)` without its `(`.
        return position == units.count ? ending : nil
    }

    /// `\u{1F44D}`, which only the flags `u` and `v` know, as the character it names, or as `\u` with four digits.
    private static func withCharactersForCodePoints(_ units: [UInt16]) -> [UInt16] {
        var written: [UInt16] = []
        var index = 0
        while index < units.count {
            guard units[index] == UInt16(UInt8(ascii: "\\")), index + 1 < units.count else {
                written.append(units[index])
                index += 1
                continue
            }
            if units[index...].starts(with: #"\u{"#.utf16), let end = units[index...].firstIndex(of: UInt16(UInt8(ascii: "}"))),
               let scalar = UInt32(String(decoding: units[(index + 3)..<end], as: UTF16.self), radix: 16).flatMap(Unicode.Scalar.init) {
                written += scalar.value > 0xFFFF ? Array(String(scalar).utf16) : Array(String(format: #"\u%04x"#, scalar.value).utf16)
                index = end + 1
            } else {
                written += units[index...(index + 1)]
                index += 2
            }
        }
        return written
    }

    /// Names are read first, as `\k<name>` may come before its group.
    private static func groupNumbers(in units: [UInt16]) -> [String: Int] {
        var numbers: [String: Int] = [:]
        var count = 0
        var isInClass = false
        var index = 0
        while index < units.count {
            switch units[index] {
            case UInt16(UInt8(ascii: "\\")): index += 1
            case UInt16(UInt8(ascii: "[")): isInClass = true
            case UInt16(UInt8(ascii: "]")): isInClass = false
            case UInt16(UInt8(ascii: "(")) where !isInClass:
                let rest = units[(index + 1)...]
                if !rest.starts(with: "?".utf16) {
                    count += 1
                } else if rest.starts(with: "?<".utf16), !rest.starts(with: "?<=".utf16), !rest.starts(with: "?<!".utf16) {
                    count += 1
                    let name = rest.dropFirst(2).prefix { unit in unit != UInt16(UInt8(ascii: ">")) }
                    numbers[String(decoding: name, as: UTF16.self)] = count
                }
            default: break
            }
            index += 1
        }
        return numbers
    }

    private mutating func translateAlternatives() -> Ending? {
        guard depth < Self.maximumDepth else { return nil }
        depth += 1
        defer { depth -= 1 }
        guard var ending = translateSequence() else { return nil }
        while current == UInt16(UInt8(ascii: "|")) {
            position += 1
            output += "|"
            guard let alternative = translateSequence() else { return nil }
            ending.finalCharacters.formUnion(alternative.finalCharacters)
            ending.canBeEmpty = ending.canBeEmpty || alternative.canBeEmpty
        }
        return ending
    }

    private mutating func translateSequence() -> Ending? {
        var ending = Ending()
        while let unit = current, unit != UInt16(UInt8(ascii: "|")), unit != UInt16(UInt8(ascii: ")")) {
            guard var atom = translateAtom() else { return nil }
            if translateQuantifier() == .mayMatchNothing { atom.canBeEmpty = true }
            ending = ending.followed(by: atom)
        }
        return ending
    }

    // MARK: Quantifiers

    private enum Quantifier { case none, atLeastOne, mayMatchNothing }

    private mutating func translateQuantifier() -> Quantifier {
        guard let unit = current else { return .none }
        let quantifier: Quantifier
        switch unit {
        case UInt16(UInt8(ascii: "*")), UInt16(UInt8(ascii: "?")):
            quantifier = .mayMatchNothing
            output += unit == UInt16(UInt8(ascii: "*")) ? "*" : "?"
            position += 1
        case UInt16(UInt8(ascii: "+")):
            quantifier = .atLeastOne
            output += "+"
            position += 1
        case UInt16(UInt8(ascii: "{")):
            guard let length = boundsLength else { return .none }
            let bounds = String(decoding: units[position..<(position + length)], as: UTF16.self)
            quantifier = bounds.dropFirst().hasPrefix("0") ? .mayMatchNothing : .atLeastOne
            output += bounds
            position += length
        default: return .none
        }
        if current == UInt16(UInt8(ascii: "?")) {
            output += "?"
            position += 1
        }
        return quantifier
    }

    /// The length of `{2}`, `{2,}` or `{2,3}` at the position; nil for a `{` that is only a character.
    private var boundsLength: Int? {
        var index = position + 1
        func skipDigits() -> Bool {
            let start = index
            while index < units.count, (0x30...0x39).contains(units[index]) { index += 1 }
            return index > start
        }
        guard skipDigits() else { return nil }
        if index < units.count, units[index] == UInt16(UInt8(ascii: ",")) {
            index += 1
            _ = skipDigits()
        }
        guard index < units.count, units[index] == UInt16(UInt8(ascii: "}")) else { return nil }
        return index + 1 - position
    }

    // MARK: Atoms

    private mutating func translateAtom() -> Ending? {
        guard let unit = current else { return nil }
        switch unit {
        case UInt16(UInt8(ascii: "(")): return translateGroup()
        case UInt16(UInt8(ascii: "[")): return translateClass()
        case UInt16(UInt8(ascii: "\\")): return translateEscape()
        case UInt16(UInt8(ascii: "^")):
            position += 1
            output += "^"
            return Ending()
        case UInt16(UInt8(ascii: "$")):
            position += 1
            // Without `m`, Foundation's `$` also matches before a last line break.
            output += flags.contains("m") ? "$" : #"\z"#
            return Ending()
        case UInt16(UInt8(ascii: ".")):
            position += 1
            output += flags.contains("s") ? #"[\s\S]"# : #"[^\n\r\u2028\u2029]"#
            return Ending(finalCharacters: .all, canBeEmpty: false)
        case UInt16(UInt8(ascii: "*")), UInt16(UInt8(ascii: "+")), UInt16(UInt8(ascii: "?")): return nil
        default:
            position += 1
            return literal(unit)
        }
    }

    private mutating func literal(_ unit: UInt16) -> Ending {
        appendLiteral(unit)
        return Ending(finalCharacters: MathSnippetFinalCharacters(unit), canBeEmpty: false)
    }

    /// A character that stands for itself, escaped where Foundation would read it as a sign.
    private mutating func appendLiteral(_ unit: UInt16) {
        if UTF16.isSurrogate(unit) {
            // Both halves are needed to write the character; a lone half matches nothing.
            if UTF16.isLeadSurrogate(unit), let next = current, UTF16.isTrailSurrogate(next) {
                position += 1
                output += String(decoding: [unit, next], as: UTF16.self)
            } else {
                output += #"\uFFFF"#
            }
            return
        }
        guard let scalar = Unicode.Scalar(unit) else { return }
        let needsEscape = scalar.isASCII && !Self.isLetterOrDigit(unit) && unit > 0x20
        if needsEscape { output += "\\" }
        output.unicodeScalars.append(scalar)
    }

    private static func isLetterOrDigit(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A: true
        default: false
        }
    }

    private mutating func translateGroup() -> Ending? {
        position += 1
        var isLookaround = false, ignoresCase = false
        if isAt("?<=") || isAt("?<!") {
            output += "(" + String(decoding: units[position..<(position + 3)], as: UTF16.self)
            position += 3
            isLookaround = true
        } else if isAt("?=") || isAt("?!") {
            output += "(" + String(decoding: units[position..<(position + 2)], as: UTF16.self)
            position += 2
            isLookaround = true
        } else if isAt("?:") {
            output += "(?:"
            position += 2
        } else if isAt("?i:") {
            output += "(?i:"
            position += 3
            ignoresCase = true
        } else if isAt("?<") {
            // Foundation's group names allow no `_`: the group is numbered instead.
            guard let end = units[position...].firstIndex(of: UInt16(UInt8(ascii: ">"))) else { return nil }
            position = end + 1
            output += "("
        } else if isAt("?") {
            return nil
        } else {
            output += "("
        }
        guard var ending = translateAlternatives(), current == UInt16(UInt8(ascii: ")")) else { return nil }
        position += 1
        output += ")"
        if ignoresCase { ending.finalCharacters = ending.finalCharacters.ignoringCase }
        return isLookaround ? Ending() : ending
    }

    private mutating func translateEscape() -> Ending? {
        position += 1
        guard let unit = current else { return nil }
        position += 1
        guard let scalar = Unicode.Scalar(unit) else { return literal(unit) }
        switch Character(scalar) {
        case "b": output += Self.wordBoundary; return Ending()
        case "B": output += Self.notWordBoundary; return Ending()
        case "k" where current == UInt16(UInt8(ascii: "<")):
            guard let end = units[position...].firstIndex(of: UInt16(UInt8(ascii: ">"))) else { return nil }
            let name = String(decoding: units[(position + 1)..<end], as: UTF16.self)
            guard let number = groupNumbers[name] else { return nil }
            position = end + 1
            output += "(?:\\\(number))"
            return Ending(finalCharacters: .all, canBeEmpty: true)
        case "1"..."9":
            var number = String(scalar)
            while let digit = current, (0x30...0x39).contains(digit) { number += String(decoding: [digit], as: UTF16.self); position += 1 }
            output += "(?:\\\(number))"
            return Ending(finalCharacters: .all, canBeEmpty: true)
        default:
            if let (text, characters) = classEscape(Character(scalar)) {
                output += "[" + text + "]"
                return Ending(finalCharacters: characters, canBeEmpty: false)
            }
            return literal(characterEscape(unit))
        }
    }

    /// `\d`, `\w`, `\s` and their opposites, as the inside of a bracketed set.
    private mutating func classEscape(_ letter: Character) -> (text: String, characters: MathSnippetFinalCharacters)? {
        var digits = MathSnippetFinalCharacters()
        for unit in UInt16(0x30)...0x39 { digits.insert(unit) }
        var words = digits
        for unit in Array(UInt16(0x41)...0x5A) + Array(UInt16(0x61)...0x7A) + [0x5F] { words.insert(unit) }
        var spaces = MathSnippetFinalCharacters()
        for unit in Array(UInt16(0x09)...0x0D) + [0x20, 0xA0] { spaces.insert(unit) }
        switch letter {
        case "d": return (Self.digits, digits)
        case "D": return ("[^\(Self.digits)]", digits.inverted)
        case "w": return (Self.wordCharacters, words)
        case "W": return ("[^\(Self.wordCharacters)]", words.inverted)
        case "s": return (Self.spaces, spaces)
        case "S": return ("[^\(Self.spaces)]", spaces.inverted)
        case "p", "P":
            guard flags.contains("u") || flags.contains("v"), current == UInt16(UInt8(ascii: "{")),
                  let end = units[position...].firstIndex(of: UInt16(UInt8(ascii: "}"))) else { return nil }
            let property = String(decoding: units[position...end], as: UTF16.self)
            position = end + 1
            return ("\\\(letter)\(property)", .all)
        default: return nil
        }
    }

    /// The character an escape such as `\n` or `\u00e9` stands for; any other escaped character is itself.
    private mutating func characterEscape(_ unit: UInt16) -> UInt16 {
        switch unit {
        case UInt16(UInt8(ascii: "n")): return 0x0A
        case UInt16(UInt8(ascii: "r")): return 0x0D
        case UInt16(UInt8(ascii: "t")): return 0x09
        case UInt16(UInt8(ascii: "v")): return 0x0B
        case UInt16(UInt8(ascii: "f")): return 0x0C
        case UInt16(UInt8(ascii: "0")): return 0
        case UInt16(UInt8(ascii: "x")): return hexadecimal(digitCount: 2) ?? unit
        case UInt16(UInt8(ascii: "u")): return hexadecimal(digitCount: 4) ?? unit
        default: return unit
        }
    }

    private mutating func hexadecimal(digitCount: Int) -> UInt16? {
        guard position + digitCount <= units.count,
              let value = UInt16(String(decoding: units[position..<(position + digitCount)], as: UTF16.self), radix: 16) else { return nil }
        position += digitCount
        return value
    }

    // MARK: Sets

    private mutating func translateClass() -> Ending? {
        position += 1
        let isInverted = current == UInt16(UInt8(ascii: "^"))
        if isInverted { position += 1 }
        if current == UInt16(UInt8(ascii: "]")) {
            // JavaScript's `[]` matches nothing and `[^]` anything.
            position += 1
            output += isInverted ? #"[\s\S]"# : "(?!)"
            return Ending(finalCharacters: isInverted ? .all : .none, canBeEmpty: false)
        }
        output += isInverted ? "[^" : "["
        var characters = MathSnippetFinalCharacters()
        var rangeStart: UInt16?
        while let unit = current, unit != UInt16(UInt8(ascii: "]")) {
            position += 1
            if unit == UInt16(UInt8(ascii: "-")), let start = rangeStart, let next = current, next != UInt16(UInt8(ascii: "]")) {
                rangeStart = nil
                let saved = position
                guard let end = classCharacter(), end >= start else { position = saved; output += #"\-"#; characters.insert(unit); continue }
                output += "-"
                appendLiteral(end)
                for character in start...end { characters.insert(character) }
                continue
            }
            if unit == UInt16(UInt8(ascii: "\\")), let next = current, let scalar = Unicode.Scalar(next) {
                position += 1
                if let (text, escaped) = classEscape(Character(scalar)) {
                    output += text
                    characters.formUnion(escaped)
                    rangeStart = nil
                    continue
                }
                // In a set, `\b` is a backspace.
                let character = next == UInt16(UInt8(ascii: "b")) ? 0x08 : characterEscape(next)
                appendLiteral(character)
                characters.insert(character)
                rangeStart = character
                continue
            }
            appendLiteral(unit)
            characters.insert(unit)
            rangeStart = unit
        }
        guard current != nil else { return nil }
        position += 1
        output += "]"
        return Ending(finalCharacters: isInverted ? characters.inverted : characters, canBeEmpty: false)
    }

    /// A single character at the end of a range; nil for `\d` and its like.
    private mutating func classCharacter() -> UInt16? {
        guard let unit = current else { return nil }
        position += 1
        guard unit == UInt16(UInt8(ascii: "\\")) else { return unit }
        guard let escaped = current else { return nil }
        position += 1
        if "dDwWsSpP".utf16.contains(escaped) { return nil }
        return escaped == UInt16(UInt8(ascii: "b")) ? 0x08 : characterEscape(escaped)
    }
}
