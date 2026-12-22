/**
 * File: MarkdownPropertyIndentation.swift
 * ---------------------------------------
 * Layer: Core
 * Description: Keeps tabs out of the indentation of a note's properties, where YAML does not allow them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

extension MarkdownEditing {
    /// One level of indentation in the properties, as Obsidian writes their lists. One tab there makes the YAML invalid, and
    /// none of the note's properties is read any more.
    static let propertyIndentUnit = "  "

    /// Whether the line at `location` is one of the note's properties, the lines around them included.
    static func isInProperties(_ location: Int, of text: NSString) -> Bool {
        let lineStart = text.lineRange(for: NSRange(location: location, length: 0)).location
        let length = FrontmatterLocator.length(in: text)
        return lineStart < length || (length == 0 && isInPropertiesBeingWritten(lineStart, of: text))
    }

    /// Whether the line at `lineStart` goes on with properties whose closing line is not written yet: under a first line of
    /// dashes and a `name:`, with no empty line between.
    private static func isInPropertiesBeingWritten(_ lineStart: Int, of text: NSString) -> Bool {
        guard lineStart > 0, text.hasPrefix("---"), BlockHandleEditing.line(at: 0, in: text) == "---" else { return false }
        let firstPropertyStart = NSMaxRange(text.lineRange(for: NSRange(location: 0, length: 0)))
        guard firstPropertyStart < lineStart else { return false }
        let firstProperty = BlockHandleEditing.line(at: firstPropertyStart, in: text)
        guard firstProperty.range(of: #"^[^\s#>|-][^:]*:(?:\s|$)"#, options: .regularExpression) != nil else { return false }
        var location = firstPropertyStart
        while location < lineStart {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            if text.substring(with: lineRange).allSatisfy(\.isWhitespace) { return false }
            location = NSMaxRange(lineRange)
        }
        return true
    }

    /// The line that opens or closes the properties, which indented would no longer do so.
    static func isPropertyBoundary(_ line: String) -> Bool {
        line.hasPrefix("---") || line.hasPrefix("...")
    }

    /// Text typed or pasted between the lines around the properties, with two spaces for each tab of a line's indentation, and
    /// for a typed Tab. Nil where nothing is to be changed. Tabs further on in a pasted line are its text and stay.
    public static func writingTabsAsSpacesInProperties(replacing range: NSRange, with replacement: String, in text: NSString) -> MarkdownTextEdit? {
        guard replacement.contains("\t"), range.location >= 0, NSMaxRange(range) <= text.length, isInProperties(range.location, of: text) else { return nil }
        let lineStart = text.lineRange(for: NSRange(location: range.location, length: 0)).location
        guard lineStart > 0 else { return nil }
        let textBefore = text.substring(with: NSRange(location: lineStart, length: range.location - lineStart))
        // Behind the dashes that close the properties is no place of theirs.
        guard !isPropertyBoundary(textBefore) else { return nil }
        var isInIndentation = textBefore.allSatisfy { character in character == " " || character == "\t" }
        var written = replacement == "\t" ? propertyIndentUnit : ""
        if written.isEmpty {
            for character in replacement {
                written += character == "\t" && isInIndentation ? propertyIndentUnit : String(character)
                isInIndentation = character.isNewline || (isInIndentation && (character == " " || character == "\t"))
            }
        }
        guard written != replacement else { return nil }
        return MarkdownTextEdit(range: range, replacement: written, selectionAfter: NSRange(location: range.location + written.utf16.count, length: 0))
    }
}
