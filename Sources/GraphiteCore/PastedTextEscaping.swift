/**
 * File: PastedTextEscaping.swift
 * ------------------------------
 * Layer: Core
 * Description: Puts a backslash before the characters of a web page's text that Markdown would read as its own marks.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation

/// The backslashes that keep the text of pasted HTML text: a page that shows `1. foo`, `# bar`, `*x*` or `[[y]]` shows the
/// same in the note, where they became a list, a heading, italic text and a link.
///
/// `HTMLToMarkdown` marks each character of the page's text that can be a Markdown mark, and where text starts a line; its own
/// marks have none. Once the whole text is written, only those that would be read as marks get a backslash: a `*` with no
/// partner, `snake_case`, `2 * 3`, `#tag`, a web address and the formulas between `$` stay as they are.
struct PastedTextEscaping {
    /// Before a character of the page's text, and before text that starts a line: two control characters no page may hold.
    static let textMark: Character = "\u{1}", lineStartMark: Character = "\u{2}"

    private typealias Unit = UInt16
    private static let textMarkUnit: Unit = 1, lineStartMarkUnit: Unit = 2
    private static let backslash = unit("\\"), backtick = unit("`"), asterisk = unit("*"), underscore = unit("_"), tilde = unit("~"), equalsSign = unit("=")
    private static let openingBracket = unit("["), closingBracket = unit("]"), openingParenthesis = unit("("), lessThan = unit("<"), greaterThan = unit(">")
    private static let ampersand = unit("&"), semicolon = unit(";"), numberSign = unit("#"), hyphen = unit("-"), plus = unit("+"), bar = unit("|")
    private static let colon = unit(":"), slash = unit("/"), caret = unit("^"), space = unit(" "), lineFeed = unit("\n")

    private static func unit(_ scalar: Unicode.Scalar) -> Unit { Unit(scalar.value) }

    /// Whether `character` may be a Markdown mark inside a line, so it is marked where the page's text has it.
    static func mayBeMark(_ character: Character) -> Bool {
        switch character {
        case "\\", "`", "*", "_", "~", "=", "[", "]", "<", "&": true
        default: false
        }
    }

    /// `markdown` without its marks and with the backslashes the page's text needs. Read once, a paragraph at a time.
    static func escaped(_ markdown: String) -> String {
        guard markdown.contains(where: { character in character == textMark || character == lineStartMark }) else { return markdown }
        var result: [Unit] = []
        var paragraph = PastedTextEscaping()
        var lineStart = 0
        let units = Array(markdown.utf16)
        while lineStart < units.count {
            let lineEnd = units[lineStart...].firstIndex(of: lineFeed) ?? units.count
            paragraph.append(units[lineStart..<lineEnd])
            // Only a `<br>` breaks a line inside a paragraph: it is written as two spaces before the line break.
            let goesOn = lineEnd < units.count && lineEnd >= lineStart + 2 && units[lineEnd - 1] == space && units[lineEnd - 2] == space
            if goesOn { paragraph.append([lineFeed]) } else {
                result += paragraph.escapedUnits()
                if lineEnd < units.count { result.append(lineFeed) }
                paragraph = PastedTextEscaping()
            }
            lineStart = lineEnd + 1
        }
        return String(decoding: result + paragraph.escapedUnits(), as: UTF16.self)
    }

    // MARK: A paragraph

    private var units: [Unit] = []
    /// Whether each unit is the page's text and may be a mark, and whether it gets a backslash.
    private var isText: [Bool] = [], isEscaped: [Bool] = []
    /// What is written as it is: formulas, web addresses, code, and the names and addresses of links.
    private var isVerbatim: [Bool] = []
    /// Where text starts a line, and whether that is the paragraph's first line.
    private var lineTextStarts: [(location: Int, isOnFirstLine: Bool)] = []
    private var isOnFirstLine = true

    private mutating func append(_ markedUnits: some Sequence<Unit>) {
        var isNextText = false
        for unit in markedUnits {
            if unit == Self.textMarkUnit { isNextText = true; continue }
            if unit == Self.lineStartMarkUnit { lineTextStarts.append((units.count, isOnFirstLine)); continue }
            units.append(unit)
            isText.append(isNextText)
            isNextText = false
            if unit == Self.lineFeed { isOnFirstLine = false }
        }
    }

    private mutating func escapedUnits() -> [Unit] {
        guard !lineTextStarts.isEmpty || isText.contains(true) else { return units }
        isEscaped = [Bool](repeating: false, count: units.count)
        isVerbatim = isEscaped
        for (location, isOnFirstLine) in lineTextStarts { escapeLineStart(at: location, isOnFirstLine: isOnFirstLine) }
        if isText.contains(true) {
            findVerbatimText()
            escapeCodeMarks()
            escapePairs()
            escapeLinks()
            escapeTags()
            // Last: whether a backslash is one more mark depends on the character after it.
            for location in units.indices where units[location] == Self.backslash && isText[location] && location + 1 < units.count
                && units[location + 1] < 0x80 && units[location + 1].isPunctuation {
                isEscaped[location] = true
            }
        }
        var result: [Unit] = []
        result.reserveCapacity(units.count + 8)
        for location in units.indices {
            if isEscaped[location] { result.append(Self.backslash) }
            result.append(units[location])
        }
        return result
    }

    private mutating func keepVerbatim(_ range: Range<Int>) {
        for location in range {
            isText[location] = false
            isVerbatim[location] = true
        }
    }

    /// Obsidian and Graphite read nothing inside `$x_1 * y_1$`, and pages show formulas so. A `_` or `*` in a web address is
    /// part of it.
    private mutating func findVerbatimText() {
        if units.contains(Self.unit("$")) {
            for formula in PastedFormulas.ranges(in: units, outside: ownCodeRanges()) { keepVerbatim(formula.location..<NSMaxRange(formula)) }
        }
        for codeRange in ownCodeRanges() { keepVerbatim(codeRange) }
        var location = 0
        while location + 1 < units.count {
            let start = location
            location += 1
            guard !isVerbatim[start], !isText[start] else { continue }
            var end = start
            if units[start] == Self.colon, units[start + 1] == Self.slash, start + 2 < units.count, units[start + 2] == Self.slash {
                while end < units.count, !units[end].isWhitespace, ![Self.lessThan, Self.greaterThan, Self.closingBracket].contains(units[end]) { end += 1 }
            } else if units[start] == Self.closingBracket, units[start + 1] == Self.openingParenthesis {
                let closing = start + 2 < units.count && units[start + 2] == Self.lessThan ? Self.greaterThan : Self.unit(")")
                end = units[(start + 2)...].firstIndex(of: closing) ?? units.count
            } else if units[start] == Self.openingBracket, units[start + 1] == Self.openingBracket, !isText[start + 1] {
                end = units[start...].firstIndex(of: Self.closingBracket) ?? units.count
            }
            keepVerbatim(start..<end)
            location = max(location, end)
        }
    }

    /// The converter's own code: from the end of one run of backticks to the next as long.
    private func ownCodeRanges() -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var codeStart: Int?, codeMarkLength = 0
        for run in runs(of: [Self.backtick]) where !run.isText {
            if let start = codeStart {
                guard run.range.count == codeMarkLength else { continue }
                ranges.append(start..<run.range.lowerBound)
                codeStart = nil
            } else {
                codeStart = run.range.upperBound
                codeMarkLength = run.range.count
            }
        }
        return ranges
    }

    // MARK: Line starts

    /// What makes a list, a heading, a quote, a rule, code, a table or a definition of the line whose text starts at `start`.
    private mutating func escapeLineStart(at start: Int, isOnFirstLine: Bool) {
        let end = units[start...].firstIndex(of: Self.lineFeed) ?? units.count
        guard start < end else { return }
        func isFollowedBySpace(_ location: Int) -> Bool { location >= end || units[location].isWhitespace }
        let first = units[start]
        // The converter's own mark can stand right after the text: `**` after a `*`.
        let runEnd = (start..<end).first { location in units[location] != first || isText[location] != isText[start] } ?? end
        switch first {
        case Self.numberSign:
            isEscaped[start] = runEnd - start <= 6 && isFollowedBySpace(runEnd)
        case Self.greaterThan:
            isEscaped[start] = true
        case Self.hyphen, Self.plus, Self.asterisk, Self.underscore, Self.equalsSign, Self.bar, Self.colon:
            let isMarker = [Self.hyphen, Self.plus, Self.asterisk].contains(first) && isFollowedBySpace(start + 1)
            isEscaped[start] = isMarker || isRuleOrUnderline(start..<end, isFirstLine: isOnFirstLine)
        case Self.tilde:
            if runEnd - start >= 3 { for location in start..<runEnd { isEscaped[location] = true } }
        case Self.openingBracket:
            // `[name]: address` and `[^1]: text` define a link and a footnote, and show nothing where they stand.
            if let closing = units[start..<end].firstIndex(of: Self.closingBracket), closing > start + 1, closing + 1 < end,
               units[closing + 1] == Self.colon {
                isEscaped[start] = units[start + 1] == Self.caret || isAddressOfDefinition((closing + 2)..<end)
            }
        case Self.lessThan:
            isEscaped[start] = startsBlockOfHTML(at: start, end: end)
        default:
            let digitsEnd = units[start..<end].firstIndex { unit in !(Self.unit("0")...Self.unit("9")).contains(unit) } ?? end
            if (1...9).contains(digitsEnd - start), digitsEnd < end, units[digitsEnd] == Self.unit(".") || units[digitsEnd] == Self.unit(")"),
               isFollowedBySpace(digitsEnd + 1) { isEscaped[digitsEnd] = true }
        }
    }

    /// Whether the line is a rule (`---`, `* * *`), or, under another line, the underline of a heading or of a table's header.
    private func isRuleOrUnderline(_ line: Range<Int>, isFirstLine: Bool) -> Bool {
        let visible = units[line].filter { unit in !unit.isWhitespace }
        guard let first = visible.first else { return false }
        if visible.allSatisfy({ unit in unit == first }) {
            if [Self.hyphen, Self.asterisk, Self.underscore].contains(first), visible.count >= 3 { return true }
            return !isFirstLine && (first == Self.hyphen || first == Self.equalsSign)
        }
        return !isFirstLine && visible.contains(Self.hyphen) && visible.allSatisfy { unit in [Self.hyphen, Self.bar, Self.colon].contains(unit) }
    }

    /// Whether the text after `[name]:` is all a definition has: one address, which may stand on the next line, and a title in
    /// quotes. `[10:30]: see you there` defines nothing.
    private func isAddressOfDefinition(_ rest: Range<Int>) -> Bool {
        guard let start = units[rest].firstIndex(where: { unit in !unit.isWhitespace }), units[start] != Self.lessThan,
              let end = units[start..<rest.upperBound].firstIndex(where: \.isWhitespace),
              let title = units[end..<rest.upperBound].first(where: { unit in !unit.isWhitespace }) else { return true }
        return [Self.unit("\""), Self.unit("'"), Self.openingParenthesis].contains(title)
    }

    /// Whether the line starts with a whole tag's name, `<div`, or a comment: a block of HTML needs no `>` on its first line.
    private func startsBlockOfHTML(at start: Int, end: Int) -> Bool {
        guard let nameEnd = tagNameEnd(at: start) else { return false }
        return nameEnd >= end || units[nameEnd].isWhitespace || units[nameEnd] == Self.greaterThan || units[nameEnd] == Self.slash
            || units[start + 1] == Self.unit("!") || units[start + 1] == Self.unit("?")
    }

    // MARK: Pairs

    /// Backticks that a later run of the same length would close, one in the page's own code included, and a fence's.
    private mutating func escapeCodeMarks() {
        // Read from the end. A backslash keeps a backtick from opening code, not from closing it: escaped, a run is as many
        // runs of one, the last of them one with a mark of the converter's own right after it.
        let lineStarts = Set(lineTextStarts.map(\.location))
        var laterLengths: Set<Int> = []
        for run in runs(of: [Self.backtick], includesVerbatim: true).reversed() {
            let isFence = run.range.count >= 3 && lineStarts.contains(run.range.lowerBound)
            if run.isText, isFence || touchesOwnMark(run) || laterLengths.contains(run.range.count) {
                escape(run)
                laterLengths.insert(1)
            } else {
                laterLengths.insert(run.range.count)
                if !run.isText { laterLengths.insert(run.range.count + 1) }
            }
        }
    }

    /// The runs of `*`, `_`, `~~` and `==` that a later run would close, and those that would close a mark of the converter's own.
    private mutating func escapePairs() {
        let runs = runs(of: [Self.asterisk, Self.underscore, Self.tilde, Self.equalsSign])
        guard runs.contains(where: \.isText) else { return }
        // `~` and `==` close only with a run of the same length, `*` and `_` with any.
        func key(_ run: Run) -> Int { Int(run.unit) * 4 + (run.unit == Self.tilde || run.unit == Self.equalsSign ? min(run.range.count, 3) : 0) }
        var lastCloserByKey: [Int: Int] = [:]
        for (runIndex, run) in runs.enumerated() where canClose(run) { lastCloserByKey[key(run)] = runIndex }
        /// How many characters of the converter's own marks are open.
        var openOwnMarks: [Unit: Int] = [:]
        for (runIndex, run) in runs.enumerated() {
            let openLength = openOwnMarks[run.unit] ?? 0
            guard run.isText else {
                let closes = openLength > 0 && canClose(run)
                openOwnMarks[run.unit] = closes ? max(openLength - run.range.count, 0) : openLength + run.range.count
                continue
            }
            let isColorMark = run.unit == Self.tilde && run.range.count == 1 && run.range.upperBound + 1 < units.count
                && units[run.range.upperBound] == Self.equalsSign && units[run.range.upperBound + 1] == Self.unit("{")
            guard isColorMark || isPairLength(run) else { continue }
            if isColorMark || touchesOwnMark(run) || openLength > 0 && (canOpen(run) || canClose(run))
                || canOpen(run) && (lastCloserByKey[key(run)] ?? 0) > runIndex { escape(run) }
        }
    }

    private struct Run {
        let unit: Unit
        let range: Range<Int>
        let isText: Bool
    }

    /// The runs of one repeated character of `kinds`, each either the page's text or the converter's marks.
    private func runs(of kinds: [Unit], includesVerbatim: Bool = false) -> [Run] {
        var runs: [Run] = []
        var start = 0
        while start < units.count {
            guard kinds.contains(units[start]), !isEscaped[start], includesVerbatim || !isVerbatim[start] else { start += 1; continue }
            var end = start + 1
            while end < units.count, units[end] == units[start], isText[end] == isText[start], isVerbatim[end] == isVerbatim[start] { end += 1 }
            runs.append(Run(unit: units[start], range: start..<end, isText: isText[start]))
            start = end
        }
        return runs
    }

    private mutating func escape(_ run: Run) {
        for location in run.range { isEscaped[location] = true }
    }

    /// Whether the run stands right beside the same character as a mark, with which it would be one longer run.
    private func touchesOwnMark(_ run: Run) -> Bool {
        (run.range.lowerBound > 0 && units[run.range.lowerBound - 1] == run.unit && !isText[run.range.lowerBound - 1])
            || (run.range.upperBound < units.count && units[run.range.upperBound] == run.unit && !isText[run.range.upperBound])
    }

    /// `~x~` and `~~x~~` are struck out, `==x==` is highlighted, and `*` and `_` are read in runs of any length.
    private func isPairLength(_ run: Run) -> Bool {
        switch run.unit {
        case Self.tilde: run.range.count <= 2
        case Self.equalsSign: run.range.count == 2
        default: true
        }
    }

    /// CommonMark's rule: text starts right after a run that opens, and `_` opens nothing inside a word.
    private func canOpen(_ run: Run) -> Bool {
        let (isLeft, isRight) = flanks(run)
        return isLeft && (run.unit != Self.underscore || !isRight || unit(before: run).isPunctuation)
    }

    private func canClose(_ run: Run) -> Bool {
        let (isLeft, isRight) = flanks(run)
        return isRight && (run.unit != Self.underscore || !isLeft || unit(after: run).isPunctuation)
    }

    private func flanks(_ run: Run) -> (isLeft: Bool, isRight: Bool) {
        let before = unit(before: run), after = unit(after: run)
        let isLeft = !after.isWhitespace && (!after.isPunctuation || before.isWhitespace || before.isPunctuation)
        let isRight = !before.isWhitespace && (!before.isPunctuation || after.isWhitespace || after.isPunctuation)
        return (isLeft, isRight)
    }

    private func unit(before run: Run) -> Unit { run.range.lowerBound > 0 ? units[run.range.lowerBound - 1] : Self.space }
    private func unit(after run: Run) -> Unit { run.range.upperBound < units.count ? units[run.range.upperBound] : Self.space }

    // MARK: Links and HTML

    /// The first bracket of `[[Note]]`, `[text](address)` and `^[footnote]`. `[1]` and `[ ]` stay as they are.
    private mutating func escapeLinks() {
        guard units.contains(Self.openingBracket) else { return }
        // Backslashes and backticks that get a backslash of their own hide no bracket.
        let source = String(decoding: units.indices.map { location in
            isText[location] && (units[location] == Self.backslash || isEscaped[location]) ? Self.hyphen : units[location]
        }, as: UTF16.self) as NSString
        let lastClosing = units.lastIndex(of: Self.closingBracket) ?? 0
        /// The brackets still open; more than these are no page's text, and bound the work.
        var openBrackets: [Int] = []
        for location in units.indices where isText[location] && !isEscaped[location] {
            let linkLimit = min(units.count, location + Self.maximumLinkLength)
            if units[location] == Self.openingBracket {
                let linkRange = NSRange(location: location, length: linkLimit - location)
                let startsWikilink = location + 1 < units.count && units[location + 1] == Self.openingBracket && lastClosing > location
                    && source.range(of: "]]", options: .literal, range: linkRange).location != NSNotFound
                if startsWikilink || (location > 0 && units[location - 1] == Self.caret && lastClosing > location) { isEscaped[location] = true; continue }
                if openBrackets.count == Self.maximumOpenBrackets { openBrackets.removeFirst() }
                openBrackets.append(location)
            } else if units[location] == Self.closingBracket, let opening = openBrackets.popLast(),
                      location + 1 < units.count, units[location + 1] == Self.openingParenthesis,
                      units[(location + 2)...].prefix(Self.maximumLinkLength).first(where: { unit in !unit.isWhitespace }) == Self.unit(")")
                        || MarkdownLinkSyntax.inlineLink(in: source, openingBracket: opening, limit: linkLimit) != nil {
                // A bracket still open before it would make the link in its place.
                for bracket in openBrackets + [opening] { isEscaped[bracket] = true }
                openBrackets = []
            }
        }
    }

    private static let maximumOpenBrackets = 32
    private static let maximumLinkLength = 1_000

    /// `<tag>` shows nothing, and `&lt;` another character. An address between `<` and `>` shows itself.
    private mutating func escapeTags() {
        let lastGreaterThan = units.lastIndex(of: Self.greaterThan) ?? 0
        for location in units.indices where isText[location] {
            if units[location] == Self.lessThan, location < lastGreaterThan, let nameEnd = tagNameEnd(at: location),
               units[nameEnd].isWhitespace || [Self.greaterThan, Self.slash].contains(units[nameEnd])
                || [Self.unit("!"), Self.unit("?")].contains(units[location + 1]) {
                isEscaped[location] = true
            } else if units[location] == Self.ampersand, let end = units[location...].prefix(12).firstIndex(of: Self.semicolon) {
                isEscaped[location] = HTMLToMarkdown.isCharacterReference(String(decoding: units[location...end], as: UTF16.self))
            }
        }
    }

    /// Where the name of the tag that `<` at `location` starts ends, or nil when no tag, comment or declaration starts there.
    private func tagNameEnd(at location: Int) -> Int? {
        var end = location + 1
        guard end < units.count else { return nil }
        if [Self.unit("!"), Self.unit("?")].contains(units[end]) { return end + 1 < units.count ? end + 1 : nil }
        if units[end] == Self.slash { end += 1 }
        let nameStart = end
        while end < units.count, units[end].isLetterOrDigit || (end > nameStart && units[end] == Self.hyphen) { end += 1 }
        guard end > nameStart, !(Self.unit("0")...Self.unit("9")).contains(units[nameStart]) else { return nil }
        return end
    }
}

private extension UTF16.CodeUnit {
    var isLetterOrDigit: Bool {
        guard self < 0x80, let scalar = Unicode.Scalar(self) else { return false }
        return scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }

    var isWhitespace: Bool {
        Unicode.Scalar(self).map { scalar in scalar.properties.isWhitespace } ?? false
    }

    /// ASCII punctuation, the only characters a backslash can stand before, and typographic punctuation beside a mark.
    var isPunctuation: Bool {
        guard let scalar = Unicode.Scalar(self) else { return false }
        if self < 0x80 { return self > 0x20 && self < 0x7F && !isLetterOrDigit }
        switch scalar.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .otherPunctuation,
             .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol: return true
        default: return false
        }
    }
}

/// The formulas in a paragraph a page or a copy from the reading view gives as text.
private enum PastedFormulas {
    private static let dollar = UInt16(UInt8(ascii: "$")), backslash = UInt16(UInt8(ascii: "\\")), hyphen = UInt16(UInt8(ascii: "-"))

    /// Each `$…$` and `$$…$$` of `units`, dollars included. A dollar in code opens no formula, and none goes over code.
    static func ranges(in units: [UInt16], outside codeRanges: [Range<Int>]) -> [NSRange] {
        var searchedUnits = units
        for codeRange in codeRanges {
            for location in codeRange where units[location] == dollar { searchedUnits[location] = hyphen }
        }
        let codeRangeSet = SortedRangeSet(codeRanges.map { codeRange in NSRange(location: codeRange.lowerBound, length: codeRange.count) })
        let inlineFormulas = MarkdownInlineMathSyntax.formulas(in: String(decoding: searchedUnits, as: UTF16.self), range: NSRange(location: 0, length: units.count))
        return (inlineFormulas.map(\.range) + displayRanges(in: searchedUnits)).filter { formula in !codeRangeSet.intersects(formula) }
    }

    /// Each `$$…$$`, which may go over lines.
    private static func displayRanges(in units: [UInt16]) -> [NSRange] {
        var formulas: [NSRange] = []
        var openingStart: Int?
        var location = 0
        while location + 1 < units.count {
            if units[location] == backslash { location += 2; continue }
            guard units[location] == dollar, units[location + 1] == dollar else { location += 1; continue }
            if let start = openingStart { formulas.append(NSRange(location: start, length: location + 2 - start)) }
            openingStart = openingStart == nil ? location : nil
            location += 2
        }
        return formulas
    }
}
