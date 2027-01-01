/**
 * File: PDFSessionPageInsertion.swift
 * -----------------------------------
 * Layer: UI
 * Description: Puts new pages into an open PDF: paper like the page in view, or the pages of another PDF.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import Foundation
import PDFKit
import GraphiteCore
import GraphiteApple

extension PDFSession {
    /// Inserts a page of paper the size of the page in view, in the spacing and colors
    /// `paper` gives.
    func insertPaper(_ paper: PaperSpecification, at insertionIndex: Int) async throws {
        let referencePage = document.page(at: min(currentPageIndex, max(0, pageCount - 1)))
        let referenceBounds = referencePage?.bounds(for: .cropBox) ?? CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        // The page as shown: a portrait page turned a quarter is shown landscape.
        let isQuarterTurned = ((referencePage?.rotation ?? 0) / 90) % 2 != 0
        let pageSize = isQuarterTurned ? CGSize(width: referenceBounds.height, height: referenceBounds.width) : referenceBounds.size
        let paperData = try await Task.detached { try PDFTemplateGenerator.pageData(paper: paper, matching: pageSize) }.value
        let clampedIndex = min(max(0, insertionIndex), pageCount)
        try insertPages(paperData, at: clampedIndex, actionName: "Insert Page")
        go(to: clampedIndex)
    }

    /// The file is read, and its pages made ready, in the background. Copying its pages into the displayed document
    /// stays on the main actor, which owns that `PDFDocument`.
    func importPages(from sourceLocation: URL, at insertionIndex: Int) async throws {
        let pages = try await Task.detached {
            let hasAccess = sourceLocation.startAccessingSecurityScopedResource()
            defer { if hasAccess { sourceLocation.stopAccessingSecurityScopedResource() } }
            return try PDFPagesToInsert(data: AtomicFileWriter().read(sourceLocation, maximumBytes: Self.maximumImportedPDFBytes).data).prepared()
        }.value
        let clampedIndex = min(max(0, insertionIndex), pageCount)
        try insertPages(pages, at: clampedIndex, actionName: "Import Pages")
        go(to: clampedIndex)
    }
}
