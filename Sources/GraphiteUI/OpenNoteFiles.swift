/**
 * File: OpenNoteFiles.swift
 * -------------------------
 * Layer: UI
 * Description: The notes and canvases open in the windows of the process, by file, so one in several windows is one document.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

/// The notes, or the canvases, open in the windows of the process, by file. A note open in two windows, or two
/// tabs, is one text, and a canvas in two windows is one board: an edit in one shows in the other at once, and a save
/// in either is the saved state of both, so neither save overwrites the other or is refused as another app's
/// change (`MarkdownSession`, `CanvasSession`). Sessions are held weakly and leave the list as they close.
@MainActor
final class OpenFileSessions<Session: AnyObject> {
    private struct WeakSession {
        weak var session: Session?
    }

    private var sessionsByFile: [String: [WeakSession]] = [:]

    /// The key of a file: its resolved path, the same whichever vault folder reached it.
    nonisolated static func key(for location: URL) -> String {
        location.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Adds `session` to its file's sessions and returns one already open, whose edits and
    /// saved state it takes.
    func register(_ session: Session, file: String) -> Session? {
        let openSessions = sessionsByFile[file, default: []].filter { entry in entry.session != nil }
        sessionsByFile[file] = openSessions + [WeakSession(session: session)]
        return openSessions.first?.session
    }

    /// `session`'s file moved: it is found under the new key from now on.
    func moveSession(_ session: Session, fromFile oldFile: String, toFile newFile: String) {
        let sessionsLeft = sessionsByFile[oldFile, default: []].filter { entry in entry.session != nil && entry.session !== session }
        sessionsByFile[oldFile] = sessionsLeft.isEmpty ? nil : sessionsLeft
        sessionsByFile[newFile, default: []].append(WeakSession(session: session))
    }

    /// The open sessions of the file.
    func sessions(ofFile file: String) -> [Session] {
        sessionsByFile[file, default: []].compactMap(\.session)
    }

    /// The open sessions of the files inside the folder, every window's: what waits to go into a note's text is each session's own.
    func sessions(inFolder folder: URL) -> [Session] {
        let folderPath = Self.key(for: folder) + "/"
        return sessionsByFile.flatMap { file, entries in file.hasPrefix(folderPath) ? entries.compactMap(\.session) : [] }
    }

    /// The other open sessions of the file.
    func siblings(of session: Session, file: String) -> [Session] {
        guard let entries = sessionsByFile[file] else { return [] }
        return entries.compactMap(\.session).filter { sibling in sibling !== session }
    }
}

typealias OpenNoteFiles = OpenFileSessions<MarkdownSession>
typealias OpenCanvasFiles = OpenFileSessions<CanvasSession>

extension WorkspaceModel {
    /// Saves the notes and canvases of the vault that other windows hold with changes not in their files yet. A move that
    /// rewrites a link in such a file would leave its window with a question about two versions, and a link just typed there
    /// would be missed. A base has nothing to save here: each change of it is written as it is made.
    /// - Returns: The notes and canvases that were saved.
    @discardableResult
    func saveDocumentsOfOtherWindows() async -> [VaultPath] {
        guard let root = folderAccess?.root else { return [] }
        var savedPaths: [VaultPath] = []
        for note in processServices.openNotes.sessions(inFolder: root) {
            note.takeInEverythingTyped()
            guard note.hasUnsavedChanges else { continue }
            do {
                try await note.save()
                if let path = vaultPath(for: try note.path.url(in: note.vaultRoot)) { savedPaths.append(path) }
            } catch { continue } // The note itself says why and keeps its text, and the move goes on without it.
        }
        for window in processServices.openWindows.all where window !== openWindow {
            savedPaths += await window.saveCanvases(root).compactMap { location in vaultPath(for: location) }
        }
        return savedPaths
    }

    /// Saves the canvases of this window inside `folder`, a card's text being typed included.
    func saveCanvasesWithUnsavedEdits(inside folder: URL) async -> [URL] {
        guard let root = folderAccess?.root else { return [] }
        let folderPath = OpenNoteFiles.key(for: folder) + "/"
        var savedLocations: [URL] = []
        for canvas in tabDocuments.values.compactMap(\.canvasSession) where canvas.hasUnsavedChanges {
            guard let location = try? canvas.path.url(in: root), OpenNoteFiles.key(for: location).hasPrefix(folderPath) else { continue } // Outside it.
            do {
                try await canvas.save()
                savedLocations.append(location)
            } catch { continue } // As for a note: the canvas says why and keeps its edits.
        }
        return savedLocations
    }
}
