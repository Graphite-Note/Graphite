/**
 * File: MarkdownMacTextViewAddPropertyRow.swift
 * ---------------------------------------------
 * Layer: UI
 * Description: The "+ Add Property" row under the title of a note in the Mac's Live Preview and Source mode, shown while
 *              the note has no Properties panel of its own, as on the iPhone (`NoteTitleAddProperty`); the text starts
 *              below it. Both modes show it, so a line keeps its place when the mode changes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI

extension MarkdownMacTextView {
    /// Shows the row for `session` while `addProperty` is set, takes it away when it is nil. The row hides itself while the
    /// note has a frontmatter, whose Properties panel offers Add Property in its own list.
    func updateAddPropertyRow(session: MarkdownSession, addProperty: (() -> Void)?) {
        guard let addProperty else {
            addPropertyRowHost?.removeFromSuperview()
            addPropertyRowHost = nil
            addPropertyRowHeight = 0
            return
        }
        let row = NoteTitleAddProperty(session: session, addProperty: addProperty, isOfferedUnderEveryTitle: true,
                                       runsFromRightToLeft: runsFromRightToLeft) { [weak self] height in
            self?.addPropertyRowHeight = height
        }
        if let addPropertyRowHost {
            addPropertyRowHost.rootView = row
            return
        }
        let host = NSHostingView(rootView: row)
        host.sizingOptions = []
        addSubview(host)
        addPropertyRowHost = host
        layOutInlineTitle()
    }

    /// Puts the row at `top` across the text's column and returns the room it takes, zero while it is hidden.
    func layOutAddPropertyRow(top: CGFloat) -> CGFloat {
        guard let addPropertyRowHost else { return 0 }
        let padding = textContainer?.lineFragmentPadding ?? 0
        // The row's label lines up with the title's text, its padding reaching into the margin.
        let leading = textContainerInset.width + padding - NoteTitleAddProperty.labelInset
        let frame = NSRect(x: leading, y: top, width: max(self.frame.width - 2 * leading, 1), height: max(addPropertyRowHeight, 1))
        if addPropertyRowHost.frame != frame { addPropertyRowHost.frame = frame }
        return addPropertyRowHeight
    }
}
#endif
