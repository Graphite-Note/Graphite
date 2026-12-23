/**
 * File: EditingBehaviorTyping.swift
 * ---------------------------------
 * Layer: UI
 * Description: What a key typed in a note does beyond inserting itself, the same in the iPad's and the Mac's editors.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

extension EditingBehavior {
    /// Obsidian's typing helpers: text kept off a table's last row, lists that continue on Return, indentation kept on Return,
    /// Tab to indent list items, bracket pairs, a code fence's closing line, and Backspace
    /// removing an empty pair or a level of spaces. The edit to make in place of replacing `range` with
    /// `replacement`, or nil to let the text view make that change.
    func typingEdit(replacing range: NSRange, with replacement: String, in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        // Text typed right after a table never joins it, and Backspace there selects it.
        if selection.length == 0, let edit = MarkdownEditing.editBesideTable(typed: replacement, replacing: range, in: text) { return edit }
        return keyEdit(replacing: range, with: replacement, in: text, selection: selection) ?? linesEdit(replacing: range, with: replacement, in: text)
    }

    /// The edit to make in place of text that arrives whole, as pasted or dropped: it stays as it was copied, so a `(` is
    /// no pair, a `*` over selected words replaces them, and a line break starts no list item.
    func insertionEdit(replacing range: NSRange, with replacement: String, in text: NSString) -> MarkdownTextEdit? {
        MarkdownEditing.editBesideTable(typed: replacement, replacing: range, in: text) ?? linesEdit(replacing: range, with: replacement, in: text)
    }

    /// The edit that moves text dragged within the note, the numbered lists at both places counted again when the note
    /// continues lists. Nil when it is let go on itself.
    func moveEdit(moving range: NSRange, to location: Int, in text: NSString) -> MarkdownTextEdit? {
        continuesLists ? DraggedTextMove.edit(moving: range, to: location, in: text, renumberingListsWithTabSize: tabSize)
            : DraggedTextMove.edit(moving: range, to: location, in: text)
    }

    /// What any change does to the lines around it.
    private func linesEdit(replacing range: NSRange, with replacement: String, in text: NSString) -> MarkdownTextEdit? {
        // Tab, and tabs in pasted lines, would make the note's properties unreadable.
        if let edit = MarkdownEditing.writingTabsAsSpacesInProperties(replacing: range, with: replacement, in: text) { return edit }
        // Any other edit that adds or removes lines, a deleted item or pasted lines, counts
        // the numbered lists again in the same change, so one Undo takes both back.
        guard continuesLists else { return nil }
        return MarkdownEditing.renumberingLists(replacing: range, with: replacement, in: text, tabSize: tabSize)
    }

    /// What Return, Tab, Backspace or a typed character does in place of inserting itself.
    private func keyEdit(replacing range: NSRange, with replacement: String, in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        switch replacement {
        case "\n":
            if continuesLists, let edit = MarkdownEditing.continuingList(in: text, selection: range, indentUnit: indentUnit, tabSize: tabSize) { return edit }
            // As in Obsidian, the indentation is kept with or without smart lists.
            return MarkdownEditing.newLineKeepingIndentation(in: text, selection: range)
        case "\t":
            let line = text.substring(with: text.lineRange(for: NSRange(location: range.location, length: 0)))
            let isListItem = MarkdownListSyntax.listLine(line.trimmingCharacters(in: .newlines))?.isListItem == true
            guard continuesLists, isListItem || selection.length > 0 else { return nil }
            return MarkdownEditing.indenting(in: text, selection: selection, indentUnit: indentUnit, tabSize: tabSize)
        case "":
            guard range.length == 1, selection.length == 0, NSMaxRange(range) == selection.location else { return nil }
            if let edit = MarkdownEditing.deletingIndentation(in: text, selection: selection, indentUnit: indentUnit) { return edit }
            guard pairsBrackets || pairsMarkdown else { return nil }
            return MarkdownEditing.deletingPair(in: text, selection: selection, pairsBrackets: pairsBrackets, pairsMarkdown: pairsMarkdown)
        default:
            // A fence's closing line, like Obsidian's backtick pairs, comes with "Auto pair Markdown syntax".
            if pairsMarkdown, let fence = MarkdownEditing.closingCodeFence(typed: replacement, in: text, selection: range) { return fence }
            return MarkdownEditing.pairing(typed: replacement, in: text, selection: range, pairsBrackets: pairsBrackets, pairsMarkdown: pairsMarkdown)
        }
    }
}
