/**
 * File: VaultCloudNotes.swift
 * ---------------------------
 * Layer: Index
 * Description: Notes the index found in the cloud: asking iCloud to download them, and reading each into the index once it
 *              is on this device, so bases, search and backlinks know a note without it being opened first.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// Most notes one pass asks iCloud for. A note's text is small; a pass after the next scan asks for the rest.
    public static let maximumCloudNotesPerPass = 5_000

    /// Markdown notes the index found in the cloud and could not read, at most `limit`, in path order. Only notes: a PDF,
    /// a picture or a canvas stays in the cloud until it is opened.
    public nonisolated func notesInTheCloud(limit: Int = VaultIndex.maximumCloudNotesPerPass) async throws -> [VaultPath] {
        try await readOnAReader { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE contentIndexed = ? AND size <= ? AND (path LIKE '%.md' OR path LIKE '%.markdown')"
                                + " ORDER BY path LIMIT ?",
                                arguments: [IndexedContentState.notDownloaded.rawValue, Self.maximumIndexedNoteBytes, max(limit, 0)])
                .compactMap { path in try? VaultPath(path) } // A stored path is valid; one that is not names no note.
        }
    }

    /// Asks the file provider to download these notes, without waiting for any of them.
    public nonisolated func requestDownloads(ofNotes notes: [VaultPath], root: URL) {
        for note in notes {
            guard let location = try? note.url(in: root) else { continue } // Outside the vault: not the vault's note.
            cloudFileStatus.requestDownload(location)
        }
    }

    /// Reads into the index the notes among `notes` that are now on this device, as a refresh reads them.
    /// - Parameter shownVersion: What the asking window has shown: another window on the vault may have read them first.
    /// - Returns: The notes read, and what changed since `shownVersion`, with the version it leads to; nil when none had arrived.
    public func readNotesNowOnThisDevice(_ notes: [VaultPath], root: URL, since shownVersion: IndexFactsVersion = IndexFactsVersion())
        throws -> (notes: [VaultPath], change: IndexRefreshChange, version: IndexFactsVersion)? {
        let arrivedNotes = notes.filter { note in
            guard let location = try? note.url(in: root) else { return false } // Outside the vault: never read here.
            return !cloudFileStatus.isNotDownloaded(location)
        }
        guard !arrivedNotes.isEmpty else { return nil }
        let (change, version) = try refreshReportingChange(paths: arrivedNotes, root: root, since: shownVersion)
        return (arrivedNotes, change, version)
    }
}
