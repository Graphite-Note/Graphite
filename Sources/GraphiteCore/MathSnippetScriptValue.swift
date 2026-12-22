/**
 * File: MathSnippetScriptValue.swift
 * ----------------------------------
 * Layer: Core
 * Description: A value written in LaTeX Suite's snippet and variable files, and what reading such a file gives.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// A value of the JavaScript array LaTeX Suite keeps its snippets in, as far as it can be read
/// without running it. Whatever is not a plain value (a function, a call, `new RegExp(…)`) is
/// kept as the place where its code is, for a JavaScript context to run when it is needed.
indirect enum MathSnippetScriptValue: Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case nothing
    case regularExpression(source: String, flags: String)
    case array([Element])
    case object([Member])
    /// Code, as UTF-16 offsets in the source.
    case code(NSRange)

    /// An array's element, with where it starts so a rejected snippet can be named by its line.
    struct Element: Equatable, Sendable {
        let offset: Int
        let value: MathSnippetScriptValue
    }

    struct Member: Equatable, Sendable {
        let name: String
        let value: MathSnippetScriptValue
    }

    /// An object's member, the last one when a name is written twice, as JavaScript reads it.
    func member(_ name: String) -> MathSnippetScriptValue? {
        guard case .object(let members) = self else { return nil }
        return members.last { member in member.name == name }?.value
    }
}

/// Why a snippet, a variable or a whole file was left out; shown in Settings.
public struct MathSnippetProblem: Equatable, Sendable, Identifiable {
    public enum Reason: Equatable, Sendable {
        /// The file holds no list of snippets (or no object of variables).
        case noList
        /// The text around this place is not JavaScript that can be read.
        case unreadable
        case missingField(String)
        /// The regular expression is not one Graphite can run.
        case regularExpression(String)
        case triggerIsCode
        /// A field that needs Obsidian's editor, such as `context`.
        case needsObsidianEditor(field: String)
        case keyNotAvailable(String)
        case visualTriggerTooLong
        /// The snippet's function threw, ran too long or answered something else than text.
        case functionFailed(String)
        case functionTookTooLong
        case fileNotFound
    }

    /// The snippet's description or trigger, or the file's name.
    public let name: String
    /// The line in the snippets' text, from 1; nil when the problem is the whole file.
    public let line: Int?
    public let reason: Reason

    public init(name: String, line: Int?, reason: Reason) {
        self.name = name
        self.line = line
        self.reason = reason
    }

    public var id: String { "\(line ?? 0) \(name) \(reason)" }
}
