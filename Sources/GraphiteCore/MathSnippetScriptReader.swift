/**
 * File: MathSnippetScriptReader.swift
 * -----------------------------------
 * Layer: Core
 * Description: Reads the JavaScript array or object of a LaTeX Suite snippet or variable file without running it: strings,
 *              regular expressions, comments and trailing commas, with functions kept as code.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// The value a LaTeX Suite file exports. An element that cannot be read is left out and
/// reported; the ones after it are still read.
struct MathSnippetScript: Equatable, Sendable {
    let source: String
    let exported: MathSnippetScriptValue
    /// Where the exported value starts in the source, and where `export default` was written
    /// before it (an empty range when it was not, as in LaTeX Suite's older files).
    let exportedOffset: Int
    let exportKeywords: NSRange
    /// The offsets of elements that could not be read.
    let unreadableOffsets: [Int]

    /// Nil when the text exports nothing that can be read.
    init?(source: String) {
        var reader = MathSnippetScriptReader(source: source)
        guard let start = reader.moveToExportedValue() else { return nil }
        self.source = source
        exportKeywords = start
        reader.skipOpeningParentheses()
        exportedOffset = reader.position
        guard let value = reader.readValue() else { return nil }
        exported = value
        unreadableOffsets = reader.unreadableOffsets
    }

    /// The line of a UTF-16 offset, from 1.
    func line(at offset: Int) -> Int {
        source.utf16.prefix(offset).reduce(1) { line, codeUnit in codeUnit == MathSnippetScriptReader.lineFeed ? line + 1 : line }
    }
}

/// A tolerant reader for JavaScript literals. It understands enough of the language's
/// lexical rules (comments, strings, templates, regular expressions) to find where an
/// expression it does not evaluate ends.
struct MathSnippetScriptReader {
    static let lineFeed = UInt16(UInt8(ascii: "\n"))
    /// Deep enough for any real file; nesting beyond it is refused instead of recursing on.
    private static let maximumDepth = 64

    private let units: [UInt16]
    private(set) var position = 0
    private(set) var unreadableOffsets: [Int] = []
    private var depth = 0
    private var templateDepth = 0

    init(source: String) {
        units = Array(source.utf16)
    }

    // MARK: Characters

    private func unit(at offset: Int) -> UInt16? { offset < units.count && offset >= 0 ? units[offset] : nil }
    private var current: UInt16? { unit(at: position) }

    private func isAt(_ text: StaticString) -> Bool {
        text.withUTF8Buffer { bytes in
            guard position + bytes.count <= units.count else { return false }
            return bytes.enumerated().allSatisfy { index, byte in units[position + index] == UInt16(byte) }
        }
    }

    private func text(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }

    static func isIdentifierUnit(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x5F, 0x24: true // digits, letters, _ and $
        default: unit > 0x7F && !isSpace(unit)
        }
    }

    private static func isSpace(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x09...0x0D, 0x20, 0xA0, 0x2028, 0x2029, 0xFEFF: true
        default: false
        }
    }

    /// Skips white space and comments.
    private mutating func skipTrivia() {
        while let unit = current {
            if Self.isSpace(unit) {
                position += 1
            } else if isAt("//") {
                while let unit = current, unit != Self.lineFeed { position += 1 }
            } else if isAt("/*") {
                position += 2
                while position < units.count, !isAt("*/") { position += 1 }
                position = min(position + 2, units.count)
            } else {
                return
            }
        }
    }

    private mutating func readIdentifier() -> String? {
        let start = position
        while let unit = current, Self.isIdentifierUnit(unit) { position += 1 }
        return position > start ? text(start..<position) : nil
    }

    // MARK: The exported value

    /// Moves to the value after `export default`, or to the file's only expression when the
    /// words are not there. Returns the words' range, empty when they are missing.
    mutating func moveToExportedValue() -> NSRange? {
        skipTrivia()
        let firstExpression = position
        var candidate = position
        while candidate < units.count {
            position = candidate
            if let unit = current, Self.isIdentifierUnit(unit), let word = readIdentifier() {
                if word == "export" {
                    skipTrivia()
                    if readIdentifier() == "default" {
                        let keywords = NSRange(location: candidate, length: position - candidate)
                        skipTrivia()
                        return keywords
                    }
                }
                candidate = max(position, candidate + 1)
            } else if !skipToken(previousSignificant: nil) {
                break
            } else {
                candidate = max(position, candidate + 1)
            }
            position = candidate
            skipTrivia()
            candidate = position
        }
        position = firstExpression
        guard isAt("[") || isAt("{") || isAt("(") else { return nil }
        return NSRange(location: firstExpression, length: 0)
    }

    /// Moves to the list or the object in `([…])` and `({…})`, a common way to write one that
    /// stands alone. Parentheses around something else are left to be read as code.
    mutating func skipOpeningParentheses() {
        let start = position
        while isAt("(") {
            position += 1
            skipTrivia()
        }
        if !isAt("["), !isAt("{") { position = start }
    }

    // MARK: Values

    /// The value at the position. An expression that is not a plain value is read as code;
    /// nil only at the end of the text or where nothing can be read.
    mutating func readValue() -> MathSnippetScriptValue? {
        skipTrivia()
        let start = position
        guard let unit = current, unit != UInt16(UInt8(ascii: ",")) else { return nil }
        guard depth < Self.maximumDepth else { return nil }
        depth += 1
        defer { depth -= 1 }
        if let value = readPlainValue() {
            let end = position
            skipTrivia()
            if isAtEndOfExpression { return value }
            if case .string(let firstPart) = value, let joined = readJoinedStrings(after: firstPart) { return .string(joined) }
            position = end
        }
        position = start
        guard skipExpression(), position > start else { return nil }
        var end = position
        while end > start, Self.isSpace(units[end - 1]) { end -= 1 }
        return .code(NSRange(location: start, length: end - start))
    }

    private var isAtEndOfExpression: Bool {
        current == nil || isAt(",") || isAt("]") || isAt("}") || isAt(")") || isAt(";")
            // The exported array is followed by whatever the file declares next.
            || depth == 1
    }

    /// `"a" + "b"`, which long replacements are written as.
    private mutating func readJoinedStrings(after firstPart: String) -> String? {
        var joined = firstPart
        while isAt("+") {
            position += 1
            skipTrivia()
            guard case .string(let part)? = readPlainValue() else { return nil }
            joined += part
            skipTrivia()
        }
        return isAtEndOfExpression ? joined : nil
    }

    private mutating func readPlainValue() -> MathSnippetScriptValue? {
        guard let unit = current else { return nil }
        switch unit {
        case UInt16(UInt8(ascii: "\"")), UInt16(UInt8(ascii: "'")): return readString().map(MathSnippetScriptValue.string)
        case UInt16(UInt8(ascii: "`")): return readTemplate(isRaw: false).map(MathSnippetScriptValue.string)
        case UInt16(UInt8(ascii: "/")): return readRegularExpression()
        case UInt16(UInt8(ascii: "[")): return readArray()
        case UInt16(UInt8(ascii: "{")): return readObject()
        case 0x30...0x39, UInt16(UInt8(ascii: "-")), UInt16(UInt8(ascii: ".")): return readNumber()
        default: return readWord()
        }
    }

    private mutating func readWord() -> MathSnippetScriptValue? {
        if isAt("String.raw`") {
            position += "String.raw".utf16.count
            return readTemplate(isRaw: true).map(MathSnippetScriptValue.string)
        }
        switch readIdentifier() {
        case "true": return .bool(true)
        case "false": return .bool(false)
        case "null", "undefined": return .nothing
        default: return nil
        }
    }

    private mutating func readNumber() -> MathSnippetScriptValue? {
        let start = position
        if isAt("-") { position += 1 }
        while let unit = current, Self.isIdentifierUnit(unit) || unit == UInt16(UInt8(ascii: ".")) { position += 1 }
        return Double(text(start..<position)).map(MathSnippetScriptValue.number)
    }

    private mutating func readArray() -> MathSnippetScriptValue? {
        position += 1
        var elements: [MathSnippetScriptValue.Element] = []
        while true {
            skipTrivia()
            guard current != nil else { return elements.isEmpty ? nil : .array(elements) }
            if isAt("]") { position += 1; return .array(elements) }
            if isAt(",") { position += 1; continue }
            let offset = position
            if let value = readValue() {
                elements.append(MathSnippetScriptValue.Element(offset: offset, value: value))
                skipTrivia()
                if isAt(",") || isAt("]") || current == nil { continue }
            }
            // The element is not one JavaScript would read: it is left out, and the next one
            // starts after the comma that ends it.
            unreadableOffsets.append(offset)
            if position == offset { position += 1 }
            _ = skipExpression()
            if isAt("}") || isAt(")") || isAt(";") { position += 1 }
        }
    }

    private mutating func readObject() -> MathSnippetScriptValue? {
        position += 1
        var members: [MathSnippetScriptValue.Member] = []
        while true {
            skipTrivia()
            guard let unit = current else { return nil }
            if isAt("}") { position += 1; return .object(members) }
            if isAt(",") { position += 1; continue }
            let nameStart = position
            let isQuoted = unit == UInt16(UInt8(ascii: "\"")) || unit == UInt16(UInt8(ascii: "'"))
            guard let name = isQuoted ? readString() : readIdentifier() else { return nil }
            skipTrivia()
            if isAt(":") {
                position += 1
                guard let value = readValue() else { return nil }
                members.append(MathSnippetScriptValue.Member(name: name, value: value))
            } else if isAt("(") {
                // A method: `replacement(match) { … }`.
                guard skipBalanced(), skipToOpeningBrace(), skipBalanced() else { return nil }
                members.append(MathSnippetScriptValue.Member(name: name, value: .code(NSRange(location: nameStart, length: position - nameStart))))
            } else if isAt(",") || isAt("}") {
                // `{ trigger }`, the shorthand for a variable of that name.
                members.append(MathSnippetScriptValue.Member(name: name, value: .code(NSRange(location: nameStart, length: position - nameStart))))
            } else {
                return nil
            }
            skipTrivia()
            guard isAt(",") || isAt("}") else { return nil }
        }
    }

    private mutating func skipToOpeningBrace() -> Bool {
        skipTrivia()
        return isAt("{")
    }

    // MARK: Strings

    private mutating func readString() -> String? {
        guard let quote = current else { return nil }
        position += 1
        var characters: [UInt16] = []
        while let unit = current {
            position += 1
            if unit == quote { return String(decoding: characters, as: UTF16.self) }
            if unit == Self.lineFeed { return nil }
            if unit == UInt16(UInt8(ascii: "\\")) { readEscape(into: &characters) } else { characters.append(unit) }
        }
        return nil
    }

    /// A template without `${…}`: one with an expression in it has to be run.
    private mutating func readTemplate(isRaw: Bool) -> String? {
        position += 1
        var characters: [UInt16] = []
        while let unit = current {
            if isAt("${") { return nil }
            position += 1
            if unit == UInt16(UInt8(ascii: "`")) { return String(decoding: characters, as: UTF16.self) }
            if unit == UInt16(UInt8(ascii: "\\")) {
                if isRaw {
                    characters.append(unit)
                    if let escaped = current { characters.append(escaped); position += 1 }
                } else {
                    readEscape(into: &characters)
                }
            } else {
                characters.append(unit)
            }
        }
        return nil
    }

    /// The character after a backslash, with the position after the backslash.
    private mutating func readEscape(into characters: inout [UInt16]) {
        guard let unit = current else { return }
        position += 1
        switch unit {
        case UInt16(UInt8(ascii: "n")): characters.append(0x0A)
        case UInt16(UInt8(ascii: "t")): characters.append(0x09)
        case UInt16(UInt8(ascii: "r")): characters.append(0x0D)
        case UInt16(UInt8(ascii: "b")): characters.append(0x08)
        case UInt16(UInt8(ascii: "f")): characters.append(0x0C)
        case UInt16(UInt8(ascii: "v")): characters.append(0x0B)
        case UInt16(UInt8(ascii: "0")): characters.append(0)
        case Self.lineFeed: break // A line continued in the source.
        case UInt16(UInt8(ascii: "x")): if let value = readHexadecimal(digitCount: 2) { characters += Array(value.utf16) }
        case UInt16(UInt8(ascii: "u")):
            if isAt("{") {
                let start = position + 1
                while let unit = current, unit != UInt16(UInt8(ascii: "}")) { position += 1 }
                if let scalar = UInt32(text(start..<max(start, position)), radix: 16).flatMap(Unicode.Scalar.init) { characters += Array(String(scalar).utf16) }
                if current != nil { position += 1 }
            } else if position + 4 <= units.count, let value = UInt16(text(position..<(position + 4)), radix: 16) {
                characters.append(value)
                position += 4
            }
        default: characters.append(unit)
        }
    }

    private mutating func readHexadecimal(digitCount: Int) -> String? {
        guard position + digitCount <= units.count,
              let scalar = UInt32(text(position..<(position + digitCount)), radix: 16).flatMap(Unicode.Scalar.init) else { return nil }
        position += digitCount
        return String(scalar)
    }

    private mutating func readRegularExpression() -> MathSnippetScriptValue? {
        let start = position + 1
        guard skipRegularExpressionBody() else { return nil }
        let source = text(start..<(position - 1))
        let flags = readIdentifier() ?? ""
        return .regularExpression(source: source, flags: flags)
    }

    /// Moves past `/…/`; false when the line ends first.
    private mutating func skipRegularExpressionBody() -> Bool {
        position += 1
        var isInClass = false
        while let unit = current, unit != Self.lineFeed {
            position += 1
            switch unit {
            // The text may end at the backslash.
            case UInt16(UInt8(ascii: "\\")): position = min(position + 1, units.count)
            case UInt16(UInt8(ascii: "[")): isInClass = true
            case UInt16(UInt8(ascii: "]")): isInClass = false
            case UInt16(UInt8(ascii: "/")) where !isInClass: return true
            default: break
            }
        }
        return false
    }

    // MARK: Skipping code

    /// Moves to the `,`, `]`, `}`, `)` or `;` that ends the expression at the position.
    private mutating func skipExpression() -> Bool {
        var previous: UInt16?
        while true {
            skipTrivia()
            guard current != nil else { return true }
            if isAt(",") || isAt("]") || isAt("}") || isAt(")") || isAt(";") { return true }
            let start = position
            guard skipToken(previousSignificant: previous) else { return false }
            previous = position > start ? units[position - 1] : nil
        }
    }

    /// Moves past the bracketed code at the position, whatever it holds.
    private mutating func skipBalanced() -> Bool {
        let opening = isAt("(") || isAt("[") || isAt("{")
        guard opening else { return false }
        position += 1
        var level = 1
        var previous: UInt16? = UInt16(UInt8(ascii: "("))
        while level > 0 {
            skipTrivia()
            guard let unit = current else { return false }
            switch unit {
            case UInt16(UInt8(ascii: "(")), UInt16(UInt8(ascii: "[")), UInt16(UInt8(ascii: "{")): level += 1; position += 1
            case UInt16(UInt8(ascii: ")")), UInt16(UInt8(ascii: "]")), UInt16(UInt8(ascii: "}")): level -= 1; position += 1
            default:
                guard skipToken(previousSignificant: previous) else { return false }
            }
            previous = units[position - 1]
        }
        return true
    }

    /// Moves past one string, template, regular expression, word, bracketed group or sign.
    /// A `/` starts a regular expression unless something that has a value comes before it.
    private mutating func skipToken(previousSignificant previous: UInt16?) -> Bool {
        guard let unit = current else { return false }
        switch unit {
        case UInt16(UInt8(ascii: "\"")), UInt16(UInt8(ascii: "'")): return readString() != nil
        case UInt16(UInt8(ascii: "`")): return skipTemplate()
        case UInt16(UInt8(ascii: "/")):
            let followsValue = previous.map { previous in
                Self.isIdentifierUnit(previous) || previous == UInt16(UInt8(ascii: ")")) || previous == UInt16(UInt8(ascii: "]"))
            } ?? false
            if followsValue, !followsKeyword { position += 1; return true }
            guard skipRegularExpressionBody() else { return false }
            _ = readIdentifier()
            return true
        case UInt16(UInt8(ascii: "(")), UInt16(UInt8(ascii: "[")), UInt16(UInt8(ascii: "{")): return skipBalanced()
        default:
            if readIdentifier() == nil { position += 1 }
            return true
        }
    }

    // MARK: Loops and functions

    /// Where a program can be asked whether its time is up.
    struct CheckPlaces {
        /// The conditions of the `while` and `for (…; …; …)` loops, an empty range for a loop without one.
        var loopConditions: [Range<Int>] = []
        /// Where the statements of a `function` or of an arrow function begin, after their `{`.
        var functionStatements: [Int] = []
        /// Where the expression an arrow function answers with begins.
        var arrowExpressions: [Int] = []
    }

    /// The loops and functions from the position on. Those written in a template's `${…}` are not found.
    mutating func checkPlaces() -> CheckPlaces {
        var places = CheckPlaces()
        var previous: UInt16?
        while true {
            skipTrivia()
            guard let unit = current else { return places }
            let start = position
            if isAt("=>") {
                position += 2
                skipTrivia()
                if isAt("{") { places.functionStatements.append(position + 1) } else if current != nil { places.arrowExpressions.append(position) }
                previous = UInt16(UInt8(ascii: ">"))
                continue
            }
            if Self.isIdentifierUnit(unit) {
                let word = readIdentifier()
                if (word == "while" || word == "for") && previous != UInt16(UInt8(ascii: ".")) {
                    skipTrivia()
                    var condition = self
                    if isAt("("), let range = word == "while" ? condition.wholeCondition() : condition.middleCondition() { places.loopConditions.append(range) }
                } else if word == "function", previous != UInt16(UInt8(ascii: ".")) {
                    var function = self
                    if let statements = function.functionStatements() { places.functionStatements.append(statements) }
                }
            } else if isAt("(") || isAt("[") || isAt("{") {
                // Loops inside brackets are found on the way through them.
                position += 1
            } else if !skipToken(previousSignificant: previous) {
                position = max(position, start + 1)
            }
            previous = position > start ? units[position - 1] : nil
        }
    }

    /// Where the statements begin of a function whose name or parameters are at the position.
    private mutating func functionStatements() -> Int? {
        skipTrivia()
        if isAt("*") { position += 1; skipTrivia() }
        _ = readIdentifier()
        skipTrivia()
        guard isAt("("), skipBalanced(), skipToOpeningBrace() else { return nil }
        return position + 1
    }

    /// The text between the parentheses at the position.
    private mutating func wholeCondition() -> Range<Int>? {
        let start = position + 1
        return skipBalanced() ? start..<(position - 1) : nil
    }

    /// The text between the two `;` in the parentheses at the position; nil for `for … of`.
    private mutating func middleCondition() -> Range<Int>? {
        position += 1
        var separators: [Int] = []
        while skipExpression(), current != nil, !isAt(")") {
            if isAt(";") { separators.append(position) }
            position += 1
        }
        return separators.count == 2 ? (separators[0] + 1)..<separators[1] : nil
    }

    /// Whether the word before the position is one an expression follows, as in `return /a/`.
    private var followsKeyword: Bool {
        var end = position
        while end > 0, Self.isSpace(units[end - 1]) { end -= 1 }
        var start = end
        while start > 0, Self.isIdentifierUnit(units[start - 1]) { start -= 1 }
        return ["return", "typeof", "case", "in", "of", "delete", "void", "throw", "new", "else", "do"].contains(text(start..<end))
    }

    private mutating func skipTemplate() -> Bool {
        // A template in the `${…}` of another one is the only code that is skipped by recursion.
        guard templateDepth < Self.maximumDepth else { return false }
        templateDepth += 1
        defer { templateDepth -= 1 }
        position += 1
        while let unit = current {
            if isAt("${") {
                position += 1
                guard skipBalanced() else { return false }
                continue
            }
            position += 1
            if unit == UInt16(UInt8(ascii: "`")) { return true }
            if unit == UInt16(UInt8(ascii: "\\")) { position = min(position + 1, units.count) }
        }
        return false
    }
}
