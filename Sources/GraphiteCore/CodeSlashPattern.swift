/**
 * File: CodeSlashPattern.swift
 * ----------------------------
 * Layer: Core
 * Description: Finds the patterns JavaScript and Ruby write between slashes, `/"/g`, and tells
 *              them from a division, so that a quote in one starts no string.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// The patterns between slashes on one line of code. Only what stands before a `/` tells whether it opens one.
struct CodeSlashPattern {
    /// No pattern people write is longer. The limit keeps a line of many slashes from being read to its end for each of them.
    private static let maximumLength = 1_000
    /// Signs after which a value starts, so a `/` there opens a pattern; after a name, a number or `)` it divides.
    private static let unitsBefore = Set("(,=:[!&|?{;+~".utf16)
    /// Keywords after which a value starts: `return /"/.test(text)`.
    private static let wordsBefore: Set<String> = [
        "return", "typeof", "case", "in", "of", "delete", "void", "throw", "do", "else", "yield", "await",
        "if", "elsif", "unless", "when", "while", "until", "and", "or", "not", "then",
    ]

    let language: CodeLanguage
    let units: UnsafeBufferPointer<UInt16>
    let lineStart: Int
    let lineEnd: Int

    /// Where the pattern between slashes that starts at `index` ends, past its flags, `/"/g`. Nil when the `/` divides or closes a tag.
    func end(at index: Int) -> Int? {
        guard index + 1 < lineEnd, canStart(at: index) else { return nil }
        let limit = min(lineEnd, index + Self.maximumLength)
        var position = index + 1
        // A `/` between brackets, `/[/"]/`, does not end the pattern.
        var isInBrackets = false
        while position < limit {
            switch units[position] {
            case CodeUnits.backslash: position += 1
            case CodeUnits.openingBracket: isInBrackets = true
            case CodeUnits.closingBracket: isInBrackets = false
            case CodeUnits.slash where !isInBrackets:
                position += 1
                while position < lineEnd, CodeUnits.isASCIILetter(units[position]) { position += 1 }
                return position
            default: break
            }
            position += 1
        }
        return nil
    }

    /// Whether what stands before the `/` at `index` on its line leaves room for a value, which a pattern is.
    private func canStart(at index: Int) -> Bool {
        var previous = index - 1
        while previous >= lineStart, CodeUnits.isSpace(units[previous]) { previous -= 1 }
        // The first `/` of a line may go on dividing the line above, `/ count`, as people write it with a space, or close a tag, `/>`.
        guard previous >= lineStart else {
            let next = units[index + 1]
            return !CodeUnits.isSpace(next) && next != CodeUnits.equals && next != CodeUnits.greaterThan
        }
        let unit = units[previous]
        let unitBefore = previous > lineStart ? units[previous - 1] : 0
        if isNamePart(unit) {
            var wordStart = previous
            while wordStart > lineStart, isNamePart(units[wordStart - 1]) { wordStart -= 1 }
            if wordStart > lineStart, units[wordStart - 1] == CodeUnits.dot { return false }
            let text = String(decoding: UnsafeBufferPointer(rebasing: units[wordStart..<previous + 1]), as: UTF16.self)
            return Self.wordsBefore.contains(text) && language.keywords.contains(text)
        }
        // `=> /"/` starts a value; the `>` of a tag and the second sign of `count++ / 2` do not.
        if unit == CodeUnits.greaterThan { return unitBefore == CodeUnits.equals }
        if unit == CodeUnits.plus, unitBefore == CodeUnits.plus { return false }
        return Self.unitsBefore.contains(unit)
    }

    private func isNamePart(_ unit: UInt16) -> Bool {
        CodeUnits.isASCIILetter(unit) || CodeUnits.isDigit(unit) || unit == CodeUnits.underscore || unit >= 0x80
            || language.identifierExtraUnits.contains(unit)
    }
}
