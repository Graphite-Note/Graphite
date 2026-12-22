import Foundation

/// CommonMark code fences, read one line at a time: a run of three or more backticks or
/// tildes opens one, and only a line of the same character, at least as long, closes it.
/// Which lines a fence holds is the caller's walk (`CodeFenceTracker`, `ListItemContainers`).
public enum MarkdownFenceSyntax {
    /// The fence that `trimmedLine` opens, and the info text after it, or nil.
    public static func opening(_ trimmedLine: String) -> (fence: String, info: String)? {
        guard let fenceCharacter = trimmedLine.first, fenceCharacter == "`" || fenceCharacter == "~" else { return nil }
        let fence = String(trimmedLine.prefix { character in character == fenceCharacter })
        guard fence.count >= 3 else { return nil }
        let info = trimmedLine.dropFirst(fence.count).trimmingCharacters(in: .whitespaces)
        // A backtick fence's info text cannot contain a backtick.
        guard fenceCharacter == "~" || !info.contains("`") else { return nil }
        return (fence, info)
    }

    /// The fence that opens the list item `line` starts, right after its marker (```` - ```js ````), and the info text
    /// after it, or nil. Its closing fence is on a line of its own under the item's text.
    public static func openingAfterListMarker(_ line: String) -> (fence: String, info: String)? {
        openingAfterListMarker(line, startingWith: ListItemContainers.LineStart(of: line))
    }

    static func openingAfterListMarker(_ line: some StringProtocol, startingWith lineStart: ListItemContainers.LineStart) -> (fence: String, info: String)? {
        guard lineStart.mayOpenFenceAfterMarker else { return nil }
        // No marker holds a backtick or tilde, so the first one starts the fence.
        return opening(line.drop { character in character != "`" && character != "~" }.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func closes(_ fence: String, _ trimmedLine: String) -> Bool {
        guard let fenceCharacter = fence.first else { return false }
        return trimmedLine.count >= fence.count && trimmedLine.allSatisfy { character in character == fenceCharacter }
    }

    /// Whether `line`, as written, closes `fence`, whose container's content starts at `containerColumn`. Indented further
    /// than a fence may be, it is a line of the code, such as an example of a fence in a list item.
    static func closes(_ fence: String, untrimmedLine line: String, containerColumn: Int) -> Bool {
        closes(fence, line.trimmingCharacters(in: .whitespacesAndNewlines))
            && ListItemContainers.leadingColumns(of: line) <= containerColumn + maximumIndentation
    }

    /// The part of `line` a quoted fence's indentation is counted in: after the `quoteDepth` quote markers before it.
    static func text(of line: String, afterQuoteMarkers quoteDepth: Int) -> Substring {
        guard quoteDepth > 0 else { return Substring(line) }
        let quotedLine = line.drop { character in character == " " || character == "\t" }
        return MarkdownQuoteSyntax.markersRemoved(from: quotedLine, maximumDepth: quoteDepth).content
    }

    /// The content column of the container of the fence opened on `line`, which starts at `lineStart` in `text`: the list
    /// item the line starts or belongs to, or column 0. In a quote, whose list items are not followed, it is where the
    /// fence itself starts.
    static func containerColumn(ofFenceOn line: String, startingAt lineStart: Int, quoteDepth: Int, in text: NSString) -> Int {
        let fenceStart = ListItemContainers.LineStart(of: self.text(of: line, afterQuoteMarkers: quoteDepth))
        if fenceStart.fenceCharacter == nil, let contentColumn = fenceStart.listItemContentColumn { return contentColumn }
        return quoteDepth > 0 ? fenceStart.indentation : ListItemContainers.containerColumn(ofLineAt: lineStart, in: text)
    }

    /// Columns a fence may be indented past the content column of its container: the
    /// list item holding it, or column 0 outside lists. Indented further, a fence line
    /// is indented code or paragraph text.
    public static let maximumIndentation = 3

    /// The language of a fenced code block as Obsidian gives it to code block processors:
    /// the first word of the fence's info text, so ```` ```dataview table ```` is `dataview`.
    public static func language(ofInfo info: String) -> String {
        String(info.prefix { character in !character.isWhitespace })
    }
}
