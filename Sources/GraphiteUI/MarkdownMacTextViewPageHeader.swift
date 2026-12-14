/**
 * File: MarkdownMacTextViewPageHeader.swift
 * -----------------------------------------
 * Layer: UI
 * Description: The note's cover and icon above its title in the Mac's Live Preview, as the iPhone and the iPad draw them:
 *              a SwiftUI header laid across the top of the text view, with the title and the text below it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

#if os(macOS)
import AppKit

extension MarkdownMacTextView {
    /// The room between the header and the title below it, while the header shows.
    static let pageHeaderSpacing: CGFloat = 16

    /// Puts the header's view in the text view, and takes the last one out.
    func pageHeaderDidChange(from oldHeader: NSView?) {
        guard pageLookHeader !== oldHeader else { return }
        oldHeader?.removeFromSuperview()
        if let pageLookHeader { addSubview(pageLookHeader) }
        if pageLookHeader == nil { pageLookHeaderHeight = 0 }
        layOutInlineTitle()
    }

    /// Where the header's icon lines up with the title, and the visible height, which sets the cover's.
    var pageHeaderLayout: NotePageHeaderLayout {
        let visibleHeight = enclosingScrollView?.contentView.bounds.height ?? 0
        return NotePageHeaderLayout(columnLeading: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0),
                                    viewHeight: visibleHeight > 0 ? visibleHeight : 700)
    }

    /// Lays the header across the view's top and returns where the title starts below it: `defaultTop` while the header
    /// draws nothing.
    func placePageHeader(defaultTop: CGFloat) -> CGFloat {
        guard let pageLookHeader else { return defaultTop }
        // The header's height is reported by its content; a little room lets it start measuring.
        let frame = NSRect(x: 0, y: 0, width: max(frame.width, 1), height: max(pageLookHeaderHeight, 1))
        if pageLookHeader.frame != frame { pageLookHeader.frame = frame }
        (pageLookHeader as? NotePageHeaderMacHost)?.follow(pageHeaderLayout)
        guard pageLookHeaderHeight > 0 else { return defaultTop }
        return pageLookHeaderHeight + Self.pageHeaderSpacing
    }

    /// How much lower the header puts the title: AppKit's inset is the same above and below the text, and this much is
    /// taken off the room below the last line so the end of a note still scrolls up to the middle.
    var pageHeaderRoom: CGFloat { pageLookHeaderHeight > 0 ? pageLookHeaderHeight + Self.pageHeaderSpacing : 0 }
}
#endif
