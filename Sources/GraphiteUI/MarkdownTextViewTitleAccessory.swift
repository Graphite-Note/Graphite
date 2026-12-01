/**
 * File: MarkdownTextViewTitleAccessory.swift
 * ------------------------------------------
 * Layer: UI
 * Description: The row a note's text view can show under its inline title, such as the phone's Add Emoji, Add Cover
 *              and Add Details: placed in the text's column, with the text starting below it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if canImport(UIKit)
import UIKit

extension MarkdownTextView {
    /// The room between the row and the text below it, while the row shows.
    private static let titleAccessorySpacing: CGFloat = 8

    /// Puts the row's view in the text view, and takes the last one out.
    func titleAccessoryDidChange(from oldAccessory: UIViewController?) {
        guard titleAccessory !== oldAccessory else { return }
        oldAccessory?.view.removeFromSuperview()
        if let accessoryView = titleAccessory?.view { addSubview(accessoryView) }
        if titleAccessory == nil { titleAccessoryHeight = 0 }
        setNeedsLayout()
    }

    /// Lays the row out at `top`, across the text's column, and returns where the text starts below it.
    func placeTitleAccessory(at top: CGFloat, horizontalInset: CGFloat) -> CGFloat {
        guard let accessoryView = titleAccessory?.view else { return top }
        // The row's first label lines up with the title's text, its padding reaching into the margin.
        let leading = horizontalInset + textContainer.lineFragmentPadding - NoteTitleAddRow.labelInset
        let width = max(bounds.width - 2 * leading, 1)
        // The row's own height is reported by its content; a little room lets it start measuring.
        let frame = CGRect(x: leading, y: top, width: width, height: max(titleAccessoryHeight, 1))
        if accessoryView.frame != frame { accessoryView.frame = frame }
        guard titleAccessoryHeight > 0 else { return top }
        return top + titleAccessoryHeight + Self.titleAccessorySpacing
    }
}
#endif
