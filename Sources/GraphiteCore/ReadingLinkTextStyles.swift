/**
 * File: ReadingLinkTextStyles.swift
 * ---------------------------------
 * Layer: Core
 * Description: Keeps bold, italic, struck-through and code text inside a Markdown link for the reading view.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 21/12/2026
 */

import Foundation

/// Foundation's Markdown parser gives a link's text without its styles: `[the `sort()` call](https://…)` came out as
/// plain text, though Obsidian and Live Preview draw the code. Before the parse, the delimiters inside a link's text are
/// written as `ReadingMarkers`, which the reading view turns into the styles after it.
package enum ReadingLinkTextStyles {
    package enum Style: Sendable {
        case bold, italic, strikethrough, code

        package var startMarker: Character {
            switch self {
            case .bold: ReadingMarkers.linkBoldStartMarker
            case .italic: ReadingMarkers.linkItalicStartMarker
            case .strikethrough: ReadingMarkers.linkStrikethroughStartMarker
            case .code: ReadingMarkers.linkCodeStartMarker
            }
        }

        package var endMarker: Character {
            switch self {
            case .bold: ReadingMarkers.linkBoldEndMarker
            case .italic: ReadingMarkers.linkItalicEndMarker
            case .strikethrough: ReadingMarkers.linkStrikethroughEndMarker
            case .code: ReadingMarkers.linkCodeEndMarker
            }
        }
    }

    /// What a text with a style inside a link holds.
    package static let startScalars = Set([Style.bold, .italic, .strikethrough, .code].flatMap(\.startMarker.unicodeScalars))

    private static let linkTextPattern = ReadingLinkTextStylesPattern.linkText.compiled()
    private static let strikethroughPattern = ReadingLinkTextStylesPattern.strikethrough.compiled()
    private static let delimiters = CharacterSet(charactersIn: "*_~`")

    static func marked(in markdown: String) -> String {
        guard markdown.contains("](") else { return markdown }
        var fenceTracker = CodeFenceTracker()
        return markdown.components(separatedBy: "\n").map { line in
            if fenceTracker.isCodeLine(quotedLine: line) { return line }
            guard line.contains("]("), line.rangeOfCharacter(from: delimiters) != nil else { return line }
            return marked(inLine: line)
        }.joined(separator: "\n")
    }

    private static func marked(inLine line: String) -> String {
        let source = line as NSString
        let wholeLine = NSRange(location: 0, length: source.length)
        let codeSpans = MarkdownCodeRanges.codeSpans(in: source, range: wholeLine)
        var replacements: [(range: NSRange, text: String)] = []
        for match in linkTextPattern.matches(in: line, range: wholeLine) {
            let textRange = match.range(at: 1)
            let crossingSpans = codeSpans.filter { span in NSIntersectionRange(span.range, match.range).length > 0 }
            // A bracket in code opens no link; a `|` in a table's code is escaped, which a second escape would undo; and a
            // pair of `$` outside code is a formula.
            guard crossingSpans.allSatisfy({ span in
                NSIntersectionRange(span.range, textRange).length == span.range.length
                    && !source.substring(with: span.range).contains(where: { character in character == "|" || character == "$" })
            }) else { continue }
            replacements += codeReplacements(crossingSpans, in: source)
            replacements += styleReplacements(in: textRange, outside: crossingSpans.map(\.range), of: source)
        }
        guard !replacements.isEmpty else { return line }
        let output = NSMutableString(string: line)
        for replacement in replacements.sorted(by: { first, second in first.range.location > second.range.location }) {
            output.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        return output as String
    }

    /// Each code span with its text escaped, since it is parsed as text now.
    private static func codeReplacements(_ spans: [(range: NSRange, delimiterLength: Int)], in source: NSString) -> [(range: NSRange, text: String)] {
        spans.map { span in
            let codeRange = NSRange(location: span.range.location + span.delimiterLength, length: span.range.length - 2 * span.delimiterLength)
            var code = source.substring(with: codeRange)
            // The one space CommonMark takes off each side, as in ``` `` `a` `` ```.
            if code.hasPrefix(" "), code.hasSuffix(" "), code.contains(where: { character in character != " " }) { code = String(code.dropFirst().dropLast()) }
            let escapedCode = code.map { character in
                character.isASCII && (character.isPunctuation || character.isSymbol) ? "\\" + String(character) : String(character)
            }
            return (span.range, String(Style.code.startMarker) + escapedCode.joined() + String(Style.code.endMarker))
        }
    }

    private static func styleReplacements(in textRange: NSRange, outside codeRanges: [NSRange], of source: NSString) -> [(range: NSRange, text: String)] {
        let line = NSMutableString(string: source)
        for codeRange in codeRanges {
            let placeholder = String(repeating: "\u{FFFC}", count: codeRange.length)
            line.replaceCharacters(in: codeRange, with: placeholder)
        }
        var elements = MarkdownEmphasisSyntax.elements(in: line, range: textRange).map { element in
            (range: element.range, delimiterLength: element.delimiterLength, style: element.delimiterLength == 2 ? Style.bold : .italic)
        }
        elements += strikethroughPattern.matches(in: line as String, range: textRange).map { match in (match.range, 2, .strikethrough) }
        return elements.flatMap { element in
            [(range: NSRange(location: element.range.location, length: element.delimiterLength), text: String(element.style.startMarker)),
             (range: NSRange(location: NSMaxRange(element.range) - element.delimiterLength, length: element.delimiterLength), text: String(element.style.endMarker))]
        }
    }
}

/// The constant patterns of `ReadingLinkTextStyles`; `StaticPatternTests` compiles every case.
enum ReadingLinkTextStylesPattern: String, StaticPatternSet {
    /// The text of a link with an address, holding no brackets of its own but escaped ones. An image's text is not drawn.
    case linkText = #"(?<![!\\])\[((?:[^\[\]\\]|\\.)+)\]\([^\n]*?\)"#
    case strikethrough = #"(?<![\\~])~~(?![\s~])[^~]+?(?<!\s)~~(?!~)"#
}
