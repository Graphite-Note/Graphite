/**
 * File: PDFSessionChangedElsewhere.swift
 * --------------------------------------
 * Layer: UI
 * Description: An open PDF taking the pages another device or app changed, page by page, instead of being read again
 *              whole, so the pages nobody changed, their ink and the zoom stay as they are.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import Foundation
import PDFKit
import GraphiteCore
import GraphiteApple

/// A PDF open on two devices (the iPad and the Mac, over iCloud) is saved whole by the device written on, and the other
/// one read it again whole: a new session and new views, so every page's ink was drawn again (ink on a page nobody
/// touched blinked at each save of the other device) and the zoom went back to fitting the width. When only some pages'
/// annotations changed, which is what writing on the other device does, the open session takes those pages from the
/// version just read and keeps everything else (`PDFFileComparison`, `PDFPageManager.replacePages`).
extension PDFSession {
    /// What changed from the version of the file this session edits on to the one `reloaded` read, compared off the
    /// main actor.
    func change(toReadingOf reloaded: PDFSession) async -> PDFFileChange {
        guard !isPasswordProtected, !reloaded.isPasswordProtected else { return .pages }
        let ownBaseline = currentBaseline
        let reloadedBaseline = reloaded.currentBaseline
        return await Task.detached(priority: .userInitiated) {
            // Both copies are kept until the files are read: a save meanwhile would remove the session's own.
            withExtendedLifetime((ownBaseline, reloadedBaseline)) {
                PDFFileComparison.change(from: ownBaseline.location, to: reloadedBaseline.location)
            }
        }.value
    }

    /// Whether the open session can take the pages that changed, rather than be replaced whole or kept with its own edits.
    func canTakePages(of reloaded: PDFSession, change: PDFFileChange) -> Bool {
        guard case .annotations(let changedPageIndices) = change else { return false }
        let hasRoomForEdits = !hasUnsavedChanges && !hasExternalConflict || keepsUnsavedEdits(besideVersionOf: reloaded, onPages: changedPageIndices)
        return hasRoomForEdits && !isSaving
            && reloaded.document.pageCount == document.pageCount && reloaded.hasDigitalSignatures == hasDigitalSignatures
            && reloaded.isPasswordProtected == isPasswordProtected && reloaded.formFieldPageNumbers == formFieldPageNumbers
            && reloaded.structureEntriesLostByPageChanges == structureEntriesLostByPageChanges
    }

    /// Whether the edits not saved yet and the version another window of Graphite saved go together: no page was changed in
    /// both. Asked about all the same, one of the two was left out of the file, or kept in a copy beside it, though one
    /// person had made both. What another app or device wrote is asked about, as for a note.
    private func keepsUnsavedEdits(besideVersionOf reloaded: PDFSession, onPages changedPageIndices: [Int]) -> Bool {
        guard hasUnsavedChanges, isSuccessorFromAnotherWindow(reloaded.shownVersion), let pagesOfUnsavedEdits else { return false }
        return pagesOfUnsavedEdits.isDisjoint(with: changedPageIndices)
    }

    /// Takes from `reloaded` the pages whose annotations changed, and its reading of the file. False when the change is
    /// more than that, or this session has edits of its own that cannot stay beside it, or is saving them; `reloaded` then
    /// takes its place whole, or both versions are kept.
    func takePagesChanged(in reloaded: PDFSession, change: PDFFileChange) -> Bool {
        guard case .annotations(let changedPageIndices) = change, canTakePages(of: reloaded, change: change) else { return false }
        var replacements: [Int: PDFPage] = [:]
        for pageIndex in changedPageIndices {
            guard let page = reloaded.document.page(at: pageIndex) else { return false }
            replacements[pageIndex] = page
        }
        if !replacements.isEmpty {
            let placesBeforeReplacing = placesOfViews()
            let followedPages = replacements.compactMap { pageIndex, replacement in
                document.page(at: pageIndex).map { page in (historyPage(for: page), replacement) }
            }
            PDFPageManager.replacePages(replacements, in: document)
            // The text box typed in, and what is selected, are on the page that took their page's place.
            for (historyPage, replacement) in followedPages { rebind(historyPage, to: replacement) }
            // With the PDF on both sides of a split, PDFKit tells one view of the pages replaced.
            showPagesAgain(at: placesBeforeReplacing)
            // A step of the history may name a page replaced, whose ink it would put back over the other device's.
            undoManager.removeAllActions()
            undoAvailability.refresh()
            textBoxesDidChange()
        }
        takeReading(of: reloaded, pagesReplaced: !replacements.isEmpty)
        return true
    }

    /// A mark or note held since a menu, a colour panel or a click named it, as the document has it now: on the page that
    /// took its page's place when another device wrote there. Nil when the page, or the annotation on the new one, is gone.
    func annotationNow(_ annotation: PDFAnnotation, on page: PDFPage) -> (annotation: PDFAnnotation, page: PDFPage)? {
        guard let pageNow = pageNow(for: page) else { return nil }
        guard pageNow !== page else { return (annotation, page) }
        let reference = PDFAnnotationReference(annotation: annotation, pageIndex: document.index(for: pageNow))
        return pageNow.annotations.first(where: reference.matches).map { annotationNow in (annotationNow, pageNow) }
    }

    /// A page a tool holds since a press began or something on it was selected, as the document has it now: the page itself,
    /// or the one that took its place when another device wrote there. Nil when it is gone.
    func pageNow(for page: PDFPage) -> PDFPage? {
        guard page.document !== document else { return page }
        // A page replaced goes on naming the box that follows it, for as long as something holds the page.
        guard let pageNow = historyPages.object(forKey: page)?.page, pageNow.document === document else { return nil }
        return pageNow
    }

    /// Whether this session has edits that another version of the file must not replace, asked right before its pages are
    /// taken: ink and text a view has not written yet are written, and with the other edits kept and shown as a conflict,
    /// both versions staying until the person chooses.
    func keepsOwnEditsAsConflict() -> Bool {
        writePendingInkRecords()
        guard hasUnsavedChanges else { return false }
        hasExternalConflict = true
        errorMessage = GraphiteError.conflict.localizedDescription
        return true
    }
}
