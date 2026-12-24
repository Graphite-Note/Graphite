/**
 * File: WorkspacePDFLinkedNote.swift
 * ----------------------------------
 * Layer: UI
 * Description: New Linked Note from a PDF's page: a note beside the PDF that starts with a link to the page, and the
 *              link back on the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Makes a note for a page of an open PDF, named after both ("Paper, p.3"), in the PDF's folder: its first line links
    /// to the page as Copy Link to This Page writes it, the page gets the note's name linking to it, and the note opens
    /// beside the PDF with the cursor under its link. The page's link is Obsidian's own address of the note, so Obsidian
    /// and any PDF reader follow it; a page that cannot take it says why, and the note is there all the same.
    /// - Returns: The note made, nil when none was.
    @discardableResult
    func createLinkedNote(for pdf: VaultPath, pageIndex: Int, in session: PDFSession) async -> VaultPath? {
        guard let store, let page = session.document.page(at: pageIndex) else { return nil }
        do {
            let name = PDFCitation.pageNoteName(displayName: pdf.stem, pageNumber: pageIndex + 1)
            if let problem = FileNameRules.problem(with: name, isNote: true) { throw GraphiteError.unavailable(problem) }
            let path = try await store.uniquePath(directory: pdf.parent, stem: name, extension: "md")
            let text = await pdfPageLink(to: pdf, pageIndex: pageIndex, for: path) + "\n\n"
            _ = try await store.save(Data(text.utf8), at: path, expecting: .absent)
            guard store === self.store else { return nil } // Another vault opened meanwhile: the new note is in the one left.
            refreshIndex(for: [path])
            if let address = sectionLinkAddress(for: SectionLink(notePath: path, subpath: nil)).flatMap(URL.init(string:)) {
                do {
                    try session.addNoteLink(titled: path.stem, address: address, on: page)
                } catch { session.reportFailedChange(error) }
            }
            await open(path, placement: placementBeside)
            if let noteSession = openMarkdownSession(at: path) {
                noteSession.selectionRequest = NSRange(location: (noteSession.text as NSString).length, length: 0)
                noteSession.startsEditingWhenShown = true
            }
            await showInListings(path)
            return path
        } catch {
            errorMessage.report(error)
            return nil
        }
    }
}
