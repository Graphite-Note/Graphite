/**
 * File: WorkspaceWindowClosing.swift
 * ----------------------------------
 * Layer: UI
 * Description: What a window saves before it closes, and the copies of what cannot be saved in its file.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 25/12/2026
 */

import Foundation

extension WorkspaceModel {
    /// The window is closing: a recording is stopped and saved, then everything open in it is saved. A document whose save fails
    /// keeps its edits in a copy beside it ("… Graphite edits"), since the window that held
    /// them goes; the names of those copies, and of documents not even a copy took, are
    /// returned for another window to show.
    func saveBeforeWindowCloses() async -> (copied: [String], notCopied: [String]) {
        openWindow.isClosed = true
        // Until it is let go of, quitting waits for this window too, and so for the links to an item it has just renamed.
        if !vaultChangesAskedFor.isEmpty || !filesBeingCopied.isEmpty {
            // Saved first: a rename can wait for the vault to be read, and a folder being copied can take minutes, and no
            // autosave runs in a closed window.
            try? await saveOpenDocuments() // Tried again below, where a failure is told.
            await vaultChangesAskedFor.waitUntilAllEnded()
        }
        await saveRecordingBeforeWindowCloses()
        await filesBeingCopied.waitUntilAllEnded()
        await communityPlugins.saveOpenFileViews()
        endNamingOnCanvases()
        do {
            try await saveOpenDocuments()
            if embeddedPDFSessions.sessionsWithUnsavedChanges().isEmpty { return ([], []) }
            return await copyUnsavedDocuments()
        } catch {
            return await copyUnsavedDocuments()
        }
    }

    /// All that follows the window's closing. What could not be saved in place is said in a window that is still open.
    func saveAndLetGoOfClosedWindow() async {
        let outcome = await saveBeforeWindowCloses()
        let areEditsKept = await keepUnsavedDocuments(writesPDFCopies: true)
        if let problem = GraphiteWindowScene.closingProblem(copied: outcome.copied, notCopied: outcome.notCopied, areEditsKept: areEditsKept,
                                                            keepsUnsavedRecording: recording.recoveryURL != nil) {
            processServices.openWindows.all.first { window in !window.isClosed }?.presentProblem(problem)
        }
        if !areEditsKept { await keepUnsavedDocumentsOfClosedWindow() }
        // An import goes on, and quitting waits for it as for one in an open window. Its card went with the window: one that
        // was paused could not be gone on with.
        noteAppImport?.resumeImport()
        await waitUntilImportsHaveEnded()
        windowDidClose()
    }

    /// Once the window has closed, on a full disk or one that is gone: tries until its file, a copy or a draft holds everything.
    /// The window counts as open until then, so the text is still there and quitting says what it would lose.
    func keepUnsavedDocumentsOfClosedWindow() async {
        var failures = 0
        while await !keepUnsavedDocuments(writesPDFCopies: true) {
            failures += 1
            do { try await clock.sleep(for: AutosaveRetryPolicy.delay(afterConsecutiveFailures: failures)) } catch { return } // The app is ending.
            try? await saveOpenDocuments() // Asked again above, whether everything is kept.
        }
    }

    private func copyUnsavedDocuments() async -> (copied: [String], notCopied: [String]) {
        var copied: [String] = [], notCopied: [String] = []
        for document in tabDocuments.values {
            do {
                if let note = document.markdownSession, note.hasUnsavedChanges { copied.append(try await note.saveSeparateCopy().name) }
                if let canvas = document.canvasSession, canvas.hasUnsavedChanges { copied.append(try await canvas.saveSeparateCopy().name) }
            } catch {
                notCopied.append(document.loadedPath?.name ?? title)
            }
        }
        for pdf in pdfSessionsWithUnsavedChanges {
            do { copied.append(try await pdf.copyWithEveryChange().lastPathComponent) } catch { notCopied.append(pdf.location.lastPathComponent) }
        }
        return (copied, notCopied)
    }
}
