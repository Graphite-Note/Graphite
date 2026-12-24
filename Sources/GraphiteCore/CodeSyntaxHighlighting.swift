import Foundation
import Synchronization

/// What a piece of code is, which decides the color it is drawn in.
public enum CodeTokenKind: String, CaseIterable, Sendable {
    case keyword
    case typeName
    /// A function or macro being called or declared, or an assembly label.
    case function
    case string
    case number
    /// A named value: `true`, `nullptr`, `None`, an all-capitals constant, a markup entity.
    case constant
    case comment
    /// A preprocessor or assembler directive: `#include`, `` `define ``, `.section`.
    case preprocessor
    /// An attribute, annotation or decorator: `@objc`, `#[derive(Debug)]`, `clk'event`.
    case attribute
    /// A key: a JSON or YAML key, a CSS property, a quoted SQL name.
    case property
    /// A variable written with a sigil, or a register: `$HOME`, `%rax`, `x0`.
    case variable
    /// Any other name in code: a variable, a parameter, a field.
    case identifier
    /// `=`, `+=`, `<`, `++`, `*`, `->`, `<=`.
    case `operator`
}

/// A run of code of one kind. Text between tokens is plain code.
public struct CodeToken: Equatable, Sendable {
    /// In UTF-16 units of the text the token was found in.
    public let range: NSRange
    public let kind: CodeTokenKind

    public init(range: NSRange, kind: CodeTokenKind) {
        self.range = range
        self.kind = kind
    }
}

/// Splits code into tokens, line by line, carrying a `CodeLineState` from one line to
/// the next, so an editor can tokenize only the lines it restyles once it knows the state
/// they start in. Pure Swift over UTF-16 units: no regular expressions, and in a pass
/// that only follows the state, no strings are built.
public struct CodeLineHighlighter: Sendable {
    public let language: CodeLanguage
    /// The construct the next line starts inside.
    public private(set) var state: CodeLineState

    public init(language: CodeLanguage, state: CodeLineState = .normal) {
        self.language = language
        self.state = state
    }

    /// The tokens of `units[lineRange]`, a line without its line break, with ranges in
    /// `units`. The state moves past the line.
    public mutating func tokens(inLine lineRange: Range<Int>, of units: [UInt16]) -> [CodeToken] {
        scan(lineRange, of: units, collectsTokens: true)
    }

    /// Moves the state past `units[lineRange]` without making tokens.
    public mutating func advance(pastLine lineRange: Range<Int>, of units: [UInt16]) {
        _ = scan(lineRange, of: units, collectsTokens: false)
    }

    private mutating func scan(_ lineRange: Range<Int>, of units: [UInt16], collectsTokens: Bool) -> [CodeToken] {
        let clampedRange = max(0, lineRange.lowerBound)..<min(units.count, max(lineRange.lowerBound, lineRange.upperBound))
        let language = language
        let startState = state
        let (tokens, endState) = units.withUnsafeBufferPointer { buffer in
            var scanner = CodeLineScanner(language: language, units: buffer, state: startState, collectsTokens: collectsTokens)
            scanner.scanLine(clampedRange.lowerBound, clampedRange.upperBound)
            return (scanner.tokens, scanner.state)
        }
        state = endState
        return tokens
    }
}

/// Highlights whole code blocks, as reading view shows them.
public enum CodeSyntaxHighlighter {
    /// The language a fenced code block's info text names (```` ```cpp ````, ```` ```C++ ````,
    /// ```` ```py title="x" ````), or nil for one Graphite does not highlight.
    public static func language(forFenceInfo info: String) -> CodeLanguage? {
        CodeLanguage.named(MarkdownFenceSyntax.language(ofInfo: info.trimmingCharacters(in: .whitespaces)))
    }

    /// The tokens of `code`, with ranges in its UTF-16 units. Kept for the code blocks
    /// shown most recently, so a block scrolled back into view is not tokenized again.
    public static func tokens(in code: String, language: CodeLanguage) -> [CodeToken] {
        let key = CachedTokensKey(languageName: language.name, code: code)
        if let cachedTokens = cachedTokens.withLock({ cache in cache.tokens(for: key) }) { return cachedTokens }
        let tokens = uncachedTokens(in: code, language: language)
        cachedTokens.withLock { cache in cache.store(tokens, for: key) }
        return tokens
    }

    /// The tokens of `code`, without the cache.
    public static func uncachedTokens(in code: String, language: CodeLanguage) -> [CodeToken] {
        let units = Array(code.utf16)
        var highlighter = CodeLineHighlighter(language: language)
        var tokens: [CodeToken] = []
        for lineRange in lineRanges(in: units) {
            tokens.append(contentsOf: highlighter.tokens(inLine: lineRange, of: units))
        }
        return tokens
    }

    /// The lines of `units`, each without its line break: CommonMark's "\n", "\r\n" and "\r".
    public static func lineRanges(in units: [UInt16]) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var lineStart = 0
        var index = 0
        while index < units.count {
            let unit = units[index]
            if unit == CodeUnits.lineFeed || unit == CodeUnits.carriageReturn {
                ranges.append(lineStart..<index)
                if unit == CodeUnits.carriageReturn, index + 1 < units.count, units[index + 1] == CodeUnits.lineFeed { index += 1 }
                lineStart = index + 1
            }
            index += 1
        }
        ranges.append(lineStart..<units.count)
        return ranges
    }

    private struct CachedTokensKey: Hashable, Sendable {
        let languageName: String
        let code: String

        /// Two spellings of an accent (`é`, and `e` with an accent after it) are one text to Swift's `==`, and their tokens
        /// are at other places.
        static func == (firstKey: CachedTokensKey, secondKey: CachedTokensKey) -> Bool {
            firstKey.languageName == secondKey.languageName && firstKey.code.utf8.elementsEqual(secondKey.code.utf8)
        }
    }

    /// The most recently tokenized blocks, up to a total length, oldest dropped first.
    private struct TokenCache: Sendable {
        /// About 2 MB of code: many notes' worth of code blocks, or a few very long ones.
        static let maximumCachedUnits = 1_000_000
        private var tokensByKey: [CachedTokensKey: [CodeToken]] = [:]
        private var insertionOrder: [CachedTokensKey] = []
        private var cachedUnits = 0

        func tokens(for key: CachedTokensKey) -> [CodeToken]? { tokensByKey[key] }

        mutating func store(_ tokens: [CodeToken], for key: CachedTokensKey) {
            let length = key.code.utf16.count
            guard length <= Self.maximumCachedUnits, tokensByKey[key] == nil else { return }
            while cachedUnits + length > Self.maximumCachedUnits, !insertionOrder.isEmpty {
                let oldestKey = insertionOrder.removeFirst()
                tokensByKey[oldestKey] = nil
                cachedUnits -= oldestKey.code.utf16.count
            }
            tokensByKey[key] = tokens
            insertionOrder.append(key)
            cachedUnits += length
        }
    }

    private static let cachedTokens = Mutex(TokenCache())
}

/// One pass over one line. Ranges are offsets in `units`.
private struct CodeLineScanner {
    let language: CodeLanguage
    let units: UnsafeBufferPointer<UInt16>
    var state: CodeLineState
    let collectsTokens: Bool
    private(set) var tokens: [CodeToken] = []
    /// The kind a C preprocessor line gives its code after the directive: the whole of
    /// `#pragma HLS INTERFACE m_axi port=input` reads as one directive.
    private var directiveLineKind: CodeTokenKind?
    /// The first `{`, `;` or `}` after the CSS name looked at last, or the line's end, and whether it makes the name a property's.
    /// It answers for every name before it, so a long line of names is not read once per name.
    private var cssDeclarationEnd: (position: Int, isDeclaration: Bool)?

    init(language: CodeLanguage, units: UnsafeBufferPointer<UInt16>, state: CodeLineState, collectsTokens: Bool) {
        self.language = language
        self.units = units
        self.state = state
        self.collectsTokens = collectsTokens
    }

    private var features: CodeLanguage.Features { language.features }

    // MARK: Line

    mutating func scanLine(_ lineStart: Int, _ lineEnd: Int) {
        switch language.syntax {
        case .markdown: scanMarkdownLine(lineStart, lineEnd)
        case .markup: scanMarkupLine(lineStart, lineEnd)
        case .general: scanGeneralLine(lineStart, lineEnd)
        }
    }

    private mutating func emit(_ start: Int, _ end: Int, _ tokenKind: CodeTokenKind) {
        guard collectsTokens, end > start else { return }
        let kind = tokenKind == .string || tokenKind == .comment ? tokenKind : directiveLineKind ?? tokenKind
        if let lastToken = tokens.last, lastToken.kind == kind, NSMaxRange(lastToken.range) == start {
            tokens[tokens.count - 1] = CodeToken(range: NSRange(location: lastToken.range.location, length: end - lastToken.range.location), kind: kind)
        } else {
            tokens.append(CodeToken(range: NSRange(location: start, length: end - start), kind: kind))
        }
    }

    /// Continues a block comment or string the line starts inside. Returns where the rest
    /// of the line starts.
    private mutating func continueOpenConstruct(_ lineStart: Int, _ lineEnd: Int) -> Int {
        switch state {
        case .normal, .markupTag, .rawTextTag, .rawText:
            return lineStart
        case .blockComment(let ruleIndex, let depth):
            guard ruleIndex < language.blockComments.count else { state = .normal; return lineStart }
            let (end, remainingDepth) = scanBlockComment(language.blockComments[ruleIndex], from: lineStart, depth: depth, lineEnd: lineEnd)
            emit(lineStart, end, .comment)
            state = remainingDepth.map { depthLeft in .blockComment(ruleIndex: ruleIndex, depth: depthLeft) } ?? .normal
            return end
        case .string(let ruleIndex):
            guard ruleIndex < language.strings.count else { state = .normal; return lineStart }
            let rule = language.strings[ruleIndex]
            let (end, isClosed) = scanStringBody(rule, from: lineStart, lineEnd: lineEnd, usesEscapes: rule.usesBackslashEscapes)
            emit(lineStart, end, rule.kind)
            state = isClosed ? .normal : .string(ruleIndex: ruleIndex)
            return end
        }
    }

    private mutating func scanGeneralLine(_ lineStart: Int, _ lineEnd: Int) {
        directiveLineKind = nil
        defer { directiveLineKind = nil }
        var index = continueOpenConstruct(lineStart, lineEnd)
        guard index < lineEnd || state != .normal else { return }
        // The last unit that is not a space before `index`, or 0.
        var previousUnit: UInt16 = index > lineStart ? units[index - 1] : 0
        var previousWasIdentifier = false
        var isFirstTokenOfLine = index == lineStart
        // The kind a declaration keyword gives the next identifier: `def name`, `class Name`.
        var declaredKind: CodeTokenKind?
        if features.contains(.yamlKeys), isFirstTokenOfLine { index = scanYAMLKey(lineStart, lineEnd) }

        while index < lineEnd {
            let unit = units[index]
            if CodeUnits.isSpace(unit) { index += 1; continue }
            let tokenStart = index
            var isIdentifier = false
            defer {
                if index > tokenStart {
                    previousUnit = units[index - 1]
                    previousWasIdentifier = isIdentifier
                    isFirstTokenOfLine = false
                }
            }

            if features.contains(.assemblyLines), unit == CodeUnits.hash || unit == CodeUnits.dollar,
               index + 1 < lineEnd, CodeUnits.isDigit(units[index + 1]) || units[index + 1] == CodeUnits.minus {
                // An immediate: `#4` on ARM, `$4` in AT&T syntax.
                index = scanNumber(from: index + 1, lineEnd: lineEnd)
                emit(tokenStart, index, .number)
                continue
            }
            if let ruleIndex = blockCommentRuleIndex(at: index, lineEnd: lineEnd, isFirstTokenOfLine: isFirstTokenOfLine) {
                let rule = language.blockComments[ruleIndex]
                let (end, remainingDepth) = scanBlockComment(rule, from: index + rule.opening.count, depth: 1, lineEnd: lineEnd)
                emit(tokenStart, end, .comment)
                if let remainingDepth { state = .blockComment(ruleIndex: ruleIndex, depth: remainingDepth) }
                index = end
                continue
            }
            if startsLineComment(at: index, lineEnd: lineEnd, lineStart: lineStart) {
                emit(tokenStart, lineEnd, .comment)
                index = lineEnd
                continue
            }
            if features.contains(.transposeQuote), unit == CodeUnits.singleQuote,
               previousWasIdentifier
                   || [CodeUnits.closingParenthesis, CodeUnits.closingBracket, CodeUnits.closingBrace, CodeUnits.dot, CodeUnits.singleQuote]
                       .contains(previousUnit),
               tokenStart > lineStart, !CodeUnits.isSpace(units[tokenStart - 1]) {
                // MATLAB's transpose, not a string.
                index += 1
                continue
            }
            if features.contains(.vhdlNumbers) || features.contains(.characterLiteralsOnly) || features.contains(.verilogNumbers),
               unit == CodeUnits.singleQuote {
                index = scanSingleQuote(at: index, lineEnd: lineEnd, previousUnit: previousUnit, previousWasIdentifier: previousWasIdentifier)
                continue
            }
            if isApostrophe(at: index, lineStart: lineStart, lineEnd: lineEnd) { index += 1; continue }
            if let stringEnd = scanStringOrPattern(at: index, lineStart: lineStart, lineEnd: lineEnd) { index = stringEnd; continue }
            let isSignedCSSNumber = features.contains(.cssRules) && unit == CodeUnits.minus && index + 1 < lineEnd && CodeUnits.isDigit(units[index + 1])
            if CodeUnits.isDigit(unit) || isSignedCSSNumber
                || (unit == CodeUnits.dot && index + 1 < lineEnd && CodeUnits.isDigit(units[index + 1]) && !previousWasIdentifier) {
                index = scanNumber(from: index, lineEnd: lineEnd)
                emit(tokenStart, index, .number)
                continue
            }
            if isIdentifierStart(unit) {
                isIdentifier = true
                index = scanIdentifierToken(tokenStart, lineStart: lineStart, lineEnd: lineEnd, previousUnit: previousUnit,
                                            isFirstTokenOfLine: isFirstTokenOfLine, declaredKind: &declaredKind)
                continue
            }
            // The `=` of MATLAB's `function y = scaled(x)` keeps the declaration waiting for its name.
            if unit != CodeUnits.equals { declaredKind = nil }
            if features.contains(.identifiersAndOperators), Self.operatorUnits.contains(unit) {
                index = operatorEnd(from: index, lineStart: lineStart, lineEnd: lineEnd)
                emit(tokenStart, index, .operator)
                continue
            }
            index = scanSigil(at: index, lineStart: lineStart, lineEnd: lineEnd, isFirstTokenOfLine: isFirstTokenOfLine)
        }
    }

    /// Characters operators are made of. Comments starting with `/` or `-` are found first.
    private static let operatorUnits = Set("=+-*/%<>!&|^~?".utf16)

    // MARK: Identifiers

    private func isIdentifierStart(_ unit: UInt16) -> Bool {
        CodeUnits.isASCIILetter(unit) || unit == CodeUnits.underscore || unit >= 0x80 || language.identifierExtraUnits.contains(unit)
    }

    private func isIdentifierPart(_ unit: UInt16) -> Bool {
        isIdentifierStart(unit) || CodeUnits.isDigit(unit)
    }

    private func scanIdentifier(from start: Int, lineEnd: Int) -> Int {
        var index = start
        while index < lineEnd, isIdentifierPart(units[index]) { index += 1 }
        return index
    }

    private func word(_ start: Int, _ end: Int) -> String {
        let text = String(decoding: UnsafeBufferPointer(rebasing: units[start..<end]), as: UTF16.self)
        return language.ignoresCase ? text.lowercased() : text
    }

    /// The first unit after `index` that is not a space, or 0 at the end of the line.
    private func nextVisibleUnit(from index: Int, lineEnd: Int) -> (unit: UInt16, index: Int) {
        var position = index
        while position < lineEnd, CodeUnits.isSpace(units[position]) { position += 1 }
        return position < lineEnd ? (units[position], position) : (0, lineEnd)
    }

    private mutating func scanIdentifierToken(_ start: Int, lineStart: Int, lineEnd: Int, previousUnit: UInt16, isFirstTokenOfLine: Bool,
                                              declaredKind: inout CodeTokenKind?) -> Int {
        let end = scanIdentifier(from: start, lineEnd: lineEnd)
        // A string prefix: `r"…"`, `f'…'`, `b"…"`, `u8"…"`.
        if end < lineEnd, !language.stringPrefixes.isEmpty, let ruleIndex = stringRuleIndex(at: end, lineEnd: lineEnd),
           language.stringPrefixes.contains(String(decoding: UnsafeBufferPointer(rebasing: units[start..<end]), as: UTF16.self).lowercased()) {
            declaredKind = nil
            return scanString(ruleIndex: ruleIndex, tokenStart: start, openingStart: end, lineEnd: lineEnd)
        }
        // A VHDL bit string: `x"FF"`, `b"0101"`, `ux"0F"`.
        if features.contains(.vhdlNumbers), end < lineEnd, units[end] == CodeUnits.doubleQuote, end - start <= 2 {
            let prefix = word(start, end)
            if ["b", "o", "x", "d", "ub", "uo", "ux", "sb", "so", "sx"].contains(prefix) {
                let (stringEnd, _) = scanStringBody(CodeLanguage.StringRule(opening: "\"", closing: "\"", doubledClosingEscapes: true),
                                                    from: end + 1, lineEnd: lineEnd, usesEscapes: false)
                emit(start, stringEnd, .number)
                declaredKind = nil
                return stringEnd
            }
        }
        if features.contains(.cssRules), let addressEnd = scanUnquotedCSSAddress(nameStart: start, nameEnd: end, lineEnd: lineEnd) { return addressEnd }
        guard collectsTokens else { return end }
        let next = nextVisibleUnit(from: end, lineEnd: lineEnd)
        let text = word(start, end)
        let isMember = previousUnit == CodeUnits.dot && start > lineStart && units[start - 1] == CodeUnits.dot
        let pendingKind = declaredKind
        declaredKind = nil

        if features.contains(.assemblyLines), isFirstTokenOfLine {
            emit(start, end, next.unit == CodeUnits.colon ? .function : .keyword)
            return end
        }
        if features.contains(.cssRules) {
            // `--background-primary: …` declares a custom property; `var(--background-primary)` reads one.
            if text.hasPrefix("--") {
                emit(start, end, next.unit == CodeUnits.colon ? .property : .variable)
                return end
            }
            // `color: red;` but not the selector `a:hover {`.
            if next.unit == CodeUnits.colon, isCSSDeclaration(from: next.index, lineEnd: lineEnd) {
                emit(start, end, .property)
                return end
            }
        }
        if !isMember {
            if language.keywords.contains(text) {
                if language.functionDeclarationKeywords.contains(text) { declaredKind = .function }
                if language.typeDeclarationKeywords.contains(text) { declaredKind = .typeName }
                emit(start, end, .keyword)
                return end
            }
            if language.constants.contains(text) { emit(start, end, .constant); return end }
            if language.typeNames.contains(text) { emit(start, end, .typeName); return end }
            if language.variableNames.contains(text) { emit(start, end, .variable); return end }
        }
        if let pendingKind {
            // MATLAB's `function y = scaled(x)` names its result before the function.
            if pendingKind == .function, next.unit == CodeUnits.equals, next.index + 1 >= lineEnd || units[next.index + 1] != CodeUnits.equals {
                declaredKind = pendingKind
                return end
            }
            emit(start, end, pendingKind)
            return end
        }
        if features.contains(.macroBang), next.unit == CodeUnits.exclamation, next.index == end,
           end + 1 >= lineEnd || units[end + 1] != CodeUnits.equals {
            emit(start, end + 1, .function)
            return end + 1
        }
        if features.contains(.marksFunctionCalls), next.unit == CodeUnits.openingParenthesis {
            // `Point(1, 2)` and `new Map()` make a value of a type; `MAX(a, b)` is a macro. In
            // C++ and C# a capitalized name is as often a function, `SumArray(input)`.
            let isTypeName = features.contains(.capitalizedCallsMakeTypes) && CodeUnits.isUppercaseASCIILetter(units[start]) && !isAllCapitals(start, end)
            emit(start, end, isTypeName ? .typeName : .function)
            return end
        }
        if !isMember, language.builtinFunctions.contains(text) {
            emit(start, end, .function)
            return end
        }
        if features.contains(.yamlValues) { return end }
        let firstUnit = units[start]
        if features.contains(.uppercaseIdentifiersAreConstants), end - start > 1, isAllCapitals(start, end) {
            emit(start, end, .constant)
            return end
        }
        if features.contains(.capitalizedIdentifiersAreTypes), CodeUnits.isUppercaseASCIILetter(firstUnit) {
            emit(start, end, .typeName)
            return end
        }
        if features.contains(.underscoreTypeSuffix), end - start > 2, units[end - 2] == CodeUnits.underscore, units[end - 1] == UInt16(UInt8(ascii: "t")) {
            emit(start, end, .typeName)
            return end
        }
        if features.contains(.identifiersAndOperators) { emit(start, end, .identifier) }
        return end
    }

    /// Whether what follows a name and its colon is a declaration's value, not the rest of a
    /// selector: a `;`, a `}` or the line's end comes before any `{`.
    private mutating func isCSSDeclaration(from start: Int, lineEnd: Int) -> Bool {
        if let cssDeclarationEnd, start <= cssDeclarationEnd.position { return cssDeclarationEnd.isDeclaration }
        let ends = [CodeUnits.openingBrace, CodeUnits.semicolon, CodeUnits.closingBrace]
        let end = units[start..<lineEnd].firstIndex(where: ends.contains) ?? lineEnd
        cssDeclarationEnd = (end, isDeclaration: end == lineEnd || units[end] != CodeUnits.openingBrace)
        return cssDeclarationEnd?.isDeclaration ?? true
    }

    /// `url(https://…)` without quotes, whose address may hold `//` and `/*`, which start no
    /// comment there. Returns where the address ends, or nil for anything else.
    private mutating func scanUnquotedCSSAddress(nameStart: Int, nameEnd: Int, lineEnd: Int) -> Int? {
        guard nameEnd - nameStart == 3, matches(Array("url(".utf16), at: nameStart, lineEnd: lineEnd) else { return nil }
        let addressStart = nameEnd + 1
        let firstUnit = nextVisibleUnit(from: addressStart, lineEnd: lineEnd).unit
        guard firstUnit != CodeUnits.doubleQuote, firstUnit != CodeUnits.singleQuote else { return nil }
        var addressEnd = addressStart
        while addressEnd < lineEnd, units[addressEnd] != CodeUnits.closingParenthesis { addressEnd += 1 }
        emit(nameStart, nameEnd, .function)
        emit(addressStart, addressEnd, .string)
        return addressEnd
    }

    /// Whether the identifier has letters and all of them are capitals: `MAX_SIZE`, `EOF`.
    private func isAllCapitals(_ start: Int, _ end: Int) -> Bool {
        var hasLetter = false
        for index in start..<end {
            let unit = units[index]
            if CodeUnits.isLowercaseASCIILetter(unit) || unit >= 0x80 { return false }
            if CodeUnits.isUppercaseASCIILetter(unit) { hasLetter = true }
        }
        return hasLetter
    }

    // MARK: Comments

    private func matches(_ pattern: [UInt16], at index: Int, lineEnd: Int) -> Bool {
        guard !pattern.isEmpty, index + pattern.count <= lineEnd else { return false }
        for offset in 0..<pattern.count where units[index + offset] != pattern[offset] { return false }
        return true
    }

    private func blockCommentRuleIndex(at index: Int, lineEnd: Int, isFirstTokenOfLine: Bool) -> Int? {
        for (ruleIndex, rule) in language.blockComments.enumerated() where matches(rule.opening, at: index, lineEnd: lineEnd) {
            if rule.opensOnlyAloneOnLine {
                guard isFirstTokenOfLine, nextVisibleUnit(from: index + rule.opening.count, lineEnd: lineEnd).unit == 0 else { continue }
            }
            return ruleIndex
        }
        return nil
    }

    /// Scans to the end of a block comment, counting nested openings where the language
    /// nests them. Returns where the scan stopped and the depth still open, nil when closed.
    private func scanBlockComment(_ rule: CodeLanguage.BlockCommentRule, from start: Int, depth: Int, lineEnd: Int) -> (end: Int, remainingDepth: Int?) {
        var index = start
        var depth = depth
        if rule.opensOnlyAloneOnLine {
            // `%{ … %}` and `=begin … =end` close only on a line of their own.
            let first = nextVisibleUnit(from: start, lineEnd: lineEnd)
            if matches(rule.closing, at: first.index, lineEnd: lineEnd) { return (lineEnd, nil) }
            return (lineEnd, depth)
        }
        while index < lineEnd {
            if matches(rule.closing, at: index, lineEnd: lineEnd) {
                index += rule.closing.count
                depth -= 1
                if depth == 0 { return (index, nil) }
            } else if rule.nests, matches(rule.opening, at: index, lineEnd: lineEnd) {
                index += rule.opening.count
                depth += 1
            } else {
                index += 1
            }
        }
        return (lineEnd, depth)
    }

    private func startsLineComment(at index: Int, lineEnd: Int, lineStart: Int) -> Bool {
        for prefix in language.lineCommentPrefixes where matches(prefix, at: index, lineEnd: lineEnd) {
            // In a shell or YAML, `#` starts a comment only as a word of its own: `a#b` is one word.
            if prefix == [CodeUnits.hash], features.contains(.hashCommentsAfterSpace), index > lineStart, !CodeUnits.isSpace(units[index - 1]) { continue }
            return true
        }
        return false
    }

    // MARK: Strings

    private func isApostrophe(at index: Int, lineStart: Int, lineEnd: Int) -> Bool {
        isApostropheOfPlainYAMLValue(at: index, lineStart: lineStart) || isApostropheOfProse(at: index, lineStart: lineStart, lineEnd: lineEnd)
    }

    /// Whether a quote stands inside a YAML value that has none around it, `title: Don't panic`.
    /// After a sign the quote starts a string: `['a','b']`, and `${{ hashFiles('**/lock') }}` of a workflow file.
    private func isApostropheOfPlainYAMLValue(at index: Int, lineStart: Int) -> Bool {
        guard features.contains(.yamlValues), index > lineStart,
              units[index] == CodeUnits.singleQuote || units[index] == CodeUnits.doubleQuote else { return false }
        return isIdentifierPart(units[index - 1])
    }

    /// Whether a quote of a terminal session is an apostrophe or an inch mark of what was printed: it stands right after a
    /// letter or digit, `can't`, or no second one follows it on its line.
    private func isApostropheOfProse(at index: Int, lineStart: Int, lineEnd: Int) -> Bool {
        guard features.contains(.quotesOfProse), let ruleIndex = stringRuleIndex(at: index, lineEnd: lineEnd) else { return false }
        if index > lineStart, isIdentifierPart(units[index - 1]) { return true }
        let rule = language.strings[ruleIndex]
        return !scanStringBody(rule, from: index + rule.opening.count, lineEnd: lineEnd, usesEscapes: rule.usesBackslashEscapes).isClosed
    }

    /// Where the operator at `start` ends: at a comment or a pattern right after it too, `y =// note`, `x =/"/`.
    private func operatorEnd(from start: Int, lineStart: Int, lineEnd: Int) -> Int {
        var index = start + 1
        while index < lineEnd, Self.operatorUnits.contains(units[index]),
              !startsLineComment(at: index, lineEnd: lineEnd, lineStart: lineStart),
              blockCommentRuleIndex(at: index, lineEnd: lineEnd, isFirstTokenOfLine: false) == nil,
              slashPatternEnd(at: index, lineStart: lineStart, lineEnd: lineEnd) == nil { index += 1 }
        return index
    }

    private func slashPatternEnd(at index: Int, lineStart: Int, lineEnd: Int) -> Int? {
        guard units[index] == CodeUnits.slash, features.contains(.slashPatterns) else { return nil }
        return CodeSlashPattern(language: language, units: units, lineStart: lineStart, lineEnd: lineEnd).end(at: index)
    }

    private func stringRuleIndex(at index: Int, lineEnd: Int) -> Int? {
        for (ruleIndex, rule) in language.strings.enumerated() where matches(rule.opening, at: index, lineEnd: lineEnd) { return ruleIndex }
        return nil
    }

    /// Scans the string or the pattern that starts at `index`. Returns where the scan stopped, or nil when neither starts there.
    private mutating func scanStringOrPattern(at index: Int, lineStart: Int, lineEnd: Int) -> Int? {
        if let ruleIndex = stringRuleIndex(at: index, lineEnd: lineEnd) {
            return scanString(ruleIndex: ruleIndex, tokenStart: index, openingStart: index, lineEnd: lineEnd)
        }
        guard let patternEnd = slashPatternEnd(at: index, lineStart: lineStart, lineEnd: lineEnd) else { return nil }
        emit(index, patternEnd, .string)
        return patternEnd
    }

    /// Scans a string from its prefix or opening delimiter. Returns where the scan stopped.
    private mutating func scanString(ruleIndex: Int, tokenStart: Int, openingStart: Int, lineEnd: Int) -> Int {
        let rule = language.strings[ruleIndex]
        let isRaw = tokenStart < openingStart
            && units[tokenStart..<openingStart].contains { unit in unit == UInt16(UInt8(ascii: "r")) || unit == UInt16(UInt8(ascii: "R")) }
        let usesEscapes = rule.usesBackslashEscapes && (!isRaw || features.contains(.rawStringsKeepEscapedQuotes))
        let (end, isClosed) = scanStringBody(rule, from: openingStart + rule.opening.count, lineEnd: lineEnd, usesEscapes: usesEscapes)
        var kind = rule.kind
        if features.contains(.keysBeforeColon), nextVisibleUnit(from: end, lineEnd: lineEnd).unit == CodeUnits.colon { kind = .property }
        emit(tokenStart, end, kind)
        if !isClosed, rule.spansLines { state = .string(ruleIndex: ruleIndex) }
        return end
    }

    /// Scans a string's text and closing delimiter. A string that does not span lines and
    /// is not closed ends with the line.
    private func scanStringBody(_ rule: CodeLanguage.StringRule, from start: Int, lineEnd: Int, usesEscapes: Bool) -> (end: Int, isClosed: Bool) {
        var index = start
        while index < lineEnd {
            let unit = units[index]
            if usesEscapes, unit == CodeUnits.backslash {
                index += 2
                continue
            }
            if matches(rule.closing, at: index, lineEnd: lineEnd) {
                if rule.doubledClosingEscapes, matches(rule.closing, at: index + rule.closing.count, lineEnd: lineEnd) {
                    index += 2 * rule.closing.count
                    continue
                }
                return (index + rule.closing.count, true)
            }
            index += 1
        }
        return (lineEnd, false)
    }

    /// A single quote in a language where it is not always a string: a character literal
    /// (`'1'`), a VHDL attribute (`clk'event`), a Verilog sized number (`8'hFF`, `'0`) or a
    /// Rust lifetime (`'a`).
    private mutating func scanSingleQuote(at index: Int, lineEnd: Int, previousUnit: UInt16, previousWasIdentifier: Bool) -> Int {
        if features.contains(.verilogNumbers) { return scanVerilogSizedNumber(at: index, lineEnd: lineEnd) }
        // A VHDL qualified expression, `std_logic'('1')`: its `'('` is no character.
        if features.contains(.vhdlNumbers), previousWasIdentifier, index > 0, !CodeUnits.isSpace(units[index - 1]),
           index + 1 < lineEnd, units[index + 1] == CodeUnits.openingParenthesis {
            return index + 1
        }
        if features.contains(.vhdlNumbers), previousWasIdentifier || previousUnit == CodeUnits.closingParenthesis,
           index + 1 < lineEnd, isIdentifierStart(units[index + 1]) {
            let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
            // `'1'` right after a name is still a character (`x'1'` is rare); `clk'event` is an attribute.
            if !(end - index == 2 && end < lineEnd && units[end] == CodeUnits.singleQuote) {
                emit(index, end, .attribute)
                return end
            }
        }
        if index + 2 < lineEnd, units[index + 1] != CodeUnits.backslash, units[index + 2] == CodeUnits.singleQuote {
            emit(index, index + 3, .string)
            return index + 3
        }
        if index + 1 < lineEnd, units[index + 1] == CodeUnits.backslash {
            var end = index + 2
            while end < lineEnd, end - index < 12, units[end] != CodeUnits.singleQuote { end += 1 }
            if end < lineEnd {
                emit(index, end + 1, .string)
                return end + 1
            }
        }
        if features.contains(.macroBang), index + 1 < lineEnd, isIdentifierStart(units[index + 1]) {
            // A Rust lifetime or loop label.
            let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
            emit(index, end, .attribute)
            return end
        }
        return index + 1
    }

    /// The quote and digits of a Verilog number: `'hFF` of `8'hFF`, `'sb1010`, `'0`.
    private mutating func scanVerilogSizedNumber(at index: Int, lineEnd: Int) -> Int {
        let baseIndex = index + 1 < lineEnd
            && (units[index + 1] == UInt16(UInt8(ascii: "s")) || units[index + 1] == UInt16(UInt8(ascii: "S"))) ? index + 2 : index + 1
        guard baseIndex < lineEnd, "bBoOdDhH".utf16.contains(units[baseIndex]) || "01xXzZ".utf16.contains(units[baseIndex]) else { return index + 1 }
        var end = baseIndex + 1
        while end < lineEnd, CodeUnits.isHexadecimalDigit(units[end]) || "_xXzZ?".utf16.contains(units[end]) { end += 1 }
        emit(index, end, .number)
        return end
    }

    // MARK: Numbers

    private func scanNumber(from start: Int, lineEnd: Int) -> Int {
        var index = start
        if index < lineEnd, units[index] == CodeUnits.minus { index += 1 }
        if index + 1 < lineEnd, units[index] == UInt16(UInt8(ascii: "0")), "xXbBoO".utf16.contains(units[index + 1]) {
            index += 2
            while index < lineEnd, CodeUnits.isHexadecimalDigit(units[index]) || units[index] == CodeUnits.underscore
                    || units[index] == CodeUnits.singleQuote && features.contains(.digitSeparatorQuotes) {
                index += 1
            }
        } else {
            while index < lineEnd, CodeUnits.isDigit(units[index]) || units[index] == CodeUnits.underscore
                    || (units[index] == CodeUnits.singleQuote && features.contains(.digitSeparatorQuotes) && index + 1 < lineEnd
                        && CodeUnits.isDigit(units[index + 1])) {
                index += 1
            }
            if let end = scanBasedNumberTail(at: index, lineEnd: lineEnd) { return end }
            if index + 1 < lineEnd, units[index] == CodeUnits.dot, CodeUnits.isDigit(units[index + 1]) {
                index += 1
                while index < lineEnd, CodeUnits.isDigit(units[index]) || units[index] == CodeUnits.underscore { index += 1 }
            }
            if index < lineEnd, units[index] == UInt16(UInt8(ascii: "e")) || units[index] == UInt16(UInt8(ascii: "E")) {
                var exponentIndex = index + 1
                if exponentIndex < lineEnd, units[exponentIndex] == CodeUnits.plus || units[exponentIndex] == CodeUnits.minus { exponentIndex += 1 }
                if exponentIndex < lineEnd, CodeUnits.isDigit(units[exponentIndex]) {
                    index = exponentIndex
                    while index < lineEnd, CodeUnits.isDigit(units[index]) { index += 1 }
                }
            }
        }
        // Suffixes and units: `10u`, `1.5f`, `42i64`, `12pt`, `10ns`.
        while index < lineEnd, CodeUnits.isASCIILetter(units[index]) || CodeUnits.isDigit(units[index]) { index += 1 }
        return index
    }

    /// Where a Verilog (`8'hFF`) or VHDL (`16#FF#`) number with a base ends, when the digits
    /// scanned up to `index` are followed by its base.
    private func scanBasedNumberTail(at index: Int, lineEnd: Int) -> Int? {
        if features.contains(.verilogNumbers), index < lineEnd, units[index] == CodeUnits.singleQuote {
            // The size, then the base and digits.
            var end = index + 1
            if end < lineEnd, units[end] == UInt16(UInt8(ascii: "s")) || units[end] == UInt16(UInt8(ascii: "S")) { end += 1 }
            if end < lineEnd, "bBoOdDhH".utf16.contains(units[end]) {
                end += 1
                while end < lineEnd, CodeUnits.isHexadecimalDigit(units[end]) || "_xXzZ?".utf16.contains(units[end]) { end += 1 }
                return end
            }
        }
        if features.contains(.vhdlNumbers), index < lineEnd, units[index] == CodeUnits.hash {
            // A base, then digits between number signs.
            var end = index + 1
            while end < lineEnd, CodeUnits.isHexadecimalDigit(units[end]) || units[end] == CodeUnits.underscore || units[end] == CodeUnits.dot { end += 1 }
            if end < lineEnd, units[end] == CodeUnits.hash { return end + 1 }
        }
        return nil
    }

    // MARK: Sigils

    /// Directives, attributes and variables that start with a symbol. Returns where the
    /// scan stopped, past the symbol when it starts nothing.
    private mutating func scanSigil(at index: Int, lineStart: Int, lineEnd: Int, isFirstTokenOfLine: Bool) -> Int {
        let unit = units[index]
        let nextUnit = index + 1 < lineEnd ? units[index + 1] : 0
        if features.contains(.sigilStringPrefixes), unit == CodeUnits.at || unit == CodeUnits.dollar {
            var openingStart = index + 1
            while openingStart < lineEnd, units[openingStart] == CodeUnits.at || units[openingStart] == CodeUnits.dollar { openingStart += 1 }
            if let ruleIndex = stringRuleIndex(at: openingStart, lineEnd: lineEnd) {
                return scanString(ruleIndex: ruleIndex, tokenStart: index, openingStart: openingStart, lineEnd: lineEnd)
            }
            // No string follows the run, so none starts at its other symbols: only the last can start something.
            if openingStart > index + 1 { return openingStart - 1 }
        }
        switch unit {
        case CodeUnits.hash:
            if features.contains(.lineStartHashDirectives), isFirstTokenOfLine {
                var end = index + 1
                while end < lineEnd, CodeUnits.isSpace(units[end]) { end += 1 }
                let directiveStart = end
                end = scanIdentifier(from: end, lineEnd: lineEnd)
                emit(index, end, .preprocessor)
                directiveLineKind = .preprocessor
                let directive = word(directiveStart, end)
                let next = nextVisibleUnit(from: end, lineEnd: lineEnd)
                if ["include", "import", "include_next"].contains(directive), next.unit == CodeUnits.lessThan {
                    var closing = next.index + 1
                    while closing < lineEnd, units[closing] != CodeUnits.greaterThan { closing += 1 }
                    let stringEnd = min(closing + 1, lineEnd)
                    emit(next.index, stringEnd, .string)
                    return stringEnd
                }
                return end
            }
            if features.contains(.bracketAttributes),
               nextUnit == CodeUnits.openingBracket
                || (nextUnit == CodeUnits.exclamation && index + 2 < lineEnd && units[index + 2] == CodeUnits.openingBracket) {
                var end = index + 1
                var depth = 0
                while end < lineEnd {
                    if units[end] == CodeUnits.openingBracket { depth += 1 }
                    if units[end] == CodeUnits.closingBracket {
                        depth -= 1
                        if depth == 0 { end += 1; break }
                    }
                    end += 1
                }
                emit(index, end, .attribute)
                return end
            }
            if features.contains(.hashDirectives), isIdentifierStart(nextUnit) {
                let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
                emit(index, end, .preprocessor)
                return end
            }
            if features.contains(.cssRules), CodeUnits.isHexadecimalDigit(nextUnit) {
                // A hex color, `#1e1e2e`; an id selector (`#main`) has letters past `f`.
                let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
                if (index + 1..<end).allSatisfy({ position in CodeUnits.isHexadecimalDigit(units[position]) }) {
                    emit(index, end, .number)
                    return end
                }
            }
        case CodeUnits.at:
            if features.contains(.atVariables), isIdentifierStart(nextUnit) || nextUnit == CodeUnits.at {
                let end = scanIdentifier(from: nextUnit == CodeUnits.at ? index + 2 : index + 1, lineEnd: lineEnd)
                emit(index, end, .variable)
                return end
            }
            if features.contains(.atAttributes), isIdentifierStart(nextUnit) {
                var end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
                // `@app.route`, `@Foo.Bar`: a dotted name.
                while end + 1 < lineEnd, units[end] == CodeUnits.dot, isIdentifierStart(units[end + 1]) {
                    end = scanIdentifier(from: end + 1, lineEnd: lineEnd)
                }
                emit(index, end, features.contains(.cssRules) ? .keyword : .attribute)
                return end
            }
        case CodeUnits.dollar:
            if features.contains(.dollarFunctions), isIdentifierStart(nextUnit) {
                let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
                emit(index, end, .function)
                return end
            }
            if features.contains(.dollarVariables) {
                if nextUnit == CodeUnits.openingBrace {
                    var end = index + 2
                    while end < lineEnd, units[end] != CodeUnits.closingBrace { end += 1 }
                    end = min(end + 1, lineEnd)
                    emit(index, end, .variable)
                    return end
                }
                if isIdentifierStart(nextUnit) {
                    let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
                    emit(index, end, .variable)
                    return end
                }
                if CodeUnits.isDigit(nextUnit) || "@*#?$!-".utf16.contains(nextUnit) {
                    emit(index, index + 2, .variable)
                    return index + 2
                }
            }
            if features.contains(.assemblyLines), isIdentifierStart(nextUnit) {
                // A MIPS register: `$t0`, `$sp`.
                let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
                emit(index, end, .variable)
                return end
            }
        case CodeUnits.backtick:
            if features.contains(.backtickDirectives), isIdentifierStart(nextUnit) {
                let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
                emit(index, end, .preprocessor)
                return end
            }
        case CodeUnits.backslash:
            if features.contains(.backslashCommands) {
                guard CodeUnits.isASCIILetter(nextUnit) else { return endOfEscapedCharacter(at: index, lineEnd: lineEnd) }
                var end = index + 1
                while end < lineEnd, CodeUnits.isASCIILetter(units[end]) { end += 1 }
                if end < lineEnd, units[end] == CodeUnits.asterisk { end += 1 }
                emit(index, end, .keyword)
                let command = word(index + 1, end)
                if command == "begin" || command == "end", end < lineEnd, units[end] == CodeUnits.openingBrace {
                    var closing = end + 1
                    while closing < lineEnd, units[closing] != CodeUnits.closingBrace { closing += 1 }
                    emit(end + 1, closing, .typeName)
                    return min(closing + 1, lineEnd)
                }
                return end
            }
            return endOfEscapedCharacter(at: index, lineEnd: lineEnd)
        case CodeUnits.percent:
            if features.contains(.assemblyLines), isIdentifierStart(nextUnit) {
                let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
                emit(index, end, .variable)
                return end
            }
        case CodeUnits.dot:
            if features.contains(.assemblyLines), isIdentifierStart(nextUnit) {
                let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
                let isLabel = end < lineEnd && units[end] == CodeUnits.colon
                emit(index, end, isLabel ? .function : .preprocessor)
                return end
            }
            if features.contains(.cssRules), isFirstTokenOfLine || units[index - 1] == CodeUnits.space, isIdentifierStart(nextUnit) {
                let end = scanCSSName(from: index + 1, lineEnd: lineEnd)
                emit(index, end, .typeName)
                return end
            }
        case CodeUnits.minus:
            if features.contains(.yamlValues), isFirstTokenOfLine, matches(Array("---".utf16), at: index, lineEnd: lineEnd) {
                emit(index, index + 3, .preprocessor)
                return index + 3
            }
        case CodeUnits.ampersand, CodeUnits.asterisk:
            if features.contains(.yamlValues), isIdentifierStart(nextUnit) {
                // A YAML anchor or alias.
                let end = scanIdentifier(from: index + 1, lineEnd: lineEnd)
                emit(index, end, .variable)
                return end
            }
        case CodeUnits.exclamation:
            if features.contains(.yamlValues), isIdentifierStart(nextUnit) || nextUnit == CodeUnits.exclamation {
                // A YAML tag, `!!str`.
                var end = index + 1
                while end < lineEnd, !CodeUnits.isSpace(units[end]) { end += 1 }
                emit(index, end, .typeName)
                return end
            }
        default:
            break
        }
        return index + 1
    }

    /// Past a backslash and the whole character after it: an emoji is two units, and a token
    /// that started between them would break it in two in reading view.
    private func endOfEscapedCharacter(at backslashIndex: Int, lineEnd: Int) -> Int {
        let characterStart = backslashIndex + 1
        let isPair = characterStart < lineEnd && UTF16.isLeadSurrogate(units[characterStart])
        return min(characterStart + (isPair ? 2 : 1), lineEnd)
    }

    /// A CSS name: letters, digits, `-` and `_`.
    private func scanCSSName(from start: Int, lineEnd: Int) -> Int {
        var index = start
        while index < lineEnd, isIdentifierPart(units[index]) || units[index] == CodeUnits.minus { index += 1 }
        return index
    }

    // MARK: YAML

    /// A YAML line's key: `name:` after indentation and list dashes. Returns where the rest
    /// of the line starts.
    private mutating func scanYAMLKey(_ lineStart: Int, _ lineEnd: Int) -> Int {
        var index = lineStart
        while index < lineEnd, CodeUnits.isSpace(units[index]) { index += 1 }
        while index + 1 < lineEnd, units[index] == CodeUnits.minus, CodeUnits.isSpace(units[index + 1]) {
            index += 2
            while index < lineEnd, CodeUnits.isSpace(units[index]) { index += 1 }
        }
        let keyStart = index
        guard keyStart < lineEnd, ![CodeUnits.hash, CodeUnits.doubleQuote, CodeUnits.singleQuote, CodeUnits.openingBrace, CodeUnits.openingBracket,
                                    CodeUnits.ampersand, CodeUnits.asterisk, CodeUnits.exclamation, CodeUnits.minus, CodeUnits.question,
                                    CodeUnits.greaterThan].contains(units[keyStart]) else { return index }
        var position = keyStart
        while position < lineEnd {
            let unit = units[position]
            if unit == CodeUnits.colon, position + 1 == lineEnd || CodeUnits.isSpace(units[position + 1]) {
                var keyEnd = position
                while keyEnd > keyStart, CodeUnits.isSpace(units[keyEnd - 1]) { keyEnd -= 1 }
                emit(keyStart, keyEnd, .property)
                return position + 1
            }
            if unit == CodeUnits.hash, position > keyStart, CodeUnits.isSpace(units[position - 1]) { break }
            position += 1
        }
        return keyStart
    }

    // MARK: Markdown

    private mutating func scanMarkdownLine(_ lineStart: Int, _ lineEnd: Int) {
        var index = lineStart
        var indentation = 0
        while index < lineEnd, CodeUnits.isSpace(units[index]) { index += 1; indentation += 1 }
        let fence = markdownFence(at: index, lineEnd: lineEnd)
        if case .string(let openFence) = state {
            emit(lineStart, lineEnd, .string)
            // Closed by a fence of the same sign that is at least as long and has nothing after it.
            if let fence, fence.isBare, fence.code & 1 == openFence & 1, fence.code >= openFence { state = .normal }
            return
        }
        if let fence {
            emit(index, lineEnd, .string)
            state = .string(ruleIndex: fence.code)
            return
        }
        guard index < lineEnd else { return }
        let unit = units[index]
        if indentation < 4, unit == CodeUnits.hash {
            var end = index
            while end < lineEnd, units[end] == CodeUnits.hash { end += 1 }
            if end - index <= 6, end == lineEnd || CodeUnits.isSpace(units[end]) {
                emit(index, lineEnd, .keyword)
                return
            }
        }
        if unit == CodeUnits.greaterThan {
            emit(index, lineEnd, .comment)
            return
        }
        if indentation < 4, unit == CodeUnits.minus || unit == CodeUnits.asterisk || unit == CodeUnits.underscore,
           (index..<lineEnd).allSatisfy({ position in units[position] == unit || CodeUnits.isSpace(units[position]) }),
           (index..<lineEnd).filter({ position in units[position] == unit }).count >= 3 {
            emit(index, lineEnd, .preprocessor)
            return
        }
        // A list marker, and a task's checkbox after it.
        var markerEnd = index
        if unit == CodeUnits.minus || unit == CodeUnits.asterisk || unit == CodeUnits.plus {
            markerEnd = index + 1
        } else if CodeUnits.isDigit(unit) {
            var end = index
            while end < lineEnd, CodeUnits.isDigit(units[end]) { end += 1 }
            if end < lineEnd, units[end] == CodeUnits.dot || units[end] == CodeUnits.closingParenthesis { markerEnd = end + 1 }
        }
        if markerEnd > index, markerEnd == lineEnd || CodeUnits.isSpace(units[markerEnd]) {
            emit(index, markerEnd, .keyword)
            index = markerEnd
            let next = nextVisibleUnit(from: index, lineEnd: lineEnd)
            if next.unit == CodeUnits.openingBracket, next.index + 2 < lineEnd, units[next.index + 2] == CodeUnits.closingBracket {
                emit(next.index, next.index + 3, .keyword)
                index = next.index + 3
            }
        }
        scanMarkdownInline(from: index, lineEnd: lineEnd)
    }

    /// The fence at `index`: its length and sign as one number, twice the length, plus one for tildes, and whether the rest of
    /// the line is empty. Nil for fewer than three signs, and for code in a line, ```` ```x``` ````: no backtick follows a fence of them.
    private func markdownFence(at index: Int, lineEnd: Int) -> (code: Int, isBare: Bool)? {
        guard index < lineEnd, units[index] == CodeUnits.backtick || units[index] == CodeUnits.tilde else { return nil }
        let sign = units[index]
        let end = runEnd(from: index, lineEnd: lineEnd)
        guard end - index >= 3 else { return nil }
        if sign == CodeUnits.backtick, units[end..<lineEnd].contains(sign) { return nil }
        // A line's stored state has room for this number up to 255.
        let code = min(end - index, 127) * 2 + (sign == CodeUnits.tilde ? 1 : 0)
        return (code, nextVisibleUnit(from: end, lineEnd: lineEnd).index == lineEnd)
    }

    /// Where the run of the unit at `index` ends.
    private func runEnd(from index: Int, lineEnd: Int) -> Int {
        var end = index + 1
        while end < lineEnd, units[end] == units[index] { end += 1 }
        return end
    }

    private mutating func scanMarkdownInline(from start: Int, lineEnd: Int) {
        var index = start
        // Looked for once: a line of many brackets none of which is closed would be read to its end for each of them.
        var hasClosingBracketAhead = true
        while index < lineEnd {
            let unit = units[index]
            if unit == CodeUnits.backslash {
                index += 2
            } else if unit == CodeUnits.backtick {
                // Code ends at a run of exactly as many backticks: ``` ``a ` b`` ```.
                let openingEnd = runEnd(from: index, lineEnd: lineEnd)
                var closing = openingEnd
                var closingEnd = openingEnd
                while closing < lineEnd {
                    closingEnd = runEnd(from: closing, lineEnd: lineEnd)
                    if units[closing] == CodeUnits.backtick, closingEnd - closing == openingEnd - index { break }
                    closing = closingEnd
                }
                guard closing < lineEnd else { index = openingEnd; continue }
                emit(index, closingEnd, .string)
                index = closingEnd
            } else if unit == CodeUnits.openingBracket, hasClosingBracketAhead {
                let isWikilink = index + 1 < lineEnd && units[index + 1] == CodeUnits.openingBracket
                var closing = index + 1
                while closing < lineEnd, units[closing] != CodeUnits.closingBracket { closing += 1 }
                guard closing < lineEnd else { hasClosingBracketAhead = false; index += 1; continue }
                if isWikilink {
                    let end = closing + 1 < lineEnd && units[closing + 1] == CodeUnits.closingBracket ? closing + 2 : closing + 1
                    emit(index > start && units[index - 1] == CodeUnits.exclamation ? index - 1 : index, end, .property)
                    index = end
                } else if closing + 1 < lineEnd, units[closing + 1] == CodeUnits.openingParenthesis {
                    var urlEnd = closing + 2
                    while urlEnd < lineEnd, units[urlEnd] != CodeUnits.closingParenthesis { urlEnd += 1 }
                    emit(index, closing + 1, .property)
                    emit(closing + 1, min(urlEnd + 1, lineEnd), .string)
                    index = min(urlEnd + 1, lineEnd)
                } else {
                    index = closing + 1
                }
            } else if matches(Array("<!--".utf16), at: index, lineEnd: lineEnd) {
                var closing = index + 4
                while closing < lineEnd, !matches(Array("-->".utf16), at: closing, lineEnd: lineEnd) { closing += 1 }
                let end = min(closing + 3, lineEnd)
                emit(index, end, .comment)
                index = end
            } else {
                index += 1
            }
        }
    }

    // MARK: Markup

    private mutating func scanMarkupLine(_ lineStart: Int, _ lineEnd: Int) {
        var index = continueOpenConstruct(lineStart, lineEnd)
        while index < lineEnd {
            switch state {
            case .markupTag, .rawTextTag:
                index = scanMarkupAttributes(from: index, lineEnd: lineEnd)
                continue
            case .rawText(let element):
                guard let closingTag = closingTagStart(of: element, from: index, lineEnd: lineEnd) else { return }
                state = .normal
                index = closingTag
            case .normal, .blockComment, .string: break
            }
            let unit = units[index]
            if let ruleIndex = blockCommentRuleIndex(at: index, lineEnd: lineEnd, isFirstTokenOfLine: false) {
                let rule = language.blockComments[ruleIndex]
                let (end, remainingDepth) = scanBlockComment(rule, from: index + rule.opening.count, depth: 1, lineEnd: lineEnd)
                emit(index, end, .comment)
                if let remainingDepth { state = .blockComment(ruleIndex: ruleIndex, depth: remainingDepth) }
                index = end
            } else if unit == CodeUnits.lessThan, index + 1 < lineEnd, units[index + 1] == CodeUnits.question || units[index + 1] == CodeUnits.exclamation {
                // `<?xml …?>` and `<!DOCTYPE …>`.
                var closing = index + 2
                while closing < lineEnd, units[closing] != CodeUnits.greaterThan { closing += 1 }
                let end = min(closing + 1, lineEnd)
                emit(index, end, .preprocessor)
                index = end
            } else if unit == CodeUnits.lessThan, index + 1 < lineEnd, isIdentifierStart(units[index + 1]) || units[index + 1] == CodeUnits.slash {
                index = scanMarkupTagName(from: index, lineEnd: lineEnd)
            } else if unit == CodeUnits.ampersand {
                var end = index + 1
                while end < lineEnd, end - index < 12, isIdentifierPart(units[end]) || units[end] == CodeUnits.hash { end += 1 }
                if end < lineEnd, units[end] == CodeUnits.semicolon { emit(index, end + 1, .constant) }
                index = max(end, index + 1)
            } else {
                index += 1
            }
        }
    }

    /// The name of the tag opened at `index`, with its slash when it closes one. The state is then the tag's attributes.
    private mutating func scanMarkupTagName(from index: Int, lineEnd: Int) -> Int {
        let nameStart = units[index + 1] == CodeUnits.slash ? index + 2 : index + 1
        var nameEnd = nameStart
        while nameEnd < lineEnd, isIdentifierPart(units[nameEnd]) || units[nameEnd] == CodeUnits.colon || units[nameEnd] == CodeUnits.minus
            || units[nameEnd] == CodeUnits.dot {
            nameEnd += 1
        }
        emit(nameStart, nameEnd, .keyword)
        let rawText = nameStart == index + 1 ? MarkupRawText.allCases.first { element in isName(of: element, from: nameStart, to: nameEnd) } : nil
        state = rawText.map(CodeLineState.rawTextTag) ?? .markupTag
        return nameEnd
    }

    /// Where `</script` or `</style` starts in the rest of the line, nil when it is not there.
    private func closingTagStart(of element: MarkupRawText, from start: Int, lineEnd: Int) -> Int? {
        let nameLength = element.name.utf16.count
        var index = start
        while index + 2 + nameLength <= lineEnd {
            if units[index] == CodeUnits.lessThan, units[index + 1] == CodeUnits.slash,
               isName(of: element, from: index + 2, to: index + 2 + nameLength) { return index }
            index += 1
        }
        return nil
    }

    /// Whether the units from `start` to `end` are the element's name, in any letter case.
    private func isName(of element: MarkupRawText, from start: Int, to end: Int) -> Bool {
        let name = element.name.utf16
        guard end - start == name.count else { return false }
        return zip(units[start..<end], name).allSatisfy { unit, nameUnit in CodeUnits.isASCIILetter(unit) && unit | 0x20 == nameUnit }
    }

    /// A tag's attributes, until its `>`.
    private mutating func scanMarkupAttributes(from start: Int, lineEnd: Int) -> Int {
        var index = start
        while index < lineEnd {
            let unit = units[index]
            if unit == CodeUnits.greaterThan {
                // `<script href="…"/>` in a drawing or a feed has no text.
                if case .rawTextTag(let element) = state, index == start || units[index - 1] != CodeUnits.slash {
                    state = .rawText(element)
                } else {
                    state = .normal
                }
                return index + 1
            }
            if unit == CodeUnits.doubleQuote || unit == CodeUnits.singleQuote {
                var closing = index + 1
                while closing < lineEnd, units[closing] != unit { closing += 1 }
                let end = min(closing + 1, lineEnd)
                emit(index, end, .string)
                index = end
            } else if isIdentifierStart(unit) {
                var end = index
                while end < lineEnd, isIdentifierPart(units[end]) || units[end] == CodeUnits.colon || units[end] == CodeUnits.minus { end += 1 }
                emit(index, end, .attribute)
                index = end
            } else {
                index += 1
            }
        }
        return lineEnd
    }
}
