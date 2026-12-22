/**
 * File: PastedHTMLAsPlainText.swift
 * ---------------------------------
 * Layer: Core
 * Description: When the plain text of a copy is pasted although it has HTML beside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

extension HTMLToMarkdown {
    /// Whether the plain text beside this HTML is what was copied, and the HTML only a picture of it:
    /// - Obsidian's editor copies the Markdown as text and marks the HTML it adds for other apps. Converting that HTML
    ///   lost callouts, comments and properties.
    /// - Cells copied from a table in Graphite are the Markdown table; their HTML has no alignments.
    /// - A code editor such as Visual Studio Code copies a coloured picture of the code, one `div` for each line, whose
    ///   spaces count (`white-space: pre`). Converting it lost the indentation, which is part of the code in Python and YAML.
    ///   A page with a link, a list, a table or a picture in it is more than its plain text, whatever its spaces count for.
    public static func isPictureOfItsPlainText(_ html: String) -> Bool {
        html.contains("<!-- obsidian -->") || html.contains(graphiteMark)
            || (firstElementKeepsItsSpaces(html) && html.range(of: elementBesideColoredCode, options: [.regularExpression, .caseInsensitive]) == nil)
    }

    /// The start of any element other than those a code editor colours its lines with.
    private static let elementBesideColoredCode = #"<(?!(?:div|span|br|meta|html|head|body)\b)[a-z]"#

    /// Marks HTML that Graphite's editor adds beside copied Markdown.
    static let graphiteMark = "<!-- graphite -->"

    /// Whether the first element that shows something, past `<meta>`, `<html>` and `<body>`, keeps its spaces by its style.
    /// A `pre` element is not meant: it becomes a code block. The last of several `white-space` counts, as in a browser: Google
    /// Docs writes `white-space:pre;white-space:pre-wrap;` on ordinary text.
    private static func firstElementKeepsItsSpaces(_ html: String) -> Bool {
        // Past the start lies the page itself; a copied page's own styles can come first and are long.
        let start = html.prefix(20_000)
        guard let tag = start.range(of: #"<(?!meta\b|html\b|head\b|body\b|pre\b)[a-zA-Z][^>]*>"#, options: .regularExpression) else { return false }
        let whiteSpace = start[tag].lowercased().components(separatedBy: "white-space:").dropFirst().last
        return whiteSpace?.trimmingCharacters(in: .whitespaces).prefix { character in character.isLetter || character == "-" } == "pre"
    }
}

extension MarkdownEditing {
    /// Whether text pasted at this place is to stay as it was copied: in fenced code and in the note's properties, Markdown's
    /// marks would become part of the code or the values.
    public static func keepsPastedTextAsCopied(at location: Int, in text: NSString) -> Bool {
        let place = min(max(location, 0), text.length)
        let line = text.lineRange(for: NSRange(location: place, length: 0))
        guard let quoteDepth = codeQuoteDepth(lineStart: line.location, in: text) else { return false }
        // The line that opens the code or the properties is not inside them yet, and what follows the marks of the line that
        // closes them no longer is: a page pasted over a whole note with properties, or below the last of them, is no value.
        let propertiesLength = FrontmatterLocator.length(in: text)
        if line.location < propertiesLength {
            return line.location > 0 && (place == line.location || NSMaxRange(line) < propertiesLength)
        }
        let content = MarkdownQuoteSyntax.markersAndTrimmedContent(of: text.substring(with: line), maximumDepth: quoteDepth).content
        let isFence = content.hasPrefix("```") || content.hasPrefix("~~~")
        return place == line.location || !isFence || codeQuoteDepth(lineStart: NSMaxRange(line), in: text) != nil
    }
}
