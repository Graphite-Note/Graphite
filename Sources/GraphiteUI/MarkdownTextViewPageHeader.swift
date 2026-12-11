/**
 * File: MarkdownTextViewPageHeader.swift
 * --------------------------------------
 * Layer: UI
 * Description: The cover and icon a note's text view can show above its inline title, as Live Preview draws them on
 *              the phone and the iPad: laid across the view's whole width at its top, with the title and the text
 *              starting below.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

#if canImport(UIKit)
import UIKit

extension MarkdownTextView {
    /// The room between the header and the title below it, while the header shows.
    private static let pageHeaderSpacing: CGFloat = 16

    /// Puts the header's view in the text view, and takes the last one out.
    func pageHeaderDidChange(from oldHeader: UIViewController?) {
        guard pageHeader !== oldHeader else { return }
        oldHeader?.view.removeFromSuperview()
        if let headerView = pageHeader?.view { addSubview(headerView) }
        if pageHeader == nil { pageHeaderHeight = 0 }
        setNeedsLayout()
    }

    /// Where the header's icon lines up with the title, and the view's height, which sets the cover's.
    var pageHeaderLayout: NotePageHeaderLayout {
        let horizontalInset = usesReadableLineLength ? max(Self.minimumHorizontalInset, (bounds.width - readableColumnWidth) / 2) : Self.minimumHorizontalInset
        return NotePageHeaderLayout(columnLeading: horizontalInset + textContainer.lineFragmentPadding, viewHeight: bounds.height > 0 ? bounds.height : 700)
    }

    /// Lays the header across the view's top and returns where the title starts below it: `defaultTop` while the header
    /// draws nothing.
    func placePageHeader(defaultTop: CGFloat) -> CGFloat {
        guard let headerView = pageHeader?.view else { return defaultTop }
        // The header's own height is reported by its content; a little room lets it start measuring.
        let frame = CGRect(x: 0, y: 0, width: max(bounds.width, 1), height: max(pageHeaderHeight, 1))
        if headerView.frame != frame { headerView.frame = frame }
        guard pageHeaderHeight > 0 else { return defaultTop }
        return pageHeaderHeight + Self.pageHeaderSpacing
    }
}
#endif
