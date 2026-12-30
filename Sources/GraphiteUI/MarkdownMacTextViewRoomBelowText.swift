/**
 * File: MarkdownMacTextViewRoomBelowText.swift
 * --------------------------------------------
 * Layer: UI
 * Description: Room below the last line of the Mac's note editor, so the end of a note can be scrolled up to the eye.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit

extension MarkdownMacTextView {
    /// The room below the last line for the editor's present height (EditorRoomBelowText), and the room a switch of view
    /// added, less what the cover and the icon add to the inset below, and the height of a block the note ends with. None
    /// outside a scroll view.
    var roomBelowText: CGFloat {
        guard let clipView = enclosingScrollView?.contentView else { return 0 }
        let room = EditorRoomBelowText.height(forVisibleHeight: clipView.bounds.height) + roomAddedForShownText
        return max(room - pageHeaderRoom, 0) + (textStorage.map(EditorRoomBelowText.heightOfBlock(atEndOf:)) ?? 0)
    }

    /// The editor grew or shrank, or the note ends with another block: the room follows. TextKit sizes the view to its
    /// text again, with the new room, only when the room changed.
    func updateRoomBelowTextForVisibleHeight() {
        guard abs(roomBelowText - appliedRoomBelowText) > 0.5 else { return }
        sizeToFit()
    }

    /// The same on the next turn of the run loop, for a caller TextKit may be laying out the viewport for: a new size starts
    /// that layout again from within itself.
    func updateRoomBelowTextAfterLayout() {
        guard !isRoomBelowTextUpdateScheduled, abs(roomBelowText - appliedRoomBelowText) > 0.5 else { return }
        isRoomBelowTextUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isRoomBelowTextUpdateScheduled = false
            updateRoomBelowTextForVisibleHeight()
        }
    }
}
#endif
