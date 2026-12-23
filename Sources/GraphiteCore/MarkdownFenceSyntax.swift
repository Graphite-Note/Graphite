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

    /// Whether `line`, as written, closes `fence`, whose container's content starts at `containerColumn` and which is behind
    /// `quoteDepth` quote markers. Indented further than a fence may be, it is a line of the code, such as an example of a
    /// fence in a list item.
    static func closes(_ fence: String, untrimmedLine line: String, quoteDepth: Int = 0, containerColumn: Int) -> Bool {
        closes(fence, MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: quoteDepth).content)
            && MarkdownQuoteSyntax.indentation(of: line, afterMarkers: quoteDepth) <= containerColumn + maximumIndentation
    }

    /// The content column of the container of the fence opened on `line`, which starts at `lineStart` in `text`: the list
    /// item the line starts or belongs to, or column 0. In a quote it is counted after the `quoteDepth` markers.
    static func containerColumn(ofFenceOn line: String, startingAt lineStart: Int, quoteDepth: Int, in text: NSString) -> Int {
        if let fenceStart = ListItemContainers.LineStart(of: line, afterQuoteMarkers: quoteDepth), fenceStart.fenceCharacter == nil,
           let contentColumn = fenceStart.listItemContentColumn { return contentColumn }
        return ListItemContainers.containerColumn(ofLineAt: lineStart, quoteDepth: quoteDepth, in: text)
    }

    /// The content column of the list item holding the fence on the line that starts at `lineStart`, 0 outside lists; nil
    /// when the line is indented too far in it to be a fence.
    public static func containerColumn(ofFenceOnLineAt lineStart: Int, in text: NSString) -> Int? {
        let line = text.substring(with: text.lineRange(for: NSRange(location: lineStart, length: 0)))
        let quoteDepth = MarkdownQuoteSyntax.markersRemoved(from: line).depth
        guard ListItemContainers.allowsFence(on: line, startingAt: lineStart, quoteDepth: quoteDepth, in: text) else { return nil }
        return containerColumn(ofFenceOn: line, startingAt: lineStart, quoteDepth: quoteDepth, in: text)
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
