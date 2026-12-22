/**
 * File: MathSnippetProgram.swift
 * ------------------------------
 * Layer: Core
 * Description: A snippet file's JavaScript made ready to run for its functions: its list kept in a variable, its loops able to be stopped.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// A snippet file as the body of a function that returns the file's list.
public struct MathSnippetProgram: Equatable, Sendable {
    /// The function a loop calls before each round; it throws when the time is up.
    public static let loopCheckName = "__graphiteLoopCheck"

    public let functionBody: String

    /// Nil for a text that exports no list.
    public init?(source: String) {
        guard let script = MathSnippetScript(source: source) else { return nil }
        let units = Array(source.utf16)
        func text(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        let exportRange = script.exportKeywords.location..<NSMaxRange(script.exportKeywords)
        var changes: [(range: Range<Int>, text: String)] = [(exportRange, "var __graphiteExported = ")]
        var reader = MathSnippetScriptReader(source: source)
        for condition in reader.loopConditions() {
            let isEmpty = text(condition).allSatisfy(\.isWhitespace)
            changes.append((condition.lowerBound..<condition.lowerBound, Self.loopCheckName + "()" + (isEmpty ? "" : " && (")))
            if !isEmpty { changes.append((condition.upperBound..<condition.upperBound, ")")) }
        }
        var body = "", copied = 0
        for change in changes.sorted(by: { left, right in left.range.lowerBound < right.range.lowerBound }) {
            body += text(copied..<change.range.lowerBound) + change.text
            copied = change.range.upperBound
        }
        functionBody = body + text(copied..<units.count) + "\n;return __graphiteExported;"
    }
}
