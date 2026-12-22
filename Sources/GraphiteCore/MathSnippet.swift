/**
 * File: MathSnippet.swift
 * -----------------------
 * Layer: Core
 * Description: One math snippet of LaTeX Suite's format: what triggers it, where it may expand and what it inserts.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// A LaTeX command's arguments, such as the text of `\text{…}`, that a rule names.
public struct LaTeXMacroScope: Equatable, Sendable {
    public let name: String
    /// The arguments meant, from 0; nil for all of them.
    public let arguments: [Int]?

    public init(name: String, arguments: [Int]? = nil) {
        self.name = name
        self.arguments = arguments
    }

    func contains(command: String, argumentIndex: Int) -> Bool {
        name == command && (arguments?.contains(argumentIndex) ?? true)
    }
}

/// The letters of a snippet's `options`.
struct MathSnippetOptions: Equatable, Sendable {
    var runsInText = false
    var runsInInlineMath = false
    var runsInDisplayMath = false
    /// Only inside `\text{…}` and its like (`T`).
    var runsInMathText = false
    var runsInInlineCode = false
    var runsInCodeBlocks = false
    /// Only in code blocks of this language; from the snippet's `language`.
    var codeBlockLanguage: String?
    var isAutomatic = false
    var isRegularExpression = false
    var needsWordBoundary = false
    var isVisual = false
    /// Undo gives back the typed trigger (every snippet without `U`).
    var undoRestoresTrigger = true
    /// No place was named: the snippet runs everywhere.
    var runsEverywhere = false

    init(letters: String, language: String?) {
        for letter in letters {
            switch letter {
            case "t": runsInText = true
            case "m": runsInInlineMath = true; runsInDisplayMath = true
            case "n": runsInInlineMath = true
            case "M": runsInDisplayMath = true
            case "T": runsInMathText = true
            case "c": runsInCodeBlocks = true
            case "C": runsInInlineCode = true
            case "A": isAutomatic = true
            case "r": isRegularExpression = true
            case "w": needsWordBoundary = true
            case "v": isVisual = true
            case "U": undoRestoresTrigger = false
            default: break
            }
        }
        codeBlockLanguage = language
        if runsInMathText, !runsInInlineMath, !runsInDisplayMath { runsInInlineMath = true; runsInDisplayMath = true }
        runsEverywhere = !(runsInText || runsInInlineMath || runsInDisplayMath || runsInInlineCode || runsInCodeBlocks || language != nil)
    }

    /// Whether the snippet may run at a place. `includesRestrictedMacro` is for a snippet that
    /// names the macro around the cursor, which may expand where others may not, as in `\color{…}`.
    func runs(at place: MathSnippetPlace, includesRestrictedMacro: Bool) -> Bool {
        if place.argumentKind == .restricted, !includesRestrictedMacro { return false }
        let isInMathText = place.argumentKind == .text
        switch place.region {
        case .none: return false
        case .text: return runsInText || runsEverywhere
        // LaTeX Suite's text snippets run in inline code too.
        case .inlineCode: return runsInText || runsEverywhere || runsInInlineCode
        case .inlineMath: return runsEverywhere || runsInInlineMath && runsInMathText == isInMathText
        case .displayMath: return runsEverywhere || runsInDisplayMath && runsInMathText == isInMathText
        case .mathCodeBlock: return runsEverywhere || (runsInInlineMath || runsInDisplayMath) && runsInMathText == isInMathText
        case .codeBlock(let language): return runsEverywhere || runsInCodeBlocks || codeBlockLanguage == language
        }
    }
}

struct MathSnippet: Sendable {
    enum Trigger: Sendable {
        /// The text and its UTF-16 units, which are compared at each key.
        case text(String, units: [UInt16])
        case pattern(MathSnippetPattern)
        /// Any selection, when the snippet's key is pressed.
        case selection
    }

    /// Text that must follow the cursor, and is replaced with the trigger.
    enum FollowingText: Sendable {
        case text(String)
        case pattern(MathSnippetPattern)
    }

    enum Replacement: Equatable, Sendable {
        case template(String)
        /// A function or another expression, run when the snippet fires.
        case code(MathSnippetCodeReference)
    }

    let trigger: Trigger
    let followingText: FollowingText?
    let replacement: Replacement
    let options: MathSnippetOptions
    let priority: Double
    /// The trigger's length as LaTeX Suite counts it, which orders snippets of one priority.
    let triggerLength: Int
    /// The key that expands the snippet, for one that is not automatic; nil for the general key.
    let key: MathSnippetKey?
    let includedPaths: [MathSnippetPathPattern]
    let excludedMacros: [LaTeXMacroScope]
    let excludedEnvironments: [String]
    let includedMacros: [LaTeXMacroScope]
    /// The description or the trigger, and the line, to name the snippet in Settings.
    let name: String
    let line: Int
    /// The characters the trigger can end with.
    let finalCharacters: MathSnippetFinalCharacters
}

/// A trigger's compiled regular expression.
struct MathSnippetPattern: Sendable {
    let expression: NSRegularExpression
    let groupNumbers: [String: Int]
}

/// Where a snippet's code is, so the JavaScript context can find it again.
public struct MathSnippetCodeReference: Equatable, Hashable, Sendable {
    /// The file's place in `MathSnippetCollection.scripts`.
    public let scriptIndex: Int
    /// The element of the exported array, and of an array inside it.
    public let elementPath: [Int]

    public init(scriptIndex: Int, elementPath: [Int]) {
        self.scriptIndex = scriptIndex
        self.elementPath = elementPath
    }
}

/// A path pattern of `includedPaths`: `*` within a folder, `**` across folders, `?` and `{a,b}`.
struct MathSnippetPathPattern: Sendable {
    private let pattern: MathSnippetPattern?

    init(_ written: String) {
        var output = "^"
        var braceDepth = 0
        var characters = Substring(written)
        while let character = characters.popFirst() {
            switch character {
            case "*" where characters.first == "*":
                characters.removeFirst()
                if characters.first == "/" {
                    characters.removeFirst()
                    output += "(?:.*/)?"
                } else {
                    output += ".*"
                }
            case "*": output += "[^/]*"
            case "?": output += "[^/]"
            case "{": braceDepth += 1; output += "(?:"
            case "}" where braceDepth > 0: braceDepth -= 1; output += ")"
            case "," where braceDepth > 0: output += "|"
            default: output += NSRegularExpression.escapedPattern(for: String(character))
            }
        }
        do {
            pattern = MathSnippetPattern(expression: try NSRegularExpression(pattern: output + #"\z"#), groupNumbers: [:])
        } catch {
            // A pattern with an unclosed brace matches nothing.
            pattern = nil
        }
    }

    func matches(_ path: String) -> Bool {
        guard let pattern else { return false }
        return pattern.expression.firstMatch(in: path, range: NSRange(location: 0, length: (path as NSString).length)) != nil
    }
}
