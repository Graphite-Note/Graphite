/**
 * File: ContinuedListMarkerTracking.swift
 * ---------------------------------------
 * Layer: UI
 * Description: Remembers the marker Return put on a continued list item while typing goes on right after it, the same in the iPad's and the Mac's editors.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation
import GraphiteCore

/// The marker the editor put on the list item Return continued, kept while each key typed
/// lands right after it, so a marker typed there out of habit confirms it instead of adding
/// a second (`MarkdownEditing.confirmingContinuedListMarker`). Only the editor's own marker
/// counts: a `- ` typed on a line the person started, or after moving the cursor, is text.
struct ContinuedListMarkerTracking {
    /// Where the continued item's marker ends, while the typing since stays right after it.
    private(set) var markerEnd: Int?

    /// The continued marker confirmed, when `replacement` completes a marker typed right after
    /// it. The editors make it as an Undo step of its own, so one Undo gives the typed marker back.
    mutating func confirmation(with behavior: EditingBehavior, replacing range: NSRange, with replacement: String,
                               in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        guard let markerEnd, behavior.continuesLists, selection.length == 0, range == selection,
              let confirmation = MarkdownEditing.confirmingContinuedListMarker(typed: replacement, in: text, selection: selection,
                                                                               continuedMarkerEnd: markerEnd) else { return nil }
        self.markerEnd = nil
        return confirmation
    }

    /// The typing edit for `replacement`, as `EditingBehavior.typingEdit` makes it, keeping the
    /// continued marker while the key lands right after it.
    mutating func typingEdit(with behavior: EditingBehavior, replacing range: NSRange, with replacement: String,
                             in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        let previousMarkerEnd = markerEnd
        markerEnd = nil
        let isTypedAtCursor = selection.length == 0 && range == selection
        let edit = behavior.typingEdit(replacing: range, with: replacement, in: text, selection: selection)
        if replacement == "\n" {
            if behavior.continuesLists, let edit { markerEnd = MarkdownEditing.continuedListMarkerEnd(of: edit) }
        } else if let previousMarkerEnd, edit == nil, isTypedAtCursor, replacement.utf16.count == 1,
                  range.location >= previousMarkerEnd, range.location - previousMarkerEnd < MarkdownEditing.longestTypedListMarkerLength {
            // A character typed as it is, right after the marker or the characters typed since.
            markerEnd = previousMarkerEnd
        }
        return edit
    }

    /// Forgets the marker, as Undo, Redo or text being composed do: what follows is no
    /// longer typed right after it.
    mutating func forget() {
        markerEnd = nil
    }
}
