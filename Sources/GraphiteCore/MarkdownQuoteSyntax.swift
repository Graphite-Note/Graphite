/**
 * File: MarkdownQuoteSyntax.swift
 * -------------------------------
 * Layer: Core
 * Description: Block quote markers, callout headers and where a callout's body ends.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */

import Foundation

/// Block quote markers and callout headers, read one line at a time.
public enum MarkdownQuoteSyntax {
    private static let calloutHeaderPattern = MarkdownQuoteSyntaxPattern.calloutHeader.compiled()

    /// The line after up to `maximumDepth` `>` quote markers, as CommonMark reads them: each
    /// with up to three spaces before it and one optional space or tab after it. Returns how
    /// many there were and the rest of the line as written.
    public static func markersRemoved(from line: String, maximumDepth: Int = .max) -> (depth: Int, content: String) {
        let (depth, content) = markersRemoved(from: Substring(line), maximumDepth: maximumDepth)
        return (depth, String(content))
    }

    /// `markersRemoved(from:maximumDepth:)` without copying the line, for walks that read
    /// every line of a note.
    static func markersRemoved(from line: Substring, maximumDepth: Int = .max) -> (depth: Int, content: Substring) {
        // Most lines start with neither a space nor a marker.
        guard let firstByte = line.utf8.first, firstByte == UInt8(ascii: " ") || firstByte == UInt8(ascii: ">") else { return (0, line) }
        var remaining = line
        var depth = 0
        while depth < maximumDepth {
            let indentation = remaining.prefix { character in character == " " }
            guard indentation.count <= 3, remaining.dropFirst(indentation.count).first == ">" else { break }
            remaining = remaining.dropFirst(indentation.count + 1)
            if remaining.first == " " || remaining.first == "\t" { remaining = remaining.dropFirst() }
            depth += 1
        }
        return (depth, remaining)
    }

    /// The columns the text after the first `depth` quote markers of `line` is indented by. The space after a marker is the
    /// marker's own, and a tab there is one of its columns: tabs advance to the next multiple of four counted from the start
    /// of the line, so the text of `> <tab>text` is indented by two columns, not four.
    static func indentation(of line: some StringProtocol, afterMarkers depth: Int) -> Int {
        var column = 0, contentColumn = 0, markersLeft = depth
        for byte in line.utf8 {
            if byte == UInt8(ascii: " ") {
                column += 1
            } else if byte == UInt8(ascii: "\t") {
                column += 4 - column % 4
            } else if byte == UInt8(ascii: ">"), markersLeft > 0 {
                markersLeft -= 1
                column += 1
                contentColumn = column + 1
            } else {
                break
            }
        }
        return max(column - contentColumn, 0)
    }

    /// How many quote markers the line of `text` that holds `location` starts with, before `location`.
    static func leadingMarkerCount(before location: Int, in text: NSString) -> Int {
        let lineStart = text.lineRange(for: NSRange(location: location, length: 0)).location
        return markersAndTrimmedContent(of: text.substring(with: NSRange(location: lineStart, length: location - lineStart)), maximumDepth: .max).depth
    }

    /// Up to `maximumDepth` leading quote markers and the trimmed text after them, as the
    /// editor's block walk reads a line for fences and `$$`: the line is trimmed first, so
    /// a marker may follow any indentation, and every space and tab after a marker is skipped.
    static func markersAndTrimmedContent(of line: String, maximumDepth: Int) -> (depth: Int, content: String) {
        var remainder = Substring(line.trimmingCharacters(in: .whitespacesAndNewlines))
        var depth = 0
        while depth < maximumDepth && remainder.hasPrefix(">") {
            remainder = remainder.dropFirst().drop { character in character == " " || character == "\t" }
            depth += 1
        }
        return (depth, String(remainder))
    }

    /// The callout that `line` opens (`> [!type]` with optional `|metadata`, an optional `-` or
    /// `+` and a title): its type lowercased, its title (the type, capitalized, when none is
    /// written), whether it starts folded and its metadata (empty when none is written). As any
    /// block, a callout may be indented up to three columns past the content of the list item
    /// that holds it (`containerColumn`, 0 outside lists).
    static func calloutHeader(in line: String, containerColumn: Int = 0) -> (type: String, title: String, folding: CalloutFolding, metadata: String)? {
        guard ListItemContainers.leadingColumns(of: line) <= containerColumn + 3,
              let match = calloutHeaderPattern.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { return nil }
        let source = line as NSString
        let type = calloutType(written: source.substring(with: match.range(at: 1)))
        let metadataRange = match.range(at: 2)
        let metadata = metadataRange.location == NSNotFound ? "" : source.substring(with: metadataRange).trimmingCharacters(in: .whitespaces)
        let foldMarker = source.substring(with: match.range(at: 3))
        let writtenTitle = source.substring(with: match.range(at: 4))
        let title = writtenTitle.isEmpty ? titleOfUntitledCallout(ofType: type) : writtenTitle
        return (type, title, foldMarker == "-" ? .collapsed : foldMarker == "+" ? .expanded : .notFoldable, metadata)
    }

    /// A callout's type as Obsidian names it: any words, in lower case and joined by hyphens (`[!My type]` is `my-type`).
    static func calloutType(written: String) -> String {
        written.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: "-")
    }

    /// The title of a callout written without one: its type's words, the first letter a capital.
    static func titleOfUntitledCallout(ofType type: String) -> String {
        type.prefix(1).uppercased() + type.dropFirst().replacingOccurrences(of: "-", with: " ")
    }

    /// Whether `line` opens a callout, without reading its type and title.
    static func isCalloutHeader(_ line: String, containerColumn: Int = 0) -> Bool {
        ListItemContainers.leadingColumns(of: line) <= containerColumn + 3
            && calloutHeaderPattern.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil
    }

    /// A line of a callout's body without its quote marker (and the one space after it), and
    /// how many UTF-16 units that took. A line without a marker is a lazy continuation of
    /// the paragraph above it, which is the callout's text as written.
    static func calloutBodyLine(_ line: String, containerColumn: Int = 0) -> (content: String, markerLength: Int) {
        guard ListItemContainers.leadingColumns(of: line) <= containerColumn + 3 else { return (line, 0) }
        var remaining = Substring(line)
        var markerLength = 0
        let indentation = remaining.prefix { character in character == " " || character == "\t" }
        remaining = remaining.dropFirst(indentation.count)
        guard remaining.first == ">" else { return (line, 0) }
        remaining = remaining.dropFirst()
        markerLength = indentation.utf16.count + 1
        if remaining.first == " " { remaining = remaining.dropFirst(); markerLength += 1 }
        return (String(remaining), markerLength)
    }

    /// How many lines under the callout header at `headerIndex` are its body: the lines
    /// that carry a quote marker, and a line without one that continues the paragraph above
    /// it, as Markdown continues a quote (`> text` over `more text`). Blank lines, fences,
    /// headings, lists and other blocks end the body. Reading view and Live Preview both
    /// find a callout's end here.
    static func calloutBodyLineCount(afterHeaderAt headerIndex: Int, lineCount: Int, containerColumn: Int = 0, line lineAt: (Int) -> String) -> Int {
        calloutBody(afterHeaderAt: headerIndex, lineCount: lineCount, containerColumn: containerColumn, line: lineAt).count
    }

    /// Those lines, each as `calloutBodyLine` gives it. A fence indented by a tab after its marker (`> <tab>```` ` is less
    /// than four columns from the marker, but would be four without it: the lines of such a fence come without that tab.
    static func calloutBody(afterHeaderAt headerIndex: Int, lineCount: Int, containerColumn: Int = 0,
                            line lineAt: (Int) -> String) -> [(content: String, markerLength: Int)] {
        var fenceTracker = CodeFenceTracker()
        /// The columns such a fence is indented by, while it is open.
        var tabFenceIndentation: Int?
        var isInsideDisplayMath = false
        var previousLineIsParagraphText = false
        var bodyLines: [(content: String, markerLength: Int)] = []
        while headerIndex + 1 + bodyLines.count < lineCount {
            let line = lineAt(headerIndex + 1 + bodyLines.count)
            var body = calloutBodyLine(line, containerColumn: containerColumn)
            if body.markerLength == 0 {
                guard previousLineIsParagraphText, NoteBlocks.continuesTextLazily(line) else { break }
                bodyLines.append(body)
                continue
            }
            if tabFenceIndentation == nil, !fenceTracker.isInsideFence, body.content.utf8.contains(UInt8(ascii: "\t")) {
                var trackerWithoutTab = fenceTracker, trackerWithTab = fenceTracker
                let unindented = bodyLine(body, of: line, without: 3)
                if !trackerWithTab.isCodeLine(untrimmedLine: body.content), trackerWithoutTab.isCodeLine(untrimmedLine: unindented.content) {
                    tabFenceIndentation = indentation(of: line, afterMarkers: 1)
                }
            }
            if let tabFenceIndentation { body = bodyLine(body, of: line, without: tabFenceIndentation) }
            let isFencedCode = fenceTracker.isCodeLine(untrimmedLine: body.content)
            if !fenceTracker.isInsideFence { tabFenceIndentation = nil }
            let trimmedContent = body.content.trimmingCharacters(in: .whitespaces)
            if trimmedContent.hasPrefix("$$") && !(trimmedContent.count > 2 && trimmedContent.hasSuffix("$$")) { isInsideDisplayMath.toggle() }
            previousLineIsParagraphText = !isFencedCode && !isInsideDisplayMath && !trimmedContent.isEmpty && !trimmedContent.hasPrefix("$$")
                && !trimmedContent.hasPrefix("|") && MarkdownHeadingSyntax.level(of: body.content) == nil && !MarkdownListSyntax.isThematicBreak(body.content)
            bodyLines.append(body)
        }
        return bodyLines
    }

    /// A callout's body line without up to `columns` of the indentation after its marker, tabs counted from the start of `line`.
    private static func bodyLine(_ body: (content: String, markerLength: Int), of line: String, without columns: Int) -> (content: String, markerLength: Int) {
        let marker = line.prefix { character in character != ">" }
        var column = ListItemContainers.leadingColumns(of: marker) + 1
        let lastColumn = column + 1 + columns
        var content = line.dropFirst(marker.count + 1)
        while let character = content.first, character == " " || character == "\t" {
            let nextColumn = character == "\t" ? column + 4 - column % 4 : column + 1
            guard nextColumn <= lastColumn else { break }
            column = nextColumn
            content = content.dropFirst()
        }
        return (String(content), line.utf16.count - content.utf16.count)
    }
}

/// The constant patterns of `MarkdownQuoteSyntax`; `StaticPatternTests` compiles every case.
enum MarkdownQuoteSyntaxPattern: String, StaticPatternSet {
    /// `> [!type|metadata]+ Title`: Obsidian keeps the text after `|` as the callout's metadata, which themes and
    /// snippets read (`[!note|wide-2]`). The type may be any words, but a quoted link (`[![logo](…)](…)`) has none.
    case calloutHeader = #"^[ \t]*>[ \t]?\[!([^\[\]|]*[^\[\]|\s][^\[\]|]*)(?:\|([^\]]*))?\](?!\()([+-]?)[ \t]*(.*)$"#
}
