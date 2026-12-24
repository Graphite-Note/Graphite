/**
 * File: PDFPageJump.swift
 * -----------------------
 * Layer: UI
 * Description: Shows a page of a PDF from its top, at any zoom.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import PDFKit
#if canImport(UIKit)
import UIKit
#endif

extension PDFView {
    /// Shows `page` from its top, as far across as the view was before. PDFKit's own jump on an iPhone (HUNT-1249) showed a
    /// page with its first lines above the screen, at twice its size also moved to its right edge, and at three times
    /// stayed on the page it was on while `currentPage` said the new one.
    func showTop(of page: PDFPage) {
        #if canImport(UIKit)
        let placeAcross = documentView?.enclosingScrollView?.contentOffset.x
        go(to: page)
        guard let scrollView = documentView?.enclosingScrollView, scrollView.bounds.height > 0, let placeAcross else { return }
        let pageFrame = scrollView.convert(convert(page.bounds(for: displayBox), from: page), from: self)
        let offset = scrollView.reachableOffset(CGPoint(x: placeAcross, y: pageFrame.minY - scrollView.adjustedContentInset.top))
        if offset != scrollView.contentOffset { scrollView.setContentOffset(offset, animated: false) }
        #else
        go(to: page)
        #endif
    }
}

#if canImport(UIKit)
extension UIScrollView {
    /// The nearest offset to `offset` a finger can scroll to.
    func reachableOffset(_ offset: CGPoint) -> CGPoint {
        let insets = adjustedContentInset
        return CGPoint(x: min(max(offset.x, -insets.left), max(-insets.left, contentSize.width - bounds.width + insets.right)),
                       y: min(max(offset.y, -insets.top), max(-insets.top, contentSize.height - bounds.height + insets.bottom)))
    }
}
#endif
