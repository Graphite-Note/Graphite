/**
 * File: KeyboardBarSelectionState.swift
 * -------------------------------------
 * Layer: UI
 * Description: What the iPhone's keyboard bar and its panels show about the cursor: the marks and the block the
 *              selection is in (bold, italic, a heading level, a list, a quote, a table), a link at the cursor, and
 *              which of the block pad's line moves apply.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
 */

import Foundation
import GraphiteCore

/// What the keyboard bar and its panels show about the cursor: the marks applied, the block of the cursor's line, a link
/// or a table cell at the cursor, and which line moves apply. Read from the cursor's line and the one above it (a table
/// from its block of lines), so it stays cheap at every move.
struct KeyboardBarSelectionState: Equatable {
    /// The marks applied at the cursor, or over the whole selection.
    var marks: Set<KeyboardBarMark> = []
    var block: KeyboardBarBlockKind = .paragraph
    /// The link at the cursor, outside code: Link to Note then offers to open or remove it.
    var link: LinkInText?
    /// The cell of the table the cursor is in: the block pad then offers the table's row and column commands.
    var tableCell: TableCellPosition?
    /// The block pad's line moves that apply: up and down move the selected lines, left outdents and right indents.
    var lineMoves: Set<TextMoveDirection> = []
    var hasSelection = false
    /// The colour of the text the cursor or the whole selection is in (`TextColorEditing.colorHex`), nil for text
    /// without one: the Aa panel's text colour key is then filled.
    var textColorHex: String?
    /// The colour of the highlight the cursor or the whole selection is in, nil for the theme's own colour or outside a
    /// highlight (`marks` then holds no highlight): the highlight colour menu ticks it.
    var highlightColor: HighlightColor?

    static let empty = KeyboardBarSelectionState()

    /// How far either side of the cursor a line is read. A very long line (a pasted data address, a
    /// rule of `=`) is read only this close to the cursor, so a move inside it stays cheap.
    static let scannedDistance = 4_000

    var headingLevel: Int? { block.headingLevel }

    /// - Parameter tableCache: Keeps the table the cursor was last in, so a move inside it does not parse it again.
    /// - Parameter paletteHexByName: The palette's colours by name, for text coloured by a colour's name.
    static func state(in text: NSString, selection unclampedSelection: NSRange, tableCache: KeyboardBarTableContextCache? = nil,
                      paletteHexByName: [String: String] = [:]) -> KeyboardBarSelectionState {
        guard text.length > 0 else { return .empty }
        let location = min(max(unclampedSelection.location, 0), text.length)
        let selection = NSRange(location: location, length: min(max(unclampedSelection.length, 0), text.length - location))
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        var state = KeyboardBarSelectionState()
        state.hasSelection = selection.length > 0
        // A heading's or a list's marker is at the line's start.
        let lineBlock = MarkdownLineBlock(text.substring(with: NSRange(location: lineRange.location, length: min(lineRange.length, 1_000))) as NSString)
        let scanned = scannedRange(of: lineRange, around: location)
        let scannedText = text.substring(with: scanned) as NSString
        let selectionEnd = NSMaxRange(selection)
        if NSMaxRange(scanned) >= selectionEnd || selectionEnd == text.length {
            let marks = InlineMarkScanner.appliedMarks(in: scannedText, at: location - scanned.location)
            let endMarks = selection.length == 0 ? marks : InlineMarkScanner.appliedMarks(in: scannedText, at: selectionEnd - scanned.location)
            state.marks = marks.intersection(endMarks)
            let scannedSelection = NSRange(location: location - scanned.location, length: min(selection.length, NSMaxRange(scanned) - location))
            state.textColorHex = TextColorEditing.colorHex(around: scannedSelection, in: scannedText, paletteHexByName: paletteHexByName)
            if state.marks.contains(.highlight) { state.highlightColor = HighlightColorEditing.highlight(around: scannedSelection, in: scannedText)?.color }
        }
        if let link = LinkLocator.link(in: scannedText as String, at: location - scanned.location, includesEnd: true),
           !LivePreviewTapTargets.isInsideCode(location, in: text) {
            state.link = link
        }
        state.tableCell = KeyboardBarTableContext.cell(at: location, in: text, cache: tableCache)?.position
        state.block = state.tableCell == nil ? lineBlock.kind : .table
        state.lineMoves = lineMoves(of: lineBlock, lineRange: lineRange, selection: selection, in: text)
        return state
    }

    /// The part of the cursor's line within `scannedDistance` of the cursor.
    static func scannedRange(of lineRange: NSRange, around location: Int) -> NSRange {
        let start = max(lineRange.location, location - scannedDistance)
        let end = min(NSMaxRange(lineRange), location + scannedDistance)
        return NSRange(location: start, length: max(end - start, 0))
    }

    /// The selected lines move up below the note's first line and down above its last; a line with indentation can
    /// outdent; a list item can indent while the line above is an item at its level or deeper, its parent-to-be.
    private static func lineMoves(of lineBlock: MarkdownLineBlock, lineRange: NSRange, selection: NSRange, in text: NSString) -> Set<TextMoveDirection> {
        var moves: Set<TextMoveDirection> = []
        if lineRange.location > 0 { moves.insert(.up) }
        if NSMaxRange(text.lineRange(for: selection)) < text.length { moves.insert(.down) }
        if lineBlock.indentationWidth > 0 { moves.insert(.left) }
        if lineBlock.isListItem, lineRange.location > 0 {
            let previousLine = text.lineRange(for: NSRange(location: lineRange.location - 1, length: 0))
            let previousLineStart = NSRange(location: previousLine.location, length: min(previousLine.length, 1_000))
            let previousBlock = MarkdownLineBlock(text.substring(with: previousLineStart) as NSString)
            if previousBlock.isListItem, previousBlock.indentationWidth >= lineBlock.indentationWidth { moves.insert(.right) }
        }
        return moves
    }
}

/// The block a line starts, read with the editor's own heading, list and quote syntax (a quoted list item counts as a
/// list), and how far it is indented after its quote markers (a tab counts as four spaces).
struct MarkdownLineBlock {
    private(set) var kind: KeyboardBarBlockKind = .paragraph
    private(set) var isListItem = false
    private(set) var indentationWidth = 0

    init(_ line: NSString) {
        let lineText = (line as String).trimmingCharacters(in: .newlines)
        let listLine = MarkdownListSyntax.listLine(lineText)
        let afterQuote = String(lineText.dropFirst(listLine?.quotePrefix.count ?? 0))
        indentationWidth = afterQuote.prefix { character in character == " " || character == "\t" }
            .reduce(0) { width, character in width + (character == "\t" ? 4 : 1) }
        if let level = MarkdownHeadingSyntax.level(of: lineText) {
            kind = .heading(level: level)
        } else if let listLine, listLine.isListItem {
            isListItem = true
            if listLine.taskStatus != nil {
                kind = .task
            } else {
                kind = listLine.orderedNumber == nil ? .bulletedList : .numberedList
            }
        } else if let listLine, !listLine.quotePrefix.isEmpty {
            kind = .quote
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
    static func appliedMarks(in line: NSString, at offset: Int) -> Set<KeyboardBarMark> {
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

    private static func item(for mark: Mark) -> KeyboardBarMark {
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
