/**
 * File: NotePassages.swift
 * ------------------------
 * Layer: Core
 * Description: A note cut into short passages, each with the headings it stands under, so a question is answered from the
 *              few lines that matter and not from whole notes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

/// A few lines of a note, with where they stand in it.
public struct NotePassage: Equatable, Hashable, Sendable {
    public let path: VaultPath
    /// The headings around the text, outermost first; none before the note's first heading.
    public let headings: [String]
    /// The lines as the note writes them. Rows of a long table come with the table's header.
    public let text: String

    public init(path: VaultPath, headings: [String], text: String) {
        self.path = path
        self.headings = headings
        self.text = text
    }
}

/// Cuts a note into passages: at every heading, and wherever a passage would grow longer than `maximumLength`. It needs
/// neither headings nor short lines: a note without either is cut between its sentences. The properties are a passage too.
public struct NotePassages {
    /// The longest passage, in UTF-16 units. A single sentence or table row longer than this stays whole.
    static let maximumLength = 700

    private let path: VaultPath
    private var passages: [NotePassage] = []
    private var headings: [(level: Int, text: String)] = []
    private var lines: [String] = []
    private var length = 0
    /// The header and the delimiter row of the table being read, which each passage with rows of it starts with.
    private var tableHeader: [String] = []
    private var codeFences = CodeFenceTracker()

    private init(path: VaultPath) { self.path = path }

    public static func passages(ofNote noteText: String, at path: VaultPath) -> [NotePassage] {
        var reader = NotePassages(path: path)
        let source = noteText as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        if frontmatterLength > 0 {
            for line in source.substring(to: frontmatterLength).split(whereSeparator: \.isNewline) where !line.hasPrefix("---") { reader.add(String(line)) }
            reader.endPassage()
        }
        for line in source.substring(from: frontmatterLength).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            reader.read(String(line))
        }
        reader.endPassage()
        return reader.passages
    }

    private mutating func read(_ line: String) {
        let isCode = codeFences.isCodeLine(untrimmedLine: line)
        if !isCode, let heading = MarkdownHeadingSyntax.titledHeading(in: line) {
            endPassage()
            tableHeader = []
            headings.removeAll { outerHeading in outerHeading.level >= heading.level }
            headings.append(heading)
            return
        }
        followTable(at: line, isCode: isCode)
        guard line.utf16.count > Self.maximumLength else { return add(line) }
        // Text written without line breaks is cut between its sentences.
        for sentence in line.sentences { add(sentence) }
    }

    private mutating func followTable(at line: String, isCode: Bool) {
        guard !isCode, line.contains("|") else { return tableHeader = [] }
        guard tableHeader.isEmpty, let previousLine = lines.last, previousLine.contains("|"),
              line.contains("-"), line.allSatisfy({ character in "|-: \t".contains(character) }) else { return }
        tableHeader = [previousLine, line]
    }

    private mutating func add(_ line: String) {
        let lineLength = line.utf16.count
        if length > 0, length + lineLength > Self.maximumLength {
            endPassage()
            if tableHeader.last != line { lines = tableHeader }
        }
        lines.append(line)
        length += lineLength
    }

    private mutating func endPassage() {
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { passages.append(NotePassage(path: path, headings: headings.map(\.text), text: text)) }
        lines = []
        length = 0
    }
}

extension String {
    /// The text cut after each sentence, by the system's rules for each language, with no character left out.
    var sentences: [String] {
        var sentences: [String] = []
        enumerateSubstrings(in: startIndex..., options: [.bySentences, .substringNotRequired]) { _, _, enclosingRange, _ in
            sentences.append(String(self[enclosingRange]))
        }
        return sentences
    }
}
