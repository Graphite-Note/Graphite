/**
 * File: WorkspaceSectionLinkMoves.swift
 * -------------------------------------
 * Layer: UI
 * Description: A note that moves or is renamed keeps the PDF pages that link to its sections: the PDFs linking to it
 *              are found through the index before it moves (WorkspaceFileManagement.swift, which imports the index),
 *              and their section pictures link to its new place after. So does a recording a page's ink, or a drawing's
 *              (WorkspaceRecordedDrawings.swift), was written during.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 31/12/2026
 */

import Foundation
import PDFKit
import GraphiteCore
import GraphiteApple

extension WorkspaceModel {
    /// Whether the pages of a PDF can link to the file in a way a move follows: a note, or a recording.
    static func canBeLinkedByPDFPages(_ path: VaultPath) -> Bool {
        let kind = DocumentKind(path: path)
        return kind == .markdown || kind == .media
    }

    /// The open PDFs the index reads before a move, whose pages may link to what moves. A PDF saves itself as it is changed,
    /// so its file may be ahead of the index without a change to save now; one the index has read is only looked up.
    func openPDFsToIndex(beforeMoving path: VaultPath) -> [VaultPath] {
        guard isDirectory(path) || Self.canBeLinkedByPDFPages(path) else { return [] }
        return tabDocuments.values.compactMap(\.pdfSession).compactMap { session in vaultPath(for: session.location) }
    }

    /// Gives what these files link to its new place: the pages of the PDFs, and the recordings drawings were written during. A
    /// drawing can be a PDF file, so those are asked for both.
    /// - Returns: The files written outside a session, by their path after the move, and what could not be done.
    func relinkPDFsAndDrawings(_ files: Set<VaultPath>, after moves: [VaultPath: VaultPath]) async -> (written: [VaultPath], problems: [String]) {
        let pdfs = await relinkSectionPictures(in: files.filter { file in DocumentKind(path: file) == .pdf }, after: moves)
        let drawings = await relinkRecordings(ofDrawings: files, after: moves)
        return (pdfs.written + drawings.written, pdfs.problems + drawings.problems)
    }

    /// Gives the section pictures, the text that links to a note and the links to recordings of these PDFs the moved files' new places: through its
    /// session for a PDF that is open, which saves as an edit does, else in its file, replaced
    /// atomically if no one changed it meanwhile. Not a step of any history.
    ///
    /// - Returns: The PDFs written, by their path after the move, and what could not be done.
    func relinkSectionPictures(in pdfs: Set<VaultPath>, after moves: [VaultPath: VaultPath]) async -> (written: [VaultPath], problems: [String]) {
        let rewrite: @Sendable (String) -> String? = { address in SectionLink.address(address, following: moves) }
        var written: [VaultPath] = []
        var problems: [String] = []
        // Every open one: a link taken back by Undo is in no file, and Redo writes it again.
        for session in tabDocuments.values.compactMap(\.pdfSession) { session.followedNoteMoves.append(moves) }
        for pdf in pdfs.sorted() {
            let path = moves[pdf] ?? pdf
            do {
                if let session = tabDocuments.values.compactMap(\.pdfSession).first(where: { session in vaultPath(for: session.location) == path }) {
                    for edit in PDFPageManager.sectionLinkEdits(in: session.document, rewriting: rewrite) { try session.apply(edit) }
                } else if try await relinkSectionPictures(inClosedPDFAt: path, rewriting: rewrite) {
                    written.append(path)
                }
            } catch {
                var reason: String?
                reason.report(error)
                if let reason { problems.append("The links of “\(path.name)” to the moved file could not be updated: \(reason)") }
            }
        }
        return (written, problems)
    }

    /// A PDF that moved with the note it links to is read again by its tab while its file is given the new links: the tab
    /// could keep the version before them, and its next save would meet a conflict nobody made. Such a tab reads it once more.
    func readAgainRelinkedPDFs(_ written: [VaultPath]) async {
        guard !written.isEmpty else { return }
        let writtenPaths = Set(written)
        for tab in layout.allTabs {
            // A tab on its way to another file is left to it: the person has chosen that one.
            guard let path = tab.path, writtenPaths.contains(path), let document = tabDocuments[tab.id], document.isOpening,
                  document.requestedPath == path else { continue }
            // The reading under way gives way to this one (`TabDocument.requestIdentifier`).
            await load(path, into: tab.id, pdfPageIndex: nil, recordsHistory: false, reportsFailure: false)
        }
        await checkOpenDocumentsForExternalChanges(limitedTo: writtenPaths)
    }

    /// Rewrites the section pictures of a PDF that is not open; false when it has none to change.
    private func relinkSectionPictures(inClosedPDFAt path: VaultPath, rewriting rewrite: @escaping @Sendable (String) -> String?) async throws -> Bool {
        guard let store else { return false }
        let location = try path.url(in: store.root)
        let snapshot = try await store.read(path)
        // Away from the main thread, which a long handwritten PDF held for a second.
        let edits = try await Task.detached(priority: .userInitiated) {
            try Self.sectionLinkEdits(inPDFAt: location, holding: snapshot.data, rewriting: rewrite)
        }.value
        guard !edits.isEmpty else { return false }
        _ = try await PDFFileService(writer: store.writer).save(url: location, revision: snapshot.revision, edits: edits)
        return true
    }

    /// The edits that give a closed PDF's section pictures their notes' new places. Reads every annotation of the PDF.
    nonisolated private static func sectionLinkEdits(inPDFAt location: URL, holding data: Data, rewriting rewrite: (String) -> String?) throws -> [PDFEdit] {
        // A signed PDF would lose its signature's validity: it keeps its links, as Graphite keeps it unchanged.
        guard !PDFStructureInspection.hasDigitalSignature(in: location), let document = PDFDocument(data: data), !document.isLocked,
              document.allowsDocumentChanges else { throw SectionLinkError.pdfNotChangeable }
        return PDFPageManager.sectionLinkEdits(in: document, rewriting: rewrite)
    }
}
