/**
 * File: MathSnippetCollection.swift
 * ---------------------------------
 * Layer: Core
 * Description: The snippets and variables of LaTeX Suite's files, read, sorted and ready to be matched, with what was left out and why.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// A snippet file: its JavaScript text and the name to call it by when something is wrong in it.
public struct MathSnippetSource: Equatable, Sendable {
    public let name: String
    public let text: String

    public init(name: String, text: String) {
        self.name = name
        self.text = text
    }
}

/// Everything read from a vault's snippet files. Parsing runs no code: a function snippet is
/// kept as the place where its function is.
public struct MathSnippetCollection: Sendable {
    /// Every snippet, first to be tried first.
    let snippets: [MathSnippet]
    /// The places in `snippets` of the automatic ones that can end with each ASCII character,
    /// and of those that can end with another one.
    private let automaticSnippetIndicesByUnit: [[Int]]
    private let automaticSnippetIndicesForOtherUnits: [Int]
    /// The places of the snippets a key expands, by the key they name.
    private let snippetIndicesByKey: [MathSnippetKey: [Int]]
    private let generalKeySnippetIndices: [Int]
    /// The texts that hold function snippets, for `MathSnippetCodeReference`.
    public let sources: [MathSnippetSource]
    /// The variables as written, `${NAME}` and its text, in their order.
    public let variables: [(name: String, value: String)]
    public let problems: [MathSnippetProblem]

    public var snippetCount: Int { snippets.count }

    public init(snippetSources: [MathSnippetSource], variableSources: [MathSnippetSource]) {
        var problems: [MathSnippetProblem] = []
        variables = variableSources.flatMap { source in Self.variables(in: source, problems: &problems) }
        var parsed: [MathSnippet] = []
        for (index, source) in snippetSources.enumerated() {
            parsed += Self.snippets(in: source, scriptIndex: index, variables: variables, problems: &problems)
        }
        sources = snippetSources
        self.problems = problems
        snippets = parsed.enumerated().sorted { left, right in
            let (first, second) = (left.element, right.element)
            if first.priority != second.priority { return first.priority > second.priority }
            if first.triggerLength != second.triggerLength { return first.triggerLength > second.triggerLength }
            return left.offset < right.offset
        }.map(\.element)

        var indicesByUnit = [[Int]](repeating: [], count: 128), otherIndices: [Int] = []
        var indicesByKey: [MathSnippetKey: [Int]] = [:], generalKeyIndices: [Int] = []
        for (index, snippet) in snippets.enumerated() {
            if snippet.options.isAutomatic {
                for unit in 0..<UInt16(128) where snippet.finalCharacters.contains(unit) { indicesByUnit[Int(unit)].append(index) }
                if snippet.finalCharacters.includesOtherCharacters { otherIndices.append(index) }
            }
            if let key = snippet.key {
                indicesByKey[key, default: []].append(index)
            } else if !snippet.options.isAutomatic {
                generalKeyIndices.append(index)
            }
        }
        automaticSnippetIndicesByUnit = indicesByUnit
        automaticSnippetIndicesForOtherUnits = otherIndices
        snippetIndicesByKey = indicesByKey
        generalKeySnippetIndices = generalKeyIndices
    }

    /// The problem to show for a function snippet that did not give a replacement.
    public func problem(_ reason: MathSnippetProblem.Reason, of reference: MathSnippetCodeReference) -> MathSnippetProblem {
        let snippet = snippets.first { snippet in snippet.replacement == .code(reference) }
        return MathSnippetProblem(name: snippet?.name ?? sources[reference.scriptIndex].name, line: snippet?.line, reason: reason)
    }

    /// The automatic snippets that typing `unit` can complete.
    func automaticSnippetIndices(endingWith unit: UInt16) -> [Int] {
        unit < 128 ? automaticSnippetIndicesByUnit[Int(unit)] : automaticSnippetIndicesForOtherUnits
    }

    /// The snippets `key` expands; `generalKey` is the setting's key for those that name none.
    func snippetIndices(expandedBy key: MathSnippetKey, generalKey: MathSnippetKey?) -> [Int] {
        let named = snippetIndicesByKey[key] ?? []
        return key == generalKey ? (named + generalKeySnippetIndices).sorted() : named
    }

    // MARK: Variables

    private static func variables(in source: MathSnippetSource, problems: inout [MathSnippetProblem]) -> [(name: String, value: String)] {
        guard !source.text.allSatisfy(\.isWhitespace) else { return [] }
        guard let script = MathSnippetScript(source: source.text), case .object(let members) = script.exported else {
            problems.append(MathSnippetProblem(name: source.name, line: nil, reason: .noList))
            return []
        }
        return members.compactMap { member in
            guard case .string(let value) = member.value, member.name.hasPrefix("${") == member.name.hasSuffix("}") else {
                problems.append(MathSnippetProblem(name: member.name, line: nil, reason: .unreadable))
                return nil
            }
            return (member.name.hasPrefix("${") ? member.name : "${" + member.name + "}", value)
        }
    }

    // MARK: Snippets

    private static func snippets(in source: MathSnippetSource, scriptIndex: Int, variables: [(name: String, value: String)],
                                 problems: inout [MathSnippetProblem]) -> [MathSnippet] {
        guard let script = MathSnippetScript(source: source.text), case .array(let elements) = script.exported else {
            problems.append(MathSnippetProblem(name: source.name, line: nil, reason: .noList))
            return []
        }
        problems += script.unreadableOffsets.map { offset in MathSnippetProblem(name: source.name, line: script.line(at: offset), reason: .unreadable) }
        var snippets: [MathSnippet] = []
        func read(_ element: MathSnippetScriptValue.Element, at path: [Int]) {
            let reader = MathSnippetEntryReader(value: element.value, code: MathSnippetCodeReference(scriptIndex: scriptIndex, elementPath: path),
                                                variables: variables, line: script.line(at: element.offset), source: script.source)
            switch reader.snippets() {
            case .success(let read): snippets += read
            case .failure(let failure): problems.append(MathSnippetProblem(name: reader.name, line: reader.line, reason: failure.reason))
            }
        }
        for (index, element) in elements.enumerated() {
            // LaTeX Suite takes an array inside the array as its snippets, one level deep.
            if case .array(let nestedElements) = element.value {
                for (nestedIndex, nestedElement) in nestedElements.enumerated() { read(nestedElement, at: [index, nestedIndex]) }
            } else {
                read(element, at: [index])
            }
        }
        return snippets
    }
}

/// One entry of a snippet file made into the snippets it stands for.
struct MathSnippetEntryReader {
    struct Failure: Error {
        let reason: MathSnippetProblem.Reason
    }

    /// Triggers that mean something else inside a macro, which LaTeX Suite leaves out by itself.
    private static let builtInExclusions: [String: [LaTeXMacroScope]] = [
        #"([A-Za-z])(\d)"#: [LaTeXMacroScope(name: "ce"), LaTeXMacroScope(name: "pu")],
        "->": [LaTeXMacroScope(name: "ce")]
    ]
    /// The expression LaTeX Suite's own "display math on an empty line" snippet is written as:
    /// a class that looks behind the match. Foundation's expressions can look behind.
    private static let lineStartTriggerCode = "new(classextendsRegExp{exec(source){constresult=super.exec(source);if(result===null)returnresult;"
        + #"resultreturn/([\t]*(?:>?)*[\t]*)dm$/.exec(source);}})(/(\n|^)[\t]*(?:>?)*[\t]*dm/.source)"#
    private static let lineStartTrigger = #"(?<=\n|^)([ \t]*(?:> ?)*[ \t]*)dm"#

    let value: MathSnippetScriptValue
    let code: MathSnippetCodeReference
    let variables: [(name: String, value: String)]
    let line: Int
    let source: String

    /// The snippet's description, or its trigger.
    var name: String {
        if case .string(let description)? = value.member("description"), !description.isEmpty { return description }
        switch value.member("trigger") {
        case .string(let trigger): return trigger
        case .regularExpression(let source, let flags): return "/\(source)/\(flags)"
        case .number, .bool, .nothing, .array, .object, .code, nil: break
        }
        if case .string(let key)? = value.member("triggerKey") { return key }
        return "…"
    }

    func snippets() -> Result<[MathSnippet], Failure> {
        guard case .object = value else { return .failure(Failure(reason: .unreadable)) }
        do throws(Failure) {
            return .success(try readSnippets())
        } catch {
            return .failure(error)
        }
    }

    private func readSnippets() throws(Failure) -> [MathSnippet] {
        guard case .string(let letters)? = value.member("options") else { throw Failure(reason: .missingField("options")) }
        var options = MathSnippetOptions(letters: letters, language: string("language"))
        for field in ["context"] where !isEmptyOrMissing(field) { throw Failure(reason: .needsObsidianEditor(field: field)) }
        let replacement = try self.replacement()
        var key: MathSnippetKey?
        if let writtenKey = string("triggerKey"), !writtenKey.isEmpty {
            guard let readKey = MathSnippetKey(written: writtenKey), readKey.isAvailable else { throw Failure(reason: .keyNotAvailable(writtenKey)) }
            key = readKey
        }
        let trigger = substitutedTrigger("trigger", isTrigger: true)
        if trigger == nil, value.member("trigger").map({ member in member != .nothing }) ?? false { throw Failure(reason: .triggerIsCode) }
        guard trigger != nil || key != nil else { throw Failure(reason: .missingField("trigger")) }

        let writtenTrigger = trigger?.text ?? ""
        if options.isRegularExpression || trigger?.isRegularExpression == true {
            options.isRegularExpression = true
            return try patternSnippets(trigger: writtenTrigger, flags: trigger?.flags ?? flags, options: options, replacement: replacement, key: key)
        }
        if case .template(let text) = replacement, text.contains(MathSnippetReplacement.selectionPlaceholder), writtenTrigger.utf16.count <= 1 {
            options.isVisual = true
        }
        if options.isVisual {
            guard writtenTrigger.utf16.count <= 1 else { throw Failure(reason: .visualTriggerTooLong) }
            options.isAutomatic = false
            let triggerKey = writtenTrigger.isEmpty ? key : MathSnippetKey(character: writtenTrigger)
            return [try snippet(trigger: .selection, triggerLength: 0, following: nil, options: options,
                                replacement: replacement, key: triggerKey, finals: .all)]
        }
        let following = substitutedTrigger("triggerAfter", isTrigger: false)
        if following?.isRegularExpression == true { throw Failure(reason: .regularExpression("triggerAfter")) }
        let followingText = following.map { following in MathSnippet.FollowingText.text(following.text) }
        let finals = writtenTrigger.utf16.last.map { unit in MathSnippetFinalCharacters(unit) } ?? .all
        let units = Array(writtenTrigger.utf16)
        var snippets = [try snippet(trigger: .text(writtenTrigger, units: units), triggerLength: units.count, following: followingText,
                                    options: options, replacement: replacement, key: key, finals: finals)]
        if key != nil, options.isAutomatic {
            options.isAutomatic = false
            snippets.append(try snippet(trigger: .text("", units: []), triggerLength: 0, following: followingText, options: options,
                                        replacement: replacement, key: key, finals: .all))
        }
        return snippets
    }

    private func patternSnippets(trigger: String, flags: String, options: MathSnippetOptions, replacement: MathSnippet.Replacement,
                                 key: MathSnippetKey?) throws(Failure) -> [MathSnippet] {
        let (pattern, finals) = try self.pattern("(?:\(trigger))$", flags: flags)
        var followingText: MathSnippet.FollowingText?
        if let following = substitutedTrigger("triggerAfter", isTrigger: false) {
            followingText = .pattern(try self.pattern("^(?:\(following.text))", flags: following.flags).pattern)
        }
        // A `/` counts twice, as JavaScript writes it `\/` in an expression made from a text.
        let length = "(?:)$".utf16.count + trigger.utf16.count + unescapedSlashCount(in: trigger)
        var snippets = [try snippet(trigger: .pattern(pattern), triggerLength: length, following: followingText, options: options,
                                    replacement: replacement, key: key, finals: finals)]
        if key != nil, options.isAutomatic {
            var keyOptions = options
            keyOptions.isAutomatic = false
            snippets.append(try snippet(trigger: .text("", units: []), triggerLength: "(?:)".utf16.count, following: followingText, options: keyOptions,
                                        replacement: replacement, key: key, finals: .all))
        }
        return snippets
    }

    private func pattern(_ source: String, flags: String) throws(Failure) -> (pattern: MathSnippetPattern, finals: MathSnippetFinalCharacters) {
        guard let translation = MathSnippetPatternTranslation(source: source, flags: flags) else { throw Failure(reason: .regularExpression(source)) }
        do {
            let expression = try NSRegularExpression(pattern: translation.pattern, options: translation.options)
            return (MathSnippetPattern(expression: expression, groupNumbers: translation.groupNumbers), translation.finalCharacters)
        } catch {
            throw Failure(reason: .regularExpression(source))
        }
    }

    private func snippet(trigger: MathSnippet.Trigger, triggerLength: Int, following: MathSnippet.FollowingText?, options: MathSnippetOptions,
                         replacement: MathSnippet.Replacement, key: MathSnippetKey?, finals: MathSnippetFinalCharacters) throws(Failure) -> MathSnippet {
        let writtenTrigger = substitutedTrigger("trigger", isTrigger: true)?.text ?? ""
        return MathSnippet(trigger: trigger, followingText: following, replacement: replacement, options: options, priority: number("priority") ?? 0,
                           triggerLength: triggerLength, key: key, includedPaths: try includedPaths(),
                           excludedMacros: (Self.builtInExclusions[writtenTrigger] ?? []) + macroScopes("excludedMacros"),
                           excludedEnvironments: strings("excludedEnvironments"), includedMacros: macroScopes("includedMacros"),
                           name: name, line: line, finalCharacters: finals)
    }

    // MARK: Fields

    private func string(_ field: String) -> String? {
        guard case .string(let text)? = value.member(field) else { return nil }
        return text
    }

    private func number(_ field: String) -> Double? {
        guard case .number(let number)? = value.member(field) else { return nil }
        return number
    }

    private func strings(_ field: String) -> [String] {
        guard case .array(let elements)? = value.member(field) else { return [] }
        return elements.compactMap { element in
            if case .string(let text) = element.value { text } else { nil }
        }
    }

    private func isEmptyOrMissing(_ field: String) -> Bool {
        switch value.member(field) {
        case nil, .nothing: true
        case .array(let elements): elements.isEmpty
        case .string, .number, .bool, .regularExpression, .object, .code: false
        }
    }

    private var flags: String { string("flags") ?? "" }

    private func replacement() throws(Failure) -> MathSnippet.Replacement {
        switch value.member("replacement") {
        case .string(let template): return .template(template)
        case .code, .array: return .code(code)
        case nil, .nothing, .number, .bool, .regularExpression, .object: throw Failure(reason: .missingField("replacement"))
        }
    }

    /// The text of `trigger` or `triggerAfter` with the snippet variables put in.
    private func substitutedTrigger(_ field: String, isTrigger: Bool) -> (text: String, flags: String, isRegularExpression: Bool)? {
        let written: String, writtenFlags: String, isRegularExpression: Bool
        switch value.member(field) {
        case .string(let text): (written, writtenFlags, isRegularExpression) = (text, flags, false)
        case .regularExpression(let source, let ownFlags): (written, writtenFlags, isRegularExpression) = (source, ownFlags + flags, true)
        case .code(let range) where isTrigger && isLineStartTrigger(range): (written, writtenFlags, isRegularExpression) = (Self.lineStartTrigger, "", true)
        case .code, .number, .bool, .nothing, .array, .object, nil: return nil
        }
        let substituted = variables.reduce(written) { text, variable in text.replacingOccurrences(of: variable.name, with: variable.value) }
        return (substituted, writtenFlags, isRegularExpression)
    }

    private func isLineStartTrigger(_ range: NSRange) -> Bool {
        (source as NSString).substring(with: range).filter { character in !character.isWhitespace } == Self.lineStartTriggerCode
    }

    private func unescapedSlashCount(in pattern: String) -> Int {
        guard case .string? = value.member("trigger") else { return 0 }
        var count = 0, isEscaped = false
        for unit in pattern.utf16 {
            if unit == UInt16(UInt8(ascii: "/")), !isEscaped { count += 1 }
            isEscaped = unit == UInt16(UInt8(ascii: "\\")) && !isEscaped
        }
        return count
    }

    /// `"ce"` means its first argument; `{ name, arguments }` names them.
    private func macroScopes(_ field: String) -> [LaTeXMacroScope] {
        guard case .array(let elements)? = value.member(field) else { return [] }
        return elements.compactMap { element in
            if case .string(let name) = element.value { return LaTeXMacroScope(name: name, arguments: [0]) }
            guard case .string(let name)? = element.value.member("name") else { return nil }
            guard case .array(let arguments)? = element.value.member("arguments") else { return LaTeXMacroScope(name: name) }
            return LaTeXMacroScope(name: name, arguments: arguments.compactMap { argument in
                if case .number(let index) = argument.value { Int(exactly: index) } else { nil }
            })
        }
    }

    private func includedPaths() throws(Failure) -> [MathSnippetPathPattern] {
        let values: [MathSnippetScriptValue]
        switch value.member("includedPaths") {
        case nil, .nothing: return []
        case .array(let elements): values = elements.map(\.value)
        case .string(let path): values = [.string(path)]
        case .number, .bool, .regularExpression, .object, .code: throw Failure(reason: .needsObsidianEditor(field: "includedPaths"))
        }
        var patterns: [MathSnippetPathPattern] = []
        for value in values {
            guard case .string(let path) = value else { throw Failure(reason: .needsObsidianEditor(field: "includedPaths")) }
            patterns.append(MathSnippetPathPattern(path))
        }
        return patterns
    }
}
