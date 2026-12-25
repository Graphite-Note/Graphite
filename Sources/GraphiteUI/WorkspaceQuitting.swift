/**
 * File: WorkspaceQuitting.swift
 * -----------------------------
 * Layer: UI
 * Description: What a window saves and keeps before Graphite quits, and what quitting all the same would lose.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import Foundation

extension WorkspaceModel {
    /// Saves what the window holds, for quitting.
    func saveBeforeQuitting() async throws {
        // First: a plugin's view of a file is saved even when a note cannot be.
        await communityPlugins.saveOpenFileViews()
        await typedSettings.save()
        endNamingOnCanvases()
        // Before the documents: what is typed during a move is saved at the new place.
        await vaultChangesAskedFor.waitUntilAllEnded()
        var savingFailure: (any Error)?
        do { try await saveOpenDocuments() } catch { savingFailure = error }
        // After the notes: a folder of gigabytes takes longer than quitting waits. Also when a note could not be saved: it has
        // its draft, and quitting would leave out the rest of the files, or was refused for the note, which is safe.
        await filesBeingCopied.waitUntilAllEnded()
        await waitUntilImportsHaveEnded()
        if let savingFailure { throw savingFailure }
        // A text size changed a moment ago still waits to be written.
        await saveVaultAppearanceNow()
        // Quitting then writes a copy of it (`keepUnsavedDocumentsBeforeQuitting`).
        if let pdf = embeddedPDFSessions.sessionsWithUnsavedChanges().first { throw PDFNotSaved(name: pdf.location.lastPathComponent) }
    }

    /// Whether something was typed, pasted or moved since `saveBeforeQuitting` passed it.
    var hasMoreToSaveBeforeQuitting: Bool {
        guard attachmentSavesUnderWay.isEmpty, vaultChangesAskedFor.isEmpty, filesBeingCopied.isEmpty, !isImportingNotes else { return true }
        // A note a move let go of has its text in a copy, and is never saved.
        return tabDocuments.values.contains { document in document.hasUnsavedChanges && document.markdownSession?.wasLeftBehindByMove != true }
    }

    /// Whether quitting can go ahead with what could not be saved. Notes and canvases go to
    /// their drafts. A PDF is too large for one, so its edits go to a copy beside it, when the
    /// caller allows that write. No draft holds a picture just pasted, so quitting waits for its file, and none holds the
    /// links to an item that has just moved, so it waits for the notes with them, and for files being imported or copied, those of another app among them.
    func keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: Bool) async -> Bool {
        await keepUnsavedDocuments(writesPDFCopies: writesPDFCopies) && !isImportingNotes
    }

    /// `keepUnsavedDocumentsBeforeQuitting`, for a window that closes: an import from another app goes on without it.
    func keepUnsavedDocuments(writesPDFCopies: Bool) async -> Bool {
        // The deadline can come while another window or document still saves, before this one was asked to.
        endNamingOnCanvases()
        var isEverythingSafe = await keepUnsavedTextInDrafts()
        if !attachmentSavesUnderWay.isEmpty || !vaultChangesUnderWay.isEmpty || !filesBeingCopied.isEmpty { isEverythingSafe = false }
        // A PDF on both sides is one session: one copy of its edits.
        for pdf in pdfSessionsWithUnsavedChanges {
            guard writesPDFCopies, (try? await pdf.copyWithEveryChange()) != nil else { // Counted as not safe, which holds quitting.
                isEverythingSafe = false
                continue
            }
        }
        return isEverythingSafe
    }

    /// What neither a file nor a draft holds now, one line each.
    func lossesByQuittingNow() -> [String] {
        var losses: [String] = []
        for document in tabDocuments.values where document.takesInTextInNoDraft() {
            losses.append("What you last typed in “\(document.loadedPath?.name ?? title)”.")
        }
        for pdf in pdfSessionsWithUnsavedChanges {
            losses.append("What you wrote on “\(pdf.location.lastPathComponent)” that is not in the file yet.")
        }
        if !attachmentSavesUnderWay.isEmpty {
            losses.append(attachmentSavesUnderWay.count == 1 ? "A file you pasted or dropped, which is not in the vault yet."
                : "\(attachmentSavesUnderWay.count) files you pasted or dropped, which are not in the vault yet.")
        }
        if !vaultChangesUnderWay.isEmpty {
            losses.append("The rest of a move or a rename: the notes it has not reached keep the old name.")
        }
        if !filesBeingCopied.isEmpty {
            losses.append("The files still being copied into the vault: those not there yet are left out.")
        }
        if noteAppImport?.isImporting == true { losses.append("The rest of the import from another app: notes not in the vault yet are left out.") }
        if notebookImport?.isImporting == true { losses.append("The rest of the notebooks being imported: those not converted yet are left out.") }
        return losses.sorted()
    }

    /// Whether another app's notes, or Goodnotes or Notability notebooks, are being imported into the window's vault.
    var isImportingNotes: Bool { noteAppImport?.isImporting == true || notebookImport?.isImporting == true }

    /// Returns once no such import runs. One the person paused ends only when they go on with it or stop it.
    func waitUntilImportsHaveEnded() async {
        await noteAppImport?.waitUntilEnded()
        await notebookImport?.waitUntilEnded()
    }
}
