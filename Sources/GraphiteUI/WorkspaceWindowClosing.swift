/**
 * File: WorkspaceWindowClosing.swift
 * ----------------------------------
 * Layer: UI
 * Description: What a window saves before it closes, and the copies of what cannot be saved in its file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

extension WorkspaceModel {
    /// The window is closing: a recording is stopped and saved, then everything open in it is saved. A document whose save fails
    /// keeps its edits in a copy beside it ("… Graphite edits"), since the window that held
    /// them goes; the names of those copies, and of documents not even a copy took, are
    /// returned for another window to show.
    func saveBeforeWindowCloses() async -> (copied: [String], notCopied: [String]) {
        await saveRecordingBeforeWindowCloses()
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
