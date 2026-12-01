/**
 * File: KeyboardBarSelectionState.swift
 * -------------------------------------
 * Layer: UI
 * Description: What the iPhone's keyboard bar shows about the cursor: the marks and the block the selection is in
 *              (bold, italic, a heading level, a list) and the context it offers tools for (a list, a table, a link).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

/// Where the cursor is, for the bar's one context button: a list item, a table's cell, or a link.
enum KeyboardBarContext: Equatable {
    case list
    case table(TableCellPosition)
    case link(LinkInText)
}

/// What the bar marks as applied at the selection, and the context it offers tools for. Read
/// from the cursor's line only (a table from its block of lines), so it stays cheap at every move.
struct KeyboardBarSelectionState: Equatable {
    /// The buttons whose mark or block applies at the selection: Bold, Italic, Strikethrough,
    /// Highlight, Code, Math, and one of the three lists.
    var appliedItems: Set<KeyboardBarItem> = []
    /// The heading level of the cursor's line, 1 to 6; nil for body text.
    var headingLevel: Int?
    var context: KeyboardBarContext?

    static let empty = KeyboardBarSelectionState()

    /// How far either side of the cursor a line is read. A very long line (a pasted data address, a
    /// rule of `=`) is read only this close to the cursor, so a move inside it stays cheap.
    static let scannedDistance = 4_000

    /// - Parameter tableCache: Keeps the table the cursor was last in, so a move inside it does not parse it again.
    static func state(in text: NSString, selection unclampedSelection: NSRange,
                      tableCache: KeyboardBarTableContextCache? = nil) -> KeyboardBarSelectionState {
        guard text.length > 0 else { return .empty }
        let location = min(max(unclampedSelection.location, 0), text.length)
        let selection = NSRange(location: location, length: min(max(unclampedSelection.length, 0), text.length - location))
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        var state = KeyboardBarSelectionState()
        // A heading's or a list's marker is at the line's start.
        let lineStart = NSRange(location: lineRange.location, length: min(lineRange.length, 1_000))
        let block = MarkdownLineBlock(text.substring(with: lineStart) as NSString)
        state.headingLevel = block.headingLevel
        if let listItem = block.listItem { state.appliedItems.insert(listItem) }
        let scanned = scannedRange(of: lineRange, around: location)
        let scannedText = text.substring(with: scanned) as NSString
        let selectionEnd = NSMaxRange(selection)
        if NSMaxRange(scanned) >= selectionEnd || selectionEnd == text.length {
            let marks = InlineMarkScanner.appliedMarks(in: scannedText, at: location - scanned.location)
            let endMarks = selection.length == 0 ? marks : InlineMarkScanner.appliedMarks(in: scannedText, at: selectionEnd - scanned.location)
            state.appliedItems.formUnion(marks.intersection(endMarks))
        }
        state.context = context(in: text, location: location, scanned: scanned, scannedText: scannedText,
                                isListItem: block.listItem != nil, tableCache: tableCache)
        return state
    }

    /// The part of the cursor's line within `scannedDistance` of the cursor.
    static func scannedRange(of lineRange: NSRange, around location: Int) -> NSRange {
        let start = max(lineRange.location, location - scannedDistance)
        let end = min(NSMaxRange(lineRange), location + scannedDistance)
        return NSRange(location: start, length: max(end - start, 0))
    }

    private static func context(in text: NSString, location: Int, scanned: NSRange, scannedText: NSString, isListItem: Bool,
                                tableCache: KeyboardBarTableContextCache?) -> KeyboardBarContext? {
        if let link = LinkLocator.link(in: scannedText as String, at: location - scanned.location, includesEnd: true),
           !LivePreviewTapTargets.isInsideCode(location, in: text) {
            return .link(link)
        }
        if let cell = KeyboardBarTableContext.cell(at: location, in: text, cache: tableCache) { return .table(cell.position) }
        return isListItem ? .list : nil
    }
}

/// The block a line starts: a heading level, or the list button that matches its list marker, read
/// with the editor's own heading and list syntax (a quoted list item counts as a list).
struct MarkdownLineBlock {
    var headingLevel: Int?
    var listItem: KeyboardBarItem?

    init(_ line: NSString) {
        let lineText = (line as String).trimmingCharacters(in: .newlines)
        headingLevel = MarkdownHeadingSyntax.level(of: lineText)
        guard let listLine = MarkdownListSyntax.listLine(lineText), listLine.isListItem else { return }
        if listLine.taskStatus != nil {
            listItem = .task
        } else {
            listItem = listLine.orderedNumber == nil ? .bulletedList : .numberedList
        }
    }
}

/// Which inline marks are open around a place in a line and closed after it, as the line is written:
/// `**` bold, `*` or `_` italic, `~~`, `==`, code between backticks and math between `$`. Marks
/// inside code or math do not count, a backslash escapes the next character, and an `_` inside a
/// word is not a mark.
enum InlineMarkScanner {
    private enum Mark: CaseIterable { case bold, italic, strikethrough, highlight, code, math }

    /// One pass over the line: a run of identical characters is measured only where it is a marker, and
    /// a whole run is one token, so a long run of `=` or `A` costs its length once.
    static func appliedMarks(in line: NSString, at offset: Int) -> Set<KeyboardBarItem> {
        let characters = Array((line as String).utf16)
        var openedAt: [Mark: Int] = [:]
        var closedOpenings: [Mark: Set<Int>] = [:]
        var openAtOffset: [Mark: Int] = [:]
        var index = 0
        func toggle(_ mark: Mark) {
            if let opening = openedAt.removeValue(forKey: mark) { closedOpenings[mark, default: []].insert(opening) } else { openedAt[mark] = index }
        }
        while index <= characters.count {
            // The marks open just before the token at or before the offset; a token is never split.
            if index <= offset { openAtOffset = openedAt }
            guard index < characters.count else { break }
            let character = characters[index]
            if character == 0x5C { index += 2; continue }
            guard markCharacters.contains(character),
                  openedAt[.code] == nil || character == 0x60, openedAt[.math] == nil || character == 0x24 else { index += 1; continue }
            var run = 1
            while index + run < characters.count, characters[index + run] == character { run += 1 }
            switch character {
            case 0x60: toggle(.code)
            case 0x24 where run == 1: toggle(.math)
            case 0x2A where run == 3: toggle(.bold); toggle(.italic)
            case 0x2A where run == 2: toggle(.bold)
            case 0x2A where run == 1: toggle(.italic)
            case 0x5F where run <= 2 && isMarkUnderscore(at: index, run: run, in: characters):
                if run == 2 { toggle(.bold) } else { toggle(.italic) }
            case 0x7E where run == 2: toggle(.strikethrough)
            case 0x3D where run == 2: toggle(.highlight)
            default: break
            }
            index += run
        }
        let applied = openAtOffset.filter { mark, opening in closedOpenings[mark]?.contains(opening) ?? false }.keys
        return Set(applied.map(item(for:)))
    }

    /// Backtick, dollar, star, underscore, tilde and equals.
    private static let markCharacters: Set<UInt16> = [0x60, 0x24, 0x2A, 0x5F, 0x7E, 0x3D]

    private static func isMarkUnderscore(at index: Int, run: Int, in characters: [UInt16]) -> Bool {
        let before = index > 0 ? characters[index - 1] : 0x20
        let after = index + run < characters.count ? characters[index + run] : 0x20
        return !(isWordCharacter(before) && isWordCharacter(after))
    }

    private static func isWordCharacter(_ character: UInt16) -> Bool {
        guard let scalar = Unicode.Scalar(character) else { return true }
        return CharacterSet.alphanumerics.contains(scalar)
    }

    private static func item(for mark: Mark) -> KeyboardBarItem {
        switch mark {
        case .bold: .bold
        case .italic: .italic
        case .strikethrough: .strikethrough
        case .highlight: .highlight
        case .code: .code
        case .math: .inlineMath
        }
    }
}
