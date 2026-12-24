/**
 * File: LinkRewriterFolderNames.swift
 * -----------------------------------
 * Layer: Core
 * Description: Links to a file in a folder whose name a Wikilink cannot hold (`C#`), as a rename writes them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// `[[C#/Topic]]` means the heading `/Topic` of a note `C`, in Graphite and in Obsidian. A link to `C#/Topic.md` that needs
/// more than the note's name is written without that folder where it can be, which both read, and else as a Markdown link.
extension LinkRewriter {
    /// Paths for a Wikilink to `target` that leave out the folders no Wikilink can hold, the best first: the end of its path,
    /// the longest first, and its path from the linking note. Each may reach another file or none, which the caller finds out.
    public static func pathPartsAroundUnwritableFolders(linkingTo target: VaultPath, from source: VaultPath, writtenPath: String) -> [String] {
        let fromRoot = pathPartFromRoot(linkingTo: target, writtenPath: writtenPath)
        let names = fromRoot.split(separator: "/")
        let endings = names.indices.dropFirst().map { start in names[start...].joined(separator: "/") }
        let relativeFolder = target.relativePath(from: source.parent).split(separator: "/").dropLast()
        let relativePath = (relativeFolder + names.suffix(1)).joined(separator: "/")
        return (endings + [relativePath.hasPrefix("../") ? relativePath : "./" + relativePath]).filter(canBeWrittenInWikilink)
    }

    /// The Wikilink or embed as a Markdown link to `target` from the vault's root, showing the same text; its alias or size and
    /// its heading or block stay. A link reported inside its quoted YAML value keeps the quotes.
    /// - Parameter isWholeYAMLValue: The link is a property's whole value without quotes, which a Markdown link needs.
    public static func markdownLink(replacingWikilink linkText: String, target: VaultPath, isWholeYAMLValue: Bool) -> String? {
        let text = linkText as NSString
        let opening = text.range(of: "[["), closing = text.range(of: "]]", options: .backwards)
        guard opening.location != NSNotFound, closing.location != NSNotFound, closing.location >= NSMaxRange(opening) else { return nil }
        let content = text.substring(with: NSRange(location: NSMaxRange(opening), length: closing.location - NSMaxRange(opening)))
        let isEmbed = text.substring(to: opening.location).hasSuffix("!")
        let (writtenTarget, alias) = WikiLinkResolver.targetAndLabel(of: content)
        let headings = writtenTarget.split(separator: "#", omittingEmptySubsequences: false).dropFirst().map(String.init)
        let enclosingQuote = YAMLQuotedValue.enclosingQuote(of: text)
        let quote = enclosingQuote ?? (isWholeYAMLValue ? doubleQuote : nil)
        func escaped(_ inserted: String) -> String { quote.map { quote in YAMLQuotedValue.escaped(inserted, quote: quote) } ?? inserted }
        // What was written inside the quotes is escaped for them already.
        func escapedWritten(_ written: String) -> String { enclosingQuote == nil ? escaped(written) : written }
        let label: String
        if let alias {
            label = escapedWritten(alias.replacingOccurrences(of: "[", with: "\\["))
        } else if isEmbed {
            label = ""
        } else {
            let name = DocumentKind(path: target) == .markdown ? target.stem : target.name
            label = (quote == nil ? Self.linkText(forName: name) : escaped(name)) + headings.map { heading in " > " + escapedWritten(heading) }.joined()
        }
        let fragment = headings.map { heading in "#" + percentEncoded(heading, keepingNonASCIILiterally: true) }.joined()
        let link = "[" + label + "](" + percentEncoded(target.rawValue, keepingNonASCIILiterally: true) + fragment + ")"
        let mark = enclosingQuote == nil && isWholeYAMLValue ? "\"" : ""
        return mark + text.substring(to: opening.location) + link + text.substring(from: NSMaxRange(closing)) + mark
    }

    /// The link to `file` that a property's value holds: a Wikilink of `target`, as Obsidian writes one, or a Markdown link
    /// where a name in `target` cannot be in a Wikilink.
    /// - Parameter target: The file as a link names it, without a note's `.md` (`LinkCompletion.linkTarget`).
    public static func propertyLink(to file: VaultPath, target: String, display: String? = nil) -> String {
        guard !canBeWrittenInWikilink(target) else { return "[[" + target + (display.map { text in "|" + text } ?? "") + "]]" }
        // A bracket in the words would end the link early where a property's links are read.
        let words = (display ?? (DocumentKind(path: file) == .markdown ? file.stem : file.name))
            .replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        return "[" + words + "](" + percentEncoded(LinkCompletion.withExtension(target, of: file), keepingNonASCIILiterally: true) + ")"
    }

    /// Whether the Wikilink at `range` is all of a property's value or list item, without quotes (`up: [[Topic]]`).
    public static func isWholeYAMLValue(_ range: NSRange, in noteText: NSString) -> Bool {
        let frontmatterLength = FrontmatterLocator.length(in: noteText)
        guard range.location < frontmatterLength, YAMLQuotedValue.enclosingQuote(of: noteText.substring(with: range) as NSString) == nil else { return false }
        let line = noteText.lineRange(for: NSRange(location: range.location, length: 0))
        let isInsideQuotes = YAMLQuotedValue.values(in: noteText, range: line).contains { value in NSLocationInRange(range.location, value.range) }
        guard !isInsideQuotes else { return false }
        let before = noteText.substring(with: NSRange(location: line.location, length: range.location - line.location)).trimmingCharacters(in: .whitespaces)
        let after = noteText.substring(with: NSRange(location: NSMaxRange(range), length: NSMaxRange(line) - NSMaxRange(range)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return before.last.map { character in ":-[,".contains(character) } == true && (after.first.map { character in ",]#".contains(character) } ?? true)
    }

    private static let doubleQuote: unichar = 0x22
}
