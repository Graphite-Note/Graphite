/**
 * File: PDFViewPagesInView.swift
 * ------------------------------
 * Layer: UI
 * Description: The pages a PDF view shows, known also in the moment after a jump to another page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import PDFKit

extension PDFView {
    /// The indices of the pages on screen, first to last; nil without a page.
    ///
    /// After a jump to a page further away, PDFKit says that the pages on screen changed while its own `visiblePages` is
    /// still empty, and does not say it again once the page is there. So the pages at the view's corners count as well.
    var pageIndicesInView: ClosedRange<Int>? {
        guard let document else { return nil }
        let corners = [CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.maxY)]
        let pages = visiblePages + corners.compactMap { corner in page(for: corner, nearest: true) }
        let pageIndices = pages.map { page in document.index(for: page) }.filter { pageIndex in pageIndex != NSNotFound }
        guard let first = pageIndices.min(), let last = pageIndices.max() else { return nil }
        return first...last
    }
}
