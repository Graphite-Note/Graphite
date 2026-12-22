/**
 * File: VaultURIAddedText.swift
 * -----------------------------
 * Layer: Core
 * Description: Where a link's text goes in its note: at its start or end or under a heading, and how far from the text
 *              there, with the other options Obsidian gives `new` and `daily`.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

extension VaultURI {
    /// What Obsidian lets a `new` or `daily` link say besides the note and its text.
    public struct NoteOptions: Equatable, Sendable {
        /// The heading the text goes under (`heading`), at the start or the end of its section.
        public var heading: String?
        /// How far the text is from what the note has (`spacing`); nil keeps Graphite's own: a new line at the end, an
        /// empty line at the start.
        public var spacing: TextSpacing?
        /// Whether the text is the clipboard's (`clipboard`).
        public var usesClipboard: Bool
        /// Where the note opens (`paneType`).
        public var pane: Pane

        public init(heading: String? = nil, spacing: TextSpacing? = nil, usesClipboard: Bool = false, pane: Pane = .current) {
            self.heading = heading
            self.spacing = spacing
            self.usesClipboard = usesClipboard
            self.pane = pane
        }

        init(parameters: [String: String]) {
            let paneType = parameters["panetype"]?.lowercased()
            // As in Obsidian, `paneType` without a value is a new tab, and a value it does not know the current one.
            let pane = paneType == "" || paneType == "true" ? .tab : paneType.flatMap(Pane.init(rawValue:)) ?? .current
            self.init(heading: VaultURI.nonEmpty("heading", in: parameters),
                      spacing: parameters["spacing"].flatMap { value in TextSpacing(rawValue: value.lowercased()) },
                      usesClipboard: VaultURI.isOn("clipboard", in: parameters), pane: pane)
        }
    }

    /// Obsidian's values of `spacing`.
    public enum TextSpacing: String, Equatable, Sendable {
        case emptyLine = "auto"
        case newLine = "newline"
        case none = "inline"
    }

    /// Obsidian's values of `paneType`, and the current tab without one.
    public enum Pane: String, Equatable, Sendable {
        case current
        case tab
        case split
        case window
    }

    // MARK: Reading a link

    static func nonEmpty(_ key: String, in parameters: [String: String]) -> String? {
        parameters[key].flatMap { value in value.isEmpty ? nil : value }
    }

    /// Whether a flag is set: named without a value, or `true`.
    static func isOn(_ key: String, in parameters: [String: String]) -> Bool {
        parameters[key].map { value in value.isEmpty || value.lowercased() == "true" } ?? false
    }

    static func newNoteAction(_ parameters: [String: String]) -> Action {
        let options = NoteOptions(parameters: parameters)
        // As in Obsidian, `overwrite` counts only without the two that keep the note's text. A heading is a place in the
        // text the note has, so it adds as `append` does.
        let mode: NewNoteMode = if isOn("prepend", in: parameters) {
            .prepend
        } else if isOn("append", in: parameters) || options.heading != nil {
            .append
        } else {
            isOn("overwrite", in: parameters) ? .overwrite : .unique
        }
        return .new(name: nonEmpty("name", in: parameters), file: nonEmpty("file", in: parameters), path: nonEmpty("path", in: parameters),
                    content: parameters["content"] ?? "", opensNote: !isOn("silent", in: parameters), mode: mode, options: options)
    }

    static func dailyNoteAction(_ parameters: [String: String]) -> Action {
        let content = parameters["content"] ?? "", options = NoteOptions(parameters: parameters), opensNote = !isOn("silent", in: parameters)
        if content.isEmpty, !options.usesClipboard, options.pane == .current, opensNote { return .daily }
        return .dailyText(content: content, opensNote: opensNote, isAtStart: isOn("prepend", in: parameters), options: options)
    }

    // MARK: Adding the text

    /// `content` added at the end of a note, on a line of its own, for `new` with `append`.
    public static func appending(_ content: String, to text: String, spacing: TextSpacing = .newLine) -> String {
        joined(text, content, spacing: spacing, lineBreak: NoteLineBreaks.lineBreak(in: text))
    }

    /// `content` put at the start of a note's text, below its properties and with an empty line after it, for `new` with
    /// `prepend`.
    public static func prepending(_ content: String, to text: String, spacing: TextSpacing = .emptyLine) -> String {
        guard !text.isEmpty, !content.isEmpty else { return content + text }
        let lineBreak = NoteLineBreaks.lineBreak(in: text)
        let source = text as NSString, frontmatterLength = FrontmatterLocator.length(in: source)
        var start = source.substring(to: frontmatterLength)
        if !start.isEmpty, !NoteLineBreaks.endsWithLineBreak(start) { start += lineBreak }
        return start + joined(content, source.substring(from: frontmatterLength), spacing: spacing, lineBreak: lineBreak)
    }

    /// `content` added to a note as a link's options say, at the start or the end of the note or of the section under
    /// their heading, which reaches to the next heading of the same or a higher level; nil when the note has no such heading.
    public static func adding(_ content: String, to text: String, atStart: Bool, options: NoteOptions) -> String? {
        let spacing = options.spacing ?? (atStart ? .emptyLine : .newLine)
        guard let heading = options.heading else {
            return atStart ? prepending(content, to: text, spacing: spacing) : appending(content, to: text, spacing: spacing)
        }
        guard let section = section(under: heading, in: text) else { return nil }
        guard !content.isEmpty else { return text }
        let source = text as NSString, lineBreak = NoteLineBreaks.lineBreak(in: text)
        var headingAndBefore = source.substring(to: section.location)
        if !NoteLineBreaks.endsWithLineBreak(headingAndBefore) { headingAndBefore += lineBreak }
        let sectionText = source.substring(with: section), after = source.substring(from: NSMaxRange(section))
        // The empty lines under the heading and at the end of its section stay where they are.
        let emptyLines = sectionText.prefix(while: NoteLineBreaks.isLineBreak)
        let written = sectionText.dropFirst(emptyLines.count)
        guard !written.isEmpty else {
            return headingAndBefore + emptyLines + joined(content, after, spacing: .emptyLine, lineBreak: lineBreak)
        }
        if atStart { return headingAndBefore + emptyLines + joined(content, written + after, spacing: spacing, lineBreak: lineBreak) }
        let trailingBreaks = written.reversed().prefix(while: NoteLineBreaks.isLineBreak).count
        let addedTo = joined(String(written.dropLast(trailingBreaks)), content, spacing: spacing, lineBreak: lineBreak)
        return headingAndBefore + emptyLines + addedTo + written.suffix(trailingBreaks) + after
    }

    /// The text of the section `heading` starts, without the heading, found as a link to the heading finds it.
    private static func section(under heading: String, in text: String) -> NSRange? {
        let source = text as NSString, bodyStart = FrontmatterLocator.length(in: source)
        let body = source.substring(from: bodyStart)
        let anchor = NotePreviewDocument.anchor(forHeading: heading)
        guard let section = NotePreviewDocument.locatedSectionIfPresent(of: body, headingAnchor: anchor) else { return nil }
        let start = bodyStart + section.location
        // The line break before the next heading ends the section.
        let end = min(start + section.text.utf16.count + 1, source.length)
        let headingLine = source.lineRange(for: NSRange(location: start, length: 0))
        var headingEnd = NSMaxRange(headingLine)
        if MarkdownHeadingSyntax.level(of: source.substring(with: headingLine).trimmingCharacters(in: .newlines)) == nil, headingEnd < source.length {
            headingEnd = NSMaxRange(source.lineRange(for: NSRange(location: headingEnd, length: 0))) // The line of `=` or `-` under it.
        }
        return NSRange(location: headingEnd, length: max(end - headingEnd, 0))
    }

    /// `first` and `second` as far apart as `spacing` asks, counting the line breaks they have where they meet.
    private static func joined(_ first: String, _ second: String, spacing: TextSpacing, lineBreak: String) -> String {
        guard !first.isEmpty, !second.isEmpty else { return first + second }
        let missingBreaks = switch spacing {
        case .none: 0
        case .newLine: NoteLineBreaks.endsWithLineBreak(first) ? 0 : 1
        case .emptyLine:
            max(2 - first.reversed().prefix(while: NoteLineBreaks.isLineBreak).count - second.prefix(while: NoteLineBreaks.isLineBreak).count, 0)
        }
        return first + String(repeating: lineBreak, count: missingBreaks) + second
    }
}
