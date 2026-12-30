/**
 * File: PDFPageRowIdentity.swift
 * ------------------------------
 * Layer: UI
 * Description: Which row of a PDF's page list is which page, so a page that is moved travels to its place, a deleted one
 *              shrinks away and a new one grows in; and how the rows make room around a dragged page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import PDFKit

/// The rows' identifiers. A row is a number of its own rather than its page number, kept with its page when pages move.
/// Only the pages of rows that were shown are known, and only those near the rows on screen are asked for again, so a
/// long PDF asks PDFKit for no more pages than it shows. A class that nothing observes: it is brought up to date while
/// the list's body is read, with the version that changed.
@MainActor
final class PDFPageRowIdentity {
    private var version: Int?
    private var rowIdentifiers: [Int] = []
    private var nextIdentifier = 0
    /// The shown pages' identifiers. The page is held so that its object identifier cannot be a new page's.
    private var shownPages: [ObjectIdentifier: (identifier: Int, page: PDFPage)] = [:]
    /// Rows asked for past those on screen, which a deleted page pulls up into view.
    private static let windowMargin = 2

    func identifiers(for document: PDFDocument, version newVersion: Int, shownRows: some Collection<Int>) -> [Int] {
        guard newVersion != version else { return rowIdentifiers }
        let pageCount = document.pageCount
        guard version != nil else {
            version = newVersion
            rowIdentifiers = Array(0..<pageCount)
            nextIdentifier = pageCount
            return rowIdentifiers
        }
        version = newVersion
        var window = 0..<0
        if let first = shownRows.min(), let last = shownRows.max() {
            let lower = max(0, min(first - Self.windowMargin, pageCount))
            window = lower..<max(lower, min(pageCount, last + abs(pageCount - rowIdentifiers.count) + Self.windowMargin + 1))
        }
        var identifierByIndex: [Int: Int] = [:]
        var pagesInWindow: [Int: PDFPage] = [:]
        for pageIndex in window {
            guard let page = document.page(at: pageIndex) else { continue }
            pagesInWindow[pageIndex] = page
            identifierByIndex[pageIndex] = shownPages[ObjectIdentifier(page)]?.identifier
        }
        rowIdentifiers = Self.reconciled(previous: rowIdentifiers, pageCount: pageCount, window: window, known: identifierByIndex,
                                      nextIdentifier: &nextIdentifier)
        shownPages = [:]
        for (pageIndex, page) in pagesInWindow { record(page, at: pageIndex) }
        return rowIdentifiers
    }

    /// A row on screen shows `page` at `pageIndex`.
    func record(_ page: PDFPage, at pageIndex: Int) {
        guard rowIdentifiers.indices.contains(pageIndex) else { return }
        shownPages[ObjectIdentifier(page)] = (rowIdentifiers[pageIndex], page)
    }

    func identifier(at pageIndex: Int) -> Int? {
        rowIdentifiers.indices.contains(pageIndex) ? rowIdentifiers[pageIndex] : nil
    }

    /// The identifiers after a change to `pageCount` pages. A page in the window whose identifier is known keeps it; one
    /// that is not known there is new. Elsewhere a row keeps the identifier at its place, unless a page took it away.
    /// With no page of the window known, as when the whole document was read again, every row keeps its place.
    static func reconciled(previous: [Int], pageCount: Int, window: Range<Int>, known: [Int: Int], nextIdentifier: inout Int) -> [Int] {
        var taken = Set(known.values)
        var given = Set<Int>()
        return (0..<pageCount).map { pageIndex in
            if let identifier = known[pageIndex], given.insert(identifier).inserted { return identifier }
            if !(window.contains(pageIndex) && !known.isEmpty), previous.indices.contains(pageIndex), taken.insert(previous[pageIndex]).inserted {
                return previous[pageIndex]
            }
            defer { nextIdentifier += 1 }
            return nextIdentifier
        }
    }
}

/// One row of the page list.
struct PDFPageListRowPlace: Identifiable {
    let id: Int
    let pageIndex: Int
}

/// Rows before the place a drag would put its pages move up and those after it down, opening room for the line, and the
/// dragged page's own row dims.
struct PDFPageListRoom: ViewModifier {
    let targeting: PDFPageListDropTargeting
    let pageIndex: Int
    /// How far the rows on each side move.
    static let parting: CGFloat = 5
    static let draggedOpacity = 0.35

    func body(content: Content) -> some View {
        let insertionIndex = targeting.insertionIndex
        content
            .opacity(insertionIndex != nil && targeting.draggedPageIndex == pageIndex && targeting.carriesPage ? Self.draggedOpacity : 1)
            .offset(y: insertionIndex.map { index in pageIndex < index ? -Self.parting : Self.parting } ?? 0)
            .animation(GraphiteMotion.animation(for: .control), value: insertionIndex)
    }
}
