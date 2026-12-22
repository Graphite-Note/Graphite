/**
 * File: NoteEntityPieces.swift
 * ----------------------------
 * Layer: Core
 * Description: A long note's text split into pieces of a given size, at its headings, else at paragraphs, table rows or
 *              lines, each with the note's name, folder and properties.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// One piece of a note's text, readable without the others.
public struct NoteEntityPiece: Equatable, Sendable {
    /// The heading the piece starts at or continues; nil before the first one and in a note without headings.
    public let heading: String?
    /// The note's name and folder, its properties, then this part of its text.
    public let text: String
}

extension NoteEntityText {
    /// The note's text in pieces of at most `maximumLength` UTF-16 units, in order; at least one, also for an empty note.
    ///
    /// A piece ends before a heading where one is near enough, else between two paragraphs, else between two lines, and
    /// inside a line only when the line alone is too long. A table's rows are lines that carry their columns' names, so
    /// a table split over pieces is readable in each. A piece that continues a section starts with its heading again.
    public func pieces(maximumLength: Int) -> [NoteEntityPiece] {
        let introduction = introduction(maximumLength: maximumLength / 2)
        let bodyLength = max(maximumLength - introduction.utf16.count - 2, 1)
        var packer = NoteEntityPacker(maximumLength: bodyLength)
        for section in Self.divided(bodyLines[...], before: \.isHeading) { packer.add(section: section) }
        let bodies = packer.finishedPieces()
        guard !bodies.isEmpty else { return [NoteEntityPiece(heading: nil, text: introduction)] }
        return bodies.map { body in NoteEntityPiece(heading: body.heading, text: introduction + "\n\n" + body.lines.joined(separator: "\n")) }
    }

    /// What every piece starts with. Long properties are cut so half of a piece is left for the text.
    private func introduction(maximumLength: Int) -> String {
        var lines: [String] = [], length = 0
        for line in [([name] + addedNames).joined(separator: ", ")] + (folder.isEmpty ? [] : [folder]) + fileNameDates + propertyLines {
            let shownLine = line.beginning(maximumLength: maximumLength - length)
            guard !shownLine.isEmpty else { break }
            lines.append(shownLine)
            length += shownLine.utf16.count + 1
        }
        return lines.joined(separator: "\n")
    }

    /// `lines` in runs, each but the first starting with a line for which `startsRun` is true.
    fileprivate static func divided(_ lines: ArraySlice<NoteEntityLine>, before startsRun: (NoteEntityLine) -> Bool) -> [ArraySlice<NoteEntityLine>] {
        var runs: [ArraySlice<NoteEntityLine>] = []
        var runStart = lines.startIndex
        for index in lines.indices.dropFirst() where startsRun(lines[index]) {
            runs.append(lines[runStart..<index])
            runStart = index
        }
        if runStart < lines.endIndex { runs.append(lines[runStart...]) }
        return runs
    }
}

/// Fills pieces with whole sections, paragraphs and lines, in that order of preference.
private struct NoteEntityPacker {
    struct Body {
        var heading: String?
        var lines: [String] = []
        /// With one line break for each line.
        var length = 0
    }

    let maximumLength: Int
    private var pieces: [Body] = []
    private var current = Body()
    /// The heading of the section being added, which a piece that continues it repeats.
    private var sectionHeading: String?

    init(maximumLength: Int) { self.maximumLength = maximumLength }

    func finishedPieces() -> [Body] {
        (pieces + [current]).compactMap { piece in
            var piece = piece
            while piece.lines.last?.isEmpty == true { piece.lines.removeLast() }
            while piece.lines.first?.isEmpty == true { piece.lines.removeFirst() }
            return piece.lines.isEmpty ? nil : piece
        }
    }

    mutating func add(section: ArraySlice<NoteEntityLine>) {
        guard !fits(section) else { return append(section, startingSectionAt: heading(of: section)) }
        // A section that fits in a piece of its own is not split to fill the one before it.
        startPiece(continuing: nil)
        guard !fits(section) else { return append(section, startingSectionAt: heading(of: section)) }
        sectionHeading = heading(of: section)
        current.heading = sectionHeading
        for paragraph in NoteEntityText.divided(section, before: { line in line.text.isEmpty }) { add(paragraph: paragraph) }
    }

    private mutating func add(paragraph: ArraySlice<NoteEntityLine>) {
        if !fits(paragraph), !current.lines.isEmpty { startPiece(continuing: sectionHeading) }
        guard !fits(paragraph) else { return append(paragraph) }
        for line in paragraph { add(line: line.text) }
    }

    private mutating func add(line: String) {
        if current.length + line.utf16.count + 1 > maximumLength, !current.lines.isEmpty { startPiece(continuing: sectionHeading) }
        var rest = line
        while current.length + rest.utf16.count + 1 > maximumLength {
            let part = rest.beginningOfWords(maximumLength: max(maximumLength - current.length - 1, 1))
            append(part)
            rest = String(rest.dropFirst(part.count)).trimmingCharacters(in: .whitespaces)
            startPiece(continuing: sectionHeading)
        }
        append(rest)
    }

    private func heading(of section: ArraySlice<NoteEntityLine>) -> String? {
        section.first.flatMap { line in line.isHeading ? line.text : nil }
    }

    private func fits(_ lines: ArraySlice<NoteEntityLine>) -> Bool {
        current.length + lines.reduce(0) { length, line in length + line.text.utf16.count + 1 } <= maximumLength
    }

    private mutating func append(_ section: ArraySlice<NoteEntityLine>, startingSectionAt heading: String?) {
        sectionHeading = heading
        if current.lines.isEmpty { current.heading = heading }
        append(section)
    }

    private mutating func append(_ lines: ArraySlice<NoteEntityLine>) { for line in lines { append(line.text) } }

    private mutating func append(_ line: String) {
        current.lines.append(line)
        current.length += line.utf16.count + 1
    }

    /// Ends the piece being filled. The next one starts with `heading`, cut so most of the piece is left for text.
    private mutating func startPiece(continuing heading: String?) {
        // A repeated heading with nothing under it yet is not a piece.
        let holdsText = current.lines.contains { line in !line.isEmpty && line != current.heading }
        if holdsText || (heading == nil && !current.lines.isEmpty) { pieces.append(current) }
        current = Body(heading: heading)
        let shownHeading = heading?.beginning(maximumLength: maximumLength / 4) ?? ""
        if !shownHeading.isEmpty { append(shownHeading) }
    }
}

private extension String {
    /// The first characters, at most `maximumLength` UTF-16 units, never ending in half of one.
    func beginning(maximumLength: Int) -> String {
        guard utf16.count > maximumLength else { return self }
        guard maximumLength > 0 else { return "" }
        let source = self as NSString
        return source.substring(to: source.rangeOfComposedCharacterSequence(at: maximumLength).location)
    }

    /// `beginning`, ending after a word where the text has spaces, and with at least one character. A language written
    /// without spaces is cut between two characters.
    func beginningOfWords(maximumLength: Int) -> String {
        let longest = beginning(maximumLength: maximumLength)
        guard !longest.isEmpty else { return String(prefix(1)) }
        guard longest.count < count, let lastSpace = longest.lastIndex(where: \.isWhitespace), lastSpace > longest.startIndex,
              longest.distance(from: longest.startIndex, to: lastSpace) > longest.count / 2 else { return longest }
        return String(longest[...lastSpace])
    }
}
