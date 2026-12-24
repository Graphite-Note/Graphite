/**
 * File: ReadingSelectionFormatting.swift
 * --------------------------------------
 * Layer: UI
 * Description: Highlighting, bold, italic, strikethrough and code for text selected in the reading view: the entries its
 *              menu gets, and the edit of the note each one makes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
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
    /// Where each of the note's own top-level blocks starts in its text, by block.
    private var blockOffsets: [String: Int] = [:]

    func update(editing: ReadingSelectionEditing?, blockOffsets: [String: Int]) {
        self.editing = editing
        self.blockOffsets = blockOffsets
    }

    /// The entries for a selection in a block: Highlight in the colour chosen last, the colours, and Format. None where the
    /// note cannot be changed, and none for text whose place in the note is not certain, such as an embedded note's.
    /// `endSelection` runs once the note is changed: a selection would hide the colour.
    func entries(for shownText: ReadingSelectionSource.ShownText, inBlock blockIdentifier: String,
                 endSelection: @escaping @MainActor () -> Void = {}) -> [EditorContextMenuEntry] {
        guard let editing, let range = sourceRange(of: shownText, inBlock: blockIdentifier, of: editing) else { return [] }
        let run: @MainActor (EditorCommand) -> Void = { [weak self] command in
            // Found again: the note may have changed while the menu was open.
            guard let range = self?.sourceRange(of: shownText, inBlock: blockIdentifier, of: editing) else { return }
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

    private func sourceRange(of shownText: ReadingSelectionSource.ShownText, inBlock blockIdentifier: String, of editing: ReadingSelectionEditing) -> NSRange? {
        guard let start = blockOffsets[blockIdentifier] else { return nil }
        let text = editing.noteText() as NSString
        let end = blockOffsets.values.filter { offset in offset > start }.min() ?? text.length
        guard start < min(end, text.length) else { return nil }
        return ReadingSelectionSource.range(of: shownText, inBlock: NSRange(location: start, length: min(end, text.length) - start), of: text)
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
