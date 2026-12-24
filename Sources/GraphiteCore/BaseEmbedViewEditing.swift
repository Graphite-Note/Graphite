/**
 * File: BaseEmbedViewEditing.swift
 * --------------------------------
 * Layer: Core
 * Description: Writes the view an embedded base shows into its link, as Obsidian names it after `#`
 *              (`![[Courses.base#This course]]`), and writes a new embed link in the vault's link style. Nothing here
 *              touches the base file.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation

public enum BaseEmbedViewEditing {
    /// The view name after the first `#` of an embed's target, or nil when it names none.
    public static func viewName(inTarget target: String) -> String? {
        guard let hashIndex = target.firstIndex(of: "#") else { return nil }
        let name = target[target.index(after: hashIndex)...].trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// Whether a view name can stand in a Wikilink: `|` would start the link's alias and brackets would end it early.
    public static func isWritableInWikilink(_ viewName: String) -> Bool {
        !viewName.isEmpty && viewName.rangeOfCharacter(from: CharacterSet(charactersIn: "|[]")) == nil
    }

    /// `source` with the first embed in it, of `target`, showing the view named `viewName`: only the `#View` part of the
    /// link changes, so an alias or a size after `|` and the text around the embed stay as they are. Nil when the first
    /// embed is not of `target` (the note changed meanwhile), is not a link to a base, or the name is empty.
    public static func settingView(_ viewName: String, ofEmbedOf target: String, in source: String) -> String? {
        let start = (source as NSString).range(of: "![")
        guard start.location != NSNotFound else { return nil }
        return settingView(viewName, ofEmbedOf: target, at: start.location, in: source)
    }

    /// The same for the embed that starts at `location` (UTF-16 units, as an embed's range counts).
    public static func settingView(_ viewName: String, ofEmbedOf target: String, at location: Int, in source: String) -> String? {
        let name = viewName.trimmingCharacters(in: .whitespaces)
        let text = source as NSString
        guard !name.isEmpty, location >= 0, location + 1 < text.length, let embed = EmbedLocator.embed(at: location + 1, in: text),
              embed.range.location == location, embed.target == target, basePart(of: target).lowercased().hasSuffix(".base") else { return nil }
        let embedText = text.substring(with: embed.range)
        let rewritten = embed.isWiki ? wikiEmbed(embedText, viewName: name) : markdownEmbed(embedText, viewName: name)
        return rewritten.map { rewritten in text.replacingCharacters(in: embed.range, with: rewritten) }
    }

    /// The embed text for a base chosen in the vault: `![[Courses.base#View]]` in the vault's Wikilink style, or the
    /// Markdown form `![Courses](Courses.base#View)` when the vault writes Markdown links or a name has characters a
    /// Wikilink cannot hold. `target` is the base's path as the vault's link format writes it, with its extension.
    public static func embedText(target: String, viewName: String?, usesWikilinks: Bool) -> String {
        let name = viewName?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        let reserved = CharacterSet(charactersIn: "|[]#^")
        let wikilinkFits = target.rangeOfCharacter(from: reserved) == nil && (name.map(isWritableInWikilink) ?? true)
        if usesWikilinks && wikilinkFits { return "![[" + target + (name.map { name in "#" + name } ?? "") + "]]" }
        return "![" + stemAsLabel(of: target) + "](" + encodedDestination(target) + (name.map { name in "#" + encodedFragment(name) } ?? "") + ")"
    }

    /// The base's name without `.base`, its brackets escaped, as a Markdown embed's label.
    private static func stemAsLabel(of target: String) -> String {
        ((target as NSString).lastPathComponent as NSString).deletingPathExtension
            .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
    }

    private static func basePart(of target: String) -> String {
        target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? target
    }

    /// `![[Base.base#Old|label]]`: the target is kept as written up to its `#`, and the alias or size after `|` is kept whole.
    /// For a view name no Wikilink can hold (`Open | Late`) the embed becomes the Markdown one `embedText` writes for it, the
    /// alias or size as its label: the choice wrote nothing, without a word.
    private static func wikiEmbed(_ embedText: String, viewName: String) -> String? {
        guard embedText.hasPrefix("![["), embedText.hasSuffix("]]") else { return nil }
        let content = String(embedText.dropFirst(3).dropLast(2))
        let separator = content.firstIndex(of: "|")
        var targetPart = separator.map { separator in String(content[..<separator]) } ?? content
        // A table's escaped `\|` leaves its backslash on the target; it stays where it was.
        let escape = targetPart.hasSuffix("\\") && separator != nil ? "\\" : ""
        if !escape.isEmpty { targetPart.removeLast() }
        let rest = separator.map { separator in String(content[separator...]) } ?? ""
        guard isWritableInWikilink(viewName) else {
            let label = separator.map { separator in String(content[content.index(after: separator)...]) } ?? stemAsLabel(of: basePart(of: targetPart))
            return "![" + label + "](" + encodedDestination(basePart(of: targetPart)) + "#" + encodedFragment(viewName) + ")"
        }
        return "![[" + basePart(of: targetPart) + "#" + viewName + escape + rest + "]]"
    }

    /// `![label](Base.base#Old)`: the destination's fragment is replaced, percent-encoded as it is written.
    private static func markdownEmbed(_ embedText: String, viewName: String) -> String? {
        guard embedText.hasPrefix("!["), let labelEnd = embedText.range(of: "]("), embedText.hasSuffix(")") else { return nil }
        let destination = String(embedText[labelEnd.upperBound...].dropLast())
        // Only a plain destination: one in `<…>` or followed by a title is left alone.
        guard !destination.isEmpty, destination.rangeOfCharacter(from: .whitespaces) == nil, !destination.hasPrefix("<") else { return nil }
        return String(embedText[..<labelEnd.upperBound]) + basePart(of: destination) + "#" + encodedFragment(viewName) + ")"
    }

    private static let unreservedDestinationCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~/")

    private static func encodedDestination(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: unreservedDestinationCharacters) ?? path
    }

    private static func encodedFragment(_ name: String) -> String {
        name.addingPercentEncoding(withAllowedCharacters: unreservedDestinationCharacters) ?? name
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
