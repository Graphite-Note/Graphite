/**
 * File: HeadingLinkFormulas.swift
 * -------------------------------
 * Layer: Core
 * Description: The formulas in the heading a Wikilink names, `[[#Integers ($\mathbb{Z}$)]]`: the link shows the heading's text, so its
 *              formulas are drawn as they are in the heading. A note's name and an alias stay as written, as in Obsidian.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

package enum HeadingLinkFormulas {
    /// The formulas in a heading's text, both `$` included, left to right.
    package static func ranges(inHeading headingText: String) -> [NSRange] {
        guard headingText.contains("$") else { return [] }
        return MarkdownInlineMathSyntax.formulas(in: headingText, range: NSRange(location: 0, length: (headingText as NSString).length)).map(\.range)
    }

    /// The formulas a Wikilink shows, in the positions of `line`: those of each heading of its target, none with an alias.
    /// - Parameter contentRange: What is between the link's brackets.
    static func ranges(inLinkContent contentRange: NSRange, of line: NSString) -> [NSRange] {
        guard line.range(of: "|", options: .literal, range: contentRange).location == NSNotFound else { return [] }
        var ranges: [NSRange] = []
        var partStart = contentRange.location
        var isNoteName = true
        for part in line.substring(with: contentRange).components(separatedBy: "#") {
            if !isNoteName { ranges += self.ranges(inHeading: part).map { range in NSRange(location: partStart + range.location, length: range.length) } }
            isNoteName = false
            partStart += part.utf16.count + 1
        }
        return ranges
    }
}
