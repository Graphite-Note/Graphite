/**
 * File: PDFPageExport.swift
 * -------------------------
 * Layer: Apple
 * Description: Pages of a PDF as PDFs of their own, as saving would write them: for sharing, and for Undo of deleted pages
 *              and of a change of paper.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */
import Foundation
import PDFKit
import GraphiteCore

extension PDFPageManager {
    /// A PDF with only the given pages. The document is written and read back first so
    /// that annotation names and appearance streams are carried exactly as they are saved;
    /// copying live pages into a new document drops them.
    public static func export(pages: [Int], from document: PDFDocument) throws -> Data {
        let selectedPages = try pagesToExport(pages, from: document)
        guard let documentData = writtenData(of: document) else { throw couldNotPrepareExport }
        return try export(selectedPages, fromFile: documentData, objects: PDFKeptFile.objects(of: documentData), pageCount: document.pageCount)
    }

    /// One PDF for each run of pages, as `export(pages:from:)` writes them. The document is written once for all of them:
    /// written again for each run, a change of the paper of every page of a notebook wrote the notebook once a page.
    public static func export(pageRuns: [[Int]], from document: PDFDocument) throws -> [Data] {
        let selectedRuns = try pageRuns.map { pageRun in try pagesToExport(pageRun, from: document) }
        guard !selectedRuns.isEmpty else { return [] }
        guard let documentData = writtenData(of: document) else { throw couldNotPrepareExport }
        let objects = PDFKeptFile.objects(of: documentData)
        return try selectedRuns.map { selectedPages in
            // A run's document is let go before the next is read, so a long notebook is not in memory once a page.
            try autoreleasepool { try export(selectedPages, fromFile: documentData, objects: objects, pageCount: document.pageCount) }
        }
    }

    private static let couldNotPrepareExport = GraphiteError.invalidFile("Could not prepare the pages for export.")

    private static func pagesToExport(_ pages: [Int], from document: PDFDocument) throws -> Set<Int> {
        let selectedPages = Set(pages)
        guard !selectedPages.isEmpty else { throw GraphiteError.invalidFile("Select at least one page to export.") }
        guard selectedPages.allSatisfy({ pageIndex in pageIndex >= 0 && pageIndex < document.pageCount }) else {
            throw GraphiteError.invalidFile("Cannot export missing page.")
        }
        return selectedPages
    }

    /// The selected pages of a file `writtenData(of:)` wrote. Taking pages out changes the document read, so each run reads its own.
    /// Only the annotations of the selected pages are read: on a written notebook, reading them was nine tenths of the time a
    /// page took, and those of the pages taken out say nothing about the ones that stay.
    private static func export(_ selectedPages: Set<Int>, fromFile documentData: Data, objects: PDFFileObjects?, pageCount: Int) throws -> Data {
        guard let exported = PDFDocument(data: documentData), exported.pageCount == pageCount else { throw couldNotPrepareExport }
        prepareForWriting(exported)
        let keptFile = PDFKeptFile.remember(exported, editedPageIndices: selectedPages, objects: objects)
        let pages = selectedPages.sorted().compactMap(exported.page(at:))
        PDFAnnotationInFile.remember(on: pages)
        // Outline entries and links to pages that are not exported are removed rather than
        // written as destinations to the first page.
        var destinations = ResolvedDestinations(in: exported, includesOutline: true, includesLinks: false)
        destinations.readLinks(on: pages)
        for pageIndex in (0..<exported.pageCount).reversed() where !selectedPages.contains(pageIndex) {
            exported.removePage(at: pageIndex)
        }
        destinations.restore(in: exported)
        keptFile?.noteChanges(on: exported, changesPages: true)
        preserveGraphiteKeysThroughPageTreeRewrite(in: exported)
        guard exported.pageCount == selectedPages.count, let exportedData = writtenData(of: exported) else {
            throw GraphiteError.invalidFile("Could not export the selected pages.")
        }
        return exportedData
    }
}
