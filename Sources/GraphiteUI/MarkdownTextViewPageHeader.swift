/**
 * File: MarkdownTextViewPageHeader.swift
 * --------------------------------------
 * Layer: UI
 * Description: The cover and icon a note's text view can show above its inline title, as Live Preview draws them on
 *              the phone and the iPad: laid across the view's whole width at its top, with the title and the text
 *              starting below.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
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

    /// Hears the keyboard come and go, for the height the cover is sized from (`PageHeaderViewHeight`).
    func watchKeyboardForPageHeader() {
        let center = NotificationCenter.default
        // The change of frame is announced first, before the views make room for the keyboard.
        center.addObserver(self, selector: #selector(keyboardWillChangeFrame(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardDidHide), name: UIResponder.keyboardDidHideNotification, object: nil)
    }

    @objc private func keyboardWillChangeFrame(_ notification: Notification) {
        guard let frame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue,
              let screen = (notification.object as? UIScreen) ?? window?.windowScene?.screen else { return }
        // A keyboard on its way out counts as up until it is gone: the view gets its height back only then.
        if frame.height > 0, frame.minY < screen.bounds.maxY { pageHeaderViewHeight.isKeyboardUp = true }
    }

    @objc private func keyboardDidHide() {
        pageHeaderViewHeight.isKeyboardUp = false
        if pageHeader != nil { setNeedsLayout() }
    }

    /// Where the header's icon lines up with the title, and the view's height, which sets the cover's.
    var pageHeaderLayout: NotePageHeaderLayout {
        let horizontalInset = usesReadableLineLength ? max(Self.minimumHorizontalInset, (bounds.width - readableColumnWidth) / 2) : Self.minimumHorizontalInset
        return NotePageHeaderLayout(columnLeading: horizontalInset + textContainer.lineFragmentPadding,
                                    viewHeight: pageHeaderViewHeight.height > 0 ? pageHeaderViewHeight.height : 700)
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
