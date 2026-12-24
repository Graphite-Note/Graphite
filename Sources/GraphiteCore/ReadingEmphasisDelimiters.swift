/**
 * File: ReadingEmphasisDelimiters.swift
 * -------------------------------------
 * Layer: Core
 * Description: Lets bold and italic close and open beside punctuation in the reading view, as Obsidian's reading view
 *              does, by putting an emphasis join beside each delimiter CommonMark would leave as text, and keeps a tilde
 *              that stands alone as text.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// Obsidian's reading view closes `**` at the next `**` whatever stands around it, so `**Note:**text` is a bold
/// "Note:" followed by "text". CommonMark, which the reading view parses with, closes a delimiter run after
/// punctuation only before a space or more punctuation, and opens one before punctuation only after a space or
/// punctuation; the reading view showed the asterisks (reported 2026-12-13, #412).
///
/// `joiningAtPunctuation(in:)` pairs the `*`, `**` and `__` runs of each line as Obsidian does and, where a pair's
/// closing run stands between punctuation and a letter, puts `ReadingMarkers.emphasisJoinMarker` after it; where the
/// opening run stands between a letter and punctuation, before it. The marker is framed as punctuation for the parser
/// (`ReadingMarkerPunctuation`), which lets the run close or open, and removed after. A single `_` is left as it is:
/// Obsidian does not close it before a letter either. Code, link addresses, tags and escaped delimiters are left out.
enum ReadingEmphasisDelimiters {
    private static let skippedPattern = ReadingEmphasisDelimitersPattern.skippedPattern.compiled()

    static func joiningAtPunctuation(in markdown: String) -> String {
        guard markdown.contains("*") || markdown.contains("__") else { return markdown }
        var fenceTracker = CodeFenceTracker()
        return markdown.components(separatedBy: "\n").map { line in
            if fenceTracker.isCodeLine(quotedLine: line) { return line }
            guard line.contains("*") || line.contains("__") else { return line }
            return joiningAtPunctuation(inLine: line)
        }.joined(separator: "\n")
    }

    private static let tildePattern = ReadingEmphasisDelimitersPattern.tildePattern.compiled()
    private static let addressPattern = ReadingEmphasisDelimitersPattern.addressPattern.compiled()

    /// `markdown` with a backslash before each `~` that stands alone. Obsidian strikes text through between two `~~` only;
    /// the parser took a single `~` for the same, so `H~2~O` lost its tildes and had its 2 struck through.
    static func escapingSingleTildes(in markdown: String) -> String {
        // Two are needed for a pair, and most notes have none.
        guard markdown.utf8.lazy.filter({ byte in byte == UInt8(ascii: "~") }).prefix(2).count == 2 else { return markdown }
        let mayHoldFences = ASCIIMarkerSearch.contains("```", inLine: markdown) || ASCIIMarkerSearch.contains("~~~", inLine: markdown)
        var fenceTracker = CodeFenceTracker()
        let lines = markdown.components(separatedBy: "\n")
        return lines.enumerated().map { lineIndex, line in
            if mayHoldFences, fenceTracker.isCodeLine(quotedLine: line) { return line }
            guard line.utf8.contains(UInt8(ascii: "~")) else { return line }
            let source = line as NSString
            let wholeLine = NSRange(location: 0, length: source.length)
            let tildes = tildePattern.matches(in: line, range: wholeLine).map(\.range.location)
            guard !tildes.isEmpty, !ReadingMathPreparation.isIndentedCode(lineAt: lineIndex, of: lines) else { return line }
            var skipped = MarkdownCodeRanges.codeSpans(in: source, range: wholeLine).map(\.range)
            skipped += skippedPattern.matches(in: line, range: wholeLine).map(\.range)
            if ASCIIMarkerSearch.contains("://", inLine: line) { skipped += addressPattern.matches(in: line, range: wholeLine).map(\.range) }
            let skippedRanges = SortedRangeSet(skipped)
            let output = NSMutableString(string: line)
            for location in tildes.reversed()
            where !skippedRanges.intersects(NSRange(location: location, length: 1)) && !MarkdownLinkSyntax.isEscaped(location, in: source) {
                output.insert("\\", at: location)
            }
            return output as String
        }.joined(separator: "\n")
    }

    /// A run of one delimiter character on a line: where it starts, its length and its character.
    private struct DelimiterRun {
        let location: Int
        let length: Int
        let character: unichar
    }

    private static func joiningAtPunctuation(inLine line: String) -> String {
        let source = line as NSString
        let wholeLine = NSRange(location: 0, length: source.length)
        var skipped = MarkdownCodeRanges.codeSpans(in: source, range: wholeLine).map(\.range)
        skipped += skippedPattern.matches(in: line, range: wholeLine).map(\.range)
        var openings: [String: DelimiterRun] = [:]
        var insertions: [Int] = []
        for run in delimiterRuns(in: source) where !skipped.contains(where: { range in NSLocationInRange(run.location, range) }) {
            let before = kind(of: source, at: run.location - 1), after = kind(of: source, at: run.location + run.length)
            let key = "\(run.character)-\(run.length)"
            if let opening = openings[key], before != .whitespace {
                openings[key] = nil
                if kind(of: source, at: opening.location - 1) == .other, kind(of: source, at: opening.location + opening.length) == .punctuation {
                    insertions.append(opening.location)
                }
                if before == .punctuation, after == .other { insertions.append(run.location + run.length) }
            } else if after != .whitespace {
                openings[key] = run
            }
        }
        guard !insertions.isEmpty else { return line }
        let output = NSMutableString(string: line)
        for location in insertions.sorted(by: >) { output.insert(String(ReadingMarkers.emphasisJoinMarker), at: location) }
        return output as String
    }

    private static let asterisk = unichar(UInt8(ascii: "*")), underscore = unichar(UInt8(ascii: "_")), backslash = unichar(UInt8(ascii: "\\"))

    /// The runs Obsidian reads as italic or bold: `*`, `**` and `__`, not escaped by a backslash. Longer runs and a
    /// single `_` are not paired here.
    private static func delimiterRuns(in source: NSString) -> [DelimiterRun] {
        var runs: [DelimiterRun] = []
        var location = 0
        while location < source.length {
            let character = source.character(at: location)
            guard character == asterisk || character == underscore else {
                location += character == backslash ? 2 : 1
                continue
            }
            var end = location
            while end < source.length, source.character(at: end) == character { end += 1 }
            let length = end - location
            if length == 2 || (length == 1 && character == asterisk) { runs.append(DelimiterRun(location: location, length: length, character: character)) }
            location = end
        }
        return runs
    }

    enum Kind { case whitespace, punctuation, other }

    /// What CommonMark takes the character at `location` for; the line's ends are whitespace. A reading-view marker
    /// framed for the parser is punctuation (`ReadingMarkerPunctuation`).
    static func kind(of source: NSString, at location: Int) -> Kind {
        guard location >= 0, location < source.length else { return .whitespace }
        // Half of a pair of surrogates, an emoji or a rarer character, is not punctuation to the parser.
        guard let scalar = Unicode.Scalar(source.character(at: location)) else { return .other }
        if scalar.properties.isWhitespace { return .whitespace }
        if ReadingMarkerPunctuation.isInlineMarker(scalar) || scalar.isASCII && scalar.properties.generalCategory.isSymbolOrPunctuation {
            return .punctuation
        }
        return scalar.properties.generalCategory.isPunctuation ? .punctuation : .other
    }
}

private extension Unicode.GeneralCategory {
    var isPunctuation: Bool {
        switch self {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .otherPunctuation:
            return true
        default:
            return false
        }
    }

    /// ASCII punctuation in CommonMark's sense also counts `$`, `+`, `<`, `=`, `>`, `^`, `` ` ``, `|` and `~`, which Unicode calls symbols.
    var isSymbolOrPunctuation: Bool {
        switch self {
        case .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol: return true
        default: return isPunctuation
        }
    }
}

/// The constant patterns of `ReadingEmphasisDelimiters`; `StaticPatternTests` compiles every case.
enum ReadingEmphasisDelimitersPattern: String, StaticPatternSet {
    /// A link's address in parentheses after its text, and a tag or an autolink in angle brackets: a delimiter there
    /// is part of an address, which a marker would break.
    case skippedPattern = #"\]\([^)\n]*\)|<[^<>\n]*>"#
    /// A `~` with no other beside it.
    case tildePattern = #"(?<!~)~(?!~)"#
    /// A web address written as it is, such as `https://example.com/~name/`.
    case addressPattern = #"[A-Za-z][A-Za-z0-9+.-]{0,30}://[^\s<>]*"#
}
