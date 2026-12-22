/**
 * File: MathSnippetProgram.swift
 * ------------------------------
 * Layer: Core
 * Description: A snippet file's JavaScript made ready to run for its functions: its list kept in a variable, its loops and
 *              functions able to be stopped.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// A snippet file as the body of a function that returns the file's list.
public struct MathSnippetProgram: Equatable, Sendable {
    /// The function a loop calls before each round, and a function at its start; it throws when the time is up.
    public static let timeCheckName = "__graphiteTimeCheck"

    /// The program with its loops and its functions checked: one that calls itself without end is stopped as well.
    public let functionBody: String
    /// The program with only its loops checked, for a text in which the places of its functions were misread.
    public let functionBodyWithCheckedLoops: String

    /// Nil for a text that exports no list.
    public init?(source: String) {
        guard let script = MathSnippetScript(source: source) else { return nil }
        let units = Array(source.utf16)
        func text(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        let exportRange = script.exportKeywords.location..<NSMaxRange(script.exportKeywords)
        var changes: [(range: Range<Int>, text: String)] = [(exportRange, "var __graphiteExported = ")]
        changes += Self.spreadOffsets(in: script.exported, of: units).map { offset in (offset..<(offset + Self.spread.count), "") }
        // `export default` is found without knowing what stands before it, so a text that is not JavaScript can seem to have
        // a loop in between the two words.
        func isOutsideKeywords(_ range: Range<Int>) -> Bool { range.upperBound <= exportRange.lowerBound || range.lowerBound >= exportRange.upperBound }
        var reader = MathSnippetScriptReader(source: source)
        let places = reader.checkPlaces()
        for condition in places.loopConditions where isOutsideKeywords(condition) {
            let isEmpty = text(condition).allSatisfy(\.isWhitespace)
            changes.append((condition.lowerBound..<condition.lowerBound, Self.timeCheckName + "()" + (isEmpty ? "" : " && (")))
            if !isEmpty { changes.append((condition.upperBound..<condition.upperBound, ")")) }
        }
        // A conditional takes any expression an arrow function can answer with, up to wherever that one ends.
        let functionChecks = places.functionStatements.map { offset in (range: offset..<offset, text: Self.timeCheckName + "();") }
            + places.arrowExpressions.map { offset in (range: offset..<offset, text: "!" + Self.timeCheckName + "() ? 0 : ") }

        func body(with changes: [(range: Range<Int>, text: String)]) -> String {
            var body = "", copied = 0
            for change in changes.sorted(by: { left, right in left.range.lowerBound < right.range.lowerBound }) {
                body += text(copied..<change.range.lowerBound) + change.text
                copied = change.range.upperBound
            }
            return body + text(copied..<units.count) + "\n;return __graphiteExported;"
        }
        functionBodyWithCheckedLoops = body(with: changes)
        functionBody = body(with: changes + functionChecks.filter { check in isOutsideKeywords(check.range) })
    }

    private static let spread = Array("...".utf16)

    /// Where `...` stands before an element of the list, as in `[...greek, {…}]`. The reader counts such an element as
    /// one, and JavaScript as many: without the `...` it is one list, and the snippets after it keep their places.
    private static func spreadOffsets(in value: MathSnippetScriptValue, of units: [UInt16]) -> [Int] {
        guard case .array(let elements) = value else { return [] }
        return elements.flatMap { element in
            guard case .code(let range) = element.value else { return spreadOffsets(in: element.value, of: units) }
            return units[range.location...].starts(with: spread) ? [range.location] : []
        }
    }
}
