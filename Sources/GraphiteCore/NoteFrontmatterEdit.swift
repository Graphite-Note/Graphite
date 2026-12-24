/**
 * File: NoteFrontmatterEdit.swift
 * -------------------------------
 * Layer: Core
 * Description: Changes to a note's properties as one edit of its text: only the frontmatter is replaced, so the
 *              editor applies the change as one step that can be undone, and the text after it is left as it is.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

public enum NoteFrontmatterEdit {
    /// The edit that writes `value` into the property `key`, added when the note has none, or removes the property when
    /// `value` is nil. Throws when the frontmatter is not YAML Graphite can rewrite without changing other properties
    /// (`BasePropertyEditing`); nil when the note already says so.
    public static func settingProperty(_ key: String, to value: PropertyValue?, in noteText: String, selection: NSRange,
                                       declaredTypes: [String: PropertyType] = [:]) throws -> MarkdownTextEdit? {
        let editedText = try BasePropertyEditing.settingProperty(key, to: value, in: noteText, declaredTypes: declaredTypes)
        return edit(from: noteText, to: editedText, selection: selection)
    }

    /// The edit that gives the note exactly `properties`, in their order, as the Properties panel commits them. The
    /// properties must have been parsed with `declaredTypes`, so unchanged values keep their exact YAML; nil when the
    /// note already has them.
    public static func replacingProperties(with properties: [NoteProperty], in noteText: String, selection: NSRange,
                                           declaredTypes: [String: PropertyType] = [:]) -> MarkdownTextEdit? {
        let editedText = NoteProperties.replacingFrontmatter(in: noteText, with: properties, declaredTypes: declaredTypes)
        return edit(from: noteText, to: editedText, selection: selection)
    }

    /// The edit that renames the property `key` where it is written, keeping its place, its value's YAML and the
    /// comments around it. Nil when the new name is empty or taken, or when the key is not written at the start of a
    /// line of a block mapping, where a rename could not be checked.
    public static func renamingProperty(_ key: String, to newName: String, in noteText: String, selection: NSRange) -> MarkdownTextEdit? {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = noteText as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        guard !trimmedName.isEmpty, trimmedName != key, frontmatterLength > 0,
              let properties = parsedProperties(inFrontmatter: source.substring(to: frontmatterLength)),
              properties.contains(where: { property in property.key == key }),
              !properties.contains(where: { property in property.key != key && property.key.caseInsensitiveCompare(trimmedName) == .orderedSame })
        else { return nil }
        let frontmatter = source.substring(to: frontmatterLength) as NSString
        var lineStart = 0
        while lineStart < frontmatter.length {
            let lineRange = frontmatter.lineRange(for: NSRange(location: lineStart, length: 0))
            let line = frontmatter.substring(with: lineRange)
            if let keyLength = writtenKeyLength(of: key, atStartOf: line) {
                let renamedFrontmatter = frontmatter.replacingCharacters(in: NSRange(location: lineRange.location, length: keyLength),
                                                                         with: NoteProperties.quotedIfNeeded(trimmedName))
                let expectedKeys = properties.map { property in property.key == key ? trimmedName : property.key }
                guard parsedProperties(inFrontmatter: renamedFrontmatter)?.map(\.key) == expectedKeys else { return nil }
                return edit(from: noteText, to: renamedFrontmatter + source.substring(from: frontmatterLength), selection: selection)
            }
            lineStart = NSMaxRange(lineRange)
        }
        return nil
    }

    /// The length of `key` as written at the start of `line` (plain, or in quotes, where `'it''s'` is `it's`) when a colon
    /// follows it, so the line is that property's.
    static func writtenKeyLength(of key: String, atStartOf line: String) -> Int? {
        if line.hasPrefix("\"") || line.hasPrefix("'") { return PropertyRenaming.writtenKeyRange(of: key, inLine: line)?.length }
        guard line.hasPrefix(key) else { return nil }
        let rest = line.dropFirst(key.count).drop { character in character == " " || character == "\t" }
        return rest.hasPrefix(":") ? (key as NSString).length : nil
    }

    static func parsedProperties(inFrontmatter frontmatter: String) -> [NoteProperty]? {
        guard let yaml = try? MarkdownSemantics.parse(frontmatter).frontmatter else { return nil } // Unreadable YAML is not renamed.
        return NoteProperties.parse(yaml)
    }

    /// The edit that starts an empty frontmatter (`---` twice) at the top of a note without one, for the Properties
    /// panel to add the first property to; the selection moves with the text. Nil when the note has a frontmatter.
    public static func emptyFrontmatter(in noteText: String, selection: NSRange) -> MarkdownTextEdit? {
        guard FrontmatterLocator.length(in: noteText as NSString) == 0 else { return nil }
        let lineEnding = noteText.contains("\r\n") ? "\r\n" : "\n"
        let frontmatter = "---" + lineEnding + "---" + lineEnding
        let insertedLength = (frontmatter as NSString).length
        return MarkdownTextEdit(range: NSRange(location: 0, length: 0), replacement: frontmatter,
                                selectionAfter: NSRange(location: selection.location + insertedLength, length: selection.length))
    }

    /// The edit that opens an empty line at the end of the note's frontmatter, before its closing `---`, with the
    /// cursor on it, adding an empty frontmatter to a note without one: where a property is typed as `name: value`.
    public static func newPropertyLine(in noteText: String) -> MarkdownTextEdit {
        let source = noteText as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        let frontmatter = source.substring(to: frontmatterLength)
        let lineEnding = frontmatter.contains("\r\n") || (frontmatterLength == 0 && noteText.contains("\r\n")) ? "\r\n" : "\n"
        guard frontmatterLength > 0 else {
            let opening = "---" + lineEnding
            return MarkdownTextEdit(range: NSRange(location: 0, length: 0), replacement: opening + lineEnding + "---" + lineEnding,
                                    selectionAfter: NSRange(location: (opening as NSString).length, length: 0))
        }
        // The closing line starts after the last line break before it.
        let withoutFinalBreak = (frontmatter as NSString).length - (frontmatter.hasSuffix("\r\n") ? 2 : frontmatter.hasSuffix("\n") ? 1 : 0)
        let lastBreak = (frontmatter as NSString).range(of: "\n", options: .backwards, range: NSRange(location: 0, length: withoutFinalBreak))
        let closingLineStart = lastBreak.location == NSNotFound ? withoutFinalBreak : NSMaxRange(lastBreak)
        return MarkdownTextEdit(range: NSRange(location: closingLineStart, length: 0), replacement: lineEnding,
                                selectionAfter: NSRange(location: closingLineStart, length: 0))
    }

    /// The edit that turns `noteText` into `editedText`, the same note with another frontmatter: the frontmatter is
    /// replaced and the selection moves with the text after it. A selection inside the old frontmatter goes to the
    /// start of the text after the new one. Nil when nothing changed; the whole text is replaced when the text after
    /// the frontmatter changed too, which a frontmatter edit never does.
    public static func edit(from noteText: String, to editedText: String, selection: NSRange) -> MarkdownTextEdit? {
        guard editedText != noteText else { return nil }
        let originalText = noteText as NSString
        let changedText = editedText as NSString
        let originalFrontmatterLength = FrontmatterLocator.length(in: originalText)
        let editedFrontmatterLength = FrontmatterLocator.length(in: changedText)
        guard originalText.substring(from: originalFrontmatterLength) == changedText.substring(from: editedFrontmatterLength) else {
            return MarkdownTextEdit(range: NSRange(location: 0, length: originalText.length), replacement: editedText,
                                    selectionAfter: NSRange(location: editedFrontmatterLength, length: 0))
        }
        let replacement = changedText.substring(to: editedFrontmatterLength)
        let shift = editedFrontmatterLength - originalFrontmatterLength
        let selectionAfter = selection.location >= originalFrontmatterLength
            ? NSRange(location: selection.location + shift, length: selection.length)
            : NSRange(location: editedFrontmatterLength, length: 0)
        return MarkdownTextEdit(range: NSRange(location: 0, length: originalFrontmatterLength), replacement: replacement, selectionAfter: selectionAfter)
    }
}
