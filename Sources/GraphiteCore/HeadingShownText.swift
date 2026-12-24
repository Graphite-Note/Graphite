/**
 * File: HeadingShownText.swift
 * ----------------------------
 * Layer: Core
 * Description: A heading as a list of headings shows it: its words, without the Markdown around them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

public enum HeadingShownText {
    /// A longer heading is a paragraph by mistake and is listed as written; its list shows two lines of it.
    static let maximumReadLength = 2_000
    private static let markup = HeadingShownTextPattern.markup.compiled()
    private static let markupStarts = Set("*_`=~$[\\%<".utf8)

    /// `heading` as it is read: a link as its text, code and formulas as their source, and no markers of bold, italic,
    /// highlighted or struck text, comments or color tags. A heading of nothing else is given as written.
    public static func text(of heading: String) -> String {
        guard heading.utf8.count <= maximumReadLength, heading.utf8.contains(where: markupStarts.contains) else { return heading }
        let shown = withoutMarkup(HTMLColorSpans.textWithoutTags(heading)).trimmingCharacters(in: .whitespaces)
        return shown.isEmpty ? heading : shown
    }

    private static func withoutMarkup(_ text: String) -> String {
        let source = text as NSString
        let shown = NSMutableString(string: text)
        for match in markup.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
            shown.replaceCharacters(in: match.range, with: replacement(for: match, in: source))
        }
        return shown as String
    }

    private static func replacement(for match: NSTextCheckingResult, in source: NSString) -> String {
        func firstText(ofGroups names: [String]) -> String? {
            names.lazy.map(match.range(withName:)).first { range in range.location != NSNotFound }.map(source.substring(with:))
        }
        // What is in code and formulas is not markup; what is in a link's text or between markers may be.
        if let asWritten = firstText(ofGroups: ["code", "formula", "escaped"]) { return asWritten }
        if let marked = firstText(ofGroups: ["alias", "linkText", "marked", "bold", "italic", "underscored"]) { return withoutMarkup(marked) }
        return firstText(ofGroups: ["target"]).map(linkTargetText) ?? ""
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
