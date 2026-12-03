/**
 * File: MarkdownContinuedListMarker.swift
 * ---------------------------------------
 * Layer: Core
 * Description: A list marker typed right after the one Return put on a continued item confirms that marker instead of adding a second.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation

extension MarkdownEditing {
    /// The longest marker a person types by hand before its space: nine digits and `.` or `)`.
    public static let longestTypedListMarkerLength = 10

    /// Where the marker Return put on a new list item ends, when `edit` is the continuation
    /// `continuingList(in:selection:indentUnit:tabSize:)` made: the new line's markup (quote
    /// markers, indentation, the marker and any checkbox) follows the line break the edit
    /// starts with, and the cursor waits after it. Nil for any other edit, such as Return on
    /// an empty item, which ends the list instead.
    public static func continuedListMarkerEnd(of edit: MarkdownTextEdit) -> Int? {
        let replacement = edit.replacement as NSString
        let lineBreakLength = replacement.hasPrefix("\r\n") ? 2 : 1
        guard replacement.length > lineBreakLength, replacement.hasPrefix("\n") || replacement.hasPrefix("\r") else { return nil }
        let markupLength = edit.selectionAfter.location - edit.range.location - lineBreakLength
        guard edit.selectionAfter.length == 0, markupLength > 0, lineBreakLength + markupLength <= replacement.length else { return nil }
        let markup = replacement.substring(with: NSRange(location: lineBreakLength, length: markupLength))
        guard let item = MarkdownListSyntax.listLine(markup), item.isListItem, !item.spacing.isEmpty, item.prefixLength == markupLength else { return nil }
        return edit.selectionAfter.location
    }

    /// A list marker typed right after the one Return put on a continued item, at the space
    /// that completes it: the typed marker is taken back and the continued one kept, so
    /// `- ` typed out of habit on a new item leaves `- 200 g flour` and not `- - 200 g flour`,
    /// which CommonMark reads as an item nested in an empty one. The continued marker stays,
    /// so the item keeps its list's bullet and its next number (`1. ` typed after `2. `). A
    /// bullet typed on a continued task takes the checkbox off with it: `- ` alone makes a
    /// plain item, and `- [ ] ` typed in full makes the task again. Nil when `typed` does not
    /// complete a marker typed right after `continuedMarkerEnd`, where the continued marker
    /// ends, so the text is typed as it is.
    public static func confirmingContinuedListMarker(typed: String, in text: NSString, selection: NSRange,
                                                     continuedMarkerEnd: Int) -> MarkdownTextEdit? {
        guard typed == " ", selection.length == 0, selection.location <= text.length else { return nil }
        let typedLength = selection.location - continuedMarkerEnd
        guard typedLength > 0, typedLength <= longestTypedListMarkerLength else { return nil }
        var lineStart = 0, contentsEnd = 0
        text.getLineStart(&lineStart, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: continuedMarkerEnd, length: 0))
        guard lineStart < continuedMarkerEnd, selection.location <= contentsEnd else { return nil }
        let markupLength = continuedMarkerEnd - lineStart
        guard let continuedItem = MarkdownListSyntax.listLine(text.substring(with: NSRange(location: lineStart, length: markupLength))),
              continuedItem.isListItem, !continuedItem.spacing.isEmpty, continuedItem.prefixLength == markupLength else { return nil }
        let typedMarker = text.substring(with: NSRange(location: continuedMarkerEnd, length: typedLength)) + typed
        guard let typedItem = MarkdownListSyntax.listLine(typedMarker), typedItem.isListItem, typedItem.quotePrefix.isEmpty,
              typedItem.indentation.isEmpty, typedItem.prefixLength == typedMarker.utf16.count else { return nil }
        // The edit spans both markers, so Undo restores and selects up to the end of the typed one.
        let markerStart = lineStart + (continuedItem.quotePrefix + continuedItem.indentation).utf16.count
        // The space completes the typed marker before any checkbox could follow it, so a continued
        // task's checkbox goes, and one typed after the space makes the task again.
        let keptMarker = continuedItem.marker + continuedItem.spacing
        return MarkdownTextEdit(range: NSRange(location: markerStart, length: selection.location - markerStart), replacement: keptMarker,
                                selectionAfter: NSRange(location: markerStart + keptMarker.utf16.count, length: 0))
    }
}
