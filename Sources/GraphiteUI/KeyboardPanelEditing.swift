/**
 * File: KeyboardPanelEditing.swift
 * --------------------------------
 * Layer: UI
 * Description: The text edits of the iPhone's writing panels that the other editor commands do not make: a quote, the
 *              block pad's blocks inserted below the selection, an embed and a footnote at the cursor, and the bins
 *              that delete the block at the cursor or the selection.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 21/12/2026
 */

import Foundation
import GraphiteCore

extension MarkdownEditing {
    /// The edit of a writing panel's command, or nil for a command whose edit is made elsewhere.
    static func panelEdit(for command: EditorCommand, in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        switch command {
        case .quote: return ParagraphEditing.togglingQuote(in: text, selection: selection)
        case .insertCodeBlock: return blockBelow(EditorContextMenuContent.codeBlock, in: text, selection: selection)
        case .insertCallout: return blockBelow(EditorContextMenuContent.calloutBlock, in: text, selection: selection)
        case .insertMathBlock: return blockBelow(EditorContextMenuContent.mathBlock, in: text, selection: selection)
        case .insertEmbedBlock: return blockBelow(EditorContextMenuContent.embedBlock, in: text, selection: selection)
        case .insertEmbed:
            // Typed `![[`, so the link suggestions open for the file's name.
            let selected = text.substring(with: selection)
            return MarkdownTextEdit(range: selection, replacement: "![[" + selected + "]]",
                                    selectionAfter: NSRange(location: selection.location + 3 + selected.utf16.count, length: 0))
        case .insertFootnote: return insertingFootnote(in: text, selection: selection)
        case .insertMath(let symbol): return symbol.edit(in: text, selection: selection)
        case .deleteBlock: return deletingBlock(at: selection, in: text)
        case .deleteSelection: return deletingSelection(selection, in: text)
        case .textColor(let hex, let paletteHexByName):
            guard let hex else { return TextColorEditing.removing(in: text, selection: selection, paletteHexByName: paletteHexByName) }
            return TextColorEditing.coloring(in: text, selection: selection, hex: hex, paletteHexByName: paletteHexByName)
        case .highlightColor(let color): return HighlightColorEditing.highlighting(in: text, selection: selection, color: color)
        case .undo, .redo, .heading, .wrap, .bulletList, .numberedList, .task, .indent, .outdent, .moveLinesUp, .moveLinesDown,
             .lineBreakInItem, .insertWikilink, .insertTag, .insertMarkdownLink, .insertTable, .insertBase, .attach, .draw, .find, .findAndReplace,
             .dismissKeyboard, .followLink, .tableCell, .removeLink, .toggleFold, .key, .mathSnippet:
            return nil
        }
    }

    /// A block on lines of its own below the selection's last line, which stays whole, as the Insert menu adds it, the
    /// cursor where the block is filled in.
    private static func blockBelow(_ block: String, in text: NSString, selection: NSRange) -> MarkdownTextEdit {
        var lineContentsEnd = 0
        text.getLineStart(nil, end: nil, contentsEnd: &lineContentsEnd, for: NSRange(location: min(NSMaxRange(selection), text.length), length: 0))
        return MarkdownSession.menuBlockEdit(block, in: text, after: lineContentsEnd)
    }
}
