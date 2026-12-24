/**
 * File: ReadingSelectionFormatting.swift
 * --------------------------------------
 * Layer: UI
 * Description: Highlighting, bold, italic, strikethrough and code for text selected in the reading view: the entries its
 *              menu gets, and the edit of the note each one makes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import GraphiteCore
import SwiftUI

/// The note whose reading view formats the text selected in it.
struct ReadingSelectionEditing {
    /// The note's text as it is when asked, which can be newer than what is shown.
    let noteText: @MainActor () -> String
    /// The highlight colour chosen last in this note, nil for the theme's own.
    let chosenHighlightColor: @MainActor () -> HighlightColor?
    /// Runs a formatting command on a range of the note's text.
    let format: @MainActor (EditorCommand, NSRange) -> Void
}

/// What the reading view's texts ask when their selection's menu opens. One object that stays while the view is updated,
/// so that a new closure draws no text again.
@MainActor
final class ReadingSelectionFormatting {
    private var editing: ReadingSelectionEditing?
    /// The text the blocks shown were drawn from, and where each of the note's own top-level blocks starts in it, by block.
    private var shownNoteText = ""
    private var blockOffsets: [String: Int] = [:]

    /// A block in the text it was drawn from. A menu keeps it: once the note is drawn again, the block's identifier is
    /// another block's.
    private struct ShownBlock {
        let range: NSRange
        let noteText: String
    }

    func update(editing: ReadingSelectionEditing?, blockOffsets: [String: Int], shownNoteText: String) {
        self.editing = editing
        self.blockOffsets = blockOffsets
        self.shownNoteText = shownNoteText
    }

    /// The entries for a selection in a block: Highlight in the colour chosen last, the colours, and Format. None where the
    /// note cannot be changed, and none for text whose place in the note is not certain, such as an embedded note's.
    /// `endSelection` runs once the note is changed: a selection would hide the colour.
    func entries(for shownText: ReadingSelectionSource.ShownText, inBlock blockIdentifier: String,
                 endSelection: @escaping @MainActor () -> Void = {}) -> [EditorContextMenuEntry] {
        guard let editing, let block = shownBlock(blockIdentifier), let range = Self.sourceRange(of: shownText, in: block, of: editing) else { return [] }
        let run: @MainActor (EditorCommand) -> Void = { command in
            // Found again: the note may have changed while the menu was open.
            guard let range = Self.sourceRange(of: shownText, in: block, of: editing) else { return }
            editing.format(command, range)
            endSelection()
        }
        let isInHighlight = HighlightColorEditing.highlight(around: range, in: editing.noteText() as NSString) != nil
        let removal = EditorContextMenuEntry.action("Remove Highlight", "xmark.circle", isEnabled: isInHighlight) { run(.highlight) }
        return [
            isInHighlight ? removal : .action("Highlight", "highlighter") { run(.highlightColor(editing.chosenHighlightColor())) },
            .submenu(EditorContextMenuContent.highlightColorTitle, "paintpalette", [
                .group([.action("Default", "highlighter") { run(.highlightColor(nil)) }]
                       + HighlightColor.allCases.map { color in .highlightColor(color) { run(.highlightColor(color)) } }),
                .group([removal]),
            ]),
            .submenu("Format", "bold.italic.underline", [
                .action("Bold", "bold") { run(.bold) },
                .action("Italic", "italic") { run(.italic) },
                .action("Strikethrough", "strikethrough") { run(.strikethrough) },
                .action("Code", "chevron.left.forwardslash.chevron.right") { run(.code) },
            ]),
        ]
    }

    private func shownBlock(_ blockIdentifier: String) -> ShownBlock? {
        guard let start = blockOffsets[blockIdentifier] else { return nil }
        let length = shownNoteText.utf16.count
        let end = min(blockOffsets.values.filter { offset in offset > start }.min() ?? length, length)
        return start < end ? ShownBlock(range: NSRange(location: start, length: end - start), noteText: shownNoteText) : nil
    }

    private static func sourceRange(of shownText: ReadingSelectionSource.ShownText, in block: ShownBlock, of editing: ReadingSelectionEditing) -> NSRange? {
        let text = editing.noteText() as NSString
        guard let range = range(of: block, in: text) else { return nil }
        return ReadingSelectionSource.range(of: shownText, inBlock: range, of: text)
    }

    /// Where the block is in the note as it is now, which another window or another app may have changed since it was
    /// drawn: the text from the block on is still the note's end, the text up to its end still the note's start, or the
    /// change is within the block. Nil when the note changed both above and below it, until it is drawn again.
    private static func range(of block: ShownBlock, in text: NSString) -> NSRange? {
        let shownText = block.noteText as NSString, start = block.range.location, end = NSMaxRange(block.range)
        let addedLength = text.length - shownText.length
        func startsAsShown(upTo offset: Int) -> Bool {
            guard offset <= text.length else { return false }
            return text.compare(shownText.substring(to: offset), options: .literal, range: NSRange(location: 0, length: offset)) == .orderedSame
        }
        func endsAsShown(from offset: Int) -> Bool {
            let length = shownText.length - offset
            guard length <= text.length else { return false }
            let lastPart = NSRange(location: text.length - length, length: length)
            return text.compare(shownText.substring(from: offset), options: .literal, range: lastPart) == .orderedSame
        }
        if endsAsShown(from: start) { return NSRange(location: start + addedLength, length: block.range.length) }
        if startsAsShown(upTo: end) { return block.range }
        guard block.range.length + addedLength > 0, startsAsShown(upTo: start), endsAsShown(from: end) else { return nil }
        return NSRange(location: start, length: block.range.length + addedLength)
    }
}

extension EnvironmentValues {
    /// Set by the reading view of a note that can be changed; nil elsewhere, where a selection is only copied and shared.
    @Entry var readingSelectionFormatting: ReadingSelectionFormatting? = nil
    /// The note's own top-level block a text is in, also inside a callout; nil outside a note's reading view.
    @Entry var readingNoteBlockIdentifier: String? = nil
}

extension MarkdownSession {
    /// Runs a formatting command on a range of the text, as the reading view's selection asks, leaving the cursor where it
    /// is, and remembers the highlight colour it chose.
    func format(_ command: EditorCommand, at range: NSRange) {
        if case .highlightColor(let color) = command { readingHighlightColor = color }
        guard let edit = MarkdownEditing.edit(for: command, in: text as NSString, selection: range, indentUnit: "\t") else { return }
        apply(edit.keepingSelection(selection))
    }
}
