/**
 * File: MarkdownMacTextViewRoomBelowText.swift
 * --------------------------------------------
 * Layer: UI
 * Description: Room below the last line of the Mac's note editor, so the end of a note can be scrolled up to the eye.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 14/12/2026
 */

#if os(macOS)
import AppKit

extension MarkdownMacTextView {
    /// The room below the last line for the editor's present height (EditorRoomBelowText), and the room a switch of view
    /// added, less what the cover and the icon add to the inset below. None outside a scroll view.
    var roomBelowText: CGFloat {
        guard let clipView = enclosingScrollView?.contentView else { return 0 }
        let room = EditorRoomBelowText.height(forVisibleHeight: clipView.bounds.height) + roomAddedForShownText
        return max(room - pageHeaderRoom, 0)
    }

    /// The editor grew or shrank: the room follows its new height. TextKit sizes the view to its
    /// text again, with the new room, only when the room changed.
    func updateRoomBelowTextForVisibleHeight() {
        guard abs(roomBelowText - appliedRoomBelowText) > 0.5 else { return }
        sizeToFit()
    }
}
#endif
