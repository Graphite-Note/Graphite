/**
 * File: NoteEntityLineText.swift
 * ------------------------------
 * Layer: Core
 * Description: One line of Markdown as the text a reader sees: links as their visible text and embeds as their names,
 *              without the markers of emphasis, highlights, colors and HTML.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Turns one line of a note into plain text for the system's index (`NoteEntityText`). Code spans keep their text as
/// written, and a formula keeps its source.
enum NoteEntityLineText {
    private static let markupPattern = NoteEntityLinePattern.markup.compiled()
    private static let bytesOfMarkup = Set("*_~=[<!`&\\^$".utf8)
    /// A line longer than this is no prose a person wrote, but data such as an encoded picture: it is kept as written.
    private static let maximumLineLength = 20_000
    /// Emphasis in a link in emphasis; deeper nesting is left as written.
    private static let maximumDepth = 8

    /// The groups of `NoteEntityLinePattern.markup`.
    private enum Group: Int, CaseIterable {
        case codeSpan = 2, formula, wikiEmbed, markdownEmbed, wikiLink, linkText, address, inlineFootnote, footnoteReference
        case starred = 12, underscored = 14, struckThrough, lineBreakTag, removedMarker, escaped, entity
    }

    /// `line` as text. `line` holds neither its line ending nor its list, quote or heading markers.
    static func text(of line: String) -> String { text(of: line, depth: 0) }

    private static func text(of line: String, depth: Int) -> String {
        guard depth < maximumDepth, line.utf8.contains(where: bytesOfMarkup.contains) else { return line }
        let source = line as NSString
        guard source.length <= maximumLineLength else { return line }
        var output = "", unchangedStart = 0
        for match in markupPattern.matches(in: line, range: NSRange(location: 0, length: source.length)) {
            output += source.substring(with: NSRange(location: unchangedStart, length: match.range.location - unchangedStart))
            output += replacement(for: match, in: source, depth: depth)
            unchangedStart = NSMaxRange(match.range)
        }
        return output + source.substring(from: unchangedStart)
    }

    private static func replacement(for match: NSTextCheckingResult, in source: NSString, depth: Int) -> String {
        guard let group = Group.allCases.first(where: { group in match.range(at: group.rawValue).location != NSNotFound }) else { return "" }
        let written = source.substring(with: match.range(at: group.rawValue))
        switch group {
        case .codeSpan: return written.trimmingCharacters(in: .whitespaces)
        case .formula, .address, .escaped: return written
        case .wikiEmbed, .markdownEmbed: return embedText(written, depth: depth)
        case .wikiLink: return linkText(written, depth: depth)
        case .linkText, .starred, .underscored, .struckThrough: return text(of: written, depth: depth + 1)
        case .inlineFootnote: return " (" + text(of: written, depth: depth + 1) + ")"
        case .footnoteReference, .removedMarker: return ""
        case .lineBreakTag: return " "
        case .entity: return characters[written] ?? "&\(written);"
        }
    }

    private static let characters = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " "]

    /// The name of the embedded file, after the words written for it where there are some (`![[Sauce|the sauce]]`), which
    /// are not its size. What the file holds stays out: it is an item of its own, or one that is excluded.
    private static func embedText(_ written: String, depth: Int) -> String {
        guard let embed = EmbedLocator.embed(at: 0, in: written as NSString) else { return "" }
        let label = embed.isWiki ? WikiLinkResolver.targetAndLabel(of: String(written.dropFirst(3).dropLast(2))).label : embed.label
        let words = embed.displaySize == nil ? text(of: label ?? "", depth: depth + 1).trimmingCharacters(in: .whitespaces) : ""
        // A picture on the web, or written into the note itself (`data:`), has no name a reader knows.
        guard !WikiLinkResolver.isExternalAddress(embed.target, isWiki: embed.isWiki) else { return words }
        let path = WikiLinkResolver.pathPart(embed.target)
        let name = readableName(ofFileAt: embed.isWiki ? path : path.removingPercentEncoding ?? path)
        return words.isEmpty || words == name ? name : "\(words) (\(name))"
    }

    /// A file's name, without the extension of a note.
    private static func readableName(ofFileAt path: String) -> String {
        let fileName = (path as NSString).lastPathComponent
        return DocumentKind(fileExtension: (fileName as NSString).pathExtension) == .markdown ? (fileName as NSString).deletingPathExtension : fileName
    }

    /// A Wikilink's label, else the name of the note and heading it leads to.
    private static func linkText(_ content: String, depth: Int) -> String {
        let (target, label) = WikiLinkResolver.targetAndLabel(of: content)
        if let label, !label.allSatisfy(\.isWhitespace) { return text(of: label, depth: depth + 1) }
        var parts = target.components(separatedBy: "#")
        let name = readableName(ofFileAt: parts.removeFirst())
        // A block's identifier names nothing a reader knows.
        return ([name] + parts.filter { part in !part.hasPrefix("^") }).filter { part in !part.isEmpty }.joined(separator: ", ")
    }
}

/// The constant patterns of `NoteEntityLineText`; `StaticPatternTests` compiles every case.
enum NoteEntityLinePattern: String, StaticPatternSet {
    /// Everything written for its effect. What comes first claims its characters, so markers in code and formulas stay.
    case markup = #"""
        (?<![\\`])(`+)(?!`)(.{1,2000}?)(?<!`)\1(?!`)
        |(?<![\\$\p{N}])\$(?=[^\s$])((?:[^$\\]|\\.){1,1000})(?<=\S)\$(?![\d$])
        |(?<!\\)(!\[\[[^\]\n]+\]\])
        |(?<!\\)(!\[[^\]\n]*\]\((?:<[^<>\n]*>[^)\n]*|[^()\n]*(?:\([^()\n]*\)[^()\n]*)?)\))
        |(?<!\\)\[\[([^\[\]\n]+)\]\]
        |(?<!\\)\[(?!\^)((?:[^\[\]\\]|\\.){1,1000})\]\((?:<[^<>\n]*>[^)\n]*|[^()\n]*(?:\([^()\n]*\)[^()\n]*)?)\)
        |<((?:[a-z][a-z0-9+.\-]{1,31}:|[^\s<>@]{1,100}@)[^\s<>]{1,2000})>
        |(?<!\\)\^\[([^\[\]\n]{1,1000})\]
        |(?<!\\)\[\^([^\]\s]{1,200})\]
        |(?<!\\)(\*{1,3})(?=[^\s*])(.{1,2000}?)(?<=[^\s*\\])\11(?!\*)
        |(?<![\\\p{L}\p{N}_])(_{1,3})(?=[^\s_])(.{1,2000}?)(?<=[^\s_\\])\13(?![\p{L}\p{N}_])
        |(?<!\\)~~(?=\S)(.{1,2000}?)(?<=\S)~~
        |(<br\s*/?>)
        |(</?[a-z][a-z0-9\-]*(?:\s[^<>\n]{0,2000})?/?>|~=\{[^}\s]{1,64}\}|=~
            |==(?=\S)(?:[\x{1F534}\x{1F7E0}\x{1F7E1}\x{1F7E2}\x{1F535}\x{1F7E3}]\x{FE0F}?)?|(?<=\S)==)
        |\\([!-/:-@\[-`{-~])
        |&(amp|lt|gt|quot|apos|nbsp);
        """#

    var options: NSRegularExpression.Options { [.caseInsensitive, .allowCommentsAndWhitespace] }
}
