/**
 * File: SearchPatternFunctions.swift
 * ----------------------------------
 * Layer: Index
 * Description: Regular expressions of a search as functions of SQLite, with the compiled patterns they share.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// `graphite_regexp(pattern, text)` for SQLite: whether an ICU regular expression, as
/// Obsidian's `/…/` search, finds a match in the text.
enum RegularExpressionFunction {
    /// A pattern with nested repetition, such as `(a+)+$`, can take minutes on one line.
    /// SQLite cannot interrupt a function while it runs, so the function stops itself.
    static let maximumMatchDuration = TimeLimitedRegularExpression.maximumMatchDuration
    static let timeLimitMessage = "graphite_regexp: the regular expression took too long"
    static let invalidPatternMessage = "graphite_regexp: invalid regular expression"

    /// Case sensitivity travels with the pattern, so one function serves both.
    static func argument(pattern: String, isCaseSensitive: Bool) -> String {
        (isCaseSensitive ? "c:" : "i:") + pattern
    }

    static let function = DatabaseFunction(SearchSQLCompiler.regularExpressionFunctionName, argumentCount: 2, pure: true) { values in
        guard let argument = String.fromDatabaseValue(values[0]), let text = String.fromDatabaseValue(values[1]) else { return false }
        guard let pattern = cache.pattern(for: argument) else {
            throw DatabaseError(resultCode: .SQLITE_ERROR, message: invalidPatternMessage)
        }
        guard pattern.mayMatch(text) else { return false }
        return try containsMatch(pattern.regularExpression, in: text)
    }

    static let mayMatchFunctionName = "graphite_regexp_may_match"

    /// `graphite_regexp_may_match(pattern, text)`: false when the text lacks what every match of the pattern holds.
    static let mayMatchFunction = DatabaseFunction(mayMatchFunctionName, argumentCount: 2, pure: true) { values in
        guard let argument = String.fromDatabaseValue(values[0]), let text = String.fromDatabaseValue(values[1]) else { return false }
        return cache.pattern(for: argument)?.mayMatch(text) ?? true
    }

    /// Whether `text` has a match, giving up after `maximumMatchDuration` with an error, or
    /// early when the searching task is cancelled (GRDB then fails the statement).
    static func containsMatch(_ regularExpression: NSRegularExpression, in text: String) throws -> Bool {
        do {
            return try TimeLimitedRegularExpression.firstMatch(of: regularExpression, in: text, maximumDuration: maximumMatchDuration) != nil
        } catch TimeLimitedRegularExpression.Interruption.timeLimitExceeded {
            throw DatabaseError(resultCode: .SQLITE_ERROR, message: timeLimitMessage)
        } catch {
            return false
        }
    }

    static let cache = RegularExpressionCache()
}

/// A pattern of a search, compiled, with the text every match of it holds.
final class CompiledSearchPattern: Sendable {
    let regularExpression: NSRegularExpression
    let requiredText: RegularExpressionRequiredText?

    init(regularExpression: NSRegularExpression, requiredText: RegularExpressionRequiredText?) {
        self.regularExpression = regularExpression
        self.requiredText = requiredText
    }

    /// False only when the pattern has no match in `text`.
    func mayMatch(_ text: String) -> Bool {
        requiredText?.mayBeHeld(by: text) ?? true
    }
}

/// Compiled patterns shared by every database connection.
/// `NSCache` is thread-safe and `CompiledSearchPattern` is immutable, so the cache can be
/// used from SQLite's threads without further locking.
final class RegularExpressionCache: @unchecked Sendable {
    private let compiled = NSCache<NSString, CompiledSearchPattern>()

    init() { compiled.countLimit = 64 }

    /// Nil for a malformed pattern; `VaultIndex.search` reports those before any SQL runs.
    func pattern(for argument: String) -> CompiledSearchPattern? {
        if let cached = compiled.object(forKey: argument as NSString) { return cached }
        let isCaseSensitive = argument.hasPrefix("c:")
        let options = SearchRegularExpressions.options(isCaseSensitive: isCaseSensitive)
        let text = String(argument.dropFirst(2))
        // The person's own pattern: a malformed one matches nothing.
        guard let regularExpression = try? NSRegularExpression(pattern: text, options: options) else { return nil } // Told of before.
        let pattern = CompiledSearchPattern(regularExpression: regularExpression,
                                            requiredText: RegularExpressionRequiredText(pattern: text, isCaseSensitive: isCaseSensitive))
        compiled.setObject(pattern, forKey: argument as NSString)
        return pattern
    }
}
