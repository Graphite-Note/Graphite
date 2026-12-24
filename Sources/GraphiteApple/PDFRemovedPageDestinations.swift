/**
 * File: PDFRemovedPageDestinations.swift
 * --------------------------------------
 * Layer: Apple
 * Description: The outline entries and links a deletion of pages takes from a PDF, kept as plain values so that undoing
 *              the deletion gives them back; and the outline entries removed by themselves.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */
import Foundation
import PDFKit
import GraphiteCore

/// The outline entries and links that open pages about to be deleted, and the links on those pages. A deletion removes
/// the entries and empties the links (`ResolvedDestinations`), in the file too, and the copies of the pages Undo puts
/// back carry neither. Pages are named by their index before the deletion, which is their index once they are back.
public struct PDFRemovedPageDestinations: Sendable {
    private struct Target: Sendable {
        let pageIndex: Int
        let point: CGPoint
        let zoom: CGFloat

        init?(_ destination: PDFDestination?, in document: PDFDocument) {
            guard let destination, let page = destination.page, ResolvedDestinations.contains(page, in: document) else { return nil }
            pageIndex = document.index(for: page)
            point = destination.point
            zoom = destination.zoom
        }

        func destination(in document: PDFDocument) -> PDFDestination? {
            guard pageIndex < document.pageCount, let page = document.page(at: pageIndex) else { return nil }
            let destination = PDFDestination(page: page, at: point)
            destination.zoom = zoom
            return destination
        }
    }

    private struct OutlineEntry: Sendable {
        /// Child indices from the outline root, before the deletion.
        let path: [Int]
        let label: String?
        let isOpen: Bool
        /// Whether the deletion removes the entry; one that keeps children stays without its destination.
        let isRemoved: Bool
        /// Nil for an entry that opens no page, as one that only holds others or opens `address`.
        let target: Target?
        var address: URL?
    }

    private struct Link: Sendable {
        let pageIndex: Int
        let bounds: CGRect
        let opensThroughAction: Bool
        let target: Target
    }

    /// In outline order, each parent before its children, so each path is right once the entries before it are back.
    private let outlineEntries: [OutlineEntry]
    private let links: [Link]

    /// How far, in points, a link's rectangle may be from the one kept: a written file rounds it.
    private static let boundsTolerance: CGFloat = 0.5

    public var isEmpty: Bool { outlineEntries.isEmpty && links.isEmpty }

    /// Reads them before the pages at `removedIndices` are deleted from `document`.
    public init(deletingPagesAt removedIndices: Set<Int>, from document: PDFDocument) {
        outlineEntries = Self.outlineEntries(openingPagesAt: removedIndices, in: document)
        links = (0..<document.pageCount).flatMap { pageIndex in
            (document.page(at: pageIndex)?.annotations ?? []).compactMap { annotation -> Link? in
                guard let target = Self.linkTarget(of: annotation, in: document),
                      removedIndices.contains(pageIndex) || removedIndices.contains(target.pageIndex) else { return nil }
                return Link(pageIndex: pageIndex, bounds: annotation.bounds, opensThroughAction: annotation.action is PDFActionGoTo, target: target)
            }
        }
    }

    /// Only the outline entries, for pages the history takes out again: nothing but the outline is read.
    public init(outlineEntriesOpeningPagesAt removedIndices: Set<Int>, in document: PDFDocument) {
        outlineEntries = Self.outlineEntries(openingPagesAt: removedIndices, in: document)
        links = []
    }

    /// The outline entry at `path` with all entries under it, about to be removed (`PDFEdit.removeOutlineItem`).
    public init(removingOutlineItemAt path: [Int], from document: PDFDocument) {
        outlineEntries = Self.outlineItems(of: document).filter { _, itemPath in itemPath.starts(with: path) }.map { item, itemPath in
            OutlineEntry(path: itemPath, label: item.label, isOpen: item.isOpen, isRemoved: true, target: Target(item.destination, in: document),
                         address: (item.action as? PDFActionURL)?.url)
        }
        links = []
    }

    private init(outlineEntries: [OutlineEntry], links: [Link]) {
        self.outlineEntries = outlineEntries
        self.links = links
    }

    /// The same links, with the outline entries of a later deletion of the same pages: bookmarks may have come and gone since.
    public func takingOutlineEntries(from laterDeletion: PDFRemovedPageDestinations) -> PDFRemovedPageDestinations {
        PDFRemovedPageDestinations(outlineEntries: laterDeletion.outlineEntries, links: links)
    }

    /// Every entry of the outline, each before those under it, with its path of child indices.
    private static func outlineItems(of document: PDFDocument) -> [(item: PDFOutline, path: [Int])] {
        guard let root = document.outlineRoot else { return [] }
        var items: [(item: PDFOutline, path: [Int])] = []
        var pendingItems: [(item: PDFOutline, path: [Int])] = (0..<root.numberOfChildren).reversed().compactMap { childIndex in
            root.child(at: childIndex).map { child in (child, [childIndex]) }
        }
        while let (item, path) = pendingItems.popLast() {
            items.append((item, path))
            for childIndex in (0..<item.numberOfChildren).reversed() {
                if let child = item.child(at: childIndex) { pendingItems.append((child, path + [childIndex])) }
            }
        }
        return items
    }

    private static func outlineEntries(openingPagesAt removedIndices: Set<Int>, in document: PDFDocument) -> [OutlineEntry] {
        let items = outlineItems(of: document)
        var entries: [OutlineEntry] = []
        var removedChildCounts: [[Int]: Int] = [:]
        // Children first: the deletion removes a parent only when all its children went.
        for (item, path) in items.reversed() {
            guard let target = Target(item.destination, in: document), removedIndices.contains(target.pageIndex) else { continue }
            let isRemoved = item.numberOfChildren == removedChildCounts[path, default: 0]
            if isRemoved { removedChildCounts[Array(path.dropLast()), default: 0] += 1 }
            entries.append(OutlineEntry(path: path, label: item.label, isOpen: item.isOpen, isRemoved: isRemoved, target: target))
        }
        return entries.reversed()
    }

    private static func linkTarget(of annotation: PDFAnnotation, in document: PDFDocument) -> Target? {
        guard annotation.type == "Link" else { return nil }
        return Target(annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination, in: document)
    }

    /// Gives the entries and links back, once the pages are back at their places.
    func restore(in document: PDFDocument) {
        restoreOutline(in: document)
        for (pageIndex, pageLinks) in Dictionary(grouping: links, by: \.pageIndex) where pageIndex < document.pageCount {
            var emptiedLinks = (document.page(at: pageIndex)?.annotations ?? []).filter { annotation in
                annotation.type == "Link" && Self.linkTarget(of: annotation, in: document) == nil
            }
            for link in pageLinks {
                guard let position = emptiedLinks.firstIndex(where: { annotation in Self.isSamePlace(annotation.bounds, link.bounds) }),
                      let destination = link.target.destination(in: document) else { continue }
                let annotation = emptiedLinks.remove(at: position)
                if link.opensThroughAction { annotation.action = PDFActionGoTo(destination: destination) } else { annotation.destination = destination }
            }
        }
    }

    private func restoreOutline(in document: PDFDocument) {
        guard !outlineEntries.isEmpty else { return }
        let root = document.outlineRoot ?? PDFOutline()
        var restoredItems: [(item: PDFOutline, isOpen: Bool)] = []
        for entry in outlineEntries {
            let destination = entry.target?.destination(in: document)
            guard destination != nil || entry.target == nil, let childIndex = entry.path.last,
                  let parent = Self.item(at: entry.path.dropLast(), below: root) else { continue }
            if entry.isRemoved {
                let item = PDFOutline()
                item.label = entry.label
                if let destination { item.destination = destination }
                if let address = entry.address { item.action = PDFActionURL(url: address) }
                parent.insertChild(item, at: min(childIndex, parent.numberOfChildren))
                restoredItems.append((item, entry.isOpen))
            } else if childIndex < parent.numberOfChildren, let item = parent.child(at: childIndex), item.label == entry.label,
                      Target(item.destination, in: document) == nil {
                item.destination = destination
            }
        }
        // Once their children are back: an entry without children is never open.
        for (item, isOpen) in restoredItems where item.isOpen != isOpen { item.isOpen = isOpen }
        document.outlineRoot = root
    }

    private static func item(at path: ArraySlice<Int>, below root: PDFOutline) -> PDFOutline? {
        var item = root
        for childIndex in path {
            guard childIndex < item.numberOfChildren, let child = item.child(at: childIndex) else { return nil }
            item = child
        }
        return item
    }

    private static func isSamePlace(_ bounds: CGRect, _ otherBounds: CGRect) -> Bool {
        abs(bounds.minX - otherBounds.minX) <= boundsTolerance && abs(bounds.minY - otherBounds.minY) <= boundsTolerance
            && abs(bounds.width - otherBounds.width) <= boundsTolerance && abs(bounds.height - otherBounds.height) <= boundsTolerance
    }
}

public extension PDFFileService {
    /// The runs of pages as PDFs, as `export(baselineURL:edits:pageRuns:)` writes them, with the outline entries and links
    /// deleting those pages takes away: what Undo needs to put the pages back.
    func copyForUndo(baselineURL: URL, edits: [PDFEdit], pageRuns: [[Int]]) throws -> (pageRuns: [Data], destinations: PDFRemovedPageDestinations) {
        let document = try Self.snapshot(at: baselineURL)
        PDFPageManager.prepareForWriting(document)
        try PDFPageManager.replay(edits, on: document)
        // Written before the links are read: once a link's action has been read, PDFKit writes the link with something that
        // is no page (`/D [ /#23233 … ]`), and the page put back then opened its own copy's first page.
        let copies = try pageRuns.map { pageRun in try PDFPageManager.export(pages: pageRun, from: document) }
        return (copies, PDFRemovedPageDestinations(deletingPagesAt: Set(pageRuns.joined()), from: document))
    }

    /// The PDF as it was before the edits that are replayed on it.
    internal static func snapshot(at baselineURL: URL) throws -> PDFDocument {
        guard let document = PDFDocument(url: baselineURL) else { throw GraphiteError.invalidFile("The PDF snapshot is unavailable.") }
        return document
    }
}
