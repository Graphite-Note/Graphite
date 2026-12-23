/**
 * File: PDFSessionBookmarks.swift
 * -------------------------------
 * Layer: UI
 * Description: The bookmarks of a PDF: which pages have one, and adding one to a page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteApple
import PDFKit

extension PDFSession {
    /// Pages with a bookmark: a top-level outline entry without children pointing to them.
    var bookmarkedPageIndices: Set<Int> {
        Set(outlineEntries.filter(\.isBookmark).compactMap(\.pageIndex))
    }

    func addBookmark(pageIndex: Int) throws {
        guard let page = document.page(at: pageIndex) else { return }
        // Without labels of its own, PDFKit names a page by its place in the file it was read from, which stays the same
        // after pages were moved, inserted or deleted.
        let numberInItsFile = page.pageRef.map { corePage in "\(corePage.pageNumber)" }
        let pageLabel = page.label.flatMap { label in label.isEmpty || label == numberInItsFile ? nil : label } ?? "\(pageIndex + 1)"
        try apply(.bookmark(page: pageIndex, label: PDFOutlineEntry.bookmarkLabelPrefix + pageLabel))
    }
}
