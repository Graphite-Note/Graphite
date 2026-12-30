/**
 * File: WorkspaceCanvas.swift
 * ---------------------------
 * Layer: UI
 * Description: Opening and creating canvases in a window.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

/// Canvases in the workspace: opening a `.canvas` file in a tab, and creating one.
extension WorkspaceModel {
    /// The focused tab's canvas, once loaded.
    var canvasSession: CanvasSession? { activeDocument.loadedPath == selection ? activeDocument.canvasSession : nil }

    /// Keeps the names still typed on the window's canvases, before a save after which the window or the app goes.
    func endNamingOnCanvases() {
        for document in tabDocuments.values { document.canvasSession?.endNaming() }
    }

    /// Reads a canvas for a tab. A file that is not a readable canvas throws, and the tab
    /// says why; the file is not touched.
    func openCanvasSession(at path: VaultPath, store: VaultStore) async throws -> CanvasSession {
        let snapshot = try await store.read(path, maximumBytes: CanvasFile.maximumSourceBytes)
        let session = try CanvasSession(path: path, snapshot: snapshot, store: store, clock: clock, deviceDefaults: deviceDefaults,
                                        openCanvases: processServices.openCanvases) { [weak self] savedPath in
            self?.refreshIndex(for: [savedPath])
        }
        #if canImport(UIKit)
        // As for notes: "Default view for new tabs" decides between reading and editing.
        session.isWriting = initialNoteViewMode != .reading
        #endif
        // It shows the board of another window, which saved while this one read the file, or has not heard that another app did.
        if session.revision != snapshot.revision {
            session.draftKeeper = draftKeeper(for: path) // For the edits not saved there, when another app changed the file.
            await session.checkExternalChange()
        }
        await restoreUnsavedDraft(into: session)
        return session
    }

    /// A new, empty `.canvas` file as Obsidian creates one, opened ready to add cards.
    func createCanvas(named name: String, in directory: VaultPath? = nil, opens: Bool = true) async {
        guard let store else { return }
        do {
            if let problem = FileNameRules.problem(with: name, isNote: false) { throw GraphiteError.unavailable(problem) }
            let directory = newFileDirectory(directory)
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: name, extension: "canvas")
            _ = try await store.save(CanvasFile.emptyFileData, at: path, expecting: .absent)
            guard store === self.store else { return } // Another vault opened meanwhile: the new file is in the one left.
            refreshIndex(for: [path])
            guard opens else { return await showInListings(path) }
            await open(path)
            await showInListings(path)
            #if canImport(UIKit)
            if let session = canvasSession, session.path == path { session.isWriting = true }
            #endif
        } catch { errorMessage.report(error) }
    }
}
