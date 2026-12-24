/**
 * File: PDFSessionBookmarks.swift
 * -------------------------------
 * Layer: UI
 * Description: The bookmarks of a PDF: which pages have one, adding one to a page, and removing one or another outline entry.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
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

    /// Removes a bookmark, or an outline entry with every entry under it, as a step Undo takes back.
    func removeOutlineEntry(_ entry: PDFOutlineEntry) throws {
        let removedEntries = PDFRemovedPageDestinations(removingOutlineItemAt: entry.path, from: document)
        try apply(.removeOutlineItem(path: entry.path))
        registerStep(named: entry.isBookmark ? "Remove Bookmark" : "Remove from Outline") { session in
            try session.apply(.restoreDestinations(removedEntries))
        } redo: { session in
            try session.apply(.removeOutlineItem(path: entry.path))
        }
    }
}
