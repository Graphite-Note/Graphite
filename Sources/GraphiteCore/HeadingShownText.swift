/**
 * File: HeadingShownText.swift
 * ----------------------------
 * Layer: Core
 * Description: A heading as a list of headings shows it: its words, without the Markdown around them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

public enum HeadingShownText {
    /// A longer heading is a paragraph by mistake and is listed as written; its list shows two lines of it.
    static let maximumReadLength = 2_000
    private static let markup = HeadingShownTextPattern.markup.compiled()
    private static let markupStarts = Set("*_`=~$[\\%<".utf8)

    /// A piece of a heading as it is read: words, or the LaTeX of a formula, which a list can draw.
    public enum Part: Equatable, Sendable {
        case words(String)
        case formula(String)

        /// What a list that draws no formulas shows.
        fileprivate var text: String {
            switch self {
            case .words(let text), .formula(let text): text
            }
        }
    }

    /// `heading` as it is read: a link as its text, code and formulas as their source, and no markers of bold, italic,
    /// highlighted or struck text, comments or color tags. A heading of nothing else is given as written.
    public static func text(of heading: String) -> String { text(of: parts(of: heading)) }

    public static func text(of parts: [Part]) -> String { parts.map(\.text).joined() }

    /// `text(of:)` with its formulas apart from its words.
    public static func parts(of heading: String) -> [Part] {
        guard mayHoldMarkup(heading) else { return [.words(heading)] }
        var parts = partsWithoutMarkup(HTMLColorSpans.textWithoutTags(heading).trimmingCharacters(in: .whitespaces))
        // A comment left out at either end leaves the space beside it.
        if case .words(let words)? = parts.first { parts[0] = .words(String(words.trimmingPrefix(while: \.isWhitespace))) }
        if case .words(let words)? = parts.last { parts[parts.count - 1] = .words(words.replacing(/\s+$/, with: "")) }
        parts.removeAll { part in part.text.isEmpty }
        return parts.isEmpty ? [.words(heading)] : parts
    }

    private static func mayHoldMarkup(_ heading: String) -> Bool {
        heading.utf8.count <= maximumReadLength && heading.utf8.contains(where: markupStarts.contains)
    }

    private static func partsWithoutMarkup(_ text: String) -> [Part] {
        let source = text as NSString
        var parts: [Part] = []
        var location = 0
        func add(_ part: Part) {
            guard !part.text.isEmpty else { return }
            if case .words(let words) = part, case .words(let earlierWords)? = parts.last {
                parts[parts.count - 1] = .words(earlierWords + words)
            } else {
                parts.append(part)
            }
        }
        for match in markup.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            add(.words(source.substring(with: NSRange(location: location, length: match.range.location - location))))
            replacement(for: match, in: source).forEach(add)
            location = NSMaxRange(match.range)
        }
        add(.words(source.substring(from: location)))
        return parts
    }

    private static func replacement(for match: NSTextCheckingResult, in source: NSString) -> [Part] {
        func firstText(ofGroups names: [String]) -> String? {
            names.lazy.map(match.range(withName:)).first { range in range.location != NSNotFound }.map(source.substring(with:))
        }
        // What is in code and formulas is not markup; what is in a link's text or between markers may be.
        if let formula = firstText(ofGroups: ["formula"]) { return [.formula(formula)] }
        if let asWritten = firstText(ofGroups: ["code", "escaped"]) { return [.words(asWritten)] }
        if let marked = firstText(ofGroups: ["alias", "linkText", "marked", "bold", "italic", "underscored"]) { return partsWithoutMarkup(marked) }
        return firstText(ofGroups: ["target"]).map { target in [.words(linkTargetText(target))] } ?? []
    }

    /// "Recipes > Pasta" for `Recipes#Pasta`, as the note shows the link.
    private static func linkTargetText(_ target: String) -> String {
        target.split(separator: "#").joined(separator: " > ")
    }
}

enum HeadingShownTextPattern: String, StaticPatternSet {
    /// Code, a formula, an embed or wikilink, a Markdown link or picture, a comment, text between `*`, `~` and `=`, text
    /// between `_` outside a word, and a character with a backslash before it.
    case markup = #"""
    (?<ticks>`+)(?<code>.+?)(?<!`)\k<ticks>(?!`)
    |(?<![\\$])\$(?=[^\s$])(?<formula>(?:\\.|[^$\\])+?)(?<=\S)\$(?![\d$])
    |!?\[\[(?<target>[^\[\]|]+)(?:\|(?<alias>[^\[\]]+))?\]\]
    |!?\[(?<linkText>[^\[\]]*)\]\([^()]*\)
    |%%.*?%%
    |(?<!\\)(?<marker>\*\*\*|~~|==)(?=[^\s])(?<marked>.+?)(?<=[^\s*])\k<marker>(?!\*)
    |(?<!\\)\*\*(?=[^\s])(?<bold>.+?)(?<=[^\s*]|[^\s*]\*)\*\*(?!\*)
    |(?<!\\)\*(?=[^\s])(?<italic>.+?)(?<=[^\s*]|[^\s*]\*\*)\*(?!\*)
    |(?<![\p{L}\p{N}_\\])(?<line>__|_)(?=[^\s])(?<underscored>.+?)(?<=[^\s_])\k<line>(?![\p{L}\p{N}_])
    |\\(?<escaped>[!-/:-@\[-`{-~])
    """#

    var options: NSRegularExpression.Options { [.allowCommentsAndWhitespace] }
}
