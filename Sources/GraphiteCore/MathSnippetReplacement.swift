/**
 * File: MathSnippetReplacement.swift
 * ----------------------------------
 * Layer: Core
 * Description: What a snippet inserts: its text with the captures put in and its tabstops found, indented as the line it lands on.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// A place of a replacement to fill in, in UTF-16 units from the replacement's start.
struct MathSnippetStop: Equatable, Sendable {
    let index: Int
    var range: NSRange
}

/// A piece of what a function snippet returns with LaTeX Suite's `text_node`,
/// `tabstop_node` and `capture_node`.
public enum MathSnippetNode: Equatable, Sendable {
    case text(String)
    case tabstop(index: Int, text: String)
    case capture(index: Int, fallback: String)
    case namedCapture(name: String, fallback: String)
}

/// What a trigger's regular expression caught.
struct MathSnippetCaptures: Equatable, Sendable {
    /// The groups from the first; nil for one that did not take part in the match.
    var groups: [String?] = []
    var namedGroups: [String: String?] = [:]
}

struct MathSnippetReplacement: Equatable, Sendable {
    static let selectionPlaceholder = "${VISUAL}"

    var text: String
    var stops: [MathSnippetStop]
    /// Where the cursor goes without a stop, when that is not the end.
    var cursor: Int?

    init(text: String, stops: [MathSnippetStop] = []) {
        self.text = text
        self.stops = stops
    }

    /// A replacement written as text: `[[0]]` is the first group caught, `$1` and `${1:default}`
    /// are tabstops. `[[n]]` stays as written where the expression has fewer groups.
    init(template: String, captures: MathSnippetCaptures) {
        var expanded = template
        if !captures.groups.isEmpty, template.contains("[[") {
            expanded = Self.replacing(Self.capturePattern, in: template) { match, source in
                guard let index = Int(source.substring(with: match.range(at: 1))), index < captures.groups.count else { return nil }
                return captures.groups[index] ?? ""
            }
        }
        self.init(tabstopTemplate: expanded)
    }

    /// A visual snippet's replacement: `${VISUAL}` is the selection, whose own `$` signs stay text.
    init(template: String, selection: String) {
        // A character no keyboard types holds the selection's place while the tabstops are read.
        let placeholder = "\u{F8FE}"
        self.init(tabstopTemplate: template.replacingOccurrences(of: Self.selectionPlaceholder, with: placeholder))
        while let found = text.range(of: placeholder) {
            let location = text.utf16.distance(from: text.startIndex, to: found.lowerBound), added = selection.utf16.count - 1
            for index in stops.indices {
                if stops[index].range.location > location {
                    stops[index].range.location += added
                } else if NSMaxRange(stops[index].range) > location {
                    stops[index].range.length += added
                }
            }
            text.replaceSubrange(found, with: selection.replacingOccurrences(of: placeholder, with: ""))
        }
    }

    /// Reads `$1` and `${1:default}`. The default can hold braces of its own, as in `${1:\mathbf{x}}`.
    private init(tabstopTemplate template: String) {
        text = ""
        stops = []
        guard template.contains("$") else { text = template; return }
        let source = template as NSString
        var copiedEnd = 0
        for match in Self.tabstopPattern.matches(in: template, range: NSRange(location: 0, length: source.length)) {
            // A `$1` inside another stop's default is part of that text.
            guard match.range.location >= copiedEnd else { continue }
            let isPlain = match.range(at: 1).location != NSNotFound
            guard let index = Int(source.substring(with: match.range(at: isPlain ? 1 : 2))) else { continue }
            var stopEnd = NSMaxRange(match.range), fallback = ""
            if !isPlain {
                guard let closing = Self.closingBrace(in: source, from: stopEnd) else { continue }
                fallback = source.substring(with: NSRange(location: stopEnd, length: closing - stopEnd))
                stopEnd = closing + 1
            }
            text += source.substring(with: NSRange(location: copiedEnd, length: match.range.location - copiedEnd))
            copiedEnd = stopEnd
            appendStop(index: index, text: fallback)
        }
        text += source.substring(from: copiedEnd)
    }

    /// The `}` that ends a default starting at `start`: the one that closes no other brace, or the first one when the
    /// braces do not pair up. Nil without any.
    private static func closingBrace(in source: NSString, from start: Int) -> Int? {
        var depth = 0, first: Int?
        for location in start..<source.length {
            switch source.character(at: location) {
            case UInt16(UInt8(ascii: "{")): depth += 1
            case UInt16(UInt8(ascii: "}")):
                if depth == 0 { return location }
                first = first ?? location
                depth -= 1
            default: break
            }
        }
        return first
    }

    init(nodes: [MathSnippetNode], captures: MathSnippetCaptures) {
        text = ""
        stops = []
        for node in nodes {
            switch node {
            case .text(let added): text += added
            case .tabstop(let index, let fallback): appendStop(index: index, text: fallback)
            case .capture(let index, let fallback): text += (captures.groups.indices.contains(index) ? captures.groups[index] : nil) ?? fallback
            case .namedCapture(let name, let fallback): text += (captures.namedGroups[name] ?? nil) ?? fallback
            }
        }
    }

    private mutating func appendStop(index: Int, text added: String) {
        stops.append(MathSnippetStop(index: index, range: NSRange(location: text.utf16.count, length: added.utf16.count)))
        text += added
    }

    private static let capturePattern = MathSnippetReplacementPattern.capture.compiled()
    private static let tabstopPattern = MathSnippetReplacementPattern.tabstop.compiled()
    private static let lineIndentationPattern = MathSnippetReplacementPattern.lineIndentation.compiled()

    private static func replacing(_ pattern: NSRegularExpression, in text: String, with replacement: (NSTextCheckingResult, NSString) -> String?) -> String {
        let source = text as NSString
        var output = "", copiedEnd = 0
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            guard let replaced = replacement(match, source) else { continue }
            output += source.substring(with: NSRange(location: copiedEnd, length: match.range.location - copiedEnd)) + replaced
            copiedEnd = NSMaxRange(match.range)
        }
        return output + source.substring(from: copiedEnd)
    }

    // MARK: Fitting the place it lands on

    /// Without the white space at its end, which would leave `$x $` in inline math.
    func withoutTrailingWhitespace() -> MathSnippetReplacement {
        var end = text.endIndex
        while end > text.startIndex, text[text.index(before: end)].isWhitespace { end = text.index(before: end) }
        let trimmed = String(text[..<end])
        let length = trimmed.utf16.count
        return MathSnippetReplacement(text: trimmed, stops: stops.map { stop in
            let start = min(stop.range.location, length)
            return MathSnippetStop(index: stop.index, range: NSRange(location: start, length: min(NSMaxRange(stop.range), length) - start))
        })
    }

    /// With each of its later lines starting as `line` does: the same quote markers and
    /// indentation, a tab in the replacement as one more step of it, and `lineBreak`, the note's own.
    func indented(as line: String, lineBreak: String, indentUnit: String, tabSize: Int) -> MathSnippetReplacement {
        guard text.utf16.contains(UInt16(UInt8(ascii: "\n"))) else { return self }
        let quoteMarkers = Self.quoteMarkers(of: line)
        let indentation = line.dropFirst(quoteMarkers.count).prefix { character in character == " " || character == "\t" }
        let columns = Self.columnCount(of: String(indentation), tabSize: tabSize)
        let unitColumns = max(1, Self.columnCount(of: indentUnit, tabSize: tabSize))
        let source = text as NSString
        var output = "", copiedEnd = 0, shift = 0
        var shiftedStops = stops
        for match in Self.lineIndentationPattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let tabCount = match.range(at: 1).length
            let newColumns = tabCount * unitColumns + columns - (tabCount > 0 ? columns % unitColumns : 0)
            // A line indented as deeply keeps the very characters the current one uses.
            let newIndentation = tabCount == 0 ? String(indentation) : Self.indentation(columns: newColumns, indentUnit: indentUnit, tabSize: tabSize)
            let lineStart = lineBreak + quoteMarkers + newIndentation
            output += source.substring(with: NSRange(location: copiedEnd, length: match.range.location - copiedEnd)) + lineStart
            copiedEnd = NSMaxRange(match.range)
            let added = lineStart.utf16.count - match.range.length
            for (index, stop) in stops.enumerated() {
                if stop.range.location > match.range.location { shiftedStops[index].range.location = stop.range.location + shift + added }
                if NSMaxRange(stop.range) > match.range.location {
                    shiftedStops[index].range.length = NSMaxRange(stop.range) + shift + added - shiftedStops[index].range.location
                }
            }
            shift += added
        }
        return MathSnippetReplacement(text: output + source.substring(from: copiedEnd), stops: shiftedStops)
    }

    /// `> > ` of a quoted line, with the one space each marker may have after it when more
    /// quoting or text follows it; the rest of the white space is the line's indentation.
    private static func quoteMarkers(of line: String) -> String {
        var end = line.startIndex, position = line.startIndex
        while position < line.endIndex, line[position] == ">" {
            position = line.index(after: position)
            end = position
            if position < line.endIndex, line[position] == " " {
                position = line.index(after: position)
            }
        }
        return String(line[..<end])
    }

    private static func columnCount(of indentation: String, tabSize: Int) -> Int {
        indentation.reduce(0) { columns, character in character == "\t" ? columns + tabSize - columns % tabSize : columns + 1 }
    }

    private static func indentation(columns: Int, indentUnit: String, tabSize: Int) -> String {
        guard indentUnit.contains("\t") else { return String(repeating: " ", count: columns) }
        return String(repeating: "\t", count: columns / tabSize) + String(repeating: " ", count: columns % tabSize)
    }
}

/// The constant patterns of `MathSnippetReplacement`; `StaticPatternTests` compiles every case.
enum MathSnippetReplacementPattern: String, StaticPatternSet {
    case capture = #"\[\[(\d+)\]\]"#
    /// `$1`, or the start of `${1:default}`.
    case tabstop = #"\$(\d)|\$\{(\d+):"#
    case lineIndentation = #"\r?\n(\t*)"#
}
