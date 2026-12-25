/**
 * File: MarkdownMacTextViewAccessibility.swift
 * --------------------------------------------
 * Layer: UI
 * Description: What VoiceOver finds inside the Mac's note text: the views placed in it, beside the links AppKit offers.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

#if os(macOS)
import AppKit

extension MarkdownMacTextView {
    /// AppKit's text view names its links alone, so VoiceOver could not reach the title, Add Property, a picture, a player or
    /// a card in Live Preview (HUNT-1916). The views AppKit draws the text with are no elements and leave themselves out.
    override func accessibilityChildren() -> [Any]? {
        let placedViews = subviews.filter { subview in !subview.isHidden && subview.alphaValue > 0 }
            .sorted { upperView, lowerView in upperView.frame.minY < lowerView.frame.minY }
        return (super.accessibilityChildren() ?? []) + NSAccessibility.unignoredChildren(from: placedViews)
    }
}
#endif
