/**
 * File: MarkdownMacTextViewEditMenu.swift
 * ---------------------------------------
 * Layer: UI
 * Description: Which items of the Edit menu the Mac's note editor answers beyond those a plain text view does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit

extension MarkdownMacTextView {
    /// AppKit offers Paste for the text it can read itself. While the item is dimmed, ⌘V does nothing either: a copied picture
    /// alone, such as a screenshot, could not be pasted, though `paste(_:)` saves it as an attachment.
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), isEditable, canInsertAttachments, MacPastedAttachment.isOffered(on: pastingPasteboard) { return true }
        return super.validateUserInterfaceItem(item)
    }
}
#endif
