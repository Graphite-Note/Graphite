/**
 * File: MathSnippetEngine.swift
 * -----------------------------
 * Layer: Core
 * Description: What one key does to a note with LaTeX Suite's snippets and helpers, in LaTeX Suite's order.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// A key about to be applied to a note.
public struct MathSnippetKeyPress {
    public let key: MathSnippetKey
    public let text: NSString
    public let selection: NSRange
    /// The stops of the snippets being filled in, when there are any.
    public let tabstops: MathSnippetTabstops?
    /// The note's path in the vault, for snippets of some folders only.
    public let notePath: String?
    public let indentUnit: String
    public let tabSize: Int
    /// Whether the keyboard writes a sentence's first letter as a capital by itself, as an iPhone's and an iPad's does.
    public let capitalizesSentences: Bool

    public init(key: MathSnippetKey, text: NSString, selection: NSRange, tabstops: MathSnippetTabstops? = nil, notePath: String? = nil,
                indentUnit: String = "\t", tabSize: Int = 4, capitalizesSentences: Bool = false) {
        self.key = key
        self.text = text
        self.selection = selection
        self.tabstops = tabstops
        self.notePath = notePath
        self.indentUnit = indentUnit
        self.tabSize = tabSize
        self.capitalizesSentences = capitalizesSentences
    }
}

/// What a function snippet is called with.
public enum MathSnippetFunctionInput: Equatable, Sendable {
    /// The trigger or the selection.
    case text(String)
    /// The match of a regular expression: the whole match first, then its groups.
    case match(strings: [String?], index: Int, input: String, groups: [String: String?])
}

public enum MathSnippetFunctionResult: Equatable, Sendable {
    /// The function answered `false`, or failed: the next snippet is tried.
    case declined
    /// A text with tabstops in it.
    case text(String)
    /// The replacement turned out to be a text and not a function: captures are put in too.
    case template(String)
    case nodes([MathSnippetNode])
}

/// The text change of an expansion.
public struct MathSnippetExpansion: Equatable, Sendable {
    /// The typed character, put in the text before `edit` as a step of its own, so that
    /// undoing the expansion gives back the trigger; nil when undo goes back to before the key.
    /// `edit` is written for the text without it.
    public let typedFirst: String?
    /// The change that makes the expansion.
    public let edit: MarkdownTextEdit
    /// The stops to fill in after the edit; nil when there are none to go to.
    public let tabstops: MathSnippetTabstops?
    /// Whether a snippet made it, and not one of the helpers.
    public let isSnippet: Bool

    /// `edit` for the text that already holds `typedFirst` at `cursor`.
    public func editAfterTyping(at cursor: Int) -> MarkdownTextEdit {
        let length = (typedFirst.map { typed in (typed as NSString).length }) ?? 0
        guard length > 0, cursor >= edit.range.location, cursor <= NSMaxRange(edit.range) else { return edit }
        return MarkdownTextEdit(range: NSRange(location: edit.range.location, length: edit.range.length + length), replacement: edit.replacement,
                                selectionAfter: edit.selectionAfter)
    }
}

public enum MathSnippetResponse: Equatable, Sendable {
    case expand(MathSnippetExpansion)
    case select(NSRange)
    /// A snippet asked for the key to be typed as it is, so no other snippet expands.
    case typeNormally

    /// What a helper decided, before its text is fitted to the note.
    enum Outcome: Equatable {
        case change(MathSnippetEditingHelpers.Change)
        case edit(MarkdownTextEdit)
        case select(NSRange)
    }
}

/// LaTeX Suite's typing behaviour for one set of snippets and settings.
public struct MathSnippetEngine: Sendable {
    public typealias FunctionRunner = (MathSnippetCodeReference, MathSnippetFunctionInput) -> MathSnippetFunctionResult

    let collection: MathSnippetCollection
    let rules: MathSnippetRules
    /// The time the patterns are limited by, which a test sets.
    package var now: @Sendable () -> Duration = TimeLimitedRegularExpression.currentTime

    public init(collection: MathSnippetCollection, settings: MathSnippetSettings) {
        self.collection = collection
        rules = MathSnippetRules(settings)
    }

    public var mathCodeLanguages: Set<String> { rules.mathCodeLanguages }
    /// The key that expands the snippets that are not automatic; nil while snippets are off.
    public var expandKey: MathSnippetKey? { rules.expansion?.key }

    /// What a preview of `latex` is drawn from, with the cursor marked.
    /// - Parameter quoteMarkerSource: The line the formula begins in.
    public func previewSource(latex: String, cursor: Int, quoteMarkerSource: String, marks: MathSnippetPreviewSource.Marks) -> MathSnippetPreviewSource {
        MathSnippetPreviewSource(latex: latex, cursor: cursor, quoteMarkerSource: quoteMarkerSource, marks: marks, areas: rules.macroAreas)
    }

    /// What `press` does, or nil when it is not for the snippets.
    /// - Parameters:
    ///   - blockCheckpoint: The Markdown scanner's state at a line's start.
    ///   - runFunction: Runs a function snippet.
    public func response(to press: MathSnippetKeyPress, blockCheckpoint: (Int) -> MarkdownBlockCheckpoint,
                         runFunction: FunctionRunner) -> MathSnippetResponse? {
        guard NSMaxRange(press.selection) <= press.text.length else { return nil }
        return withoutActuallyEscaping(blockCheckpoint) { blockCheckpoint in
            var answer = MathSnippetAnswer(press: press, collection: collection, rules: rules, now: now, blockCheckpoint: blockCheckpoint)
            return answer.response(runFunction: runFunction)
        }
    }

    /// `response(to:blockCheckpoint:runFunction:)` for a text without kept checkpoints.
    public func response(to press: MathSnippetKeyPress, runFunction: FunctionRunner) -> MathSnippetResponse? {
        response(to: press, blockCheckpoint: { lineStart in MarkdownStyleScanner.blockCheckpoint(atLineStart: lineStart, in: press.text, resumingFrom: nil) },
                 runFunction: runFunction)
    }
}

/// The work of answering one key. The cursor's place is found only once something asks for it.
private struct MathSnippetAnswer {
    let press: MathSnippetKeyPress
    let collection: MathSnippetCollection
    let rules: MathSnippetRules
    let now: () -> Duration
    let blockCheckpoint: (Int) -> MarkdownBlockCheckpoint

    private var foundPlace: MathSnippetPlace?
    private var foundWindow: (text: NSString, start: Int, searchStart: Int)?
    /// How long the patterns tried for this key have looked for their matches.
    private var matchDuration: Duration = .zero

    init(press: MathSnippetKeyPress, collection: MathSnippetCollection, rules: MathSnippetRules, now: @escaping () -> Duration,
         blockCheckpoint: @escaping (Int) -> MarkdownBlockCheckpoint) {
        self.press = press
        self.collection = collection
        self.rules = rules
        self.now = now
        self.blockCheckpoint = blockCheckpoint
    }

    private var text: NSString { press.text }
    private var key: MathSnippetKey { press.key }
    private var cursor: Int { NSMaxRange(press.selection) }

    private mutating func place() -> MathSnippetPlace {
        if let foundPlace { return foundPlace }
        let place = MathSnippetPlace(at: cursor, in: text, rules: rules, blockCheckpoint: blockCheckpoint)
        foundPlace = place
        return place
    }

    private mutating func helpers() -> MathSnippetEditingHelpers {
        MathSnippetEditingHelpers(text: text, selection: press.selection, place: place(), rules: rules)
    }

    // MARK: The order of LaTeX Suite

    mutating func response(runFunction: MathSnippetEngine.FunctionRunner) -> MathSnippetResponse? {
        if key == .backspace {
            guard rules.deletesEmptyMath, press.selection.length == 0, cursor > 0, cursor < text.length,
                  isDollar(at: cursor) || isOpeningBrace(at: cursor) else { return nil }
            return helpers().deletingEmptyFormula().flatMap { change in expansion(of: change, enlarges: false) }
        }
        if let snippetResponse = snippetResponse(runFunction: runFunction) { return snippetResponse }
        for (tabstopKey, isBackward) in [(rules.nextTabstopKey, false), (rules.previousTabstopKey, true)] where key == tabstopKey {
            if let selection = press.tabstops?.selection(after: press.selection, backward: isBackward) { return .select(selection) }
        }
        return helperResponse()
    }

    private func isDollar(at location: Int) -> Bool { text.character(at: location) == UInt16(UInt8(ascii: "$")) }
    private func isOpeningBrace(at location: Int) -> Bool { text.character(at: location) == UInt16(UInt8(ascii: "{")) }

    private mutating func helperResponse() -> MathSnippetResponse? {
        if let fractions = rules.fractions, key == fractions.key, let change = helpers().fraction(fractions) {
            return expansion(of: change, enlarges: true, typedFirst: press.selection.length == 0 && key.name.count == 1 ? key.name : nil)
        }
        if let matrices = rules.matrices {
            let outcome: MathSnippetResponse.Outcome? = if key == matrices.newLineKey {
                helpers().matrixRow(matrices)
            } else if key == matrices.cellKey {
                helpers().matrixCell(matrices, tabout: rules.tabout)
            } else if key == matrices.exitKey {
                helpers().matrixExit(matrices)
            } else {
                nil
            }
            if let outcome { return response(for: outcome) }
        }
        if let tabout = rules.tabout, key == tabout.key || isTypedOverClosingBracket, let outcome = helpers().tabout(tabout) { return response(for: outcome) }
        return nil
    }

    /// Whether the key is a closing bracket typed over the same one, found before the place is.
    private var isTypedOverClosingBracket: Bool {
        guard press.selection.length == 0, [")", "]", "}"].contains(key.name), cursor < text.length else { return false }
        return text.character(at: cursor) == key.name.utf16.first
    }

    private mutating func response(for outcome: MathSnippetResponse.Outcome) -> MathSnippetResponse? {
        switch outcome {
        case .select(let selection): .select(selection)
        case .edit(let edit): .expand(MathSnippetExpansion(typedFirst: nil, edit: edit, tabstops: nil, isSnippet: false))
        case .change(let change): expansion(of: change, enlarges: false)
        }
    }

    // MARK: Snippets

    private mutating func snippetResponse(runFunction: MathSnippetEngine.FunctionRunner) -> MathSnippetResponse? {
        guard let expansionRules = rules.expansion else { return nil }
        if press.selection.length == 0, let unit = key.name.utf16.first, key.name.utf16.count == 1 {
            for index in collection.automaticSnippetIndices(endingWith: unit) {
                if let response = response(of: collection.snippets[index], typed: key.name, rules: expansionRules, runFunction: runFunction) { return response }
            }
            // After every trigger as written: the keyboard made `mk` at the start of a line `Mk`.
            for index in press.capitalizesSentences ? collection.automaticSnippetIndices(endingWith: unit) : [] {
                let snippet = collection.snippets[index]
                guard case .text(_, let units) = snippet.trigger, text.endsWithSentenceCapital(of: units, typed: key.name, at: cursor),
                      place().region == .text else { continue }
                let response = response(of: snippet, typed: key.name, rules: expansionRules, startsWithCapital: true, runFunction: runFunction)
                if let response { return response }
            }
        }
        for index in collection.snippetIndices(expandedBy: key, generalKey: expansionRules.key) {
            if let response = response(of: collection.snippets[index], typed: "", rules: expansionRules, runFunction: runFunction) { return response }
        }
        return nil
    }

    /// The part of the text a trigger replaces, and what its function is called with.
    private struct Match {
        var start: Int
        var end: Int
        var captures = MathSnippetCaptures()
        var input: MathSnippetFunctionInput
    }

    /// - Parameter startsWithCapital: The trigger was found with a sentence's capital already (`endsWithSentenceCapital`).
    private mutating func response(of snippet: MathSnippet, typed: String, rules expansionRules: MathSnippetRules.Expansion, startsWithCapital: Bool = false,
                                   runFunction: MathSnippetEngine.FunctionRunner) -> MathSnippetResponse? {
        // A plain text is compared before the cursor's place is looked for: few keys complete one.
        if case .text(_, let units) = snippet.trigger,
           press.selection.length > 0 || !(startsWithCapital || text.ends(with: units, typed: typed, at: cursor)) { return nil }
        let place = place()
        let isInIncludedMacro = !snippet.includedMacros.isEmpty && place.isDirectlyInside(macros: snippet.includedMacros)
        guard snippet.options.runs(at: place, includesRestrictedMacro: isInIncludedMacro), snippet.includedMacros.isEmpty || isInIncludedMacro,
              snippet.includedPaths.isEmpty || press.notePath.map({ path in snippet.includedPaths.contains { pattern in pattern.matches(path) } }) ?? true,
              var match = match(of: snippet, typed: typed),
              !place.isInside(environments: snippet.excludedEnvironments, macros: snippet.excludedMacros) else { return nil }
        match.start = min(match.start, press.selection.location)
        if snippet.options.needsWordBoundary, !isAtWordBoundary(start: match.start, delimiters: expansionRules.wordDelimiters) { return nil }
        guard var replacement = replacement(of: snippet, match: match, runFunction: runFunction) else { return nil }
        if place.region == .inlineMath, expansionRules.trimsInlineMath { replacement = replacement.withoutTrailingWhitespace() }

        let range = NSRange(location: match.start, length: match.end - match.start)
        let change = MathSnippetEditingHelpers.Change(range: range, replacement: replacement)
        let typedFirst = snippet.options.isAutomatic && snippet.options.undoRestoresTrigger ? typed : nil
        let enlarges = rules.enlarging?.commands.contains { command in !command.isEmpty && replacement.text.contains(command) } ?? false
        let expansion = expansion(of: change, enlarges: enlarges, typedFirst: typedFirst, isSnippet: true)
        // A snippet that puts back what was typed leaves the key to the keyboard.
        if !typed.isEmpty, match.end == cursor, replacement.text == text.substring(with: range) + typed,
           case .expand(let made)? = expansion, made.edit.replacement == replacement.text, made.tabstops == nil { return .typeNormally }
        return expansion
    }

    private static let windowLength = 1_200, windowLeadLength = 256

    /// The text a regular expression is matched on: the line up to the cursor with some of
    /// the lines before it, and the typed character. One character more stands in front, so
    /// `^` and what looks behind see that the note does not begin there.
    private mutating func window(typed: String) -> (text: NSString, start: Int, searchStart: Int) {
        if let foundWindow { return foundWindow }
        let lineStart = text.lineRange(for: NSRange(location: cursor, length: 0)).location
        let start = max(0, max(lineStart - Self.windowLeadLength, cursor - Self.windowLength))
        let window = ((text.substring(with: NSRange(location: start, length: cursor - start)) + typed) as NSString, start, start > 0 ? 1 : 0)
        foundWindow = window
        return window
    }

    private mutating func match(of snippet: MathSnippet, typed: String) -> Match? {
        var match: Match
        switch snippet.trigger {
        case .selection:
            guard press.selection.length > 0, place().holdsAll(of: press.selection) else { return nil }
            match = Match(start: press.selection.location, end: cursor, input: .text(selectedText().text))
        case .text(let trigger, let units):
            match = Match(start: cursor + typed.utf16.count - units.count, end: cursor, input: .text(trigger))
        case .pattern(let pattern):
            guard press.selection.length == 0 else { return nil }
            // The window differs between a typed key and a key that types nothing.
            if typed.isEmpty { foundWindow = nil }
            let window = window(typed: typed)
            if typed.isEmpty { foundWindow = nil }
            let searchRange = NSRange(location: window.searchStart, length: window.text.length - window.searchStart)
            guard let result = firstMatch(of: pattern, in: window.text as String,
                                          options: [.withoutAnchoringBounds, .withTransparentBounds], range: searchRange) else { return nil }
            func string(at index: Int) -> String? {
                let range = result.range(at: index)
                return range.location == NSNotFound ? nil : window.text.substring(with: range)
            }
            let strings = (0..<result.numberOfRanges).map(string)
            let namedGroups = pattern.groupNumbers.mapValues { number in number < strings.count ? strings[number] : nil }
            match = Match(start: window.start + result.range.location, end: cursor,
                          captures: MathSnippetCaptures(groups: Array(strings.dropFirst()), namedGroups: namedGroups),
                          input: .match(strings: strings, index: result.range.location, input: window.text as String, groups: namedGroups))
        }
        switch snippet.followingText {
        case nil: break
        case .text(let following):
            let length = (following as NSString).length
            guard cursor + length <= text.length, text.substring(with: NSRange(location: cursor, length: length)) == following else { return nil }
            match.end = cursor + length
        case .pattern(let pattern):
            let after = text.substring(with: NSRange(location: cursor, length: min(text.length - cursor, Self.windowLength)))
            let afterRange = NSRange(location: 0, length: (after as NSString).length)
            guard let result = firstMatch(of: pattern, in: after, options: .anchored, range: afterRange) else { return nil }
            match.end = cursor + result.range.length
        }
        return match
    }

    /// How long all the patterns tried for one key may look for their matches together: the key is answered on the main thread.
    private static let maximumMatchDuration: Duration = .milliseconds(100)
    /// What a pattern gets once the others used that up. A usual pattern takes microseconds, so it still expands after slow ones.
    private static let minimumMatchDuration: Duration = .milliseconds(1)

    private mutating func firstMatch(of pattern: MathSnippetPattern, in text: String, options: NSRegularExpression.MatchingOptions,
                                     range: NSRange) -> NSTextCheckingResult? {
        let startTime = now()
        defer { matchDuration += now() - startTime }
        return try? TimeLimitedRegularExpression.firstMatch( // Given up, as after a long word: the snippet does not run, and the key is typed.
            of: pattern.expression, in: text, options: options, range: range,
            maximumDuration: max(Self.maximumMatchDuration - matchDuration, Self.minimumMatchDuration), now: now)
    }

    private func isAtWordBoundary(start: Int, delimiters: Set<UInt16>) -> Bool {
        (start == 0 || delimiters.contains(text.character(at: start - 1))) && (cursor == text.length || delimiters.contains(text.character(at: cursor)))
    }

    private func replacement(of snippet: MathSnippet, match: Match, runFunction: MathSnippetEngine.FunctionRunner) -> MathSnippetReplacement? {
        var replacement: MathSnippetReplacement
        switch snippet.replacement {
        case .template(let template): replacement = self.replacement(template: template, snippet: snippet, match: match)
        case .code(let reference):
            switch runFunction(reference, match.input) {
            case .declined: return nil
            case .text(let text): replacement = MathSnippetReplacement(template: text, captures: MathSnippetCaptures())
            case .template(let template): replacement = self.replacement(template: template, snippet: snippet, match: match)
            case .nodes(let nodes): replacement = MathSnippetReplacement(nodes: nodes, captures: match.captures)
            }
        }
        guard case .selection = snippet.trigger else { return replacement }
        let prefix = selectedText().prefix
        if replacement.stops.isEmpty {
            // Without a place to go to, what was wrapped stays selected.
            let wrapped = prefix + replacement.text
            return MathSnippetReplacement(text: wrapped, stops: [MathSnippetStop(index: 0, range: NSRange(location: 0, length: wrapped.utf16.count))])
        }
        let prefixLength = prefix.utf16.count
        for index in replacement.stops.indices { replacement.stops[index].range.location += prefixLength }
        replacement.text = prefix + replacement.text
        return replacement
    }

    private func replacement(template: String, snippet: MathSnippet, match: Match) -> MathSnippetReplacement {
        if case .selection = snippet.trigger { return MathSnippetReplacement(template: template, selection: selectedText().text) }
        return MathSnippetReplacement(template: template, captures: match.captures)
    }

    /// The selection without the quote markers and indentation its lines share, which the
    /// replacement's lines get again, and the part of them the selection starts with.
    private func selectedText() -> (prefix: String, text: String) {
        let selected = text.substring(with: press.selection)
        let lineStart = text.lineRange(for: NSRange(location: press.selection.location, length: 0)).location
        let firstLine = text.substring(from: lineStart, to: NSMaxRange(press.selection))
        let shared = String(firstLine.prefix { character in character == ">" || character == " " || character == "\t" })
        let prefix = lineStart == press.selection.location && selected.hasPrefix(shared) ? shared : ""
        // A Windows line ending is one character, which is not "\n". The replacement gets the note's own endings again.
        let lines = selected.dropFirst(prefix.count).split(omittingEmptySubsequences: false) { character in character == "\n" || character == "\r\n" }
        guard lines.count > 1, lines.dropFirst().allSatisfy({ line in line.hasPrefix(shared) }) else {
            return (prefix, String(selected.dropFirst(prefix.count)))
        }
        return (prefix, ([lines[0]] + lines.dropFirst().map { line in line.dropFirst(shared.count) }).joined(separator: "\n"))
    }

    // MARK: The edit

    /// `change` as one edit of the note: indented as its line, the brackets around it grown,
    /// and written at every place of a mirrored tabstop.
    private mutating func expansion(of change: MathSnippetEditingHelpers.Change, enlarges: Bool, typedFirst: String? = nil,
                                    isSnippet: Bool = false) -> MathSnippetResponse? {
        let line = text.substring(with: text.lineRange(for: NSRange(location: NSMaxRange(change.range), length: 0)))
        let lineBreak = MarkdownEditing.lineBreakForNewLine(at: NSMaxRange(change.range), in: text)
        let replacement = change.replacement.indented(as: line, lineBreak: lineBreak, indentUnit: press.indentUnit, tabSize: press.tabSize)
        let place = place()
        let grown = enlarges ? grownEdit(change.range, replacement, formulaRange: place.formulaRange) : nil
        let (range, written) = grown ?? (change.range, replacement)

        let newStops = Self.stops(written, at: range.location)
        let selection = newStops.first?.first ?? NSRange(location: range.location + (written.cursor ?? (written.text as NSString).length), length: 0)
        var edit = MarkdownTextEdit(range: range, replacement: written.text, selectionAfter: selection)
        var tabstops = press.tabstops ?? MathSnippetTabstops(stops: [])
        if let mirrored = tabstops.mirrored(edit, in: text) {
            let shift = mirrored.edit.selectionAfter.location - edit.selectionAfter.location
            (edit, tabstops) = mirrored
            let shiftedStops = newStops.map { ranges in ranges.map { range in NSRange(location: range.location + shift, length: range.length) } }
            if !newStops.isEmpty { tabstops.replaceCurrentStop(with: shiftedStops) }
        } else {
            tabstops.moveForChange(of: range, toLength: (written.text as NSString).length)
            if !newStops.isEmpty { tabstops.replaceCurrentStop(with: newStops) }
        }
        let goesOn = tabstops.follow(selection: edit.selectionAfter)
        return .expand(MathSnippetExpansion(typedFirst: typedFirst, edit: edit, tabstops: goesOn ? tabstops : nil, isSnippet: isSnippet))
    }

    /// The replacement's stops in the note, one entry for each number, in their order.
    private static func stops(_ replacement: MathSnippetReplacement, at location: Int) -> [[NSRange]] {
        Dictionary(grouping: replacement.stops, by: \.index).sorted { left, right in left.key < right.key }.map { entry in
            entry.value.map { stop in NSRange(location: location + stop.range.location, length: stop.range.length) }
                .sorted { left, right in left.location < right.location }
        }
    }

    /// The change with the formula's brackets around it made `\left( … \right)`: a longer
    /// range, whose replacement holds the brackets too. Nil when none has to grow.
    private func grownEdit(_ range: NSRange, _ replacement: MathSnippetReplacement, formulaRange: NSRange?) -> (NSRange, MathSnippetReplacement)? {
        guard let enlarging = rules.enlarging, let formulaRange, range.location >= formulaRange.location,
              NSMaxRange(range) <= NSMaxRange(formulaRange) else { return nil }
        let start = range.location - formulaRange.location
        let latex = (text.substring(with: formulaRange) as NSString)
            .replacingCharacters(in: NSRange(location: start, length: range.length), with: replacement.text)
        let formula = LaTeXFormula(latex)
        let pairs = formula.bracketsToEnlarge(around: enlarging.commands)
        guard !pairs.isEmpty else { return nil }
        let space = enlarging.addsSpace ? " " : ""
        let growths = pairs.flatMap { pair in
            [(range: pair.opening, text: "\\left" + formula.text(pair.opening) + space),
             (range: pair.closing, text: space + "\\right" + formula.text(pair.closing))]
        }.sorted { left, right in left.range.lowerBound < right.range.lowerBound }

        let replacementLength = (replacement.text as NSString).length, delta = replacementLength - range.length
        let end = start + replacementLength
        let firstChange = min(start, growths.first?.range.lowerBound ?? start), lastChange = max(end, growths.last?.range.upperBound ?? end)
        var written = "", copied = firstChange
        for growth in growths {
            written += formula.text(copied..<growth.range.lowerBound) + growth.text
            copied = growth.range.upperBound
        }
        written += formula.text(copied..<lastChange)
        /// Where a place of the formula ends up in `written`.
        func moved(_ position: Int) -> Int {
            growths.reduce(position - firstChange) { result, growth in
                growth.range.upperBound <= position ? result + growth.text.utf16.count - growth.range.count : result
            }
        }
        let stops = replacement.stops.map { stop in
            let stopStart = moved(start + stop.range.location)
            return MathSnippetStop(index: stop.index, range: NSRange(location: stopStart, length: moved(start + NSMaxRange(stop.range)) - stopStart))
        }
        var grown = MathSnippetReplacement(text: written, stops: stops)
        grown.cursor = moved(end)
        return (NSRange(location: formulaRange.location + firstChange, length: lastChange - firstChange - delta), grown)
    }
}

private extension NSString {
    func substring(from start: Int, to end: Int) -> String { substring(with: NSRange(location: start, length: end - start)) }
}
