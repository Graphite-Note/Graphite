/**
 * File: FootnotesInParsedText.swift
 * ---------------------------------
 * Layer: Core
 * Description: Writes a note's footnotes so that the Markdown parser, which knows none, reads the text of each as text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

extension Footnotes {
    /// `text` for the Markdown parser, as long as before in characters and in bytes, so every place in it is a place in `text`.
    ///
    /// CommonMark has no footnotes. `[^1]: [Paper](Paper.pdf)` was the definition of a link named `^1` to it, and a footnote's
    /// second paragraph, indented under the first, was code: neither held a link, so a renamed note was not renamed there.
    /// Here the first loses its colon and the second is the text of a list item.
    static func textForParser(_ text: String) -> String {
        guard text.contains("[^") else { return text }
        let definitions = parse(text).definitions
        guard !definitions.isEmpty else { return text }
        let source = text as NSString
        let written = NSMutableString(string: text)
        for definition in definitions {
            let colon = source.range(of: "]:", options: .literal, range: definition.range)
            guard colon.location != NSNotFound else { continue }
            written.replaceCharacters(in: NSRange(location: colon.location + 1, length: 1), with: ";")
            separateFirstParagraph(of: definition.range, fromLineUnderItIn: source, in: written)
            takeOffIndentation(ofParagraphsAfterTheFirstIn: definition.range, of: source, in: written)
        }
        var textForParser = written as String
        textForParser.makeContiguousUTF8()
        return textForParser
    }

    /// A divider right under a footnote underlined its text, which made the footnote a heading, and the title of a note with no
    /// other. It becomes a divider written with `*`, which underlines nothing.
    private static func separateFirstParagraph(of range: NSRange, fromLineUnderItIn source: NSString, in written: NSMutableString) {
        var lineStart = NSMaxRange(source.lineRange(for: NSRange(location: range.location, length: 0)))
        while lineStart < source.length, lineStart <= NSMaxRange(range) {
            let line = source.lineRange(for: NSRange(location: lineStart, length: 0))
            lineStart = NSMaxRange(line)
            let lineText = source.substring(with: line)
            guard let underline = lineText.first(where: { character in !character.isWhitespace }) else { return }
            guard underline == "-" || underline == "=", lineText.allSatisfy({ character in character == underline || character.isWhitespace }) else { continue }
            written.replaceOccurrences(of: String(underline), with: "*", options: .literal, range: line)
            return
        }
    }

    private static func takeOffIndentation(ofParagraphsAfterTheFirstIn range: NSRange, of source: NSString, in written: NSMutableString) {
        var lineStart = range.location
        var isAfterBlankLine = false, hasBlankLine = false
        while lineStart < NSMaxRange(range) {
            let line = source.lineRange(for: NSRange(location: lineStart, length: 0))
            lineStart = NSMaxRange(line)
            let lineText = source.substring(with: line)
            guard lineText.contains(where: { character in !character.isWhitespace }) else {
                (isAfterBlankLine, hasBlankLine) = (true, true)
                continue
            }
            defer { isAfterBlankLine = false }
            guard hasBlankLine else { continue }
            if let tab = lineText.prefix(3).firstIndex(of: "\t"), lineText[..<tab].allSatisfy({ character in character == " " }) {
                let tabLocation = line.location + lineText.utf16.distance(from: lineText.startIndex, to: tab)
                written.replaceCharacters(in: NSRange(location: tabLocation, length: 1), with: " ")
            } else if isAfterBlankLine, lineText.hasPrefix("    ") || lineText.hasPrefix("   \t") {
                // What follows is indented as far as this item's text, and so is in it.
                written.replaceCharacters(in: NSRange(location: line.location, length: 1), with: "-")
                return
            }
        }
    }
}
