/**
 * File: VaultCloudNotes.swift
 * ---------------------------
 * Layer: Index
 * Description: Notes the index found in the cloud: asking iCloud to download them, and reading each into the index once it
 *              is on this device, so bases, search and backlinks know a note without it being opened first; and the bases
 *              in the cloud, asked for so that a note showing one does not wait for its download.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// Most notes one pass asks iCloud for. A note's text is small; a pass after the next scan asks for the rest.
    public static let maximumCloudNotesPerPass = 5_000
    /// Most bases one pass looks at. A vault has a few dozen.
    public static let maximumCloudBasesPerPass = 500

    /// Markdown notes the index found in the cloud and could not read, at most `limit`, in path order. Only notes: a PDF,
    /// a picture or a canvas stays in the cloud until it is opened.
    public nonisolated func notesInTheCloud(limit: Int = VaultIndex.maximumCloudNotesPerPass) async throws -> [VaultPath] {
        try await readOnAReader { database in
            try String.fetchAll(database, sql: Self.notesInTheCloudQuery,
                                arguments: [IndexedContentState.notDownloaded.rawValue, Self.maximumIndexedNoteBytes, max(limit, 0)])
                .compactMap { path in try? VaultPath(path) } // A stored path is valid; one that is not names no note.
        }
    }

    /// Bases that are only in the cloud, in path order. The index does not read a base's text, so it is the file itself
    /// that tells; asking it downloads nothing.
    public nonisolated func basesInTheCloud(root: URL) async throws -> [VaultPath] {
        let paths = try await readOnAReader { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE path LIKE '%.base' AND size <= ? ORDER BY path LIMIT ?",
                                arguments: [BaseDefinition.maximumSourceBytes, Self.maximumCloudBasesPerPass])
        }
        return paths.compactMap { path in try? VaultPath(path) }.filter { base in // A stored path is valid; one that is not names no base.
            guard let location = try? base.url(in: root) else { return false } // Outside the vault: not the vault's base.
            return cloudFileStatus.isDatalessPlaceholder(location)
        }
    }

    /// Asks the file provider to download these notes or bases, without waiting for any of them.
    public nonisolated func requestDownloads(of files: [VaultPath], root: URL) {
        for file in files {
            guard let location = try? file.url(in: root) else { continue } // Outside the vault: not the vault's file.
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
