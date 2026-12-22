/**
 * File: CodeFormattingCaution.swift
 * ---------------------------------
 * Layer: Core
 * Description: Finds the text formatting has to leave as written although the highlighter reads it
 *              as code: here-documents, raw strings, and lines whose `/` may start a pattern.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// What formatting may not touch. The highlighter colours these a little wrong at worst, but a space or an indentation
/// written into them changes what the code does, so formatting reads them for itself and keeps what it cannot tell.
struct CodeFormattingCaution {
    /// Where text kept as written ends.
    enum Ending: Equatable {
        /// At a line of this word alone, `EOF`.
        case line(String)
        /// Right after these units, `)"`.
        case text([UInt16])
        /// At a quote that is not doubled, of C#'s `@"C:\"`.
        case singleQuotation
        /// Nowhere: what follows cannot be told from a string.
        case codeEnd
    }

    /// Environments of LaTeX that print their text as it is written.
    private static let verbatimEnvironments = ["verbatim", "verbatim*", "Verbatim", "lstlisting", "minted"]

    /// C++ allows no longer tag.
    private static let maximumTagLength = 16

    struct RawString {
        let start: Int
        let textStart: Int
        let ending: Ending
    }

    let language: CodeLanguage
    let units: [UInt16]

    // MARK: Here-documents

    /// What ends the here-documents a line opens, `cat <<EOF`, in order. `isCode` tells of each unit of the line whether it
    /// is code. A `<<` whose word stands on no line of its own shifts a number.
    func hereDocuments(in lineRange: Range<Int>, isCode: [Bool], linesOfCode: () -> Set<String>) -> [Ending] {
        guard language.name == "shell" || language.name == "ruby" else { return [] }
        var endings: [Ending] = []
        var index = lineRange.lowerBound
        while index + 2 < lineRange.upperBound {
            guard units[index] == CodeUnits.lessThan, units[index + 1] == CodeUnits.lessThan, isCode[index - lineRange.lowerBound] else {
                index += 1
                continue
            }
            var wordStart = index + 2
            // `<<<` gives the word itself.
            guard units[wordStart] != CodeUnits.lessThan else {
                index += 3
                continue
            }
            index = wordStart
            if units[wordStart] == CodeUnits.minus || units[wordStart] == CodeUnits.tilde { wordStart += 1 }
            if language.name == "shell" { while wordStart < lineRange.upperBound, CodeUnits.isSpace(units[wordStart]) { wordStart += 1 } }
            if wordStart < lineRange.upperBound,
               [CodeUnits.singleQuote, CodeUnits.doubleQuote, CodeUnits.backtick, CodeUnits.backslash].contains(units[wordStart]) { wordStart += 1 }
            var wordEnd = wordStart
            while wordEnd < lineRange.upperBound, isNamePart(units[wordEnd]) { wordEnd += 1 }
            guard wordEnd > wordStart else { continue }
            let word = String(decoding: units[wordStart..<wordEnd], as: UTF16.self)
            if linesOfCode().contains(word) { endings.append(.line(word)) }
            index = wordEnd
        }
        return endings
    }

    // MARK: Raw strings

    /// The first raw string that starts on a line at `searchStart` or after it: C++'s `R"(…)"`, Rust's `r#"…"#`, Swift's
    /// `#"…"#` and `#/…/#`, C#'s `@"…"` and Lua's `[=[…]=]`, and LaTeX's `verbatim` with the like. Quotes and backslashes in one are text.
    func rawString(in lineRange: Range<Int>, from searchStart: Int, isCode: [Bool], startsInCode: Bool) -> RawString? {
        guard ["cpp", "rust", "swift", "csharp", "lua", "latex"].contains(language.name) else { return nil }
        for start in searchStart..<max(searchStart, lineRange.upperBound) {
            let offset = start - lineRange.lowerBound
            // The highlighter takes the `R` of `R"(` for a part of the string.
            guard isCode[offset] || (offset == 0 ? startsInCode : isCode[offset - 1]) else { continue }
            if let string = rawString(at: start, lineEnd: lineRange.upperBound) { return string }
        }
        return nil
    }

    private func rawString(at start: Int, lineEnd: Int) -> RawString? {
        switch (language.name, units[start]) {
        case ("cpp", UInt16(UInt8(ascii: "R"))): return taggedString(at: start, lineEnd: lineEnd)
        case ("swift", CodeUnits.hash): return stringBetweenNumberSigns(at: start, lineEnd: lineEnd)
        case ("rust", UInt16(UInt8(ascii: "r"))):
            let quote = endOfRun(of: CodeUnits.hash, from: start + 1, lineEnd: lineEnd)
            guard quote < lineEnd, units[quote] == CodeUnits.doubleQuote, start == 0 || !isNamePart(units[start - 1]) else { return nil }
            return RawString(start: start, textStart: quote + 1, ending: .text([CodeUnits.doubleQuote] + units[(start + 1)..<quote]))
        case ("csharp", CodeUnits.at):
            let quote = endOfRun(of: CodeUnits.dollar, from: start + 1, lineEnd: lineEnd)
            guard quote < lineEnd, units[quote] == CodeUnits.doubleQuote else { return nil }
            return RawString(start: start, textStart: quote + 1, ending: .singleQuotation)
        case ("lua", CodeUnits.openingBracket):
            let bracket = endOfRun(of: CodeUnits.equals, from: start + 1, lineEnd: lineEnd)
            guard bracket > start + 1, bracket < lineEnd, units[bracket] == CodeUnits.openingBracket else { return nil }
            return RawString(start: start, textStart: bracket + 1,
                             ending: .text([CodeUnits.closingBracket] + units[(start + 1)..<bracket] + [CodeUnits.closingBracket]))
        case ("latex", CodeUnits.backslash):
            return Self.verbatimEnvironments.first { name in units[start..<lineEnd].starts(with: "\\begin{\(name)}".utf16) }.map { name in
                RawString(start: start, textStart: start + "\\begin{\(name)}".utf16.count, ending: .text(Array("\\end{\(name)}".utf16)))
            }
        default:
            return nil
        }
    }

    /// C++'s `R"tag(…)tag"`.
    private func taggedString(at start: Int, lineEnd: Int) -> RawString? {
        let tagStart = start + 2
        guard tagStart < lineEnd, units[start + 1] == CodeUnits.doubleQuote,
              let parenthesis = units[tagStart..<min(lineEnd, tagStart + Self.maximumTagLength + 1)].firstIndex(of: CodeUnits.openingParenthesis)
        else { return nil }
        return RawString(start: start, textStart: parenthesis + 1,
                         ending: .text([CodeUnits.closingParenthesis] + units[tagStart..<parenthesis] + [CodeUnits.doubleQuote]))
    }

    /// Swift's `#"…"#`, `#"""…"""#` and `#/…/#`.
    private func stringBetweenNumberSigns(at start: Int, lineEnd: Int) -> RawString? {
        let delimiterStart = endOfRun(of: CodeUnits.hash, from: start, lineEnd: lineEnd)
        guard delimiterStart < lineEnd, [CodeUnits.doubleQuote, CodeUnits.slash].contains(units[delimiterStart]) else { return nil }
        let delimiter = units[delimiterStart]
        // The text of `#"""` starts after all its quotes; that of `#""#`, which has none, after the first.
        let delimiterEnd = endOfRun(of: delimiter, from: delimiterStart, lineEnd: lineEnd)
        return RawString(start: start, textStart: delimiterEnd - delimiterStart >= 3 ? delimiterEnd : delimiterStart + 1,
                         ending: .text([delimiter] + units[start..<delimiterStart]))
    }

    private func endOfRun(of unit: UInt16, from start: Int, lineEnd: Int) -> Int {
        var index = start
        while index < lineEnd, units[index] == unit { index += 1 }
        return index
    }

    /// Where the text that ends with `ending` stops on a line, from `start` on; nil when it goes on after the line.
    func end(of ending: Ending, in lineRange: Range<Int>, from start: Int) -> Int? {
        switch ending {
        case .codeEnd:
            return nil
        case .line(let word):
            return Self.trimmedText(of: lineRange, in: units) == word ? lineRange.upperBound : nil
        case .text(let closing):
            guard closing.count <= lineRange.upperBound - start else { return nil }
            return (start...(lineRange.upperBound - closing.count)).first { position in units[position...].starts(with: closing) }
                .map { position in position + closing.count }
        case .singleQuotation:
            var index = start
            while index < lineRange.upperBound {
                if units[index] == CodeUnits.doubleQuote {
                    guard index + 1 < lineRange.upperBound, units[index + 1] == CodeUnits.doubleQuote else { return index + 1 }
                    index += 1
                }
                index += 1
            }
            return nil
        }
    }

    static func trimmedText(of lineRange: Range<Int>, in units: [UInt16]) -> String {
        String(decoding: units[lineRange], as: UTF16.self).trimmingCharacters(in: .whitespaces)
    }

    // MARK: Doubt

    /// From where on a line is not certain to be code. A `/` read as a division may start a pattern the highlighter did not
    /// know, `if (found) /a{1,2}/.test(text)`, when a second one follows; Ruby writes patterns and lists as `%r{…}` and `%w[…]` too.
    func startOfDoubt(in lineRange: Range<Int>, isCode: [Bool]) -> Int? {
        guard language.features.contains(.slashPatterns) || language.name == "swift" else { return nil }
        for index in lineRange where isCode[index - lineRange.lowerBound] {
            if units[index] == CodeUnits.slash {
                if units[(index + 1)..<lineRange.upperBound].contains(CodeUnits.slash) { return index }
                if language.name != "ruby" { return nil }
            }
            if language.name == "ruby", units[index] == CodeUnits.percent, startsRubyLiteral(at: index, in: lineRange) { return index }
        }
        return nil
    }

    private func startsRubyLiteral(at index: Int, in lineRange: Range<Int>) -> Bool {
        if index > lineRange.lowerBound, isNamePart(units[index - 1]) { return false }
        var delimiter = index + 1
        if delimiter < lineRange.upperBound, "qQwWiIrsx".utf16.contains(units[delimiter]) { delimiter += 1 }
        return delimiter < lineRange.upperBound && "([{<|!/^".utf16.contains(units[delimiter])
    }

    /// Whether a line of JavaScript or TypeScript holds tags, as JSX does: `<li`, `</li>` or `<br/>`. Between tags is text,
    /// and it is indented by the tags, which formatting does not read.
    func holdsTags(in lineRange: Range<Int>, isCode: [Bool]) -> Bool {
        guard language.name == "javascript" || language.name == "typescript" else { return false }
        var isFirst = true
        for index in lineRange {
            let unit = units[index]
            guard !CodeUnits.isSpace(unit), isCode[index - lineRange.lowerBound], index + 1 < lineRange.upperBound else { continue }
            defer { isFirst = false }
            let nextUnit = units[index + 1]
            if unit == CodeUnits.lessThan, nextUnit == CodeUnits.slash || isFirst && (CodeUnits.isASCIILetter(nextUnit) || nextUnit == CodeUnits.greaterThan) {
                return true
            }
            if unit == CodeUnits.slash, nextUnit == CodeUnits.greaterThan { return true }
        }
        return false
    }

    private func isNamePart(_ unit: UInt16) -> Bool { CodeUnits.isASCIILetter(unit) || CodeUnits.isDigit(unit) || unit == CodeUnits.underscore }
}
