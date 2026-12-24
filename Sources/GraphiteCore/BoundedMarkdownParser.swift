import Foundation
import Markdown

/// The only way into swift-markdown's parser. Text nested deeper than
/// `MarkdownNesting.maximumContainerDepth` never reaches it, because the parser's recursion
/// would exhaust the thread's stack (see `MarkdownNesting`).
enum BoundedMarkdownParser {
    /// The parsed document, or nil when the text is nested too deeply to parse safely.
    static func document(parsing text: String) -> Document? {
        MarkdownNesting.exceedsSafeDepth(text) ? nil : Document(parsing: text)
    }

    /// The parsed document of text whose lines, split at line feeds, are found by the document's line numbers. Nil also when a
    /// carriage return stands alone in it: the parser counts a line there, and every line number after it would be another line's.
    static func document(parsingLinesOf text: String) -> Document? {
        var previousIsCarriageReturn = false
        for byte in text.utf8 {
            if previousIsCarriageReturn, byte != UInt8(ascii: "\n") { return nil }
            previousIsCarriageReturn = byte == UInt8(ascii: "\r")
        }
        return document(parsing: text)
    }
}
